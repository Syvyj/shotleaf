import SwiftUI
import AppFeature
import Core

/// Thin entry point. All logic lives in the AppFeature package; this target only
/// provides the `@main`, the scenes, and the signable bundle for TCC permissions.
/// Starts as a menu-bar agent (LSUIElement = YES); "Show in Dock" in Settings
/// switches to a regular Dock app at runtime. The main UI is the floating panel.
@main
struct ShotleafApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarRootView(coordinator: delegate.coordinator)
        } label: {
            MenuBarLabel(coordinator: delegate.coordinator)
        }

        Settings {
            SettingsRootView(coordinator: delegate.coordinator)
        }
    }
}

/// Boots the coordinator at launch (reliable, vs. lazy scene `.task`).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator: AppCoordinator

    override init() {
        AppInfo.migrateFromAPILA() // before anything reads the settings or the files
        coordinator = AppCoordinator()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--guide-shots") { // developer run: PNGs of the windows for the site's guide
            let out = URL(fileURLWithPath: CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : NSTemporaryDirectory())
            Task { await GuideShots.run(coordinator, out: out); exit(0) }
            return
        }
        #endif
        // One Shotleaf at a time: two copies fight over the global hotkeys.
        if !OlderCopy.others.isEmpty {
            Task {
                if await OlderCopy.giveWay() { await coordinator.start() } else { NSApp.terminate(nil) }
            }
            return
        }
        #if DEBUG
        if CommandLine.arguments.contains("--install-update") { // developer run: the in-app update, end to end
            Task {
                await coordinator.start()
                for _ in 0..<60 where coordinator.update == nil { try? await Task.sleep(for: .seconds(0.5)) }
                coordinator.installUpdate(confirmed: true)
            }
            return
        }
        #endif
        Task { await coordinator.start() }
    }

    /// Finder › Open With › Shotleaf (or a picture dropped on the app): each one in the editor.
    func application(_ application: NSApplication, open urls: [URL]) {
        coordinator.openImages(urls)
    }

    /// A recording in progress is saved first. (Shotleaf's own restarts save it before they get here:
    /// they quit from a task, and the main queue doesn't run another one until that ends.)
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard coordinator.holdsRecording else { return .terminateNow }
        Task {
            sender.reply(toApplicationShouldTerminate: await coordinator.keepRecording())
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { coordinator.keepMarks() }

    /// Clicking the Dock icon (when shown) opens Settings — there's no main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { coordinator.openSettingsWindow() }
        return true
    }
}
