// swift-tools-version: 6.2
import PackageDescription

// The individual upcoming features behind Xcode's SWIFT_APPROACHABLE_CONCURRENCY setting that
// are not already on in Swift 6 language mode, plus MemberImportVisibility.
let concurrency: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

// The prebuilt GRDB framework's umbrella header omits sqlite3.h, which clang reports once per
// target that loads the module. Silence that one third-party diagnostic so builds stay clean.
let grdbQuiet: [SwiftSetting] = [.unsafeFlags(["-Xcc", "-Wno-incomplete-umbrella"])]

let library: [SwiftSetting] = concurrency
let app: [SwiftSetting] = concurrency + grdbQuiet + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Awaaz",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0"),
        // DuckDuckGo's GRDB plus SQLCipher fork, pinned by commit: its release tags collide with
        // the upstream GRDB tags it inherited, so a version range resolves to the wrong package.
        .package(
            url: "https://github.com/duckduckgo/GRDB.swift",
            revision: "46098847eeabdb008f238bef5750a8e64097b6ed"
        ),
        // Test only: the offscreen UI suite's image references and view inspection.
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", exact: "1.19.6"),
        .package(url: "https://github.com/nalexn/ViewInspector", exact: "0.10.5"),
    ],
    targets: [
        .executableTarget(
            name: "Awaaz",
            dependencies: [
                "AwaazCore", "AwaazAudio", "AwaazSpeech", "AwaazHotkey", "AwaazInsert",
                "AwaazContext", "AwaazStore", "AwaazWriting", "AwaazParakeet",
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
            ],
            resources: [.copy("Resources")],
            swiftSettings: app
        ),
        // The crash relaunch helper build.sh puts in Contents/Helpers; the app starts it at
        // launch. Foundation only, so it costs a few megabytes while it waits.
        .executableTarget(name: "AwaazRelaunch", swiftSettings: library),
        .target(name: "AwaazCore", swiftSettings: library),
        .target(name: "AwaazAudio", swiftSettings: library),
        .target(
            name: "AwaazSpeech", dependencies: ["AwaazAudio"], exclude: ["README.md"],
            swiftSettings: library),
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
        // script/dictionary-replay.py: every stored take's text through the dictionary and the rules.
        .executableTarget(
            name: "DictionaryReplay", dependencies: ["AwaazWriting"],
            path: "script/dictionary-replay", swiftSettings: library),
        .target(
            name: "AwaazParakeet",
            dependencies: ["AwaazSpeech"],
            swiftSettings: library
        ),
        // Test doubles more than one test target uses, as the clock that moves only when a test
        // moves it.
        .target(name: "AwaazTestSupport", path: "Tests/AwaazTestSupport", swiftSettings: library),
        .testTarget(
            name: "AwaazTests", dependencies: ["Awaaz", "AwaazTestSupport"], swiftSettings: app),
        // Renders the windows' views offscreen in an NSHostingView, never in a window on screen,
        // and compares them with the images in __Snapshots__; drives the views' buttons with
        // ViewInspector. Part of every `swift test`.
        .testTarget(
            name: "AwaazUITests",
            dependencies: [
                "Awaaz",
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
                .product(name: "ViewInspector", package: "ViewInspector"),
            ],
            exclude: ["__Snapshots__"],
            swiftSettings: app + grdbQuiet),
        // End-to-end tests that drive the real Awaaz E2E app through Accessibility, in the
        // background: launched without activation, driven only by AX actions and attribute
        // writes on its own elements, and keys posted to its process alone. Every test that
        // launches it is skipped unless AWAAZ_E2E=1, which only `script/e2e.sh --i-am-away`
        // sets; a plain `swift test` runs the harness's own unit tests here and opens no
        // window. AwaazUITests is the everyday UI coverage.
        .testTarget(
            name: "AwaazE2ETests", dependencies: ["Awaaz"], exclude: ["References"],
            swiftSettings: app),
        .testTarget(name: "AwaazCoreTests", dependencies: ["AwaazCore"], swiftSettings: library),
        .testTarget(
            name: "AwaazAudioTests", dependencies: ["AwaazAudio", "AwaazTestSupport"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazHotkeyTests", dependencies: ["AwaazCore", "AwaazHotkey"],
            swiftSettings: library),
        .testTarget(
            name: "AwaazInsertTests", dependencies: ["AwaazInsert"], swiftSettings: library),
        .testTarget(
            name: "AwaazContextTests", dependencies: ["AwaazContext"], swiftSettings: library),
        .testTarget(
            name: "AwaazStoreTests", dependencies: ["AwaazStore"],
            swiftSettings: library + grdbQuiet
        ),
        .testTarget(
            name: "AwaazWritingTests", dependencies: ["AwaazWriting"], swiftSettings: library),
        .testTarget(
            name: "AwaazRelaunchTests", dependencies: ["AwaazRelaunch"], swiftSettings: library),
        .testTarget(
            name: "AwaazParakeetTests", dependencies: ["AwaazParakeet", "AwaazTestSupport"],
            swiftSettings: library),
    ],
    swiftLanguageModes: [.v6]
)
