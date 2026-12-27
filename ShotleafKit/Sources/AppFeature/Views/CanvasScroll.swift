import AppKit
import SwiftUI

/// Scrolling and pinching over the canvas. SwiftUI has no gesture for the wheel, and the views on the
/// canvas (drag-out, Live Text) would swallow it, so this watches the window's events for its own area.
struct CanvasScroll: NSViewRepresentable {
    enum Action {
        case pan(CGSize)
        case zoom(CGFloat)
    }

    /// The action, and where on the canvas the pointer is (y down).
    var act: (Action, CGPoint) -> Void

    static func action(for event: NSEvent) -> Action? {
        switch event.type {
        case .magnify:
            return .zoom(max(0.1, 1 + event.magnification))
        case .scrollWheel:
            let line: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 16 // a mouse wheel counts lines, a trackpad points
            guard event.modifierFlags.contains(.command) else {
                return .pan(CGSize(width: event.scrollingDeltaX * line, height: event.scrollingDeltaY * line))
            }
            // The glide after a scroll must not turn into zoom when ⌘ is pressed.
            return event.momentumPhase.isEmpty ? .zoom(exp(event.scrollingDeltaY * line * 0.01)) : nil
        default:
            return nil
        }
    }

    final class Watcher: NSView {
        var act: (Action, CGPoint) -> Void = { _, _ in }
        private var monitor: Any?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow new: NSWindow?) {
            super.viewWillMove(toWindow: new)
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = new == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                let at = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(at), let action = CanvasScroll.action(for: event) else { return event }
                self.act(action, at)
                return nil
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.act = act }
}
