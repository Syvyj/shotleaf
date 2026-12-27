import AppKit
import SwiftUI
import Testing
@testable import AppFeature
@testable import Core

@Suite("Marks kept with recent shots")
@MainActor
struct SavedMarksTests {
    static func picture(_ w: Int = 200, _ h: Int = 100, _ color: NSColor = .white) -> CGImage {
        let ctx = CGContext.sRGB(width: w, height: h)!
        ctx.setFillColor(color.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    static func payload(_ image: CGImage = picture()) -> ImagePayload {
        ScreenshotWindows.payload(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!)
    }

    static func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("marks-\(UUID())") }

    static let fill = NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1)
    static let kinds: [Annotation.Kind] = [
        .arrow(from: CGPoint(x: 1, y: 2), to: CGPoint(x: 30, y: 40)), .rectangle(CGRect(x: 1, y: 2, width: 3, height: 4)),
        .highlight(CGRect(x: 2, y: 2, width: 3, height: 4)), .blur(CGRect(x: 3, y: 2, width: 3, height: 4)),
        .step(center: CGPoint(x: 5, y: 6), number: 3), .text(origin: CGPoint(x: 7, y: 8), string: "Привіт", tail: CGPoint(x: 1, y: 1), width: 90, size: 28),
        .text(origin: .zero, string: "plain"), .erase(CGRect(x: 4, y: 2, width: 3, height: 4), fill: fill),
        .piece(source: CGRect(x: 5, y: 2, width: 3, height: 4), offset: CGSize(width: 9, height: -9), fill: fill),
        .focus(CGRect(x: 6, y: 2, width: 3, height: 4)), .ellipse(CGRect(x: 7, y: 2, width: 3, height: 4)),
        .crop(CGRect(x: 8, y: 2, width: 30, height: 40)), .measure(from: .zero, to: CGPoint(x: 50, y: 0)),
        .pen([CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 5)]), .magnify(CGRect(x: 9, y: 2, width: 30, height: 30)),
    ]

    @Test("Every kind of mark comes back as it was")
    func everyKind() throws {
        let doc = AnnotationDocument()
        for kind in Self.kinds { doc.add(kind) }
        doc.restyle(doc.items[0].id, color: .sky, lineWidth: 7)
        doc.backdrop = Backdrop(fill: .solid(3), padding: 20, corner: 5)
        doc.watermark = Watermark(text: "me", position: 2)
        let url = Self.folder().appendingPathComponent("a.png")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.payload().data.write(to: url)
        SavedMarks(doc, size: CGSize(width: 100, height: 50)).write(beside: url)
        let saved = try #require(SavedMarks.beside(url))
        #expect(saved.size == CGSize(width: 100, height: 50))
        let back = AnnotationDocument()
        back.restore(saved)
        #expect(back.items.map(\.kind) == doc.items.map(\.kind))
        #expect(back.items.map(\.color) == doc.items.map(\.color))
        #expect(back.items.map(\.lineWidth) == doc.items.map(\.lineWidth))
        #expect(back.backdrop == doc.backdrop && back.watermark == doc.watermark)
    }

    @Test("A pasted picture and an applied crop come back; ⌘Z gives the shot as it was taken")
    func pictures() throws {
        let shot = Self.picture()
        let doc = AnnotationDocument()
        doc.add(.image(Self.picture(10, 10, .red), CGRect(x: 20, y: 20, width: 5, height: 5)))
        doc.add(.crop(CGRect(x: 10, y: 10, width: 40, height: 20)))
        doc.applyCrop(original: shot, size: CGSize(width: 100, height: 50))
        let data = try JSONEncoder().encode(SavedMarks(doc, size: CGSize(width: 100, height: 50)))
        let back = AnnotationDocument()
        back.restore(try JSONDecoder().decode(SavedMarks.self, from: data))
        #expect(back.base?.size == CGSize(width: 40, height: 20))
        #expect(back.base?.image.width == 80)
        guard case .image(let pasted, let at)? = back.items.first?.kind else { Issue.record("no picture"); return }
        #expect(pasted.width == 10 && at == CGRect(x: 10, y: 10, width: 5, height: 5))
        back.undo()
        #expect(back.items.isEmpty && back.base == nil)
    }

    private func view(_ windows: ScreenshotWindows) throws -> ScreenshotView {
        try #require((windows.open.values.first?.contentViewController as? NSHostingController<ScreenshotView>)?.rootView)
    }

    @Test("A recent shot reopens with its marks, until they are all removed")
    func reopens() throws {
        let dir = Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try #require(ScreenshotWindows.remember(Self.payload(), in: dir).first)
        let windows = ScreenshotWindows()
        windows.openRecent(url)
        let first = try view(windows)
        first.doc.add(.rectangle(CGRect(x: 5, y: 5, width: 20, height: 20)))
        windows.openRecent(url)
        #expect(windows.open.count == 1) // already open: its window comes to the front
        first.actions.close()
        #expect(windows.open.isEmpty)

        windows.openRecent(url)
        let second = try view(windows)
        #expect(second.doc.items.map(\.kind) == [.rectangle(CGRect(x: 5, y: 5, width: 20, height: 20))])
        second.doc.remove(second.doc.items[0].id)
        second.actions.close()
        #expect(SavedMarks.beside(url) == nil)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Marks keep their place on a screen of another density")
    func density() throws {
        let dir = Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try #require(ScreenshotWindows.remember(Self.payload(), in: dir).first)
        let doc = AnnotationDocument()
        doc.add(.blur(CGRect(x: 1, y: 1, width: 9, height: 9)))
        SavedMarks(doc, size: CGSize(width: 50, height: 25)).write(beside: url) // 4 pixels per point: no real screen has it
        let windows = ScreenshotWindows()
        windows.openRecent(url)
        let shown = try view(windows)
        defer { shown.actions.close() }
        #expect(shown.displaySize == CGSize(width: 50, height: 25))
    }

    @Test("Marks go with their shot, and aren't written once it's cleared")
    func cleared() throws {
        let dir = Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let doc = AnnotationDocument()
        doc.add(.blur(CGRect(x: 1, y: 1, width: 9, height: 9)))
        let marks = SavedMarks(doc, size: CGSize(width: 100, height: 50))
        let oldest = try #require(ScreenshotWindows.remember(Self.payload(), in: dir, now: Date(timeIntervalSince1970: 0)).first)
        marks.write(beside: oldest)
        for i in 1...10 { ScreenshotWindows.remember(Self.payload(), in: dir, now: Date(timeIntervalSince1970: Double(i) * 60)) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 10)
        marks.write(beside: oldest)
        #expect(SavedMarks.beside(oldest) == nil)
    }

    @Test("A damaged marks file opens the plain shot")
    func damaged() throws {
        let dir = Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try #require(ScreenshotWindows.remember(Self.payload(), in: dir).first)
        try Data("nonsense".utf8).write(to: SavedMarks.file(beside: url))
        let windows = ScreenshotWindows()
        windows.openRecent(url)
        let shown = try view(windows)
        defer { shown.actions.close() }
        #expect(shown.doc.isEmpty)
    }

    @Test("⌘Z after reopening takes the backdrop and watermark off too; redo brings them back")
    func undoEverything() {
        let doc = AnnotationDocument()
        doc.add(.blur(CGRect(x: 1, y: 1, width: 9, height: 9)))
        doc.backdrop = Backdrop()
        doc.watermark = Watermark(text: "me")
        let back = AnnotationDocument()
        back.restore(SavedMarks(doc, size: CGSize(width: 100, height: 50)))
        back.undo()
        #expect(back.isEmpty && back.backdrop == nil && back.watermark == nil)
        back.redo()
        #expect(back.items.count == 1 && back.backdrop == doc.backdrop && back.watermark == doc.watermark)
        // An ordinary step leaves them alone.
        back.add(.blur(CGRect(x: 1, y: 1, width: 9, height: 9)))
        back.undo()
        #expect(back.backdrop == doc.backdrop)
    }

    @Test("Quitting keeps the marks of an open editor")
    func quitting() throws {
        let dir = Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try #require(ScreenshotWindows.remember(Self.payload(), in: dir).first)
        let windows = ScreenshotWindows()
        windows.openRecent(url)
        let shown = try view(windows)
        defer { shown.actions.close() }
        shown.doc.add(.blur(CGRect(x: 1, y: 1, width: 9, height: 9)))
        windows.keepMarks()
        #expect(SavedMarks.beside(url)?.items.count == 1)
    }

    @Test("Marks that couldn't be written are tried again")
    func retried() throws {
        let dir = Self.folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try #require(ScreenshotWindows.remember(Self.payload(), in: dir).first)
        let windows = ScreenshotWindows()
        windows.openRecent(url)
        let shown = try view(windows)
        shown.doc.add(.blur(CGRect(x: 1, y: 1, width: 9, height: 9)))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        windows.keepMarks()
        #expect(SavedMarks.beside(url) == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        shown.actions.close()
        #expect(SavedMarks.beside(url)?.items.count == 1)
    }
}
