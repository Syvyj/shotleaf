import AppKit

/// Another copy of Shotleaf already running, from another place. Two at once fight over the global
/// hotkeys, so only one stays. An older one used to win silently: a new version put in another
/// folder just never opened.
@MainActor
public enum OlderCopy {
    public static var others: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0 != .current }
    }

    /// True once this copy may run: the others are older, the user agreed to quit them, and they have quit.
    public static func giveWay() async -> Bool {
        let others = others
        guard let first = others.first, others.allSatisfy({ isOlder($0.bundleURL) }) else { return others.isEmpty }
        guard Ask.show(String(localized: "An older Shotleaf (\(version(first.bundleURL) ?? "")) is running"),
            String(localized: "Quit it and use \(Updates.current)? Save what’s open in it first. Then move the old copy to the Trash, or it may start again at login: \(first.bundleURL?.path ?? "")"),
            buttons: [String(localized: "Quit the Old One"), String(localized: "Cancel")]) else { return false }
        others.forEach { $0.terminate() }
        let end = ContinuousClock.now + .seconds(10)
        while others.contains(where: { !$0.isTerminated }), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(100)) }
        return others.allSatisfy(\.isTerminated)
    }

    /// The copy at `url` is an older version than `current`.
    static func isOlder(_ url: URL?, than current: String = Updates.current) -> Bool {
        version(url).map { Updates.isNewer(current, than: $0) } ?? false
    }

    private static func version(_ url: URL?) -> String? {
        url.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }?["CFBundleShortVersionString"] as? String
    }
}
