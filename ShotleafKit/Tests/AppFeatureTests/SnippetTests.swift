import Testing
import AppKit
@testable import AppFeature

@Suite("Snippets")
@MainActor
struct SnippetTests {
    @Test("Pictures: saved with the snippet, pasted as separate pictures after the text, dropped from disk when unused")
    func pictures() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shotleaf-snip-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SnippetStore(file: dir.appendingPathComponent("s.json"))
        let work = SnippetFolder(name: "Робота")
        store.folders = [work]
        let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
        let saved = store.save(title: "Схема", text: "Як доїхати:", pngs: [png, png], folder: work.id)
        #expect(saved.folder == work.id && saved.images?.count == 2)
        #expect(store.imageURLs(saved).allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(SnippetStore(file: store.file).snippets.first?.images == saved.images) // survives a restart

        let board = NSPasteboard(name: .init("shotleaf-test-\(UUID())"))
        defer { board.releaseGlobally() }
        Paster.put("Як доїхати:", images: store.imageURLs(saved), on: board)
        let items = board.pasteboardItems ?? []
        #expect(items.count == 3 && items[0].string(forType: .string) == "Як доїхати:" && items[1].data(forType: .png) != nil)

        store.save(title: "Адреса", text: "вул. Садова, 1", pngs: [], folder: work.id)
        let shared = store.exportFiles(of: work.id, into: dir.appendingPathComponent("out/Робота"))
        #expect(shared.map(\.lastPathComponent) == ["Схема.png", "Схема 2.png", "Робота.txt"])
        #expect(try String(contentsOf: shared[2], encoding: .utf8).contains("Адреса\nвул. Садова, 1"))

        let files = store.imageURLs(saved)
        store.snippets.removeAll()
        #expect(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test("Variables: date, time, clipboard, answers; {cursor} says how far back the caret goes")
    func expand() {
        var c = DateComponents(); c.year = 2026; c.month = 10; c.day = 14; c.hour = 9; c.minute = 5
        let now = Calendar.current.date(from: c)!
        let text = "Добрий день, {?Ім'я}! Рахунок до {date}.{cursor} З повагою"
        #expect(SnippetText.questions(in: text + " {?Ім'я} {?Сума}") == ["Ім'я", "Сума"])
        let out = SnippetText.expand(text, answers: ["Ім'я": "Марино"], now: now)
        #expect(out.text.hasPrefix("Добрий день, Марино! Рахунок до "))
        #expect(out.text.hasSuffix(". З повагою") && out.afterCursor == " З повагою".count)
        #expect(SnippetText.expand("{clipboard}!", clipboard: "abc").text == "abc!")
        #expect(SnippetText.expand("a{?x}b").text == "ab")                      // unanswered: empty
        #expect(SnippetText.expand("x{cursor}y{cursor}z") == ("xyz", 2))       // only the first counts
        // What goes in is pasted as it is: a copied "{cursor}" or "{?x}" isn't read as a variable.
        #expect(SnippetText.expand("Hi {clipboard}!{cursor}", clipboard: "see {?x} {cursor}") == ("Hi see {?x} {cursor}!", 0))
        #expect(SnippetText.expand("{?Name} {cursor}ok", answers: ["Name": "{date}"]) == ("{date} ok", 2))
    }

    @Test("A bare word never fires: abbreviations get a ; in front, old ones too")
    func bareWord() throws {
        let bare = [Snippet(title: "Mail", text: "me@example.com", abbreviation: "mail")]
        for typing in ["mail", "write to mail", "e-mail", "gmail"] { #expect(SnippetExpander.match(typing, in: bare) == nil) }
        #expect(Snippet.abbreviation("mail") == ";mail" && Snippet.abbreviation("2fa") == ";2fa")
        #expect(Snippet.abbreviation(";mail") == ";mail" && Snippet.abbreviation("//sig") == "//sig" && Snippet.abbreviation("").isEmpty)
        let mail = [Snippet(title: "Mail", text: "me@example.com", abbreviation: ";mail")]
        #expect(SnippetExpander.match("write to ;mail", in: mail) != nil)
        #expect(SnippetExpander.match("write to mail", in: mail) == nil)

        // A store saved before this keeps working, with the ; added.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("snippets-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try #"{"snippets":[{"id":"\#(UUID())","title":"Mail","text":"me@example.com","abbreviation":"mail"}],"folders":[]}"#
            .write(to: file, atomically: true, encoding: .utf8)
        #expect(SnippetStore(file: file).snippets.first?.abbreviation == ";mail")
    }

    @Test("Abbreviation: the typing must end with it; the longest wins")
    func match() {
        let s = [Snippet(title: "a", text: "A", abbreviation: ";addr"), Snippet(title: "b", text: "B", abbreviation: "/dr"),
                 Snippet(title: "c", text: "C")]
        #expect(SnippetExpander.match("hello ;addr", in: s)?.title == "a")
        #expect(SnippetExpander.match("hello ;add", in: s) == nil)
        #expect(SnippetExpander.match("word /dr", in: s)?.title == "b")
    }

    @Test("Store: search by title, text or abbreviation; survives a restart")
    func store() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shotleaf-snippets-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = SnippetStore(file: file)
        let folder = SnippetFolder(name: "Робота")
        store.folders.append(folder)
        store.snippets.append(Snippet(title: "Реквізити ФОП", text: "IBAN UA00 1234 5678 0000 0000 0000 001", abbreviation: ";рекв", folder: folder.id))
        store.snippets.append(Snippet(title: "Підпис", text: "З повагою, Оксана", abbreviation: ";підп"))
        #expect(store.search("iban").count == 1 && store.search(";підп").count == 1 && store.search("").count == 2)
        let again = SnippetStore(file: file)
        #expect(again.snippets.count == 2 && again.folder(again.snippets[0].folder)?.name == "Робота")
    }

    @Test("A temporary paste puts the clipboard back as it was")
    func restore() {
        let board = NSPasteboard(name: .init("shotleaf-test-\(UUID())"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("мій текст", forType: .string)
        board.setData("{\\rtf1 x}".data(using: .utf8)!, forType: .rtf)
        let saved = Paster.snapshot(board)
        Paster.put("сніпет", on: board)
        #expect(board.string(forType: .string) == "сніпет")
        Paster.restore(saved, to: board)
        #expect(board.string(forType: .string) == "мій текст" && board.data(forType: .rtf) != nil)
        #expect(board.types?.contains(ClipboardHistory.ownType) == true) // not recorded again
    }

    @Test("Editor and the panel's Snippets tab render")
    func render() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shotleaf-snip-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SnippetStore(file: dir.appendingPathComponent("s.json"))
        let work = SnippetFolder(name: "Робота", color: 0)
        store.folders = [work, SnippetFolder(name: "Підписи", color: 1), SnippetFolder(name: "Адреси", color: 2)]
        store.snippets = [
            Snippet(title: "Відповідь клієнту", text: "Добрий день, {?Ім'я}!\nДякую за звернення. Надішлю рахунок до {date}.\n{cursor}\nЗ повагою, Оксана", abbreviation: ";відп", folder: work.id),
            Snippet(title: "Реквізити ФОП", text: "IBAN UA00 1234 5678 0000 0000 0000 001", abbreviation: ";рекв", folder: work.id),
        ]
        try renderPreview(SnippetEditorView(store: store).frame(width: 1000, height: 600), "snippets-editor.png")
        let model = ClipboardPanelModel(history: ClipboardHistory(folder: dir), snippets: store)
        model.showsSnippets = true
        try renderPreview(ClipboardPanelView(model: model, pick: { _, _ in }, close: {}), "clipboard-snippets.png")
        model.asking = store.snippets[0]
        model.answers = ["Ім'я": "Марино"]
        try renderPreview(ClipboardPanelView(model: model, pick: { _, _ in }, close: {}), "clipboard-asking.png")
    }
}

@Suite("A snippet's temporary paste")
@MainActor
struct SnippetPasteTests {
    @Test("The paste says when an app read it; a read before ⌘V doesn't count")
    func readWatch() {
        let board = NSPasteboard(name: .init("shotleaf-watch-\(UUID())"))
        defer { board.releaseGlobally() }
        let watch = ReadWatch()
        Paster.put("Добрий день!", on: board, watch: watch)
        #expect(board.types?.contains(ClipboardHistory.ownType) == true) // the history skips it without reading the text
        #expect(board.string(forType: .string) == "Добрий день!")      // a clipboard tool peeking first
        #expect(!watch.read)
        let second = ReadWatch()
        Paster.put("Добрий день!", on: board, watch: second)
        second.armed = true
        #expect(board.string(forType: .string) == "Добрий день!")
        #expect(second.read)
    }
}

@Suite("The clipboard panel")
@MainActor
struct ClipboardPanelFocusTests {
    @Test("Opens with the keyboard out of the search, so 1–9 paste a row")
    func opensOutOfSearch() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shotleaf-panel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let panel = ClipboardPanelController(history: ClipboardHistory(folder: dir), snippets: SnippetStore(file: dir.appendingPathComponent("s.json")))
        panel.show()
        defer { panel.close() }
        for _ in 0..<10 { try await Task.sleep(for: .milliseconds(50)) } // SwiftUI lays out and may focus late
        #expect(panel.isShown)
        #expect(!panel.searchHasKeyboard)
    }
}

@Suite("After text completion was removed")
struct LeftoverCompletionTests {
    @Test("The model goes from the Hugging Face cache (where the environment put it), the writing samples from Shotleaf's folder; other models stay")
    func removesLeftovers() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("shotleaf-leftover-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let support = home.appendingPathComponent("Support")
        let model = LeftoverCompletion.modelFolder(environment: [:], home: home)
        #expect(model.path.hasSuffix(".cache/huggingface/hub/models--mlx-community--gemma-4-e2b-4bit"))
        let other = model.deletingLastPathComponent().appendingPathComponent("models--someone--else")
        for folder in [model.appendingPathComponent("snapshots"), other, support] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("{}".utf8).write(to: support.appendingPathComponent("writing-history.json"))
        try Data("[]".utf8).write(to: support.appendingPathComponent("snippets.json"))
        LeftoverCompletion.remove(environment: [:], home: home, support: support)
        #expect(!FileManager.default.fileExists(atPath: model.path))
        #expect(!FileManager.default.fileExists(atPath: support.appendingPathComponent("writing-history.json").path))
        #expect(FileManager.default.fileExists(atPath: other.path))
        #expect(FileManager.default.fileExists(atPath: support.appendingPathComponent("snippets.json").path))
        #expect(LeftoverCompletion.modelFolder(environment: ["HF_HOME": "/Volumes/X/hf"], home: home).path
                == "/Volumes/X/hf/hub/models--mlx-community--gemma-4-e2b-4bit")
        #expect(LeftoverCompletion.modelFolder(environment: ["HF_HUB_CACHE": "/Volumes/X/cache"], home: home).path
                == "/Volumes/X/cache/models--mlx-community--gemma-4-e2b-4bit")
    }
}


/// A pretend text field in front: keys change `text`, nothing reaches the user's apps or clipboard.
@MainActor
private final class FakeField {
    var text = "Hi "
    var caretFromEnd = 0
    let expander: SnippetExpander
    let board = NSPasteboard(name: .init("shotleaf-expand-\(UUID())"))
    var asked: Snippet?
    private(set) var pastes = 0

    init(_ snippet: String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        let store = SnippetStore(file: file)
        store.snippets = [Snippet(title: "a", text: snippet, abbreviation: ";ad")]
        try? FileManager.default.removeItem(at: file)
        expander = SnippetExpander(store: store)
        board.clearContents()
        board.setString("mine", forType: .string)
        expander.board = board
        expander.frontApp = { 1 }
        expander.ask = { [unowned self] in asked = $0 }
        expander.pressDelete = { [unowned self] in if !text.isEmpty { text.removeLast() } }
        expander.pressPaste = { [unowned self] in pastes += 1; text += board.string(forType: .string) ?? "" }
        expander.pressLeft = { [unowned self] in caretFromEnd += $0 }
    }

    func type(_ chars: String) {
        for c in chars { text.append(c); expander.type(String(c)) }
    }

    func settle(until done: () -> Bool) async {
        for _ in 0..<300 where !done() { try? await Task.sleep(for: .milliseconds(20)) }
        for _ in 0..<100 where board.string(forType: .string) != "mine" { try? await Task.sleep(for: .milliseconds(30)) }
    }
}

@Suite("Typing on right after an abbreviation")
@MainActor
struct TypingOnTests {
    @Test("Every character typed on stays, after the snippet", arguments: [0, 30, 60, 75, 100])
    func keepsTyping(_ pause: Int) async {
        let field = FakeField("Main St 1")
        defer { field.board.releaseGlobally() }
        field.type(";ad")
        try? await Task.sleep(for: .milliseconds(pause))
        field.type(" x")
        await field.settle { field.pastes > 0 }
        #expect(field.text == "Hi Main St 1 x")
        #expect(field.pastes == 1)
        #expect(field.board.string(forType: .string) == "mine")
    }

    @Test("With {cursor}, what was typed on goes to the cursor")
    func atCursor() async {
        let field = FakeField("<b>{cursor}</b>")
        defer { field.board.releaseGlobally() }
        field.type(";ad")
        field.type("x")
        await field.settle { field.caretFromEnd > 0 }
        #expect(field.text == "Hi <b>x</b>" && field.caretFromEnd == 4)
    }

    @Test("Typing after the paste leaves the caret alone")
    func noLeftWhileTyping() async {
        let field = FakeField("<b>{cursor}</b>")
        defer { field.board.releaseGlobally() }
        let paste = field.expander.pressPaste
        field.expander.pressPaste = { paste(); field.type("x") }
        field.type(";ad")
        await field.settle { field.pastes > 0 }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(field.text == "Hi <b></b>x" && field.caretFromEnd == 0)
    }

    @Test("A snippet with a question keeps it too, after its text")
    func question() async {
        let field = FakeField("Dear {?Name}")
        defer { field.board.releaseGlobally() }
        field.type(";ad")
        field.type(",")
        await field.settle { field.asked != nil }
        #expect(field.text == "Hi " && field.asked?.text == "Dear {?Name},")
    }
}
