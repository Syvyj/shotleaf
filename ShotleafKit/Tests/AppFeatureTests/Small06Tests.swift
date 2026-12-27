import AppKit
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import AppFeature
@testable import Core

@Suite("Small things in 0.6")
@MainActor
struct Small06Tests {
    private static func video() throws -> URL {
        let url = TempFolder.recordings.new().appendingPathComponent("Recording.mp4")
        try Data("not really a video".utf8).write(to: url)
        return url
    }

    @Test("Recordings can be opened again, newest first, while their files are there")
    func recordings() async throws {
        let windows = ScreenshotWindows()
        let first = try Self.video(), second = try Self.video()
        await windows.showRecording(first)
        await windows.showRecording(second)
        #expect(windows.recentRecordings == [second, first])
        #expect(windows.open.count == 2)
        #expect(await windows.openRecording(first)) // open already: the same window
        #expect(windows.open.count == 2)
        for panel in windows.open.values { windows.close(panel) }
        #expect(await windows.openRecording(first))
        #expect(windows.open.count == 1)
        #expect(windows.recentRecordings == [second, first]) // opening doesn't reorder
        try FileManager.default.removeItem(at: second)
        #expect(await windows.openRecording(second) == false)
        #expect(windows.recentRecordings == [first])
        for panel in windows.open.values { windows.close(panel) }
    }

    @Test("The menu bar icon has a dot when an update is out")
    func dot() throws {
        func ink(_ image: NSImage) throws -> CGFloat { // the top right, where the mark leaves room
            let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 18, pixelsHigh: 18, bitsPerSample: 8, samplesPerPixel: 4,
                                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
            NSGraphicsContext.restoreGraphicsState()
            return rep.colorAt(x: 14, y: 3)?.alphaComponent ?? 0
        }
        #expect(try ink(BrandMark.menuBarIcon) < 0.1)
        #expect(try ink(BrandMark.menuBarIconWithUpdate) > 0.9)
        #expect(BrandMark.menuBarIconWithUpdate.isTemplate)
    }

    @Test("A click finds the word under it, also far down a long shot", .disabled(if: ProcessInfo.processInfo.environment["CI"] != nil))
    func word() async throws {
        let size = CGSize(width: 800, height: 6000)
        let ctx = try #require(CGContext.sRGB(width: 800, height: 6000))
        ctx.setFillColor(.white); ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let font: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black]
        ("Contact Margaret tomorrow" as NSString).draw(at: CGPoint(x: 40, y: 1000), withAttributes: font) // about 4980 from the top
        NSGraphicsContext.restoreGraphicsState()
        let image = try #require(ctx.makeImage())
        let start = 40 + ("Contact " as NSString).size(withAttributes: font).width
        let width = ("Margaret" as NSString).size(withAttributes: font).width
        let at = CGPoint(x: start + width / 2, y: 6000 - 1000 - 20)
        let found = try #require(await PrivateSpots.word(at: at, in: image, size: size))
        #expect(abs(found.minX - start) < 14 && abs(found.maxX - start - width) < 14)
        #expect(found.contains(at) && found.height < 70)
        #expect(await PrivateSpots.word(at: CGPoint(x: 400, y: 300), in: image, size: size) == nil)
    }

    @Test("A long address and a big headline are covered whole", .disabled(if: ProcessInfo.processInfo.environment["CI"] != nil))
    func wholeWord() async throws {
        let size = CGSize(width: 1600, height: 900)
        func covered(_ string: String, font: CGFloat, clickAt share: CGFloat) async throws -> (CGRect, CGRect) {
            let ctx = try #require(CGContext.sRGB(width: 1600, height: 900))
            ctx.setFillColor(.white); ctx.fill(CGRect(origin: .zero, size: size))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let text = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: font), .foregroundColor: NSColor.black])
            text.draw(at: CGPoint(x: 60, y: 400))
            NSGraphicsContext.restoreGraphicsState()
            let drawn = CGRect(x: 60, y: 900 - 400 - text.size().height, width: text.size().width, height: text.size().height)
            let at = CGPoint(x: drawn.minX + drawn.width * share, y: drawn.midY)
            return (try #require(await PrivateSpots.word(at: at, in: ctx.makeImage()!, size: size)), drawn)
        }
        let (address, drawn) = try await covered("https://example.com/reset/account/confirmation/8f3a9c27d1e64b50", font: 40, clickAt: 0.05)
        #expect(drawn.width > 1000 && address.minX < drawn.minX + 12 && address.maxX > drawn.maxX - 12)
        let (headline, big) = try await covered("Secret", font: 260, clickAt: 0.5)
        #expect(headline.height > big.height * 0.6)
    }

    @Test("Opening one recording twice at once makes one window")
    func twiceAtOnce() async throws {
        let windows = ScreenshotWindows()
        let url = try Self.video()
        async let a = windows.openRecording(url)
        async let b = windows.openRecording(url)
        _ = await (a, b)
        #expect(windows.open.count == 1)
        for panel in windows.open.values { windows.close(panel) }
    }

    private static func rounded() -> CGImage {
        let ctx = CGContext.sRGB(width: 100, height: 60)!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 100, height: 60), cornerWidth: 20, cornerHeight: 20, transform: nil))
        ctx.fillPath()
        return ctx.makeImage()!
    }

    @Test("Clear corners stay clear under marks, and turn white when a mark sticks out")
    func clearCorners() throws {
        let size = CGSize(width: 100, height: 60)
        func corner(_ r: CGRect) throws -> NSColor {
            let out = try #require(AnnotationRenderer.export(Self.rounded(), imageSize: size, items: [Annotation(kind: .rectangle(r), color: .coral)]))
            return try #require(NSBitmapImageRep(cgImage: out).colorAt(x: 0, y: 0))
        }
        #expect(try corner(CGRect(x: 30, y: 20, width: 20, height: 20)).alphaComponent == 0)
        #expect(try corner(CGRect(x: 80, y: 20, width: 60, height: 20)).alphaComponent == 1)
    }

    @Test("Saved as JPEG, clear corners are white")
    func jpegCorners() throws {
        let png = try #require(NSBitmapImageRep(cgImage: Self.rounded()).representation(using: .png, properties: [:]))
        let jpeg = try #require(ScreenshotWindows.encoded(png, as: .jpeg, scale: 1))
        let color = try #require(NSBitmapImageRep(data: jpeg)?.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB))
        #expect(color.redComponent > 0.95 && color.greenComponent > 0.95 && color.blueComponent > 0.95)
    }
}
