import AppKit
import Carbon

/// Abbreviations: typing a snippet's abbreviation (e.g. ";addr") anywhere
/// replaces it with the snippet. Listens to key presses in other apps (needs
/// Accessibility); secure fields never reach it.
/// The paste goes through the clipboard, which is put back right after.
@MainActor
final class SnippetExpander {
    let store: SnippetStore
    /// A snippet with {?questions}: the panel asks them.
    var ask: (Snippet) -> Void = { _ in }
    // Replaced in tests, so no real keys are sent and the user's clipboard stays out of it.
    var board = NSPasteboard.general
    var frontApp: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    var pressDelete: @MainActor () -> Void = { Paster.pressDeleteOnce() }
    var pressPaste: @MainActor () -> Void = { Paster.pressCommandV() }
    var pressLeft: @MainActor (Int) -> Void = { Paster.pressLeft($0) }

    private var typed = ""
    /// The same keys read on the Latin layout: "mail" typed with Ukrainian on
    /// still matches (it comes out as "ьфшд" in `typed`).
    private var keys = ""
    private var monitors: [Any] = []
    /// Clicks, arrows, Tab, shortcuts so far: one during an expansion may have moved the caret.
    private var moves = 0
    /// Typed on while an abbreviation is being replaced: erased with it and put into the snippet. Nil otherwise.
    private var typedOn: String?
    private var lastKey = ContinuousClock.now

    init(store: SnippetStore) { self.store = store }

    func start() {
        guard monitors.isEmpty else { return }
        if let keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.key(event) }
        }) { monitors.append(keys) }
        if let clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.moved() } // the caret may have moved
        }) { monitors.append(clicks) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        reset()
    }

    private func key(_ event: NSEvent) {
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Paster.marker { return } // our own keys
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        switch Int(event.keyCode) {
        case 51: moves += 1; typed = String(typed.dropLast()); keys = String(keys.dropLast()); return // ⌫
        case 36, 76, 48, 53, 123, 124, 125, 126, 115, 116, 119, 121: moved(); return // ↩ Tab esc arrows Home/End/PgUp/PgDn
        default: break
        }
        guard mods.subtracting(.option).isEmpty, let chars = event.characters, !chars.isEmpty else { moved(); return }
        type(chars, latin: Self.latin(event))
    }

    /// Characters the user typed.
    func type(_ chars: String, latin: String? = nil) {
        lastKey = .now
        if typedOn != nil { typedOn! += chars; return }
        moves += 1
        typed = String((typed + chars).suffix(64))
        keys = String((keys + (latin ?? chars)).suffix(64))
        guard let snippet = Self.match(typed, in: store.snippets) ?? Self.match(keys, in: store.snippets) else { return }
        reset()
        expand(snippet)
    }

    private func moved() { moves += 1; reset() }

    private func reset() { typed = ""; keys = "" }

    /// What the key types on the Latin (ASCII-capable) layout the user has.
    private static func latin(_ event: NSEvent) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let layout = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        let shift: UInt32 = event.modifierFlags.contains(.shift) ? UInt32(shiftKey >> 8) : 0
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = layout.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self), event.keyCode,
                           UInt16(kUCKeyActionDown), shift, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        return status == noErr && length > 0 ? String(utf16CodeUnits: chars, count: length) : nil
    }

    /// The snippet whose abbreviation the typing ends with (the longest wins).
    /// Only ";mail" style ones: a bare word ("mail") would go off in the middle of
    /// ordinary typing, so it never counts (the store gives such ones a ";").
    static func match(_ typed: String, in snippets: [Snippet]) -> Snippet? {
        snippets.filter { snippet in
            guard let first = snippet.abbreviation.first, !first.isLetter, !first.isNumber else { return false }
            return typed.hasSuffix(snippet.abbreviation)
        }
        .max { $0.abbreviation.count < $1.abbreviation.count }
    }

    private func expand(_ snippet: Snippet) {
        let app = frontApp(), moves = moves
        // Still where the abbreviation was typed? Else nothing is deleted or pasted.
        let here = { [weak self] in self?.frontApp() == app && self?.moves == moves }
        typedOn = ""
        Task {
            guard let (saved, ours, watch, afterCursor) = await replace(snippet, while: here) else { return }
            if afterCursor > 0 {
                try? await Task.sleep(for: .milliseconds(120))
                if here() { pressLeft(afterCursor) }
            }
            // The old clipboard comes back once the app has taken the snippet (a slow app gets up to 2 s).
            await watch.waitForRead(upTo: .seconds(2))
            Paster.restore(saved, to: board, ifStill: ours)
        }
    }

    /// Erases the abbreviation and pastes the snippet. What the user types on meanwhile is erased too and
    /// pasted as part of it. Nil: a question is asked instead, or the user has moved on.
    private func replace(_ snippet: Snippet, while here: () -> Bool) async
        -> (saved: [[NSPasteboard.PasteboardType: Data]], ours: Int, watch: ReadWatch, afterCursor: Int)? {
        defer { typedOn = nil }
        var erased = 0
        var pending: Int { snippet.abbreviation.count + (typedOn?.count ?? 0) - erased }
        func erase() async -> Bool {
            while pending > 0 {
                // We see a key before the app has typed it: let it land, then erase.
                while lastKey.duration(to: .now) < .milliseconds(50) { try? await Task.sleep(for: .milliseconds(10)) }
                guard await Paster.pressDelete(1, while: here, press: pressDelete) else { return false }
                erased += 1
            }
            return here()
        }
        guard await erase() else { return nil }
        if !SnippetText.questions(in: snippet.text).isEmpty {
            var snippet = snippet
            snippet.text = Self.adding(typedOn ?? "", to: snippet.text)
            ask(snippet)
            return nil
        }
        let saved = Paster.snapshot(board), clipboard = board.string(forType: .string) ?? ""
        while true {
            let filled = SnippetText.expand(Self.adding(typedOn ?? "", to: snippet.text), clipboard: clipboard)
            let watch = ReadWatch()
            Paster.put(filled.text, images: store.imageURLs(snippet), on: board, watch: watch)
            let ours = board.changeCount
            try? await Task.sleep(for: .milliseconds(40))
            let more = pending > 0
            guard await erase(), board.changeCount == ours else { Paster.restore(saved, to: board, ifStill: ours); return nil }
            if more { continue } // typed on since: once more, with that in it
            watch.armed = true
            typedOn = nil // from here on, typing lands after the snippet by itself
            pressPaste()
            return (saved, ours, watch, filled.afterCursor)
        }
    }

    /// `typed` where typing would go on: at {cursor}, else at the end.
    private static func adding(_ typed: String, to text: String) -> String {
        guard let cursor = text.range(of: "{cursor}") else { return text + typed }
        return text.replacingCharacters(in: cursor, with: typed + "{cursor}")
    }
}
