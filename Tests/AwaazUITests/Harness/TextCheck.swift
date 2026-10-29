import AppKit
import Vision

/// Reads the text of an offscreen render with Vision, on this Mac, and finds the lines SwiftUI
/// cut short: a line that ends in an ellipsis and is not one of the titles that end in one by
/// design, such as Export All... An accessibility walk would be the natural probe, but SwiftUI
/// builds no accessibility tree for a view in a window that was never on screen.
enum TextCheck {
    /// The titles that end in an ellipsis on purpose: a button that asks something first.
    static let designedEllipses = [
        "Export All", "Delete All", "Add an app", "Choose Other", "Remove All Learned Words",
        "Remove All", "Delete Profile",
    ]

    /// The recognised lines of `image`, top to bottom.
    static func lines(in image: NSImage) throws -> [String] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return []
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    /// The lines of `image` that were cut short.
    static func truncatedLines(in image: NSImage) throws -> [String] {
        try lines(in: image).filter(isTruncated)
    }

    /// Whether `line` ends in an ellipsis that is not part of a designed title.
    static func isTruncated(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("\u{2026}") || trimmed.hasSuffix("...") else { return false }
        // Vision reads an ellipsis as two to four dots; all of them go.
        let stem = String(trimmed.reversed().drop { $0 == "." || $0 == "\u{2026}" }.reversed())
            .trimmingCharacters(in: .whitespaces)
        return !designedEllipses.contains { stem.hasSuffix($0) }
    }
}
