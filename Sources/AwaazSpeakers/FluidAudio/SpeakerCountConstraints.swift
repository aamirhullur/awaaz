// Copied from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Clustering/SpeakerCountConstraints.swift.
// Awaaz copies the parts of FluidAudio's offline diarizer it uses rather than link the package.
// This copy stands apart from the FluidAudio 0.17.5 copy in AwaazParakeet: neither uses the
// other. Changes are marked Awaaz, and upstream's `#if Diarizer` guard is dropped; the rest is
// as upstream.

import Foundation
import OSLog

/// Resolves and validates speaker count constraints for clustering.
@available(macOS 14.0, iOS 17.0, *)
struct SpeakerCountConstraints: Sendable {

    let numSpeakers: Int?
    let minSpeakers: Int
    let maxSpeakers: Int

    // Awaaz: logs to the module's log; FluidAudio's AppLogger is not copied.
    private static let logger = Log.speakers

    /// Resolves speaker count constraints, clamping to valid ranges.
    ///
    /// - Parameters:
    ///   - numEmbeddings: Total number of embeddings available for clustering.
    ///   - numSpeakers: Exact speaker count (overrides min/max if set). Values <= 0 are clamped to 1.
    ///   - minSpeakers: Minimum speakers (defaults to 1). Values <= 0 are clamped to 1.
    ///   - maxSpeakers: Maximum speakers (defaults to numEmbeddings).
    /// - Returns: Resolved constraints with validated bounds.
    ///
    /// - Note: If `minSpeakers > maxSpeakers`, `minSpeakers` is silently clamped to `maxSpeakers`.
    ///   This prevents crashes but may not reflect user intent.
    static func resolve(
        numEmbeddings: Int,
        numSpeakers: Int?,
        minSpeakers: Int?,
        maxSpeakers: Int?
    ) -> SpeakerCountConstraints {
        var resolvedMin = numSpeakers ?? minSpeakers ?? 1
        resolvedMin = max(1, min(numEmbeddings, resolvedMin))

        var resolvedMax = numSpeakers ?? maxSpeakers ?? numEmbeddings
        resolvedMax = max(1, min(numEmbeddings, resolvedMax))

        if resolvedMin > resolvedMax {
            logger.warning(
                "minSpeakers (\(resolvedMin)) > maxSpeakers (\(resolvedMax)); clamping minSpeakers to \(resolvedMax)"
            )
            resolvedMin = resolvedMax
        }

        let resolvedNum: Int?
        if resolvedMin == resolvedMax {
            resolvedNum = resolvedMin
        } else {
            resolvedNum = numSpeakers
        }

        logger.debug(
            "Resolved constraints: numSpeakers=\(resolvedNum.map(String.init) ?? "nil"), min=\(resolvedMin), max=\(resolvedMax)"
        )

        return SpeakerCountConstraints(
            numSpeakers: resolvedNum,
            minSpeakers: resolvedMin,
            maxSpeakers: resolvedMax
        )
    }

    /// Checks if the detected speaker count needs adjustment.
    func needsAdjustment(detectedCount: Int) -> Bool {
        detectedCount < minSpeakers || detectedCount > maxSpeakers
    }

    /// Returns the target speaker count to use.
    func targetCount(detectedCount: Int) -> Int {
        if detectedCount < minSpeakers {
            return minSpeakers
        }
        if detectedCount > maxSpeakers {
            return maxSpeakers
        }
        return detectedCount
    }
}
