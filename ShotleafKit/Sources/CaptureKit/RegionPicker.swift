import AppKit
import Core
import ScreenCaptureKit

/// Region picker: freezes every screen first (so menus and
/// tooltips stay put), then shows a full-screen overlay per display where the
/// user drags a region, clicks a window, takes the whole screen, or repeats the
/// last region.
@MainActor
final class RegionPicker {
    static let shared = RegionPicker()

    /// Last picked region (display + view rect) for "R — repeat"; kept across launches.
    private var last: (displayID: CGDirectDisplayID, rect: CGRect)? {
        get {
            guard let saved = UserDefaults.standard.array(forKey: "lastRegion") as? [Double], saved.count == 5 else { return nil }
            return (CGDirectDisplayID(saved[0]), CGRect(x: saved[1], y: saved[2], width: saved[3], height: saved[4]))
        }
        set {
            let saved = newValue.map { [Double($0.displayID), $0.rect.minX, $0.rect.minY, $0.rect.width, $0.rect.height] }
            UserDefaults.standard.set(saved, forKey: "lastRegion")
        }
    }

    /// Takes the frozen pictures of the screens; tests give their own.
    private let freeze: @MainActor () async throws -> [Frozen]

    init(freeze: @escaping @MainActor () async throws -> [Frozen] = RegionPicker.freezeScreens) { self.freeze = freeze }

    private var picking = false
    private var windows: [NSPanel] = []
    private var continuation: CheckedContinuation<Picked, Error>?

    /// What the user chose: a region of one display (from its frozen image).
    /// Made and used on the main actor; only passes through the continuation.
    struct Picked: @unchecked Sendable {
        let screen: NSScreen
        let displayID: CGDirectDisplayID
        /// Points, top-left origin of that screen.
        let rect: CGRect
        /// The user asked for a scrolling screenshot of it (S in the picker).
        let scrolling: Bool
        /// The window clicked (not an area drawn), and its frame in the same points.
        var window: (id: CGWindowID, frame: CGRect)?
        fileprivate let frozen: Frozen

        /// The region from the frozen screen; a window without what shows behind its round corners.
        func image() async throws -> CGImage {
            let picture = try RegionPicker.crop(frozen, rect).get()
            guard let window else { return picture }
            return await WindowShape.cut(picture, rect: rect, window: window.id, frame: window.frame, scale: screen.backingScaleFactor)
        }
    }

    /// The chosen region as a picture.
    func pick() async throws -> CGImage {
        try await pickArea().image()
    }

    /// Just where the user pointed (scrolling capture films it live, recording records it).
    /// `allowScrolling`: false hides S (scrolling screenshot), e.g. when picking an area to record.
    func pickArea(allowScrolling: Bool = true) async throws -> Picked {
        guard !picking else { throw AppError.cancelled }
        picking = true // before the first await: two quick presses would both get through
        defer { picking = false }
        let frozen = try await freeze()
        guard !frozen.isEmpty else { throw AppError.missingContext(String(localized: "No screen to capture")) }
        let onScreen = Self.onScreenWindows()

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            show(frozen, onScreen: onScreen, allowScrolling: allowScrolling)
        }
    }

    // MARK: Freeze

    struct Frozen {
        let screen: NSScreen
        let displayID: CGDirectDisplayID
        let image: CGImage
        /// The screen in CG-global coordinates (top-left origin of the primary display).
        let globalFrame: CGRect
    }

    static func freezeScreens() async throws -> [Frozen] {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw AppError.permissionDenied("Screen Recording")
        }
        // Never capture Shotleaf's own panel, even if it hasn't finished hiding.
        let ownApps = content.applications.filter { $0.processID == getpid() }

        var frozen: [Frozen] = []
        for screen in NSScreen.screens {
            guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let display = content.displays.first(where: { $0.displayID == displayID })
            else { continue }
            let scale = screen.backingScaleFactor
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = UserDefaults.standard.bool(forKey: DefaultsKey.captureShowsCursor) // Settings → Screenshots
            config.captureResolution = .best
            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            frozen.append(Frozen(screen: screen, displayID: displayID, image: image, globalFrame: CGDisplayBounds(displayID)))
        }
        return frozen
    }

    /// Normal app windows, front to back, in CG-global coordinates.
    private static func onScreenWindows() -> [(id: CGWindowID, frame: CGRect)] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int32) != getpid(),
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width >= 40, rect.height >= 40
            else { return nil }
            return (id, rect)
        }
    }

    // MARK: Overlay

    private func show(_ frozen: [Frozen], onScreen: [(id: CGWindowID, frame: CGRect)], allowScrolling: Bool) {
        for item in frozen {
            let size = item.screen.frame.size
            let local = onScreen
                .filter { $0.frame.intersects(item.globalFrame) }
                .map { (id: $0.id, frame: CaptureGeometry.viewRect(fromGlobal: $0.frame, screen: item.globalFrame)) }
            let view = SelectionView(
                frame: CGRect(origin: .zero, size: size),
                image: item.image,
                scale: item.screen.backingScaleFactor,
                windows: local.map(\.frame),
                canRepeat: last != nil,
                allowScrolling: allowScrolling
            ) { [weak self] outcome in
                self?.complete(outcome, on: item, windows: local, frozen: frozen)
            }
            let window = OverlayWindow(
                contentRect: item.screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            window.level = .screenSaver
            window.hidesOnDeactivate = false
            window.isFloatingPanel = true
            window.isOpaque = true
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.acceptsMouseMovedEvents = true
            window.contentView = view
            window.setFrame(item.screen.frame, display: false)
            window.orderFrontRegardless()
            windows.append(window)
        }
        // Non-activating panels take the keyboard without activating Shotleaf —
        // macOS may refuse to activate us (cooperative activation), and then
        // Esc / Return would go to the app underneath.
        // Keyboard goes to the screen under the mouse.
        let mouse = NSEvent.mouseLocation
        let keyWindow = windows.first { $0.frame.contains(mouse) } ?? windows.first
        keyWindow?.makeKeyAndOrderFront(nil)
        keyWindow?.makeFirstResponder(keyWindow?.contentView)
        NSCursor.crosshair.set()
    }

    private func complete(_ outcome: SelectionView.Outcome, on item: Frozen, windows local: [(id: CGWindowID, frame: CGRect)], frozen: [Frozen]) {
        let result: Result<Picked, Error>
        switch outcome {
        case .cancel:
            result = .failure(AppError.cancelled)
        case .region(let rect, let scrolling):
            last = (item.displayID, rect)
            result = .success(Picked(screen: item.screen, displayID: item.displayID, rect: rect, scrolling: scrolling, frozen: item))
        case .window(let frame):
            let rect = frame.intersection(CGRect(origin: .zero, size: item.screen.frame.size))
            last = (item.displayID, rect)
            result = .success(Picked(screen: item.screen, displayID: item.displayID, rect: rect, scrolling: false,
                                     window: local.first { $0.frame == frame }, frozen: item))
        case .repeatLast:
            if let last, let target = frozen.first(where: { $0.displayID == last.displayID }) {
                result = .success(Picked(screen: target.screen, displayID: target.displayID, rect: last.rect, scrolling: false, frozen: target))
            } else {
                result = .failure(AppError.cancelled)
            }
        }
        windows.forEach { $0.orderOut(nil) }
        windows = []
        NSCursor.arrow.set()
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(with: result)
    }

    nonisolated fileprivate static func crop(_ item: Frozen, _ rect: CGRect) -> Result<CGImage, Error> {
        let pixels = CaptureGeometry.pixelRect(
            fromView: rect,
            scale: item.screen.backingScaleFactor,
            imageSize: CGSize(width: item.image.width, height: item.image.height)
        )
        guard !pixels.isEmpty, let cropped = item.image.cropping(to: pixels) else {
            return .failure(AppError.cancelled)
        }
        return .success(cropped)
    }
}

/// Borderless panels can't become key by default — the picker needs keys.
private final class OverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
