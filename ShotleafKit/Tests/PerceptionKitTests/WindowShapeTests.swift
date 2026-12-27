import CoreGraphics
import Testing
@testable import CaptureKit

@Suite("Window corners")
struct WindowShapeTests {
    static func context(_ w: Int, _ h: Int) -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    static func solid(_ w: Int, _ h: Int) -> CGImage {
        let ctx = context(w, h)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// A window with round corners, `alpha` see-through all over.
    static func window(_ w: Int, _ h: Int, alpha: CGFloat = 1) -> CGImage {
        let ctx = context(w, h)
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: alpha))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: 30, cornerHeight: 30, transform: nil))
        ctx.fillPath()
        return ctx.makeImage()!
    }

    /// Alpha at a pixel (y down).
    static func alpha(_ image: CGImage, _ x: Int, _ y: Int) -> Int {
        let ctx = context(image.width, image.height)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Int(ctx.data!.assumingMemoryBound(to: UInt8.self)[(y * image.width + x) * 4 + 3])
    }

    @Test("The corners go clear, the rest keeps the frozen picture")
    func corners() throws {
        let out = try #require(WindowShape.cut(Self.solid(300, 200), like: Self.window(300, 200), corner: 80))
        #expect(out.width == 300 && out.height == 200)
        for (x, y) in [(1, 1), (298, 1), (1, 198), (298, 198)] { #expect(Self.alpha(out, x, y) == 0) }
        for (x, y) in [(150, 1), (1, 100), (150, 100), (40, 40)] { #expect(Self.alpha(out, x, y) == 255) }
    }

    @Test("A see-through window stays solid, only its corners go")
    func translucent() throws {
        let out = try #require(WindowShape.cut(Self.solid(300, 200), like: Self.window(300, 200, alpha: 0.6), corner: 80))
        #expect(Self.alpha(out, 1, 1) == 0)
        #expect(Self.alpha(out, 40, 40) >= 253)
    }

    @Test("A window that changed its size meanwhile, or has square corners, is left as it was")
    func leftAlone() {
        #expect(WindowShape.cut(Self.solid(300, 200), like: Self.window(300, 240), corner: 80) == nil)
        #expect(WindowShape.cut(Self.solid(300, 200), like: Self.solid(300, 200), corner: 80) == nil)
    }
}
