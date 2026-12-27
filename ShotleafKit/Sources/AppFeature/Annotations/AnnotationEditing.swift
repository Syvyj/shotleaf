import CoreGraphics

/// Pure geometry for selecting and editing marks (unit-tested): what's under
/// the pointer, where the handles are, and how a drag moves or resizes a mark.
enum AnnotationEditing {
    /// A grab point on a selected mark.
    enum Handle: Equatable {
        case arrowStart, arrowEnd
        /// A callout's tail tip (or, without a tail, the spot to pull one out).
        case tail
        /// A callout's right edge: sets where its lines wrap.
        case textWidth
        case corner(Int) // 0 top-left, 1 top-right, 2 bottom-right, 3 bottom-left
    }

    /// How close (in points on screen) a click must be to count as on a line/handle; the zoomed editor passes it in image points.
    static let tolerance: CGFloat = 8

    /// The topmost mark under `p`.
    static func hit(_ items: [Annotation], at p: CGPoint, tolerance: CGFloat = tolerance) -> Annotation.ID? {
        // Zoomed in, a thick line is wider than the tolerance: all of it counts.
        items.reversed().first { contains($0.kind, p, tolerance: max(tolerance, $0.lineWidth / 2)) }?.id
    }

    static func contains(_ kind: Annotation.Kind, _ p: CGPoint, tolerance: CGFloat = tolerance) -> Bool {
        if case .crop(let r) = kind {
            // Only its border: the inside belongs to the marks and the shot.
            return r.insetBy(dx: -tolerance, dy: -tolerance).contains(p) && !r.insetBy(dx: tolerance, dy: tolerance).contains(p)
        }
        switch kind {
        case .arrow(let a, let b), .measure(let a, let b): return distance(from: p, toSegment: a, b) <= tolerance
        case .pen(let points):
            return zip(points, points.dropFirst()).contains { distance(from: p, toSegment: $0, $1) <= tolerance }
        case .rectangle(let r), .highlight(let r), .blur(let r), .erase(let r, _), .focus(let r), .ellipse(let r), .crop(let r),
             .magnify(let r), .image(_, let r):
            return r.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(p)
        case .piece(let source, let offset, _):
            return source.offsetBy(dx: offset.width, dy: offset.height).contains(p)
        case .step(let c, _):
            return hypot(p.x - c.x, p.y - c.y) <= AnnotationStyle.stepRadius + tolerance / 2
        case .text(let o, let s, _, let w, let f):
            return AnnotationStyle.bubble(origin: o, string: s, width: w, size: f).contains(p)
        }
    }

    /// The box a selection outline is drawn around.
    static func frame(of kind: Annotation.Kind) -> CGRect {
        switch kind {
        case .arrow(let a, let b), .measure(let a, let b): return CaptureMath.rect(a, b)
        case .rectangle(let r), .highlight(let r), .blur(let r), .erase(let r, _), .focus(let r), .ellipse(let r), .crop(let r),
             .magnify(let r), .image(_, let r): return r
        case .piece(let source, let offset, _): return source.offsetBy(dx: offset.width, dy: offset.height)
        case .text(let o, let s, _, let w, let f): return AnnotationStyle.bubble(origin: o, string: s, width: w, size: f)
        default: return Annotation(kind: kind, color: .coral).bounds
        }
    }

    /// Handles a mark offers: arrow ends, or the four corners of area marks.
    /// A callout's tail. Steps and cut pieces only move.
    static func handles(of kind: Annotation.Kind) -> [(Handle, CGPoint)] {
        switch kind {
        case .arrow(let a, let b), .measure(let a, let b):
            return [(.arrowStart, a), (.arrowEnd, b)]
        case .text(let o, let s, let tail, let w, let f):
            let bubble = AnnotationStyle.bubble(origin: o, string: s, width: w, size: f)
            return [(.tail, tail ?? CGPoint(x: bubble.minX + 14, y: bubble.maxY)),
                    (.textWidth, CGPoint(x: bubble.maxX, y: bubble.midY))]
        case .rectangle(let r), .highlight(let r), .blur(let r), .erase(let r, _), .focus(let r), .ellipse(let r), .crop(let r),
             .magnify(let r), .image(_, let r):
            return [(.corner(0), CGPoint(x: r.minX, y: r.minY)), (.corner(1), CGPoint(x: r.maxX, y: r.minY)),
                    (.corner(2), CGPoint(x: r.maxX, y: r.maxY)), (.corner(3), CGPoint(x: r.minX, y: r.maxY))]
        default:
            return []
        }
    }

    static func handle(of kind: Annotation.Kind, at p: CGPoint, tolerance: CGFloat = tolerance) -> Handle? {
        handles(of: kind).first { hypot($0.1.x - p.x, $0.1.y - p.y) <= tolerance }?.0
    }

    /// The mark shifted by `d`. A cut piece moves (its hole stays); erase keeps
    /// its sampled color.
    static func moved(_ kind: Annotation.Kind, by d: CGSize) -> Annotation.Kind {
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + d.width, y: p.y + d.height) }
        func m(_ r: CGRect) -> CGRect { r.offsetBy(dx: d.width, dy: d.height) }
        switch kind {
        case .arrow(let a, let b): return .arrow(from: m(a), to: m(b))
        case .measure(let a, let b): return .measure(from: m(a), to: m(b))
        case .rectangle(let r): return .rectangle(m(r))
        case .highlight(let r): return .highlight(m(r))
        case .blur(let r): return .blur(m(r))
        case .focus(let r): return .focus(m(r))
        case .ellipse(let r): return .ellipse(m(r))
        case .crop(let r): return .crop(m(r))
        case .magnify(let r): return .magnify(m(r))
        case .image(let picture, let r): return .image(picture, m(r))
        case .pen(let points): return .pen(points.map(m))
        case .erase(let r, let fill): return .erase(m(r), fill: fill)
        case .step(let c, let n): return .step(center: m(c), number: n)
        case .text(let o, let s, let tail, let w, let f): return .text(origin: m(o), string: s, tail: tail, width: w, size: f) // the tail keeps pointing
        case .piece(let source, let offset, let fill):
            return .piece(source: source, offset: CGSize(width: offset.width + d.width, height: offset.height + d.height), fill: fill)
        }
    }

    /// The mark when the picture under it moves by `d` (after "Apply crop"):
    /// like `moved`, except a cut piece's *source* moves too — it is a place
    /// in the picture, not just where the piece sits.
    static func shiftedWithPicture(_ kind: Annotation.Kind, by d: CGSize) -> Annotation.Kind {
        if case .piece(let source, let offset, let fill) = kind {
            return .piece(source: source.offsetBy(dx: d.width, dy: d.height), offset: offset, fill: fill)
        }
        if case .text(let o, let s, let tail?, let w, let f) = kind {
            return .text(origin: CGPoint(x: o.x + d.width, y: o.y + d.height), string: s,
                         tail: CGPoint(x: tail.x + d.width, y: tail.y + d.height), width: w, size: f)
        }
        return moved(kind, by: d)
    }

    /// The mark when the whole picture is scaled by `k` (after "Shrink"): every
    /// position and size follows, so marks stay on what they pointed at.
    static func scaled(_ kind: Annotation.Kind, by k: CGFloat) -> Annotation.Kind {
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
        func m(_ r: CGRect) -> CGRect { CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k) }
        switch kind {
        case .arrow(let a, let b): return .arrow(from: m(a), to: m(b))
        case .measure(let a, let b): return .measure(from: m(a), to: m(b))
        case .rectangle(let r): return .rectangle(m(r))
        case .highlight(let r): return .highlight(m(r))
        case .blur(let r): return .blur(m(r))
        case .focus(let r): return .focus(m(r))
        case .ellipse(let r): return .ellipse(m(r))
        case .crop(let r): return .crop(m(r))
        case .magnify(let r): return .magnify(m(r))
        case .image(let picture, let r): return .image(picture, m(r))
        case .pen(let points): return .pen(points.map(m))
        case .erase(let r, let fill): return .erase(m(r), fill: fill)
        case .step(let c, let n): return .step(center: m(c), number: n)
        case .text(let o, let s, let tail, let w, let f): return .text(origin: m(o), string: s, tail: tail.map(m), width: w.map { $0 * k }, size: f * k)
        case .piece(let source, let offset, let fill):
            return .piece(source: m(source), offset: CGSize(width: offset.width * k, height: offset.height * k), fill: fill)
        }
    }

    /// `rect` trimmed to `aspect`, keeping its top-left corner (and staying inside it).
    static func constrained(_ rect: CGRect, to aspect: CropAspect) -> CGRect {
        guard let ratio = aspect.ratio, rect.width > 0, rect.height > 0 else { return rect }
        let width = min(rect.width, rect.height * ratio)
        return CGRect(x: rect.minX, y: rect.minY, width: width, height: width / ratio)
    }

    /// The mark with `handle` dragged to `p`. Corners keep the opposite corner
    /// fixed; dragging past it flips the box instead of inverting it.
    static func resized(_ kind: Annotation.Kind, _ handle: Handle, to p: CGPoint) -> Annotation.Kind {
        func opposite(_ r: CGRect) -> CGPoint? {
            guard case .corner(let i) = handle else { return nil }
            return [CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
                    CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY)][i]
        }
        func box(_ r: CGRect) -> CGRect { opposite(r).map { CaptureMath.rect($0, p) } ?? r }
        /// A pasted picture keeps its proportions: the width leads.
        func keepingShape(_ r: CGRect) -> CGRect {
            guard let o = opposite(r), r.width > 0, r.height > 0 else { return r }
            let width = max(abs(p.x - o.x), 8), height = width * r.height / r.width
            return CGRect(x: p.x < o.x ? o.x - width : o.x, y: p.y < o.y ? o.y - height : o.y, width: width, height: height)
        }
        switch (kind, handle) {
        case (.arrow(_, let b), .arrowStart): return .arrow(from: p, to: b)
        case (.arrow(let a, _), .arrowEnd): return .arrow(from: a, to: p)
        case (.measure(_, let b), .arrowStart): return .measure(from: p, to: b)
        case (.measure(let a, _), .arrowEnd): return .measure(from: a, to: p)
        case (.text(let o, let s, _, let w, let f), .tail):
            // Dropped back on the bubble: no tail.
            let inside = AnnotationStyle.bubble(origin: o, string: s, width: w, size: f).insetBy(dx: -4, dy: -4).contains(p)
            return .text(origin: o, string: s, tail: inside ? nil : p, width: w, size: f)
        case (.text(let o, let s, let tail, _, let f), .textWidth):
            return .text(origin: o, string: s, tail: tail, width: max(AnnotationStyle.minTextWidth, p.x - 10 - o.x), size: f)
        case (.rectangle(let r), _): return .rectangle(box(r))
        case (.highlight(let r), _): return .highlight(box(r))
        case (.blur(let r), _): return .blur(box(r))
        case (.focus(let r), _): return .focus(box(r))
        case (.ellipse(let r), _): return .ellipse(box(r))
        case (.crop(let r), _): return .crop(box(r))
        case (.magnify(let r), _): return .magnify(box(r))
        case (.image(let picture, let r), _): return .image(picture, keepingShape(r))
        case (.erase(let r, let fill), _): return .erase(box(r), fill: fill)
        default: return kind
        }
    }

    /// Where a pasted picture lands: at the shot's pixel density, shrunk to fit
    /// in 60 % of the shot if it's bigger, in the middle.
    static func pastedFrame(pixels: CGSize, pixelsPerPoint: CGFloat, picture: CGSize) -> CGRect {
        var size = CGSize(width: pixels.width / max(pixelsPerPoint, 0.01), height: pixels.height / max(pixelsPerPoint, 0.01))
        let fit = min(1, picture.width * 0.6 / max(size.width, 1), picture.height * 0.6 / max(size.height, 1))
        size = CGSize(width: (size.width * fit).rounded(), height: (size.height * fit).rounded())
        return CGRect(x: ((picture.width - size.width) / 2).rounded(), y: ((picture.height - size.height) / 2).rounded(),
                      width: size.width, height: size.height)
    }

    /// A ruler end snaps to horizontal / vertical when it's nearly there.
    static func snapped(_ a: CGPoint, _ b: CGPoint, within slack: CGFloat = 6) -> CGPoint {
        if abs(b.y - a.y) <= slack { return CGPoint(x: b.x, y: a.y) }
        if abs(b.x - a.x) <= slack { return CGPoint(x: a.x, y: b.y) }
        return b
    }

    /// A Shift-drawn pen line: the end turned to the nearest 45° from `a`.
    static func angleSnapped(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let step = CGFloat.pi / 4
        let angle = (atan2(b.y - a.y, b.x - a.x) / step).rounded() * step
        let length = hypot(b.x - a.x, b.y - a.y)
        return CGPoint(x: a.x + (cos(angle) * length).rounded(), y: a.y + (sin(angle) * length).rounded())
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
