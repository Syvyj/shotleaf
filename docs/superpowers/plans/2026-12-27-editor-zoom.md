# Editor Zoom Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Long shots open readable in the editor and can be zoomed and scrolled.

**Architecture:** Marks live in the shot's own points (pixels / screen scale). A pure `EditorZoom` maps them to the canvas (scale + origin, clamped on read); the view only stores `zoom`, `pan` and the canvas size. Scroll and pinch come from a local event monitor owned by an `NSView` under the canvas.

**Tech Stack:** Swift 6, SwiftUI, AppKit, Swift Testing. No new dependencies.

**Spec:** docs/superpowers/specs/2026-12-27-editor-zoom-design.md

## Global Constraints
- Zoom from "whole" to 400%; ⌘+ ⌘− ⌘0 (whole) ⌘1 (100%).
- Readable opening only when the shot would shrink more than 2×.
- Copy, save and drag always export the whole shot at full quality.
- New UI strings go to `App/Localizable.xcstrings`.

## Review Focus
- A very wide shot opens by height, not width.
- A click with a 1 px jitter on a zoomed-out shot is still a click (double-click on text).
- Crop / undo while scrolled far down: the picture stays in view.
- The window grows until the whole shot is bigger than the chosen zoom.
- A closed window frees its event monitor and screenshot.

### Task 1: Geometry — `Annotations/EditorZoom.swift`, `Tests/EditorZoomTests.swift`
- `EditorZoom(canvas:picture:content:zoom:pan:)` → `fit`, `scale`, `origin`, `rect`, `point(at:)`, `zoomed(to:at:)`, `panned(by:)`
- `EditorZoom.opening(_ points:room:) -> (size: CGSize, zoom: CGFloat?)`
- [ ] tests fail → implement → pass

### Task 2: Hit areas — `AnnotationEditing.hit/contains/handle(…, tolerance:)`
- [ ] test that the tolerance is a parameter → implement → pass

### Task 3: Window and canvas — `ScreenshotWindows.show`, `ScreenshotView`, `ScreenshotView+Canvas`, `Views/CanvasScroll.swift`
- `displaySize` is the shot's own size in points; `openSize` sizes the window
- `CanvasScroll.action(for: NSEvent) -> Action?` (`.pan(CGSize)`, `.zoom(factor)`)
- [ ] window test and event test fail → implement → pass

### Task 4: Full suite, review, live check with a 24 000 px shot, CHANGELOG, ADR
