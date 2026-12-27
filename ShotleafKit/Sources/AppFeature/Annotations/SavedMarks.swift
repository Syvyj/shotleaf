import AppKit

/// What was drawn on a recent shot, kept in a file beside it ("….marks"), so it reopens with
/// its marks still editable. The shot itself stays as it was taken.
struct SavedMarks: Codable {
    /// The shot's size in points, which the marks are measured in: a screen of another density must not move them.
    let size: CGSize
    private var marks: [Mark] = []
    /// The picture after a crop or a removed background, as PNG.
    private var picture: Data?
    private var pictureSize: CGSize?
    private var cutOut = false
    private(set) var backdrop: Backdrop?
    private(set) var watermark: Watermark?

    @MainActor
    init(_ doc: AnnotationDocument, size: CGSize) {
        self.size = size
        marks = doc.items.map(Mark.init)
        picture = doc.base.flatMap { Self.png($0.image) }
        pictureSize = doc.base?.size
        cutOut = doc.base?.cutOut ?? false
        backdrop = doc.backdrop
        watermark = doc.watermark
    }

    var isEmpty: Bool { marks.isEmpty && pictureSize == nil && backdrop == nil && watermark == nil }
    var items: [Annotation] { marks.compactMap(\.annotation) }
    var base: AnnotationDocument.Base? {
        guard let picture, let pictureSize, let image = NSBitmapImageRep(data: picture)?.cgImage else { return nil }
        return .init(image: image, size: pictureSize, cutOut: cutOut)
    }

    // MARK: File

    static func file(beside shot: URL) -> URL { shot.deletingPathExtension().appendingPathExtension("marks") }

    /// nil when there are none, or the file can't be read: then the plain shot opens.
    static func beside(_ shot: URL) -> SavedMarks? {
        (try? Data(contentsOf: file(beside: shot))).flatMap { try? JSONDecoder().decode(SavedMarks.self, from: $0) }
    }

    /// Nothing is written for a shot that is gone (cleared, or pushed out by newer ones).
    /// False: they couldn't be written, try again later.
    @discardableResult
    func write(beside shot: URL) -> Bool {
        let file = Self.file(beside: shot)
        let complete = pictureSize == nil || picture != nil // without its crop, the marks would sit in the wrong places
        guard !isEmpty, complete, FileManager.default.fileExists(atPath: shot.path) else { try? FileManager.default.removeItem(at: file); return complete }
        do {
            try JSONEncoder().encode(self).write(to: file, options: .atomic)
            return true
        } catch {
            // Never the marks from before: they'd come back as if they were the last ones.
            try? FileManager.default.removeItem(at: file)
            return false
        }
    }

    private static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    // MARK: One mark

    /// A flat copy of a mark: the drawing's own type holds colours and pictures, which can't be written as they are.
    private struct Mark: Codable {
        var type: String
        var color: String
        var lineWidth: CGFloat
        var points: [CGPoint] = []
        var rect: CGRect?
        var offset: CGSize?
        var text: String?
        /// A step's number.
        var number: Int?
        /// A callout's wrap width and font size.
        var width: CGFloat?
        var size: CGFloat?
        /// sRGB with alpha.
        var fill: [CGFloat]?
        var picture: Data?

        init(_ item: Annotation) {
            type = ""
            color = item.color.rawValue
            lineWidth = item.lineWidth
            switch item.kind {
            case .arrow(let a, let b): type = "arrow"; points = [a, b]
            case .rectangle(let r): type = "rectangle"; rect = r
            case .highlight(let r): type = "highlight"; rect = r
            case .blur(let r): type = "blur"; rect = r
            case .step(let c, let n): type = "step"; points = [c]; number = n
            case .text(let o, let s, let tail, let w, let f): type = "text"; points = [o] + (tail.map { [$0] } ?? []); text = s; width = w; size = f
            case .erase(let r, let c): type = "erase"; rect = r; fill = Self.numbers(c)
            case .piece(let r, let d, let c): type = "piece"; rect = r; offset = d; fill = Self.numbers(c)
            case .focus(let r): type = "focus"; rect = r
            case .ellipse(let r): type = "ellipse"; rect = r
            case .crop(let r): type = "crop"; rect = r
            case .measure(let a, let b): type = "measure"; points = [a, b]
            case .pen(let line): type = "pen"; points = line
            case .magnify(let r): type = "magnify"; rect = r
            case .image(let image, let r): type = "image"; rect = r; picture = SavedMarks.png(image)
            }
        }

        var annotation: Annotation? {
            guard let kind else { return nil }
            return Annotation(kind: kind, color: AnnotationColor(rawValue: color) ?? .coral, lineWidth: lineWidth)
        }

        private var kind: Annotation.Kind? {
            switch type {
            case "arrow": points.count == 2 ? .arrow(from: points[0], to: points[1]) : nil
            case "measure": points.count == 2 ? .measure(from: points[0], to: points[1]) : nil
            case "pen": .pen(points)
            case "step": points.first.flatMap { c in number.map { .step(center: c, number: $0) } }
            case "text": points.first.map { .text(origin: $0, string: text ?? "", tail: points.dropFirst().first, width: width, size: size ?? AnnotationStyle.fontSize) }
            case "rectangle": rect.map { .rectangle($0) }
            case "highlight": rect.map { .highlight($0) }
            case "blur": rect.map { .blur($0) }
            case "focus": rect.map { .focus($0) }
            case "ellipse": rect.map { .ellipse($0) }
            case "crop": rect.map { .crop($0) }
            case "magnify": rect.map { .magnify($0) }
            case "erase": rect.map { .erase($0, fill: nsColor) }
            case "piece": rect.map { .piece(source: $0, offset: offset ?? .zero, fill: nsColor) }
            case "image":
                rect.flatMap { r in picture.flatMap { NSBitmapImageRep(data: $0)?.cgImage }.map { .image($0, r) } }
            default: nil
            }
        }

        private var nsColor: NSColor {
            guard let fill, fill.count == 4 else { return .white }
            return NSColor(srgbRed: fill[0], green: fill[1], blue: fill[2], alpha: fill[3])
        }

        private static func numbers(_ color: NSColor) -> [CGFloat]? {
            color.usingColorSpace(.sRGB).map { [$0.redComponent, $0.greenComponent, $0.blueComponent, $0.alphaComponent] }
        }
    }
}
