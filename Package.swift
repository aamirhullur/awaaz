// swift-tools-version: 6.2
import Foundation
import PackageDescription

// ADR 0014 D137
#if os(macOS)
    if Context.environment["GITHUB_ACTIONS"] != "true", Context.environment["AWAAZ_BUILD_BY"] == nil
    {
        let refusal = """
            Awaaz did not build. A build uses every core, so on a Mac it needs a way in:
              push, and GitHub CI builds and tests it: gh pr checks <number>
              script/when_away.py swift test --filter <one unit suite>, which runs while nobody uses the Mac
              script/build.sh at a terminal, to build the app

            """
        FileHandle.standardError.write(Data(refusal.utf8))
        exit(1)
    }
#endif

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
                "AwaazMeetings", "AwaazSpeakers", "AwaazCuts",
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
        // ADR 0019 D1
        .target(
            name: "AwaazCuts", dependencies: ["AwaazCore", "AwaazWriting"], swiftSettings: library),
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
            name: "AwaazStoreTests", dependencies: ["AwaazStore", "AwaazTestSupport"],
            swiftSettings: library + grdbQuiet
        ),
        .testTarget(
            name: "AwaazWritingTests", dependencies: ["AwaazWriting", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazCutsTests",
            dependencies: ["AwaazCuts", "AwaazCore", "AwaazWriting", "AwaazTestSupport"],
            resources: [.copy("Fixtures")], swiftSettings: library),
        .testTarget(
            name: "AwaazRelaunchTests", dependencies: ["AwaazRelaunch", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazRemoteTests",
            dependencies: ["AwaazRemote", "AwaazCommand", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazMeetingsTests", dependencies: ["AwaazCore", "AwaazMeetings"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazParakeetTests", dependencies: ["AwaazParakeet", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazSpeakersTests", dependencies: ["AwaazSpeakers", "AwaazTestSupport"],
            resources: [.copy("Fixtures")], swiftSettings: library),
    ],
    swiftLanguageModes: [.v6]
)
