import SwiftUI
import AppKit
import Core

/// The menu bar icon, with a dot while an update waits in the menu.
public struct MenuBarLabel: View {
    private let coordinator: AppCoordinator
    public init(coordinator: AppCoordinator) { self.coordinator = coordinator }

    public var body: some View {
        if let update = coordinator.update {
            Image(nsImage: BrandMark.menuBarIconWithUpdate)
                .accessibilityLabel(Text(verbatim: "Shotleaf. ") + Text("Update to Shotleaf \(update.version)…"))
        } else {
            Image(nsImage: BrandMark.menuBarIcon)
        }
    }
}

/// The menu bar menu: screenshots, text from a screenshot, settings, quit.
public struct MenuBarRootView: View {
    @Bindable private var coordinator: AppCoordinator
    @Environment(\.openSettings) private var openSettings

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        if let update = coordinator.update {
            Button(coordinator.updating ? "Updating Shotleaf…" : "Update to Shotleaf \(update.version)…") { coordinator.installUpdate() }
                .disabled(coordinator.updating)
            Divider()
        }
        if coordinator.isOn(.screenshots) {
            Button(Self.label(String(localized: "Screenshot…"), coordinator.actionHotkeys[.capture])) {
                coordinator.takeScreenshot()
            }
            Button(Self.label(String(localized: "Scrolling Screenshot…"), coordinator.actionHotkeys[.scrolling])) {
                coordinator.takeScrollingScreenshot()
            }
            if coordinator.isRecording {
                Button("Stop Recording") { coordinator.toggleRecording() }
            } else {
                Button(Self.label(String(localized: "Record Screen…"), coordinator.actionHotkeys[.record])) {
                    coordinator.toggleRecording()
                }
            }
            Menu("Screenshot with Delay") {
                Button("In 3 Seconds") { coordinator.takeScreenshot(delay: 3) }
                Button("In 5 Seconds") { coordinator.takeScreenshot(delay: 5) }
                Button("In 10 Seconds") { coordinator.takeScreenshot(delay: 10) }
            }
        }
        if coordinator.isOn(.screenText) {
            Button(Self.label(String(localized: "Text from Screenshot…"), coordinator.actionHotkeys[.screenshotText])) {
                coordinator.textFromScreenshot()
            }
        }
        if coordinator.isOn(.screenshots) {
            Button(Self.label(String(localized: "Edit Last Screenshot"), coordinator.actionHotkeys[.editLast])) {
                coordinator.editLastScreenshot()
            }
            Button(Self.label(String(localized: "Edit Image from Clipboard"), coordinator.actionHotkeys[.editClipboard])) {
                coordinator.editClipboardImage()
            }
            Button("Combine Images…") { coordinator.combineImages() }
            Button("Watermark Photos…") { coordinator.showBatchWatermark() }
            Menu("Recent Screenshots") {
                ForEach(coordinator.recentShots, id: \.self) { url in
                    Button {
                        coordinator.openRecent(url)
                    } label: {
                        if let thumb = Self.thumbnail(url) { Image(nsImage: thumb) }
                        Text(Self.recentTitle(url))
                    }
                }
                if coordinator.recentShots.isEmpty { Text("No screenshots yet") }
                Divider()
                Button("Show in Finder") { coordinator.showRecentFolder() }
                Button("Clear Recent Screenshots") { coordinator.clearRecentShots() }
                    .disabled(coordinator.recentShots.isEmpty)
            }
            if !coordinator.screenshots.recentRecordings.isEmpty {
                Menu("Recent Recordings") {
                    ForEach(coordinator.screenshots.recentRecordings, id: \.self) { url in
                        Button(Self.recordingTitle(url)) { coordinator.openRecording(url) }
                    }
                    Divider()
                    Text("Kept until Shotleaf restarts")
                }
            }
            if !ShotLinks.links.active.isEmpty {
                Menu("Screenshot Links") {
                    ForEach(ShotLinks.links.active, id: \.self) { made in
                        Menu(Self.linkTitle(made)) {
                            Button("Copy Link") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(made.url.absoluteString, forType: .string)
                            }
                            Button("Open") { NSWorkspace.shared.open(made.url) }
                            Button("Delete Now") { coordinator.deleteLink(made) }
                        }
                    }
                }
            }

        }
        Divider()

        if coordinator.isOn(.clipboard) {
            Menu("Clipboard History") {
                Button(Self.label(String(localized: "Open Clipboard…"), coordinator.actionHotkeys[.clipboard])) { coordinator.showClipboard() }
                if coordinator.isOn(.snippets) {
                    Button(Self.label(String(localized: "Snippets…"), coordinator.actionHotkeys[.snippets])) { coordinator.showClipboard(snippets: true) }
                    Button("Edit Snippets…") { coordinator.showSnippetEditor() }
                }
                if !coordinator.clipboard.queue.isEmpty {
                    Divider()
                    Text("Queue: \(coordinator.clipboard.queueTotal - coordinator.clipboard.queue.count) of \(coordinator.clipboard.queueTotal) pasted")
                    Button("Cancel Queue") { coordinator.cancelPasteQueue() }
                }
                Divider()
                ForEach(Array(coordinator.clipboard.items.prefix(10).enumerated()), id: \.element.id) { i, item in
                    Button("\(i + 1). \(String(ClipboardPanelView.line(item).prefix(50)))") { coordinator.pasteFromHistory(item.id) }
                }
                if coordinator.clipboard.items.isEmpty { Text("Nothing copied yet") }
                Divider()
                if coordinator.clipboard.isPaused {
                    Button("Resume Recording") { coordinator.pauseClipboard(minutes: nil) }
                } else {
                    Button("Pause for 5 Minutes") { coordinator.pauseClipboard(minutes: 5) }
                }
                Button("Clear History") { coordinator.clipboard.clear() }
            }
        } else if coordinator.isOn(.snippets) {
            Menu("Snippets") {
                Button(Self.label(String(localized: "Snippets…"), coordinator.actionHotkeys[.snippets])) { coordinator.showClipboard(snippets: true) }
                Button("Edit Snippets…") { coordinator.showSnippetEditor() }
            }
        }

        Button("Settings…") {
            openSettings()
            coordinator.raiseSettingsWindow()
        }
        .keyboardShortcut(",")
        Button("Setup Guide…") { coordinator.showOnboarding() }
        Button("Check for Updates…") { coordinator.checkForUpdatesNow() }
        Button("Report a Problem…") { NSWorkspace.shared.open(AppInfo.newIssue) }
        Button("Support the Author…") { NSWorkspace.shared.open(AppInfo.supportPage) }

        Divider()

        Button("Quit Shotleaf") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    /// "14:05" today, "11 Oct 2026, 14:05" before, from the file's time-stamped name.
    static func recentTitle(_ url: URL) -> String {
        guard let date = ScreenshotWindows.recentName.date(from: url.deletingPathExtension().lastPathComponent) else { return url.lastPathComponent }
        return date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
    }

    /// When it was recorded: "14:05", or with the day before today.
    static func recordingTitle(_ url: URL) -> String {
        guard let date = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate else { return url.lastPathComponent }
        return date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
    }

    /// "s.syvyj.dev/AbC12345 · 5 h left" (under an hour: minutes).
    static func linkTitle(_ made: ShotLinks.Made) -> String {
        let minutes = max(1, Int(made.until.timeIntervalSinceNow / 60))
        let left = minutes < 60 ? String(localized: "\(minutes) min left") : String(localized: "\(minutes / 60) h left")
        return "\(made.url.host() ?? "")\(made.url.path()) · \(left)"
    }

    /// Made once per shot: decoding ten full PNGs on every menu open was slow.
    @MainActor private static var thumbnails: [URL: NSImage] = [:]

    /// A small picture for the menu row.
    @MainActor static func thumbnail(_ url: URL) -> NSImage? {
        if let made = thumbnails[url] { return made }
        if thumbnails.count > 30 { thumbnails = [:] } // recent shots come and go
        guard let image = NSImage(contentsOf: url), image.size.width > 0 else { return nil }
        let side: CGFloat = 32
        let size = image.size.width >= image.size.height
            ? CGSize(width: side, height: max(1, side * image.size.height / image.size.width))
            : CGSize(width: max(1, side * image.size.width / image.size.height), height: side)
        // Drawn now, so the full picture isn't kept by the drawing handler.
        let thumb = NSImage(size: size)
        thumb.lockFocus()
        image.draw(in: CGRect(origin: .zero, size: size))
        thumb.unlockFocus()
        thumbnails[url] = thumb
        return thumb
    }

    private static func label(_ title: String, _ shortcut: HotkeyShortcut?) -> String {
        shortcut.map { "\(title) (\($0.title))" } ?? title
    }
}
