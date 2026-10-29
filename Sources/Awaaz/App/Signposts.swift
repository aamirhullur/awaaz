import os

/// Signpost intervals for the take pipeline, visible in Instruments under the takes category.
enum Signposts {
    nonisolated static let takes = OSSignposter(subsystem: Logger.subsystem, category: "takes")
}
