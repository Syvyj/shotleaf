import CoreGraphics
import Foundation

/// Where the shot sits on the editor's canvas (pure geometry, unit-tested): how large it is
/// drawn, and where its top-left corner is. Marks stay in the shot's own points at any zoom.
@MainActor
struct EditorZoom {
    /// What was picked: the zoom (nil = the whole shot) and where it was scrolled to.
    struct Look: Equatable {
        var zoom: CGFloat?
        var pan: CGPoint?
    }

    static let most: CGFloat = 4

    let canvas: CGSize
    /// The shot, in its own points.
    let picture: CGSize
    /// The shot with everything drawn around it, in the shot's points.
    let content: CGRect
    var zoom: CGFloat?
    /// The shot's top-left corner on the canvas; kept in range on reading, so a crop or a resized window can't lose the shot.
    var pan: CGPoint?

    private var margin: CGFloat { ScreenshotView.margin }

    /// Shows the whole shot; never enlarges it.
    var fit: CGFloat {
        guard canvas.width > 2 * margin, canvas.height > 2 * margin else { return 1 }
        return min(1, (canvas.width - 2 * margin) / max(picture.width, 1), (canvas.height - 2 * margin) / max(picture.height, 1))
    }

    /// Canvas points per point of the shot.
    var scale: CGFloat { max(fit, zoom ?? fit) }

    var origin: CGPoint { allowed(pan) }

    /// The shot on the canvas.
    var rect: CGRect { CGRect(origin: origin, size: CGSize(width: picture.width * scale, height: picture.height * scale)) }

    /// A spot on the canvas, in the shot's points.
    func point(at p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
    }

    /// Zooms with the spot under `at` staying where it is.
    func zoomed(to new: CGFloat, at: CGPoint) -> Look {
        guard new > fit else { return Look() }
        var next = self
        next.zoom = min(new, Self.most)
        let p = point(at: at)
        next.pan = CGPoint(x: at.x - p.x * next.scale, y: at.y - p.y * next.scale)
        return Look(zoom: next.zoom, pan: next.origin)
    }

    func panned(by d: CGSize) -> CGPoint {
        allowed(CGPoint(x: origin.x + d.width, y: origin.y + d.height))
    }

    private func allowed(_ p: CGPoint?) -> CGPoint {
        CGPoint(x: Self.allowed(p?.x, canvas: canvas.width, length: picture.width * scale,
                                from: content.minX * scale, to: content.maxX * scale, margin: margin),
                y: Self.allowed(p?.y, canvas: canvas.height, length: picture.height * scale,
                                from: content.minY * scale, to: content.maxY * scale, margin: margin))
    }

    /// One axis: centred while everything fits, else anywhere between showing one end and the other.
    private static func allowed(_ p: CGFloat?, canvas: CGFloat, length: CGFloat, from: CGFloat, to: CGFloat, margin: CGFloat) -> CGFloat {
        let centre = (canvas - length) / 2
        let least = min(centre, canvas - margin - to), most = max(centre, margin - from)
        return min(max(p ?? max(centre, margin), least), most)
    }

    /// The size a new window gives the shot, and the zoom it opens at: whole, unless that
    /// would shrink it more than twice (a scrolling shot). Then as large as its short side allows.
    static func opening(_ points: CGSize, room: CGSize) -> (size: CGSize, zoom: CGFloat?) {
        let whole = min(room.width / max(points.width, 1), room.height / max(points.height, 1))
        guard whole < 0.5 else { return (ScreenshotWindows.fit(points: points, in: room), nil) }
        let zoom = min(1, max(room.width / max(points.width, 1), room.height / max(points.height, 1)))
        return (CGSize(width: min(room.width, (points.width * zoom).rounded()), height: min(room.height, (points.height * zoom).rounded())), zoom)
    }
}
