import Core
import AppKit
import Observation
import SwiftUI
import ServiceManagement
import OSLog

/// Looking for a new version and updating to it.
extension AppCoordinator {
    // MARK: Updates

    public var checksForUpdates: Bool { container.settings.checksForUpdates }

    public func setChecksForUpdates(_ on: Bool) {
        container.settings.checksForUpdates = on
        startUpdateChecks()
    }

    /// At launch, then once a day while Shotleaf runs.
    func startUpdateChecks() {
        updateTask?.cancel()
        guard checksForUpdates else { update = nil; return }
        updateTask = Task { [weak self] in
            var launch = true
            while !Task.isCancelled {
                let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
                if launch || Date().timeIntervalSince(last) > 86_400, let release = try? await Updates.latest() {
                    UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
                    self?.update = Updates.isNewer(release.version, than: Updates.current) ? release : nil
                }
                launch = false
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Downloads the update, checks it and restarts into it. Windows close with the
    /// restart, so it asks first (unless that was just asked). If it can't, the
    /// DMG can still be downloaded by hand.
    public func installUpdate(confirmed: Bool = false) {
        guard let release = update, !updating else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !confirmed {
            guard Ask.show(String(localized: "Update to Shotleaf \(release.version)?"),
                String(localized: "Shotleaf downloads it, checks it and restarts in a few seconds. Open screenshots and recordings close, so copy or save what you need first."),
                buttons: [String(localized: "Update"), String(localized: "Later")]) else { return }
        }
        updating = true
        Task {
            do {
                let staged = try await Updates.prepare(release)
                guard await keepRecording() else {
                    try? FileManager.default.removeItem(at: staged)
                    updating = false
                    return
                }
                Updates.swapAndRelaunch(staged)
            } catch {
                updating = false
                Self.log.error("update failed: \(error.localizedDescription, privacy: .public)")
                if Ask.show(String(localized: "Couldn’t update Shotleaf"),
                    error.localizedDescription + " " + String(localized: "You can download the new version and drag it onto Applications yourself."),
                    buttons: [String(localized: "Download"), String(localized: "Cancel")]) { NSWorkspace.shared.open(release.download) }
            }
        }
    }

    /// "Check for Updates…": the answer right away, in a window.
    public func checkForUpdatesNow() {
        Task {
            guard let release = try? await Updates.latest() else {
                if !Ask.show(String(localized: "Couldn’t check for updates"),
                    String(localized: "GitHub didn’t answer. Check the internet connection and try again, or look at the releases page."),
                    buttons: [String(localized: "OK"), String(localized: "Open Releases Page")]) { NSWorkspace.shared.open(AppInfo.releases) }
                return
            }
            let newer = Updates.isNewer(release.version, than: Updates.current)
            update = newer ? release : nil
            if newer {
                if Ask.show(String(localized: "Shotleaf \(release.version) is out"),
                    String(localized: "You have \(Updates.current). Shotleaf downloads the new version, checks it and restarts; your settings and permissions stay."),
                    buttons: [String(localized: "Update"), String(localized: "Later")]) { installUpdate(confirmed: true) }
            } else {
                Ask.show(String(localized: "Shotleaf is up to date"), String(localized: "\(Updates.current) is the newest version."))
            }
        }
    }
}
