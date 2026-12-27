import SwiftUI
import AppKit
import VisionKit
import UniformTypeIdentifiers

/// The editor's canvas: the picture, the marks on it and the gestures.
extension ScreenshotView {
    // MARK: Canvas

    /// Where the shot is on a canvas of this size.
    func view(in size: CGSize) -> EditorZoom {
        let picture = CGRect(origin: .zero, size: pictureSize)
        // Committed marks only: the shot must not move under a mark being dragged.
        var content = AnnotationRenderer.exportBounds(doc.items, imageSize: pictureSize)
        if let backdrop = doc.backdrop { content = content.insetBy(dx: -backdrop.padding, dy: -backdrop.padding) }
        return EditorZoom(canvas: size, picture: pictureSize, content: content.union(picture),
                          zoom: look == nil ? openZoom : look?.zoom, pan: look?.pan)
    }

    var view: EditorZoom { view(in: canvasSize) }

    /// A length on screen, in image points (hit areas and the smallest drags stay the same at any zoom).
    func onScreen(_ length: CGFloat) -> CGFloat { length / view.scale }

    func scroll(_ action: CanvasScroll.Action, at p: CGPoint) {
        let v = view
        switch action {
        case .pan(let d): look = .init(zoom: v.zoom, pan: v.panned(by: d))
        case .zoom(let factor): look = v.zoomed(to: v.scale * factor, at: p)
        }
    }

    /// From the keys and the button: around the middle of the canvas.
    func setZoom(_ zoom: CGFloat) {
        look = view.zoomed(to: zoom, at: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2))
    }

    /// Whole ↔ 100%; a shot that is whole at 100% already goes to 200%.
    func toggleZoom() {
        let v = view
        if v.scale > v.fit { look = .init() } else { setZoom(v.fit < 1 ? 1 : 2) }
    }

    /// The image on a canvas that grows with the window, whole or zoomed;
    /// marks are drawn over both (in image points).
    var canvas: some View {
        GeometryReader { geo in
            let v = view(in: geo.size), origin = v.origin, scale = v.scale
            let seen = v.rect.intersection(CGRect(origin: .zero, size: geo.size))
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.primary.opacity(0.035))
                if let backdrop = doc.backdrop {
                    let area = AnnotationRenderer.exportBounds(visibleItems, imageSize: pictureSize)
                        .insetBy(dx: -backdrop.padding, dy: -backdrop.padding)
                    Rectangle().fill(backdrop.style)
                        .frame(width: area.width * scale, height: area.height * scale)
                        .offset(x: origin.x + area.minX * scale, y: origin.y + area.minY * scale)
                }
                pictureView
                    .resizable()
                    .interpolation(.high)
                    .frame(width: v.rect.width, height: v.rect.height)
                    .clipShape(RoundedRectangle(cornerRadius: doc.backdrop.map { $0.corner * scale } ?? (doc.isEmpty ? 8 : 0), style: .continuous))
                    .shadow(color: .black.opacity(doc.backdrop == nil ? 0.12 : 0.28), radius: doc.backdrop == nil ? 6 : 12, y: 3)
                    .offset(x: origin.x, y: origin.y)
                Canvas { context, _ in
                    context.translateBy(x: origin.x, y: origin.y)
                    context.withCGContext { cg in
                        cg.scaleBy(x: scale, y: scale)
                        AnnotationRenderer.draw(visibleItems, image: pictureCG, imageSize: pictureSize, in: cg)
                        doc.watermark?.draw(in: cg, area: AnnotationRenderer.exportBounds(visibleItems, imageSize: pictureSize))
                    }
                    if let selected = visibleSelection { drawSelection(selected, scale: scale, in: &context) }
                }
                .allowsHitTesting(false)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(pointerGesture)
                    .onContinuousHover { phase in
                        if case .active(let at) = phase { updateCursor(view.point(at: at)) }
                        else { NSCursor.arrow.set() }
                    }
                // In Select mode, pressing on the shot (not on a
                // mark) drags the whole result out — marks included.
                DragOutView(
                    wantsDrag: { at in
                        let p = v.point(at: CGPoint(x: seen.minX + at.x, y: seen.minY + at.y))
                        return flyout == nil && liveText == nil && doc.tool == nil && hit(p) == nil && handle(p) == nil
                    },
                    onPress: { doc.selection = nil },
                    file: actions.dragFile,
                    thumbnail: image
                )
                // Only the part in view: the rest would lie over the toolbars.
                .frame(width: seen.isNull ? 0 : seen.width, height: seen.isNull ? 0 : seen.height)
                .offset(x: seen.isNull ? 0 : seen.minX, y: seen.isNull ? 0 : seen.minY)
                if let draft = textDraft {
                    TextField("Type, then ↩", text: Binding(
                        get: { textDraft?.string ?? "" }, set: { textDraft?.string = $0 }
                    ), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: max(12, draft.size * scale), weight: .bold, design: .rounded))
                    .foregroundStyle(Color(nsColor: doc.color.nsColor))
                    .frame(width: max(160, (draft.width ?? AnnotationStyle.textWrap) * scale), alignment: .leading)
                    .padding(4)
                    .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                    .offset(x: origin.x + draft.origin.x * scale - 4, y: origin.y + draft.origin.y * scale - 4)
                    .focused($textFocused)
                    .onSubmit(commitText)
                    .onExitCommand { textDraft = nil; editingTextID = nil; doc.tool = nil }
                }
                if let liveText {
                    LiveTextView(overlay: liveText, image: pictureCG, frame: v.rect)
                }
            }
        }
        .background(CanvasScroll(act: scroll))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { canvasSize = $0 }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) // nothing spills over the toolbars
        .frame(minWidth: (openSize ?? displaySize).width + 2 * Self.margin, maxWidth: .infinity,
               minHeight: (openSize ?? displaySize).height + 2 * Self.margin, maxHeight: .infinity)
    }

    /// Dashed outline + round handles around the selected mark (screen only).
    func drawSelection(_ item: Annotation, scale: CGFloat, in context: inout GraphicsContext) {
        let frame = AnnotationEditing.frame(of: item.kind).applying(.init(scaleX: scale, y: scale)).insetBy(dx: -4, dy: -4)
        let outline = Path(roundedRect: frame, cornerRadius: 4)
        context.stroke(outline, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 3))
        context.stroke(outline, with: .color(Leaf.leaf), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        for (_, point) in AnnotationEditing.handles(of: item.kind) {
            let dot = Path(ellipseIn: CGRect(x: point.x * scale - 5.5, y: point.y * scale - 5.5, width: 11, height: 11))
            context.fill(dot, with: .color(.white))
            context.stroke(dot, with: .color(Leaf.leaf), style: StrokeStyle(lineWidth: 2))
        }
    }

    /// Committed marks, with the one being drawn / moved / resized right now.
    var visibleItems: [Annotation] {
        var items = doc.items.filter { $0.id != editingTextID }
        if let live = liveEdit, let i = items.firstIndex(where: { $0.id == live.id }) {
            items[i].kind = live.kind
        } else if case .draw = drag, let kind = pendingKind(final: false) {
            items.append(Annotation(kind: kind, color: doc.color, lineWidth: doc.lineWidth))
        }
        return items
    }

    var visibleSelection: Annotation? {
        guard let id = doc.selection else { return nil }
        return visibleItems.first { $0.id == id }
    }

    /// The move/resize in progress, applied to its mark.
    var liveEdit: (id: Annotation.ID, kind: Annotation.Kind)? {
        guard let start = dragStart, let now = dragNow else { return nil }
        switch drag {
        case .move(let id, let original):
            return (id, AnnotationEditing.moved(original, by: CGSize(width: now.x - start.x, height: now.y - start.y)))
        case .resize(let id, let handle, let original):
            let kind = AnnotationEditing.resized(original, handle, to: now)
            guard case .crop(let old) = original, case .crop(let new) = kind else { return (id, kind) }
            // A crop handle keeps the chosen proportion, anchored on the side not being dragged.
            var r = AnnotationEditing.constrained(new, to: cropAspect)
            if abs(new.minX - old.minX) > abs(new.maxX - old.maxX) { r.origin.x = new.maxX - r.width }
            if abs(new.minY - old.minY) > abs(new.maxY - old.maxY) { r.origin.y = new.maxY - r.height }
            return (id, .crop(r))
        default:
            return nil
        }
    }

    /// The topmost mark, or the selected mark's handle, under a point of the image.
    func hit(_ p: CGPoint) -> Annotation.ID? {
        AnnotationEditing.hit(doc.items, at: p, tolerance: onScreen(AnnotationEditing.tolerance))
    }
    func handle(_ p: CGPoint) -> AnnotationEditing.Handle? {
        doc.selected.flatMap { AnnotationEditing.handle(of: $0.kind, at: p, tolerance: onScreen(AnnotationEditing.tolerance)) }
    }

    var pointerGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let p = view.point(at: value.location)
                if dragStart == nil { begin(at: p) }
                if case .draw = drag, doc.tool == .pen { addPenPoint(p) }
                dragNow = p
            }
            .onEnded { _ in
                finish()
                dragStart = nil
                dragNow = nil
                drag = nil
                penPoints = []
                penStraightFrom = nil
            }
    }

    /// Freehand, or with Shift a straight line (level, plumb or at 45°) on from
    /// where Shift was pressed; what was drawn before stays.
    func addPenPoint(_ p: CGPoint) {
        guard NSEvent.modifierFlags.contains(.shift) else {
            penStraightFrom = nil
            if penPoints.last.map({ hypot($0.x - p.x, $0.y - p.y) > onScreen(1.5) }) ?? true { penPoints.append(p) }
            return
        }
        if penPoints.isEmpty { penPoints.append(p) }
        let kept = penStraightFrom ?? penPoints.count
        penStraightFrom = kept
        penPoints = Array(penPoints.prefix(kept)) + [AnnotationEditing.angleSnapped(penPoints[kept - 1], p)]
    }

    /// Decide what this drag is: a handle of the selected mark, a mark (select
    /// + move), or empty space (draw with the tool / deselect).
    func begin(at p: CGPoint) {
        dragStart = p
        flyout = nil
        if editingText {
            // A click away from the text field finishes the text (it doesn't
            // move the field around).
            commitText()
            drag = nil
        } else if let selected = doc.selected, let handle = handle(p) {
            drag = .resize(selected.id, handle, original: selected.kind)
        } else if let id = hit(p), let item = doc.items.first(where: { $0.id == id }) {
            doc.selection = id
            drag = .move(id, original: item.kind)
        } else if let tool = doc.tool, tool != .text, tool != .step {
            doc.selection = nil
            drag = .draw
        } else {
            drag = .tap
        }
    }

    func finish() {
        guard let start = dragStart, let now = dragNow else { return }
        let moved = hypot(now.x - start.x, now.y - start.y) > onScreen(1)
        switch drag {
        case .move(let id, let original):
            if moved, let live = liveEdit { doc.update(live.id, to: live.kind); break }
            // A double-click on a text mark opens it for editing.
            if case .text(let origin, let string, _, let width, let size) = original,
               let last = lastClick, last.id == id, Date().timeIntervalSince(last.at) < 0.4 {
                if let item = doc.items.first(where: { $0.id == id }) { doc.color = item.color }
                editingTextID = id
                textDraft = (origin, string, width, size)
                textFocused = true
                lastClick = nil
            } else {
                lastClick = (id, Date())
            }
        case .resize:
            if moved, let live = liveEdit { doc.update(live.id, to: live.kind) }
        case .draw:
            if let kind = pendingKind(final: true) { doc.add(kind) } else if doc.tool == .blur { blurWord(at: now) }
        case .tap:
            switch doc.tool {
            case .text:
                textDraft = (now, "", nil, doc.fontSize)
                textFocused = true
            case .step:
                doc.add(.step(center: now, number: doc.nextStep))
            default:
                doc.selection = nil
            }
        case nil:
            break
        }
    }

    /// Blur without a drag: the word clicked.
    func blurWord(at p: CGPoint) {
        let picture = pictureCG, couldRedo = doc.canRedo
        Task {
            let word = await PrivateSpots.word(at: p, in: picture, size: pictureSize)
            // Cropped or undone meanwhile: a late mark would land wrong, or take ⌘⇧Z away.
            guard picture === pictureCG, couldRedo || !doc.canRedo else { return }
            // Not selected: its handles would be in the way of the next word.
            if let word { doc.add(all: [.blur(word)]) } else { flash(String(localized: "No text here. Drag to blur an area")) }
        }
    }

    func updateCursor(_ p: CGPoint) {
        if let handle = handle(p) {
            (handle == .textWidth ? NSCursor.resizeLeftRight : .crosshair).set()
        } else if hit(p) != nil {
            NSCursor.openHand.set()
        } else if doc.tool != nil {
            (doc.tool == .text ? NSCursor.iBeam : NSCursor.crosshair).set()
        } else if CGRect(origin: .zero, size: pictureSize).contains(p) {
            NSCursor.openHand.set() // Select mode over the shot: drag it out
        } else {
            NSCursor.arrow.set()
        }
    }

    /// What the current drag would draw. `final` adds the expensive bits
    /// (sampling the erase color) only once, on release.
    func pendingKind(final: Bool) -> Annotation.Kind? {
        guard let tool = doc.tool, let a = dragStart, let b = dragNow else { return nil }
        let rect = CaptureMath.rect(a, b)
        let big = rect.width >= onScreen(4) && rect.height >= onScreen(4)
        func sampled() -> NSColor {
            final ? AnnotationRenderer.surroundingColor(of: rect, image: pictureCG, imageSize: pictureSize) : .gray.withAlphaComponent(0.5)
        }
        switch tool {
        case .arrow: return hypot(b.x - a.x, b.y - a.y) > onScreen(4) ? .arrow(from: a, to: b) : nil
        case .rectangle: return big ? .rectangle(rect) : nil
        case .highlight: return big ? .highlight(rect) : nil
        case .blur: return big ? .blur(rect) : nil
        case .focus: return big ? .focus(rect) : nil
        case .ellipse: return big ? .ellipse(rect) : nil
        case .magnify: // always round, from the corner dragged
            let side = max(rect.width, rect.height)
            return side >= onScreen(8) ? .magnify(CGRect(x: b.x < a.x ? a.x - side : a.x, y: b.y < a.y ? a.y - side : a.y, width: side, height: side)) : nil
        case .crop: // a fixed proportion keeps the corner the drag started from
            guard big else { return nil }
            var r = AnnotationEditing.constrained(rect, to: cropAspect)
            if b.x < a.x { r.origin.x = rect.maxX - r.width }
            if b.y < a.y { r.origin.y = rect.maxY - r.height }
            return .crop(r)
        case .ruler:
            let end = AnnotationEditing.snapped(a, b)
            return hypot(end.x - a.x, end.y - a.y) > onScreen(4) ? .measure(from: a, to: end) : nil
        case .erase: return big ? .erase(rect, fill: sampled()) : nil
        case .cut:
            guard big else { return nil }
            return final ? .piece(source: rect, offset: .zero, fill: sampled()) : .rectangle(rect) // outline while selecting
        case .pen: return penPoints.isEmpty ? nil : .pen(penPoints)
        case .text, .step: return nil
        }
    }

    func commitText() {
        let string = textDraft?.string.trimmingCharacters(in: .whitespaces) ?? ""
        if let draft = textDraft {
            if let id = editingTextID {
                // Editing: an emptied text removes the mark.
                if string.isEmpty { doc.remove(id) } else {
                    let tail: CGPoint? = if case .text(_, _, let t, _, _) = doc.items.first(where: { $0.id == id })?.kind { t } else { nil }
                    doc.update(id, to: .text(origin: draft.origin, string: draft.string, tail: tail, width: draft.width, size: draft.size))
                }
            } else if !string.isEmpty {
                doc.add(.text(origin: draft.origin, string: draft.string,
                              tail: AnnotationStyle.defaultTail(origin: draft.origin, string: draft.string, size: draft.size),
                              size: draft.size))
            }
        }
        textDraft = nil
        editingTextID = nil
        if doc.tool == .text { doc.tool = nil } // one text per click of the tool
    }
}
