import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// What the screenshot window can do; wired by `ScreenshotWindows`. Copy,
/// save, pin and drag use the screenshot *with* its annotations.
struct ScreenshotActions {
    /// False if the edits couldn't be drawn (nothing was copied).
    var copy: () -> Bool
    var save: () -> URL?
    var pin: () -> Void
    var close: () -> Void
    /// A PNG file of the current result, for drag-and-drop into other apps.
    var dragFile: () -> URL?
    /// "Save as…" in another format (asks where).
    var saveAs: (UTType) -> Void = { _ in }
    /// "JPEG under 1 MB…": a smaller file for mail and chats (asks where).
    var saveSmall: (Int) -> Void = { _ in }
    /// "Copy Smaller": a JPEG under that many bytes on the clipboard (remembers the limit); false if it didn't fit.
    var copySmall: (Int) async -> Bool = { _ in false }
    /// The same JPEG as a file, for dragging out; made when the drop asks for it.
    var dragSmallFile: (Int) async -> URL? = { _ in nil }
    /// Uploads the result to the link server; the link lives that many hours.
    var link: (Int) async throws -> URL = { _ in throw ShotLinks.Failure.notSetUp }
    /// The system share menu (AirDrop, Messages, Mail…).
    var share: () -> Void = {}
    /// Keeps the result as a snippet (in the folder last opened); what to say about it, nil if it wasn't kept.
    var toSnippets: () -> String? = { nil }
}
