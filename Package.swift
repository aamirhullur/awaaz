// swift-tools-version: 6.2
import PackageDescription

// ADR 0014 D7
let concurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

// ADR 0014 D8
let grdbQuiet: [SwiftSetting] = [.unsafeFlags(["-Xcc", "-Wno-incomplete-umbrella"])]

let library: [SwiftSetting] = concurrency
let app: [SwiftSetting] = concurrency + grdbQuiet + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Awaaz",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0"),
        // ADR 0007 D1
        .package(
            url: "https://github.com/duckduckgo/GRDB.swift",
            revision: "46098847eeabdb008f238bef5750a8e64097b6ed"
        ),
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", exact: "1.19.6"),
        .package(url: "https://github.com/nalexn/ViewInspector", exact: "0.10.5"),
    ],
    targets: [
        .executableTarget(
            name: "Awaaz",
            dependencies: [
                "AwaazCore", "AwaazAudio", "AwaazSpeech", "AwaazHotkey", "AwaazInsert",
                "AwaazContext", "AwaazStore", "AwaazWriting", "AwaazParakeet", "AwaazRemote",
                "AwaazMeetings", "AwaazSpeakers",
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
            ],
            resources: [.copy("Resources")],
            swiftSettings: app
        ),
        // ADR 0010 D1
        .executableTarget(name: "AwaazRelaunch", swiftSettings: library),
        .target(name: "AwaazCore", swiftSettings: library),
        .target(name: "AwaazAudio", dependencies: ["AwaazCore"], swiftSettings: library),
        .target(
            name: "AwaazSpeech", dependencies: ["AwaazCore", "AwaazAudio"], swiftSettings: library),
        .target(
            name: "AwaazHotkey",
            dependencies: [
                "AwaazCore", .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
            ],
            swiftSettings: library
        ),
        .target(name: "AwaazInsert", dependencies: ["AwaazCore"], swiftSettings: library),
        .target(name: "AwaazContext", dependencies: ["AwaazCore"], swiftSettings: library),
        .target(
            name: "AwaazStore",
            dependencies: ["AwaazCore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: library + grdbQuiet
        ),
        .target(name: "AwaazWriting", dependencies: ["AwaazCore"], swiftSettings: library),
        // ADR 0020 D1
        .binaryTarget(
            name: "LlamaFramework",
            url:
                "https://github.com/ggml-org/llama.cpp/releases/download/b13368/llama-b13368-xcframework.zip",
            checksum: "00ecc2c07b9f3c8fbbc428015e11757b431eec126ef8761b5f67dc18fa40fef6"),
        .target(
            name: "AwaazWriter", dependencies: ["AwaazWriting", "LlamaFramework"],
            swiftSettings: library),
        // ADR 0008 D1
        .executableTarget(
            name: "DictionaryReplay", dependencies: ["AwaazWriting"],
            path: "script/dictionary-replay", swiftSettings: library),
        .target(
            name: "AwaazParakeet",
            dependencies: ["AwaazCore", "AwaazSpeech"],
            swiftSettings: library
        ),
        // ADR 0016 D1
        .target(name: "AwaazSpeakers", dependencies: ["AwaazParakeet"], swiftSettings: library),
        .target(name: "AwaazRemote", dependencies: ["AwaazCore"], swiftSettings: library),
        .target(name: "AwaazMeetings", dependencies: ["AwaazCore"], swiftSettings: library),
        .executableTarget(
            name: "AwaazCommand", dependencies: ["AwaazCore", "AwaazRemote"],
            swiftSettings: library),
        .target(
            name: "AwaazTestSupport", dependencies: ["AwaazAudio"], path: "Tests/AwaazTestSupport",
            swiftSettings: library),
        .testTarget(
            name: "AwaazTests", dependencies: ["Awaaz", "AwaazTestSupport"], swiftSettings: app),
        // ADR 0013 D9
        .testTarget(
            name: "AwaazUITests",
            dependencies: [
                "Awaaz",
                "AwaazTestSupport",
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
                .product(name: "ViewInspector", package: "ViewInspector"),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: app + grdbQuiet),
        // ADR 0013 D10
        .testTarget(
            name: "AwaazE2ETests", dependencies: ["Awaaz", "AwaazTestSupport"],
            exclude: ["References"],
            swiftSettings: app),
        .testTarget(
            name: "AwaazCoreTests", dependencies: ["AwaazCore", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazAudioTests", dependencies: ["AwaazAudio", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazHotkeyTests",
            dependencies: ["AwaazCore", "AwaazHotkey", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazInsertTests",
            dependencies: ["AwaazInsert", "AwaazHotkey", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazContextTests", dependencies: ["AwaazContext"], swiftSettings: library),
        .testTarget(
            name: "AwaazStoreTests", dependencies: ["AwaazStore"],
            swiftSettings: library + grdbQuiet
        ),
        .testTarget(
            name: "AwaazWritingTests", dependencies: ["AwaazWriting", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazWriterTests",
            dependencies: ["AwaazWriter", "AwaazWriting", "AwaazCore", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazRelaunchTests", dependencies: ["AwaazRelaunch", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazRemoteTests",
            dependencies: ["AwaazRemote", "AwaazCommand", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazMeetingsTests", dependencies: ["AwaazMeetings"], swiftSettings: library),
        .testTarget(
            name: "AwaazParakeetTests", dependencies: ["AwaazParakeet", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazSpeakersTests", dependencies: ["AwaazSpeakers", "AwaazTestSupport"],
            resources: [.copy("Fixtures")], swiftSettings: library),
    ],
    swiftLanguageModes: [.v6]
)
