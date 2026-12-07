import CoreGraphics
import Foundation
import Testing

@testable import Awaaz

// ADR 0013 D177
@Suite struct AXQueryTests {
    let button = AXSnapshot(
        role: "AXButton", identifier: "takes.chip.missed", label: "Did not land, 1 take")

    @Test func anIdentifierMatchesOnlyItself() {
        #expect(AXQuery.id("takes.chip.missed").matches(button))
        #expect(!AXQuery.id("takes.chip.all").matches(button))
        #expect(!AXQuery.id("takes.chip.missed").matches(AXSnapshot(role: "AXButton")))
    }

    @Test func aPrefixMatchesEveryIdentifierUnderIt() {
        #expect(AXQuery.idPrefix("takes.chip.").matches(button))
        #expect(!AXQuery.idPrefix("dictionary.").matches(button))
    }

    @Test func roleAndTextNarrowTheMatch() {
        #expect(AXQuery.button("Did not land, 1 take").matches(button))
        #expect(!AXQuery.button("Did not land").matches(button))
        #expect(!AXQuery.role("AXStaticText").matches(button))
        #expect(AXQuery.containing("did NOT land").matches(button))
        #expect(AXQuery.id("takes.chip.missed").with(text: .prefix("Did")).matches(button))
        #expect(!AXQuery.id("takes.chip.missed").with(text: .prefix("All")).matches(button))
    }

    @Test(arguments: [
        (AXSnapshot(title: "Copy"), "Copy"),
        (AXSnapshot(title: "", label: "Delete"), "Delete"),
        (AXSnapshot(value: "Words, 52"), "Words, 52"),
        (AXSnapshot(title: "Title", label: "Label", value: "Value"), "Title"),
    ])
    func theTextIsTheFirstOfTitleLabelValue(snapshot: AXSnapshot, text: String) {
        #expect(snapshot.text == text)
    }

    @Test func aTextMatchesAnyOfTitleLabelAndValue() {
        let element = AXSnapshot(title: "Paste again", label: "", value: "Did not land")
        #expect(AXQuery.containing("Did not land").matches(element))
        #expect(AXQuery.containing("Paste again").matches(element))
    }

    @Test func anEmptyQueryMatchesAnything() {
        #expect(AXQuery().matches(AXSnapshot()))
        #expect(AXQuery().description == "any element")
    }
}

@Suite struct LayoutTests {
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)

    @Test func theContentStartsUnderTheTitleBar() {
        let content = Layout.contentRect(window: window, titlebarHeight: 52)
        #expect(content == CGRect(x: 100, y: 152, width: 800, height: 548))
    }

    @Test func aFrameInsideTheContentIsFine() {
        let content = Layout.contentRect(window: window, titlebarHeight: 52)
        let frames = [(name: "button", frame: CGRect(x: 200, y: 200, width: 80, height: 24))]
        #expect(Layout.misplaced(frames, content: content, chrome: []).isEmpty)
    }

    @Test func aFrameUnderTheTitleBarOrOutsideIsReported() {
        let content = Layout.contentRect(window: window, titlebarHeight: 52)
        let frames = [
            (name: "high", frame: CGRect(x: 200, y: 110, width: 80, height: 24)),
            (name: "wide", frame: CGRect(x: 850, y: 300, width: 80, height: 24)),
            (name: "empty", frame: CGRect(x: 300, y: 300, width: 0, height: 0)),
        ]
        let problems = Layout.misplaced(frames, content: content, chrome: [])
        #expect(problems.count == 3)
        #expect(problems.contains { $0.hasPrefix("high") })
        #expect(problems.contains { $0.hasPrefix("wide") })
        #expect(problems.contains { $0.hasPrefix("empty") })
    }

    @Test func aFrameOverTheTrafficLightsIsReported() {
        let lights = [CGRect(x: 110, y: 160, width: 16, height: 16)]
        let content = Layout.contentRect(window: window, titlebarHeight: 52)
        let frames = [(name: "title", frame: CGRect(x: 105, y: 158, width: 200, height: 30))]
        #expect(Layout.misplaced(frames, content: content, chrome: lights).count == 1)
    }

    @Test func textBrokenALetterOrTwoToALineIsSqueezed() {
        let content = CGRect(x: 0, y: 0, width: 800, height: 600)
        let texts = [
            (
                text: "Where your wording leaves room",
                frame: CGRect(x: 10, y: 10, width: 30, height: 400)
            ),
            (text: "Tone", frame: CGRect(x: 10, y: 10, width: 30, height: 40)),
            (text: "A normal line of text", frame: CGRect(x: 10, y: 10, width: 200, height: 18)),
            (text: "Scrolled out of sight", frame: CGRect(x: 10, y: 900, width: 20, height: 400)),
        ]
        #expect(
            Layout.squeezed(texts, within: content) == [
                "\"Where your wording leaves room\" in 30 pt"
            ])
    }

    @Test func aHairlineOfOverlapIsNotAnOverlap() {
        let a = CGRect(x: 0, y: 0, width: 10, height: 10)
        #expect(!Layout.overlaps(a, CGRect(x: 9.5, y: 0, width: 10, height: 10)))
        #expect(Layout.overlaps(a, CGRect(x: 5, y: 5, width: 10, height: 10)))
        #expect(Layout.contains(a, CGRect(x: -0.5, y: 0, width: 10.5, height: 10)))
    }
}

@Suite struct ImageDiffTests {
    @Test func theSameImageDoesNotDiffer() {
        let image = PixelImage(width: 8, height: 4, red: 200, green: 100, blue: 50)
        let result = ImageDiff.compare(image, image)
        #expect(result.meanDifference == 0)
        #expect(result.changedFraction == 0)
        #expect(result.passes(.screen))
    }

    @Test func blackAgainstWhiteDiffersCompletely() {
        let black = PixelImage(width: 4, height: 4, red: 0, green: 0, blue: 0)
        let white = PixelImage(width: 4, height: 4, red: 255, green: 255, blue: 255)
        let result = ImageDiff.compare(black, white)
        #expect(result.meanDifference == 1)
        #expect(result.changedFraction == 1)
        #expect(!result.passes(.screen))
    }

    @Test func aFewChangedPixelsPassAndManyFail() {
        let base = PixelImage(width: 10, height: 10, red: 128, green: 128, blue: 128)
        func changing(_ count: Int) -> PixelImage {
            var pixels = base.pixels
            for pixel in 0..<count {
                pixels[pixel * 4] = 255
            }
            return PixelImage(width: 10, height: 10, pixels: pixels)
        }
        #expect(ImageDiff.compare(base, changing(2)).passes(.screen))
        #expect(!ImageDiff.compare(base, changing(30)).passes(.screen))
        #expect(ImageDiff.compare(base, changing(30)).changedFraction == 0.3)
    }

    @Test func differentSizesNeverPass() {
        let a = PixelImage(width: 4, height: 4, red: 0, green: 0, blue: 0)
        let b = PixelImage(width: 4, height: 5, red: 0, green: 0, blue: 0)
        #expect(!ImageDiff.compare(a, b).sameSize)
        #expect(!ImageDiff.compare(a, b).passes(.screen))
        #expect(ImageDiff.difference(a, b) == nil)
    }

    @Test func scalingKeepsTheAspect() throws {
        let image = try #require(
            PixelImage(width: 200, height: 100, red: 10, green: 20, blue: 30).cgImage)
        let scaled = PixelImage(image, width: 50)
        #expect(scaled.width == 50)
        #expect(scaled.height == 25)
        #expect(Array(scaled.pixels.prefix(4)) == [10, 20, 30, 255])
    }

    @Test func aPNGReadsBackTheSame() throws {
        let image = PixelImage(width: 6, height: 3, red: 40, green: 80, blue: 160)
        let url = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-e2e-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try #require(image.png).write(to: url)
        #expect(PixelImage.read(url) == image)
    }

    @Test func theDifferenceImageIsBlackWhereTheyAgree() throws {
        let a = PixelImage(width: 2, height: 1, pixels: [10, 10, 10, 255, 10, 10, 10, 255])
        let b = PixelImage(width: 2, height: 1, pixels: [10, 10, 10, 255, 50, 10, 10, 255])
        let difference = try #require(ImageDiff.difference(a, b))
        #expect(Array(difference.pixels.prefix(3)) == [0, 0, 0])
        #expect(difference.pixels[4] == 160)
    }
}

@Suite struct E2EEnvironmentTests {
    @Test func theArtifactsLiveInTheE2EScratchFolder() {
        guard ProcessInfo.processInfo.environment["AWAAZ_E2E_ARTIFACTS"] == nil else { return }
        #expect(
            E2EEnvironment.artifacts.path(percentEncoded: false).contains(
                "/.build-e2e/artifacts/"))
    }

    @Test func theReferencesSitBesideTheTests() {
        #expect(
            E2EEnvironment.references.path(percentEncoded: false).hasSuffix(
                "Tests/AwaazE2ETests/References/"))
    }

    @Test func theHarnessLaunchesOnlyTheE2EBundle() {
        #expect(E2EEnvironment.bundleID == E2EMode.bundleID)
        #expect(E2EEnvironment.bundleID != "com.razah.awaaz.dev")
        #expect(E2EEnvironment.bundleID != AppFlavor.prodBundleID)
    }
}

@Suite struct SkipTests {
    @Test func aSkipIsOneLineOfGroupTestAndComment() {
        let line = Skip.line(group: "window tests", test: "a()", comment: "one\ttwo\nthree")
        #expect(line == "window tests\ta()\tone two three\n")
    }

    @Test func aSkipThatCannotBeRecordedFailsTheTest() {
        let underAFile = URL(filePath: "/dev/null/awaaz-e2e", directoryHint: .isDirectory)
        #expect(throws: E2EError.self) { try Skip.record("line\n", in: underAFile) }
    }

    @Test func aRecordedSkipAppendsOneLine() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-skip-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Skip.record("a\n", in: folder)
        try Skip.record("b\n", in: folder)
        let text = try String(
            contentsOf: folder.appending(path: Skip.fileName), encoding: .utf8)
        #expect(text == "a\nb\n")
    }

    @Test func everySkipGoesThroughSkip() throws {
        let harness = E2EEnvironment.packageRoot.appending(path: "Tests/AwaazE2ETests")
        let files = try #require(
            FileManager.default.enumerator(at: harness, includingPropertiesForKeys: nil))
        let cancelling = files.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "Skip.swift" }
            .filter { url in
                ((try? String(contentsOf: url, encoding: .utf8)) ?? "").contains(
                    "Test" + ".cancel(")
            }
            .map(\.lastPathComponent)
        #expect(cancelling.isEmpty)
    }
}

// ADR 0013 D342
@Suite struct PresenceTests {
    static let person: Int64 = 0

    static func ready() -> Presence {
        var presence = Presence()
        presence.listens()
        let checked301 = presence.check(idle: 301, mayListen: true)
        #expect(checked301 == nil)
        return presence
    }

    @Test func thePersonAwayForFiveMinutesLetsThePointerMove() {
        #expect(Self.ready().refusal() == nil)
    }

    @Test func thePersonAtTheMacKeepsThePointerStill() {
        var presence = Presence()
        presence.listens()
        let checked299 = presence.check(idle: 299, mayListen: true)
        #expect(checked299 == .away(seconds: 299))
        #expect(presence.refusal() == .neverAway)
    }

    @Test func withoutAnEventTapNothingMoves() {
        var presence = Presence()
        let checked3600 = presence.check(idle: 3600, mayListen: true)
        #expect(checked3600 == .cannotListen)
        #expect(presence.refusal() == .cannotListen)
    }

    @Test func anUnmarkedEventBetweenTwoPostsRefusesTheSecond() {
        var presence = Self.ready()
        #expect(presence.refusal() == nil)
        presence.saw(userData: Presence.marker)
        presence.saw(userData: Self.person)
        #expect(presence.refusal() == .personBack)
    }

    @Test func theTestsOwnMarkedEventsNeverCountAsThePerson() {
        var presence = Self.ready()
        for _ in 0..<50 { presence.saw(userData: Presence.marker) }
        #expect(presence.refusal() == nil)
        let checked0 = presence.check(idle: 0, mayListen: true)
        #expect(checked0 == nil)
    }

    @Test func thePersonsEventJustBeforeAPostIsNeverTakenForTheTests() {
        var presence = Self.ready()
        presence.saw(userData: Self.person)
        #expect(presence.refusal() == .personBack)
        let checked3600 = presence.check(idle: 3600, mayListen: true)
        #expect(checked3600 == .personBack)
    }

    @Test func aTapTheSystemTurnsOffStopsThePointer() {
        var presence = Self.ready()
        presence.stopsListening()
        #expect(presence.refusal() != nil)
    }

    @Test func withoutTheListenPermissionNothingMoves() {
        var presence = Presence()
        presence.listens()
        let checked = presence.check(idle: 3600, mayListen: false)
        #expect(checked == .cannotListen)
        #expect(presence.refusal() == .neverAway)
    }

    @Test func aTapIsMadeOnceAndNeverAgainAfterThePersonIsBack() {
        var presence = Presence()
        #expect(presence.startsTap)
        presence.listens()
        #expect(!presence.startsTap)
        presence.stopsListening()
        #expect(!presence.startsTap)
        var back = Self.ready()
        back.saw(userData: Self.person)
        #expect(!back.startsTap)
    }

    @Test func theTapHearsEveryKindOfEvent() {
        let kinds: [UInt32] = [10, 11, 12, 14, 18, 22, 25, 27, 29, 30, 31, 32]
        for kind in kinds {
            #expect(Pointer.listensTo & (1 << CGEventMask(kind)) != 0, "event type \(kind)")
        }
    }

    @Test func aClickThatStartedAlwaysLetsGoAndNothingPostsAfterThePersonIsBack() {
        var back = false
        var posted: [CGEventType] = []
        let refusal: () -> Presence.Refusal? = { back ? .personBack : nil }
        let clicked = Pointer.sequence([.leftMouseDown, .leftMouseUp], refusal: refusal) {
            posted.append($0)
            back = true
        }
        #expect(clicked == nil)
        #expect(posted == [.leftMouseDown, .leftMouseUp])
        let moved = Pointer.sequence([.mouseMoved], refusal: refusal) { posted.append($0) }
        #expect(moved == .personBack)
        #expect(posted == [.leftMouseDown, .leftMouseUp])
    }
}

// ADR 0013 D342
@Suite struct PointerScanTests {
    static let samples: [(String, String)] = [
        ("warp", "CGWarp" + "MouseCursorPosition(.zero)"),
        ("display move", "CGDisplay" + "MoveCursorToPoint(0, .zero)"),
        ("mouse position", "mouse" + "CursorPosition: p"),
        ("event source", "let s = mouse" + "EventSource"),
        ("mouse type", "mouse" + "Type: .leftMouseDown"),
        ("C post", "CGEvent" + "Post(.cghidEventTap, e)"),
        ("pid post", "event." + "post" + "ToPid(1)"),
        ("tap post", "event.\n    ." + "post(tap: .cghidEventTap)"),
        ("unapplied post", "let send = event." + "post"),
        ("AX keys", "AXUIElement" + "PostKeyboardEvent(app, 0, 9, true)"),
        ("tap proxy post", "CGEvent.tap" + "PostEvent(proxy, event)"),
        ("PyObjC mouse", "Quartz.CGEventCreate" + "MouseEvent(None, 5, (0, 0), 0)"),
        ("an AppleScript UI app", "tell application \"System" + " Events\" to beep"),
        ("AppleScript keys", "key" + "stroke \"v\" using command down"),
        ("AppleScript key code", "key" + " code 36"),
        ("AppleScript click", "click" + " at {10, 20}"),
        ("a click tool", "cli" + "click c:10,20"),
    ]

    @Test func everyKindOfPointerOrKeyPostIsFlagged() throws {
        for (name, sample) in Self.samples {
            #expect(try !PointerScan.stray(in: sample).isEmpty, "\(name) is not flagged")
        }
    }

    @Test func notificationsAndNoticesAreNotFlagged() throws {
        #expect(try PointerScan.stray(in: "center.post(name: .changed, object: nil)").isEmpty)
        #expect(try PointerScan.stray(in: "call.inputUse.post([])").isEmpty)
        let notice = "osascript -e 'display notification \"Awaaz crashed\" with title \"Awaaz\"'"
        #expect(try PointerScan.stray(in: notice).isEmpty)
    }

    @Test func everyPointerOrKeyPostOutsidePresenceIsFlagged() throws {
        let root = E2EEnvironment.packageRoot
        var stray: [String] = []
        for folder in PointerScan.folders {
            let url = root.appending(path: folder, directoryHint: .isDirectory)
            try #require(
                FileManager.default.fileExists(atPath: url.path(percentEncoded: false)),
                "\(folder) moved")
            let files = try #require(
                FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey]))
            for case let file as URL in files {
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
                else { continue }
                let path = String(
                    file.path(percentEncoded: false).dropFirst(
                        root.path(percentEncoded: false).count)
                )
                .trimmingPrefix("/")
                guard path != PointerScan.exempt else { continue }
                let data = try #require(try? Data(contentsOf: file), "\(path) does not read")
                guard let text = String(data: data, encoding: .utf8) else { continue }
                stray += try PointerScan.stray(in: text).map { "\(path): \($0)" }
            }
        }
        #expect(stray.isEmpty)
    }
}

// ADR 0013 D342
nonisolated enum PointerScan {
    static let folders = ["Tests", "script", ".claude"]
    static let exempt = "Tests/AwaazE2ETests/Harness/" + "Presence.swift"
    static let patterns = [
        "CGWarp" + "MouseCursorPosition", "CGDisplay" + "MoveCursorToPoint",
        "mouseCursor" + "Position", "mouseEvent" + "Source", "mouse" + "Type:", "CGEvent" + "Post",
        "post" + "ToPid\\(", "\\." + "\\s*post\\s*\\(\\s*tap\\b", "\\." + "\\s*post\\b(?!\\s*\\()",
        "AXUIElement" + "PostKeyboardEvent", "tap" + "PostEvent\\(", "CGEventCreate" + "MouseEvent",
        "(?i)System" + " Events", "(?i)\\bkey" + "stroke\\s+\"", "(?i)\\bkey" + " code\\s+\\d",
        "(?i)\\bclick" + " at\\s*\\{", "\\bcli" + "click\\b",
    ]

    static func stray(in text: String) throws -> [String] {
        try patterns.filter { text.contains(try Regex($0)) }
    }
}
