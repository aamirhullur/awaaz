import os

enum Signposts {
    nonisolated static let takes = OSSignposter(subsystem: Logger.subsystem, category: "takes")
}
