import AppKit
import CoreML
import Testing
import Vision

extension Trait where Self == ConditionTrait {
    // ADR 0013 D427
    nonisolated static var readsText: Self {
        .enabled(
            if: !Runner.isGitHub,
            "GitHub's runner cannot compile Vision's accurate text reader; script/release.sh reads text on the Mac"
        )
    }
}

// ADR 0013 D278
enum TextCheck {
    // ADR 0011 D349
    static let designedEllipses = [
        "Export All", "Delete All", "Add an app", "Choose Other", "Remove All Learned Words",
        "Remove All", "Delete Profile",
    ]

    static func lines(in image: NSImage) throws -> [String] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return []
        }
        let request = try request()
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    static func request() throws -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        // ADR 0013 D316
        for (stage, devices) in try request.supportedComputeStageDevices {
            request.setComputeDevice(
                devices.first { if case .cpu = $0 { true } else { false } }, for: stage)
        }
        return request
    }

    static func truncatedLines(in image: NSImage) throws -> [String] {
        try lines(in: image).filter(isTruncated)
    }

    static func isTruncated(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("\u{2026}") || trimmed.hasSuffix("...") else { return false }
        // ADR 0013 D279
        let stem = String(trimmed.reversed().drop { $0 == "." || $0 == "\u{2026}" }.reversed())
            .trimmingCharacters(in: .whitespaces)
        return !designedEllipses.contains { stem.hasSuffix($0) }
    }
}
