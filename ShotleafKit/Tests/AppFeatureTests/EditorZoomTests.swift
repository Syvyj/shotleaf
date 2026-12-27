import AppKit
import SwiftUI
import Testing
import VisionKit
@testable import AppFeature
@testable import Core

@Suite("Editor zoom")
@MainActor
struct EditorZoomTests {
    static let canvas = CGSize(width: 1000, height: 700)
    static let tall = CGSize(width: 800, height: 12_000)

    static func view(_ picture: CGSize, zoom: CGFloat? = nil, pan: CGPoint? = nil, content: CGRect? = nil, canvas: CGSize = canvas) -> EditorZoom {
        EditorZoom(canvas: canvas, picture: picture, content: content ?? CGRect(origin: .zero, size: picture), zoom: zoom, pan: pan)
    }

    @Test("Without a zoom the whole shot shows, centred and never enlarged")
    func whole() {
        let small = Self.view(CGSize(width: 400, height: 300))
        #expect(small.scale == 1)
        #expect(small.origin == CGPoint(x: 300, y: 200))
        let long = Self.view(Self.tall)
        #expect(long.scale == 620.0 / 12_000)
        #expect(abs(long.rect.minY - 40) < 0.01 && abs(long.rect.maxY - 660) < 0.01)
    }

    @Test("A zoomed long shot starts at its top and scrolls to its end, no further")
    func scrolls() {
        let v = Self.view(Self.tall, zoom: 1)
        #expect(v.origin == CGPoint(x: 100, y: 40))
        #expect(v.panned(by: CGSize(width: 50, height: 500)) == CGPoint(x: 100, y: 40))
        #expect(v.panned(by: CGSize(width: 0, height: -300)) == CGPoint(x: 100, y: -260))
        #expect(v.panned(by: CGSize(width: 0, height: -99_999)) == CGPoint(x: 100, y: 700 - 40 - 12_000))
    }

    @Test("Zooming keeps the spot under the pointer in place")
    func anchored() {
        let v = Self.view(Self.tall, zoom: 1, pan: CGPoint(x: 100, y: -5000))
        let at = CGPoint(x: 500, y: 300)
        let before = v.point(at: at)
        let next = v.zoomed(to: 2, at: at)
        let after = Self.view(Self.tall, zoom: next.zoom, pan: next.pan)
        #expect(after.scale == 2)
        #expect(after.point(at: at) == before)
    }

    @Test("Zoom stops at 400% and at the whole shot")
    func limits() {
        let v = Self.view(Self.tall, zoom: 1)
        #expect(v.zoomed(to: 9, at: .zero).zoom == 4)
        #expect(v.zoomed(to: 0.001, at: .zero).zoom == nil)
        // The window grew: the whole shot is bigger than the zoom picked before.
        #expect(Self.view(CGSize(width: 800, height: 700), zoom: 0.5).scale == 620.0 / 700)
    }

    @Test("After a crop the picture is still in view, wherever it was scrolled to")
    func cropped() {
        let v = Self.view(CGSize(width: 800, height: 900), zoom: 1, pan: CGPoint(x: 100, y: -9000))
        #expect(v.origin.y == CGFloat(-240))
    }

    @Test("Marks outside the shot can be scrolled to")
    func outside() {
        let v = Self.view(CGSize(width: 400, height: 300), content: CGRect(x: 0, y: 0, width: 400, height: 800))
        #expect(v.origin == CGPoint(x: 300, y: 200)) // the shot stays centred until scrolled
        #expect(v.panned(by: CGSize(width: 0, height: -999)).y == CGFloat(-140))
    }

    @Test("Long shots open readable, the rest whole")
    func opening() {
        let room = CGSize(width: 1300, height: 650)
        let ordinary = EditorZoom.opening(CGSize(width: 1500, height: 950), room: room)
        #expect(ordinary.zoom == nil)
        #expect(ordinary.size == ScreenshotWindows.fit(points: CGSize(width: 1500, height: 950), in: room))
        let long = EditorZoom.opening(Self.tall, room: room)
        #expect(long.zoom == 1)
        #expect(long.size == CGSize(width: 800, height: 650))
        let longAndWide = EditorZoom.opening(CGSize(width: 2600, height: 12_000), room: room)
        #expect(longAndWide.zoom == 0.5)
        #expect(longAndWide.size == CGSize(width: 1300, height: 650))
        let panorama = EditorZoom.opening(CGSize(width: 9000, height: 500), room: room)
        #expect(panorama.zoom == 1)
        #expect(panorama.size == CGSize(width: 1300, height: 500))
    }

    @Test("Handles and lines are as easy to hit at any zoom")
    func tolerance() {
        let arrow = Annotation(kind: .arrow(from: .zero, to: CGPoint(x: 100, y: 0)), color: .coral)
        let near = CGPoint(x: 50, y: 20)
        #expect(AnnotationEditing.hit([arrow], at: near) == nil)
        #expect(AnnotationEditing.hit([arrow], at: near, tolerance: 32) == arrow.id)
        let thick = Annotation(kind: arrow.kind, color: .coral, lineWidth: 7)
        #expect(AnnotationEditing.hit([thick], at: CGPoint(x: 50, y: 3), tolerance: 2) == thick.id) // at 400%
        #expect(AnnotationEditing.handle(of: arrow.kind, at: CGPoint(x: 0, y: 5)) == .arrowStart)
        #expect(AnnotationEditing.handle(of: arrow.kind, at: CGPoint(x: 0, y: 5), tolerance: 2) == nil)
    }

    @Test("The wheel scrolls; with ⌘ it zooms")
    func wheel() throws {
        func event(_ flags: CGEventFlags) throws -> NSEvent {
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 30, wheel2: -10, wheel3: 0))
            cg.flags = flags
            return try #require(NSEvent(cgEvent: cg))
        }
        guard case .pan(let by)? = CanvasScroll.action(for: try event([])) else { Issue.record("no pan"); return }
        #expect(by.height > 0 && by.width < 0)
        guard case .zoom(let factor)? = CanvasScroll.action(for: try event(.maskCommand)) else { Issue.record("no zoom"); return }
        #expect(factor > 1)
    }

    @Test("A long shot's window fits the screen, and its marks export at their usual size")
    func window() throws {
        let screen = try #require(NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)
        guard screen.visibleFrame.height > 500 else { return }
        let scale = screen.backingScaleFactor
        let ctx = try #require(CGContext.sRGB(width: Int(400 * scale), height: Int(9000 * scale)))
        let png = try #require(NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:]))
        let windows = ScreenshotWindows()
        windows.show(ScreenshotWindows.payload(png), sound: false)
        let panel = try #require(windows.open.values.first)
        defer { windows.close(panel) }
        #expect(panel.frame.height <= screen.visibleFrame.height)
        let view = try #require((panel.contentViewController as? NSHostingController<ScreenshotView>)?.rootView)
        #expect(view.displaySize == CGSize(width: 400, height: 9000)) // marks are in the shot's own points
        #expect(view.openZoom == 1)
    }

    @Test("In text mode a scrolled shot leaves the header's clicks alone")
    func liveTextStaysOnCanvas() throws {
        let overlay = ImageAnalysisOverlayView()
        let view = ScreenshotView(image: NSImage(size: Self.tall), cgImage: ScreenshotWindowTests.blankImage, pixelSize: Self.tall,
                                  displaySize: Self.tall, actions: ScreenshotActions(copy: { true }, save: { nil }, pin: {}, close: {}, dragFile: { nil }),
                                  doc: AnnotationDocument(), openSize: CGSize(width: 800, height: 500), openZoom: 1,
                                  look: .init(zoom: 1, pan: CGPoint(x: 0, y: -5000)), liveText: overlay)
        let panel = ScreenshotWindows.makePanel(view, proposedWidth: 1100, resizable: true)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let content = try #require(panel.contentView)
        content.layoutSubtreeIfNeeded()
        func isText(fromTop y: CGFloat) -> Bool {
            let hit = content.hitTest(NSPoint(x: 400, y: content.superview!.isFlipped ? y : content.bounds.height - y))
            return hit?.isDescendant(of: overlay) == true
        }
        #expect(isText(fromTop: 300))
        #expect(!isText(fromTop: 30))
    }

    @Test("A loupe shows the same picture in a long shot")
    func loupe() throws {
        let ctx = try #require(CGContext.sRGB(width: 200, height: 400))
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 400))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 90, y: 90, width: 20, height: 20)) // 300 from the top
        let made = try #require(AnnotationRenderer.export(ctx.makeImage()!, imageSize: CGSize(width: 200, height: 400),
                                                          items: [Annotation(kind: .magnify(CGRect(x: 60, y: 260, width: 80, height: 80)), color: .coral)]))
        let rep = NSBitmapImageRep(cgImage: made)
        func red(_ x: Int, _ y: Int) -> Bool { rep.colorAt(x: x, y: y).map { $0.redComponent > 0.9 && $0.greenComponent < 0.2 } ?? false }
        #expect(red(100, 300) && red(83, 300) && red(117, 317)) // 20 px drawn as 40
        #expect(!red(77, 300) && !red(100, 324))
    }
}
