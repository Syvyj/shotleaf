import Core
import CoreGraphics
import ScreenCaptureKit

/// Clean corners for a window picked with a click. The picture comes from the frozen screen (menus and
/// tooltips stay as they were), so what is behind the window shows in its round corners; the window
/// alone, taken from macOS, tells which pixels those are. Its own picture isn't used: it may have changed.
enum WindowShape {
    /// How far a corner can reach, in points (the roundest macOS windows are well inside).
    static let corner: CGFloat = 40

    /// `picture` (the part `rect` of the window `frame`, both in points) with clear corners, or as it was if that can't be done.
    static func cut(_ picture: CGImage, rect: CGRect, window id: CGWindowID, frame: CGRect, scale: CGFloat) async -> CGImage {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let window = content.windows.first(where: { $0.windowID == id }), window.frame.size == frame.size else { return picture }
        let config = SCStreamConfiguration()
        config.width = Int((frame.width * scale).rounded(.up))
        config.height = Int((frame.height * scale).rounded(.up))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = false
        guard let alone = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
        else { return picture }
        // A window partly off the screen: the same part of it.
        let part = CaptureGeometry.pixelRect(fromView: rect.offsetBy(dx: -frame.minX, dy: -frame.minY), scale: scale,
                                             imageSize: CGSize(width: alone.width, height: alone.height))
        return alone.cropping(to: part).flatMap { cut(picture, like: $0, corner: Int(corner * scale)) } ?? picture
    }

    /// `picture` with the corners `shape` has clear; nil if there is nothing to cut, or their sizes differ.
    static func cut(_ picture: CGImage, like shape: CGImage, corner: Int) -> CGImage? {
        let w = picture.width, h = picture.height
        guard abs(shape.width - w) <= 2, abs(shape.height - h) <= 2,
              let out = CGContext.sRGB(width: w, height: h), let mask = CGContext.sRGB(width: w, height: h) else { return nil }
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        out.draw(picture, in: all)
        mask.draw(shape, in: all)
        guard let pixels = out.data?.assumingMemoryBound(to: UInt8.self), let alphas = mask.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let side = min(corner, w / 2, h / 2)
        guard side > 0 else { return nil }
        var changed = false
        for right in [false, true] {
            for bottom in [false, true] {
                func alpha(_ x: Int, _ y: Int) -> Int {
                    Int(alphas[(bottom ? h - 1 - y : y) * mask.bytesPerRow + (right ? w - 1 - x : x) * 4 + 3])
                }
                // A see-through window (Terminal) is as solid as it looked: only what is clearer than its inside goes.
                let inside = alpha(side - 1, side - 1)
                guard inside > 25 else { continue }
                for y in 0..<side {
                    for x in 0..<side {
                        let a = alpha(x, y)
                        guard a < inside else { continue }
                        changed = true
                        let at = (bottom ? h - 1 - y : y) * out.bytesPerRow + (right ? w - 1 - x : x) * 4
                        for c in 0..<4 { pixels[at + c] = UInt8(Int(pixels[at + c]) * a / inside) }
                    }
                }
            }
        }
        return changed ? out.makeImage() : nil
    }
}
