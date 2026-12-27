import SwiftUI
import VisionKit

/// macOS Live Text over the shot: select words or lines like in Preview.
/// The overlay is owned by the screenshot view, which reads its selection.
struct LiveTextView: NSViewRepresentable {
    let overlay: ImageAnalysisOverlayView
    let image: CGImage
    /// Where the shot is on the canvas, which this view fills.
    let frame: CGRect

    /// As big as the canvas, so a scrolled shot's overlay can't take the clicks meant for the toolbars.
    final class Box: NSView {
        override var isFlipped: Bool { true }
    }

    func makeNSView(context: Context) -> Box {
        let box = Box()
        box.clipsToBounds = true
        box.addSubview(overlay)
        overlay.preferredInteractionTypes = .textSelection
        let image = image
        Task { @MainActor [overlay] in
            overlay.analysis = try? await ImageAnalyzer().analyze(image, orientation: .up, configuration: .init(.text))
            overlay.selectableItemsHighlighted = true
        }
        return box
    }

    func updateNSView(_ box: Box, context: Context) { overlay.frame = frame }
}
