// swift-tools-version: 6.2
import PackageDescription

// The Swift side of the comparison: the app's own modules, by link, and one program over them.
// GitHub's macOS runner builds it (blood/scripts/ci-bench.sh).
let settings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .unsafeFlags(["-Xcc", "-Wno-incomplete-umbrella"]),
]

// The mel extractor and the linkage are internal, so these two are built as `@testable` needs.
let opened = settings + [.unsafeFlags(["-enable-testing"])]

let package = Package(
    name: "swift-bench",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(
            url: "https://github.com/duckduckgo/GRDB.swift",
            revision: "46098847eeabdb008f238bef5750a8e64097b6ed")
    ],
    targets: [
        .target(name: "AwaazCore", swiftSettings: settings),
        .target(name: "AwaazWriting", dependencies: ["AwaazCore"], swiftSettings: settings),
        .target(name: "AwaazAudio", dependencies: ["AwaazCore"], swiftSettings: settings),
        .target(
            name: "AwaazSpeech", dependencies: ["AwaazCore", "AwaazAudio"], swiftSettings: settings),
        .target(
            name: "AwaazParakeet", dependencies: ["AwaazCore", "AwaazSpeech"],
            swiftSettings: opened),
        .target(name: "AwaazSpeakers", dependencies: ["AwaazParakeet"], swiftSettings: opened),
        .target(
            name: "AwaazStore",
            dependencies: ["AwaazCore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: settings),
        .executableTarget(
            name: "bench",
            dependencies: [
                "AwaazCore", "AwaazWriting", "AwaazParakeet", "AwaazSpeakers", "AwaazStore",
            ],
            swiftSettings: settings),
    ]
)
