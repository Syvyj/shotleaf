import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import AppFeature

private func tempFolder() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shotleaf-052-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Suite("Nothing is overwritten")
@MainActor
struct NoOverwriteTests {
    @Test("Watermark photos: a file already in the folder stays; two photos with one name both come out")
    func watermark() throws {
        let dir = try tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let photo = try BatchWatermarkTests.sidewaysJPEG(in: dir)
        let out = dir.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let theirs = out.appendingPathComponent("photo.jpg")
        try Data("not ours".utf8).write(to: theirs)
        let mark = Watermark(text: "S", position: 4, size: 0.5, opacity: 1)
        let names = try (0..<2).map { _ in try BatchWatermark.render(photo, mark: mark, format: .original, into: out).lastPathComponent }
        #expect(names == ["photo 2.jpg", "photo 3.jpg"])
        #expect(try Data(contentsOf: theirs) == Data("not ours".utf8))
    }

    @Test("Watermark photos: the \u{201C}watermarked\u{201D} copy next to the original isn't replaced either")
    func watermarkedTwice() throws {
        let dir = try tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let photo = try BatchWatermarkTests.sidewaysJPEG(in: dir)
        let mark = Watermark(text: "S", position: 4, size: 0.5, opacity: 1)
        let names = try (0..<2).map { _ in try BatchWatermark.render(photo, mark: mark, format: .original, into: dir).lastPathComponent }
        #expect(names == ["photo watermarked.jpg", "photo watermarked 2.jpg"])
    }

    @Test("A snippets folder saved to Finder keeps the files already there")
    func snippets() throws {
        let dir = try tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SnippetStore(file: dir.appendingPathComponent("s.json"))
        let work = SnippetFolder(name: "Work")
        store.folders = [work]
        let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
        store.save(title: "Map", text: "Left, then right", pngs: [png], folder: work.id)
        let out = dir.appendingPathComponent("Work")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for name in ["Map.png", "Work.txt"] { try Data("not ours".utf8).write(to: out.appendingPathComponent(name)) }
        #expect(store.exportFiles(of: work.id, into: out).map(\.lastPathComponent) == ["Map 2.png", "Work 2.txt"])
        for name in ["Map.png", "Work.txt"] { #expect(try Data(contentsOf: out.appendingPathComponent(name)) == Data("not ours".utf8)) }
    }

    @Test("A recording cut short by quitting is kept, next to one with the same name")
    func recording() throws {
        let dir = try tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Recording.mp4")
        try Data("video".utf8).write(to: file)
        let folder = dir.appendingPathComponent("saved")
        let kept = [RecordingModel.keep(file, in: folder), RecordingModel.keep(file, in: folder)].compactMap(\.self)
        #expect(Set(kept).count == 2)
        #expect(kept.allSatisfy { $0.pathExtension == "mp4" && (try? Data(contentsOf: $0)) == Data("video".utf8) })
    }
}

@Suite("Edits that can't be drawn")
@MainActor
struct RenderFailureTests {
    @Test("No picture rather than the original without its blur")
    func failure() throws {
        let image = try #require(TestImages.noise(width: 40, height: 40))
        let original = Data("original".utf8)
        let doc = AnnotationDocument()
        #expect(ScreenshotWindows.render(original, image, size: CGSize(width: 40, height: 40), doc: doc) == original) // no edits: as taken
        doc.add(.blur(CGRect(x: 0, y: 0, width: 20, height: 20)))
        let blurred = try #require(ScreenshotWindows.render(original, image, size: CGSize(width: 40, height: 40), doc: doc))
        #expect(blurred != original)
        // Far too big for a bitmap: the drawing context can't be made.
        doc.add(.crop(CGRect(x: 0, y: 0, width: 100_000_000, height: 100_000_000)))
        #expect(ScreenshotWindows.render(original, image, size: CGSize(width: 40, height: 40), doc: doc) == nil)
    }
}

@Suite("A blur that can't be made")
struct BlurFallbackTests {
    @Test("Covers the area with plain gray instead of leaving it readable")
    func gray() throws {
        let image = try #require(TestImages.noise(width: 40, height: 40))
        let ctx = try #require(CGContext.sRGB(width: 40, height: 40))
        // So big an area that the small picture for the blocks can't be made.
        let huge = CGSize(width: 100_000_000, height: 100_000_000)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 40))
        AnnotationRenderer.draw([Annotation(kind: .blur(CGRect(origin: .zero, size: huge)), color: .coral)], image: image, imageSize: huge, in: ctx)
        let rep = NSBitmapImageRep(cgImage: try #require(ctx.makeImage()))
        let colors = Set([(3, 3), (20, 11), (36, 30)].compactMap { rep.colorAt(x: $0.0, y: $0.1)?.description })
        #expect(colors.count == 1)
    }
}

@Suite("Secrets inside a longer text")
struct EmbeddedSecretTests {
    @Test("Keys and card numbers count wherever they are", arguments: [
        "Authorization: Bearer abcDEF123456ghiJKL789012",
        "curl -H 'Authorization: Bearer abcDEF123456ghiJKL789012' https://api.example.com",
        "export GITHUB_TOKEN=ghp_a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6q7r8",
        "OPENAI_API_KEY=\"sk-proj-a1b2c3d4e5f6g7h8i9j0\"\nDEBUG=1",
        "id AKIAIOSFODNN7EXAMPLE, region eu-west-1",
        "Card: 4242 4242 4242 4242, exp 12/29",
        "4242 4242 4242 4242 12/29 123",
        "pay with 4111-1111-1111-1111 please",
        "amex 3782 822463 10005",
        "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAA\n-----END OPENSSH PRIVATE KEY-----",
    ])
    func found(_ text: String) { #expect(ClipboardHistory.holdsSecret(text)) }

    @Test("Ordinary text stays in the history", arguments: [
        "commit 1c275f6a9b8c7d6e5f4a3b2c1d0e9f8a7b6c5d4e by Anna",
        "Session 550e8400-e29b-41d4-a716-446655440000 ended",
        "IBAN UA00 1234 5678 0000 0000 0000 001",
        "IBAN DE89 3704 0044 0532 0130 00",
        "Call +380 67 123 4567 after 14:00",
        "Card 4242 4242 4242 4243 fails the check",
        "The bearer of this internationalization certificate",
        "class task-list-item-with-a-very-long-name-2",
        "sk-learn is a nickname",
    ])
    func ordinary(_ text: String) { #expect(!ClipboardHistory.holdsSecret(text)) }

    @Test("A big text is checked quickly", arguments: ["The quick brown fox 1234 jumps over 5678 lazy dogs. ", "sk-", "-eyJabcdefgh", "bearer ", "4243 "])
    func quick(_ part: String) {
        let text = "x " + String(repeating: part, count: 200_000 / part.count)
        let start = ContinuousClock.now
        #expect(!ClipboardHistory.holdsSecret(text))
        #expect(ContinuousClock.now - start < .seconds(15)) // an unbounded pattern takes minutes; a CI runner is slow
    }
}

@Suite("A snippet goes only where it was typed")
@MainActor
struct SnippetTargetTests {
    @Test("Deleting the abbreviation stops once the app isn't in front any more")
    func stops() async {
        var pressed = 0
        let finished = await Paster.pressDelete(5, while: { pressed < 2 }, press: { pressed += 1 })
        #expect(!finished && pressed == 2)
        pressed = 0
        #expect(await Paster.pressDelete(3, while: { true }, press: { pressed += 1 }))
        #expect(pressed == 3)
    }

    @Test("Something copied meanwhile isn't replaced by the old clipboard")
    func keepsNewCopy() {
        let board = NSPasteboard(name: .init("shotleaf-test-\(UUID())"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("old", forType: .string)
        let saved = Paster.snapshot(board)
        Paster.put("snippet", on: board)
        let mine = board.changeCount
        board.clearContents()
        board.setString("copied meanwhile", forType: .string)
        Paster.restore(saved, to: board, ifStill: mine)
        #expect(board.string(forType: .string) == "copied meanwhile")
        Paster.put("snippet", on: board)
        Paster.restore(saved, to: board, ifStill: board.changeCount)
        #expect(board.string(forType: .string) == "old")
    }
}

@Suite("Another copy running")
@MainActor
struct OlderCopyTests {
    @Test("Only an older version gives way")
    func older() throws {
        let dir = try tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("Shotleaf.app")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "0.1.9"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        #expect(OlderCopy.isOlder(app, than: "0.5.2"))
        #expect(!OlderCopy.isOlder(app, than: "0.1.9"))
        #expect(!OlderCopy.isOlder(app, than: "0.1.8"))
        #expect(!OlderCopy.isOlder(dir, than: "0.5.2") && !OlderCopy.isOlder(nil, than: "0.5.2")) // no version to compare
    }
}

@Suite("Compressing a phone photo")
@MainActor
struct UprightJPEGTests {
    @Test("A photo stored sideways comes out upright")
    func upright() async throws {
        let dir = try tempFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let photo = try BatchWatermarkTests.sidewaysJPEG(in: dir) // 400×200, shown as 200×400
        let file = try await SmallFile.compressFile(photo, under: 1_000_000)
        for data in [try Data(contentsOf: file), try #require(await SmallFile.jpeg(contentsOf: photo, under: 1_000_000))] {
            let rep = try #require(NSBitmapImageRep(data: data))
            #expect(rep.pixelsWide == 200 && rep.pixelsHigh == 400)
        }
    }
}

extension SharedState {
    @Suite("History entry from the menu")
    @MainActor
    struct MenuPasteTests {
        @Test("Pastes without the panel ever opened", .enabled(if: NSWorkspace.shared.frontmostApplication != nil))
        func pastes() async throws {
            let saved = Paster.snapshot()
            defer { Paster.restore(saved) }
            let dir = try tempFolder()
            defer { try? FileManager.default.removeItem(at: dir) }
            let history = ClipboardHistory(folder: dir)
            let panel = ClipboardPanelController(history: history, snippets: SnippetStore(file: dir.appendingPathComponent("s.json")))
            var pasted = 0
            panel.pressPaste = { pasted += 1 }
            let item = ClipItem(kind: .text, text: "from the menu")
            history.add(item)
            panel.pickFromMenu(item)
            for _ in 0..<50 where pasted == 0 { try await Task.sleep(for: .milliseconds(100)) } // the main actor is busy when all suites run
            #expect(pasted == 1)
        }
    }
}
