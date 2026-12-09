import AwaazTestSupport
import CoreGraphics
import Foundation
import Synchronization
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
    static let moved = Presence.Stranger(type: CGEventType.mouseMoved.rawValue, pid: 77)

    static func at(
        _ now: TimeInterval, idle: TimeInterval, mayListen: Bool = true, secureInput: Bool = false,
        tapOn: Bool = true
    ) -> Presence.Senses {
        Presence.Senses(
            now: now, idle: idle, mayListen: mayListen, secureInput: secureInput, tapOn: tapOn)
    }

    static func listening(_ senses: Presence.Senses) -> Presence {
        var presence = Presence()
        _ = presence.listens(mayListen: true, startTap: { true }, sense: { senses })
        return presence
    }

    static func post(_ presence: inout Presence, _ senses: Presence.Senses, tap: Bool = true) {
        presence.posts(mayListen: tap, startTap: { tap }, sense: { senses }) {}
    }

    static func ready() -> Presence {
        var presence = listening(at(1000, idle: 301))
        let checked = presence.check(at(1000, idle: 301))
        #expect(checked == nil)
        return presence
    }

    static func seePerson(
        _ presence: inout Presence, _ stranger: Presence.Stranger = moved,
        at now: TimeInterval = 1001
    ) {
        presence.saw(userData: person, type: stranger.type, pid: stranger.pid, at: now)
    }

    @Test func thePersonAwayForFiveMinutesLetsThePointerMove() {
        var presence = Self.ready()
        let refusal = presence.refusal(Self.at(1001, idle: 302))
        #expect(refusal == nil)
    }

    // ADR 0013 D396
    @Test func onTheRunnerTheIdleClockNeverKeepsThePointerStill() {
        let reset = Presence.idle(onRunner: true) { 3 }
        var presence = Self.listening(Self.at(1000, idle: reset))
        #expect(presence.check(Self.at(1000, idle: reset)) == nil)
        #expect(presence.refusal(Self.at(1001, idle: Presence.idle(onRunner: true) { 0 })) == nil)
        Self.seePerson(&presence)
        #expect(presence.refusal(Self.at(1002, idle: reset)) == .personBack(Self.moved))
    }

    // ADR 0013 D396
    @Test(arguments: [
        ["GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "self-hosted"],
        ["GITHUB_ACTIONS": "true"],
        ["RUNNER_ENVIRONMENT": "github-hosted"],
        [:],
    ])
    func onlyAGitHubHostedRunnerSetsTheIdleClockAside(environment: [String: String]) {
        #expect(!HostedRunner.hosted(environment))
        let reset = Presence.idle(onRunner: HostedRunner.hosted(environment)) { 3 }
        var presence = Self.listening(Self.at(1000, idle: reset))
        #expect(presence.check(Self.at(1000, idle: reset)) == .away(seconds: 3))
    }

    @Test func aGitHubHostedRunnerIsTheRunner() {
        #expect(
            HostedRunner.hosted([
                "GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
            ]))
    }

    @Test func offTheRunnerTheIdleClockStillKeepsThePointerStill() {
        let reset = Presence.idle(onRunner: false) { 3 }
        var presence = Self.listening(Self.at(1000, idle: reset))
        #expect(presence.check(Self.at(1000, idle: reset)) == .away(seconds: 3))
    }

    @Test func thePersonAtTheMacKeepsThePointerStill() {
        var presence = Self.listening(Self.at(1000, idle: 299))
        let checked = presence.check(Self.at(1000, idle: 299))
        #expect(checked == .away(seconds: 299))
        let refusal = presence.refusal(Self.at(1001, idle: 300))
        #expect(refusal == .neverAway)
    }

    @Test func withoutAnEventTapNothingMoves() {
        var presence = Presence()
        let checked = presence.check(Self.at(1000, idle: 3600))
        #expect(checked == .cannotListen)
        let refusal = presence.refusal(Self.at(1001, idle: 3601))
        #expect(refusal == .cannotListen)
    }

    @Test func anUnmarkedEventBetweenTwoPostsRefusesTheSecond() {
        var presence = Self.ready()
        presence.saw(userData: Presence.marker, type: 5, pid: 1, at: 1001)
        let first = presence.refusal(Self.at(1001, idle: 302))
        #expect(first == nil)
        Self.seePerson(&presence)
        let second = presence.refusal(Self.at(1002, idle: 303))
        #expect(second == .personBack(Self.moved))
    }

    @Test func theFirstUnmarkedEventIsTheOneReported() {
        var presence = Self.ready()
        let derived = Presence.Stranger(type: 14, pid: 0)
        Self.seePerson(&presence, derived)
        Self.seePerson(&presence)
        let refusal = presence.refusal(Self.at(1001, idle: 302))
        #expect(refusal == .personBack(derived))
        #expect(Skip.reason(.personBack(derived)).contains("type 14 from process 0"))
    }

    @Test func theTestsOwnPostsNeverCountAsThePerson() {
        var presence = Self.ready()
        for _ in 0..<50 { presence.saw(userData: Presence.marker, type: 5, pid: 1, at: 1001) }
        Self.post(&presence, Self.at(1001.9, idle: 302.9))
        let checked = presence.check(Self.at(1002, idle: 0))
        #expect(checked == nil)
    }

    @Test func inputTheTapNeverReportedStopsThePointer() {
        var presence = Self.ready()
        Self.post(&presence, Self.at(1005, idle: 306))
        let ownPost = presence.refusal(Self.at(1005.1, idle: 0))
        #expect(ownPost == nil)
        let missed = presence.refusal(Self.at(1010, idle: 2))
        #expect(missed == .personBack(nil))
        let later = presence.refusal(Self.at(1500, idle: 400))
        #expect(later == .personBack(nil))
    }

    // ADR 0013 D351
    @Test func keysAnEarlierTestPostedNeverCountAsThePerson() {
        var presence = Presence()
        Self.post(&presence, Self.at(1000, idle: 3600))
        Self.post(&presence, Self.at(1004, idle: 4))
        let checked = presence.check(Self.at(1008, idle: 8))
        #expect(checked == nil)
    }

    @Test func thePersonAtAnyTimeAfterTheFirstPostKeepsThePointerStill() {
        for after: TimeInterval in [0.001, 0.1, 0.25, 0.5, 1, 2.9, 3, 30] {
            var presence = Presence()
            Self.post(&presence, Self.at(1000, idle: 3600))
            Self.seePerson(&presence, at: 1000 + after)
            Self.post(&presence, Self.at(1000 + after + 0.08, idle: 0.08))
            let checked = presence.check(Self.at(1000 + after + 60.5, idle: 60.4))
            #expect(
                checked == .away(seconds: 60, by: Self.moved), "the person \(after) s after a post")
        }
    }

    @Test func thePersonBeforeTheCheckOnlyDelaysIt() {
        var presence = Presence()
        Self.post(&presence, Self.at(1000, idle: 3600))
        Self.seePerson(&presence, at: 1001)
        let early = presence.check(Self.at(1200, idle: 199))
        #expect(early == .away(seconds: 199, by: Self.moved))
        let later = presence.check(Self.at(1302, idle: 301))
        #expect(later == nil)
    }

    @Test func thePersonJustBeforeTheFirstPostKeepsThePointerStill() {
        var presence = Presence()
        Self.post(&presence, Self.at(1000, idle: 10))
        let checked = presence.check(Self.at(1008, idle: 8))
        #expect(checked == .away(seconds: 18))
    }

    @Test func eachPostStartsTheTapThenReadsTheSystemThenPosts() {
        var presence = Presence()
        var order: [String] = []
        let tap = {
            order.append("tap")
            return true
        }
        let sense = {
            order.append("sense")
            return Self.at(1000, idle: 3600)
        }
        presence.posts(mayListen: true, startTap: tap, sense: sense) { order.append("post") }
        presence.posts(mayListen: true, startTap: tap, sense: sense) { order.append("post") }
        #expect(order == ["tap", "sense", "post", "sense", "post"])
        #expect(presence.personLast == -2600)
    }

    @Test func postsMadeWithoutTheTapStopThePointerForTheRest() {
        var presence = Presence()
        Self.post(&presence, Self.at(1000, idle: 3600), tap: false)
        let checked = presence.check(mayListen: true, startTap: { true }) {
            Self.at(1400, idle: 400)
        }
        #expect(!presence.listening)
        #expect(checked == .cannotListen)
        _ = presence.listens(mayListen: true, startTap: { true }) { Self.at(1500, idle: 500) }
        Self.seePerson(&presence, at: 1501)
        let later = presence.check(Self.at(1900, idle: 900))
        #expect(later == .cannotListen)
    }

    @Test func eventsFromTheHarnessAndItsAppNeverCountAsThePerson() {
        var presence = Presence(driving: 4242)
        presence.drives(5151)
        Self.post(&presence, Self.at(1000, idle: 3600))
        presence.saw(userData: Self.person, type: 12, pid: 4242, at: 1000.01)
        presence.saw(userData: Self.person, type: 10, pid: 5151, at: 1004)
        let checked = presence.check(Self.at(1008, idle: 4))
        #expect(checked == nil)
    }

    @Test func theWaitNamesTheEventThatWasThePersonsLast() {
        var presence = Presence(driving: 4242)
        Self.post(&presence, Self.at(1000, idle: 3600))
        Self.seePerson(&presence, at: 1001)
        let checked = presence.check(Self.at(1009, idle: 8))
        #expect(checked == .away(seconds: 8, by: Self.moved))
        #expect(Skip.reason(.away(seconds: 8, by: Self.moved)).contains("type 5 from process 77"))
    }

    @Test func inputTheTapMissedBeforeTheCheckKeepsThePointerStill() {
        var presence = Presence()
        Self.post(&presence, Self.at(1000, idle: 3600))
        let checked = presence.check(Self.at(1100, idle: 80))
        #expect(checked == .away(seconds: 80))
    }

    @Test func inputTheTapMissedIsReadBeforeTheNextPost() {
        var presence = Self.ready()
        Self.post(&presence, Self.at(1050, idle: 0.5))
        let refusal = presence.refusal(Self.at(1050.1, idle: 0.09))
        #expect(refusal == .personBack(nil))
    }

    @Test func aTapTheSystemTurnedOffIsCaughtWithoutItsCallback() {
        var presence = Self.ready()
        let off = presence.refusal(Self.at(1001, idle: 302, tapOn: false))
        #expect(off == .cannotListen)
        let after = presence.refusal(Self.at(1002, idle: 303))
        #expect(after == .cannotListen)
        #expect(!presence.startsTap(mayListen: true))
    }

    @Test func aClickThatStartedAlwaysLetsGoAndNothingPostsAfterThePersonIsBack() {
        var presence = Self.ready()
        var posted: [Int] = []
        var readings = [Self.at(1001, idle: 302), Self.at(1001.01, idle: 0.009)]
        let clicked = presence.sends(2, sense: { readings.removeFirst() }) { posted.append($0) }
        #expect(clicked == nil)
        #expect(posted == [0, 1])
        let moved = presence.sends(1, sense: { Self.at(1002, idle: 0.5) }) { posted.append($0) }
        #expect(moved == .personBack(nil))
        #expect(posted == [0, 1])
    }

    @Test func secureKeyboardEntryAtAPostStopsThePointer() {
        var presence = Presence()
        Self.post(&presence, Self.at(1000, idle: 3600, secureInput: true))
        let checked = presence.check(Self.at(1400, idle: 400))
        #expect(checked == .secureInput)
    }

    @Test func secureKeyboardEntryStopsThePointerForTheRest() {
        var presence = Self.ready()
        let hidden = presence.refusal(Self.at(1001, idle: 302, secureInput: true))
        #expect(hidden == .secureInput)
        let after = presence.refusal(Self.at(1002, idle: 303))
        #expect(after == .secureInput)
        var first = Self.listening(Self.at(1000, idle: 3600, secureInput: true))
        let checked = first.check(Self.at(1000, idle: 3600, secureInput: true))
        #expect(checked == .secureInput)
        #expect(first.checked == nil)
    }

    @Test func thePersonsEventJustBeforeAPostIsNeverTakenForTheTests() {
        var presence = Self.ready()
        Self.seePerson(&presence)
        let refusal = presence.refusal(Self.at(1001, idle: 302))
        #expect(refusal == .personBack(Self.moved))
        let checked = presence.check(Self.at(2000, idle: 3600))
        #expect(checked == .personBack(Self.moved))
    }

    @Test func aTapTheSystemTurnsOffStopsThePointer() {
        var presence = Self.ready()
        presence.stopsListening()
        let refusal = presence.refusal(Self.at(1001, idle: 302))
        #expect(refusal != nil)
    }

    @Test func withoutTheListenPermissionNothingMoves() {
        var presence = Self.listening(Self.at(1000, idle: 3600))
        let checked = presence.check(Self.at(1000, idle: 3600, mayListen: false))
        #expect(checked == .cannotListen)
        let refusal = presence.refusal(Self.at(1001, idle: 3601))
        #expect(refusal == .neverAway)
    }

    @Test func aTapIsMadeOnlyWithTheGrantAndNeverAgainAfterThePersonIsBack() {
        var presence = Presence()
        #expect(!presence.startsTap(mayListen: false))
        #expect(presence.startsTap(mayListen: true))
        _ = presence.listens(mayListen: true, startTap: { true }) { Self.at(1000, idle: 3600) }
        #expect(!presence.startsTap(mayListen: true))
        presence.stopsListening()
        #expect(!presence.startsTap(mayListen: true))
        var back = Self.ready()
        Self.seePerson(&back)
        #expect(!back.startsTap(mayListen: true))
    }

    @Test func theTapHearsEveryKindOfEvent() {
        #expect(Pointer.listensTo == .max)
        let kinds: [UInt32] = [10, 11, 12, 14, 22, 23, 24, 25, 27, 29, 30, 31, 32]
        for kind in kinds {
            #expect(Pointer.listensTo & (1 << CGEventMask(kind)) != 0, "event type \(kind)")
        }
    }

    @Test func aClickWhoseUpCannotBeMadePostsNothing() {
        var posted: [CGEventType] = []
        let clicked = Pointer.sequence(
            [.leftMouseDown, .leftMouseUp], make: { $0 == .leftMouseUp ? nil : $0 }
        ) {
            posted += $0
            return nil
        }
        #expect(clicked == .cannotPost)
        #expect(posted.isEmpty)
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
        ("tap post", "event.\n    ." + "post" + "(tap: .cghidEventTap)"),
        ("unapplied post", "let send = event." + "post"),
        ("AX keys", "AXUIElement" + "PostKeyboardEvent(app, 0, 9, true)"),
        ("tap proxy post", "CGEvent.tap" + "PostEvent(proxy, event)"),
        ("PyObjC mouse", "Quartz.CGEventCreate" + "MouseEvent(None, 5, (0, 0), 0)"),
        ("an AppleScript UI app", "tell application \"System" + " Events\" to beep"),
        ("AppleScript keys", "key" + "stroke \"v\" using command down"),
        ("AppleScript key code", "key" + " code 36"),
        ("AppleScript click", "click" + " at {10, 20}"),
        ("a click tool", "cli" + "click c:10,20"),
        ("a Python GUI tool", "import pyauto" + "gui"),
        ("a Python input tool", "from pyn" + "put.mouse import Controller"),
        ("a Lua key tap", "hs.event" + "tap.keyStroke({}, \"v\")"),
        ("a Lua pointer", "hs.mou" + "se.absolutePosition({x = 1, y = 2})"),
        ("C tap post", "CGEventTap" + "PostEvent(proxy, e)"),
        ("implicit self post", "post" + "(tap: .cghidEventTap)"),
        ("key source", "CGEvent(keyboard" + "EventSource: nil, virtualKey: 9, keyDown: true)"),
    ]

    @Test func everyKindOfPointerOrKeyPostIsFlagged() throws {
        for (name, sample) in Self.samples {
            #expect(try !PointerScan.stray(in: sample).isEmpty, "\(name) is not flagged")
        }
    }

    @Test func compiledScriptsAreFlaggedAndOnlyKnownBinariesSkipped() {
        #expect(PointerScan.flaggedByName("script/press.scpt"))
        #expect(PointerScan.flaggedByName("script/press.scptd/Contents/Resources/main.scpt"))
        #expect(PointerScan.flaggedByName("script/Press.SCPTD/Contents/Info.plist"))
        #expect(!PointerScan.flaggedByName("script/crashes.sh"))
        #expect(PointerScan.isKnownBinary("Tests/AwaazUITests/__Snapshots__/a.png"))
        #expect(PointerScan.isKnownBinary("Tests/Fixtures/voice.flac"))
        #expect(!PointerScan.isKnownBinary("script/press"))
        #expect(!PointerScan.isKnownBinary("script/press.py"))
    }

    @Test func eachFileIsJudgedByItsKindNameAndText() throws {
        let strange = Data([0xFF, 0xFE, 0x00])
        let post = Data(("event." + "post" + "ToPid(1)").utf8)
        #expect(try !PointerScan.findings(at: "script/tool", isLink: true) { Data() }.isEmpty)
        #expect(try !PointerScan.findings(at: "script/a.scpt", isLink: false) { Data() }.isEmpty)
        #expect(try !PointerScan.findings(at: "script/tool", isLink: false) { strange }.isEmpty)
        #expect(try PointerScan.findings(at: "Tests/a.png", isLink: false) { strange }.isEmpty)
        #expect(try !PointerScan.findings(at: "script/tool", isLink: false) { post }.isEmpty)
        #expect(try PointerScan.findings(at: PointerScan.exempt, isLink: false) { post }.isEmpty)
    }

    @Test func notificationsAndNoticesAreNotFlagged() throws {
        #expect(try PointerScan.stray(in: "center.post(name: .changed, object: nil)").isEmpty)
        #expect(try PointerScan.stray(in: "call.inputUse.post([])").isEmpty)
        let notice = "osascript -e 'display notification \"Awaaz crashed\" with title \"Awaaz\"'"
        #expect(try PointerScan.stray(in: notice).isEmpty)
    }

    @Test func everyPointerOrKeyPostOutsidePresenceIsFlagged() throws {
        let root = E2EEnvironment.packageRoot
        for folder in PointerScan.folders {
            let url = root.appending(path: folder, directoryHint: .isDirectory)
            try #require(
                FileManager.default.fileExists(atPath: url.path(percentEncoded: false)),
                "\(folder) moved")
        }
        let found = try PointerScan.walk(PointerScan.folders, in: root)
        #expect(found.isEmpty)
    }

    @Test func aLinkAStrangeFileOrAFolderThatWillNotOpenFailsTheScan() throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "pointer-scan-\(UUID().uuidString)", directoryHint: .isDirectory)
        let tools = root.appending(path: "script/tools", directoryHint: .isDirectory)
        let shut = root.appending(path: "script/shut", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: shut, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: shut.path)
            try? FileManager.default.removeItem(at: root)
        }
        try Data([0xFF, 0xFE, 0x00]).write(to: tools.appending(path: "press"))
        try Data([0xFF, 0xFE, 0x00]).write(to: tools.appending(path: "still.png"))
        try Data("echo plain".utf8).write(to: tools.appending(path: "plain.sh"))
        try FileManager.default.createSymbolicLink(
            at: tools.appending(path: "elsewhere"), withDestinationURL: URL(filePath: "/tmp"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: shut.path)
        let found = try PointerScan.walk(["script"], in: root).sorted()
        #expect(
            found.map { $0.split(separator: ":").first.map(String.init) ?? "" } == [
                "script/shut", "script/tools/elsewhere", "script/tools/press",
            ], "\(found)")
    }
}

nonisolated final class Unread: Sendable {
    private let list = Mutex<[String]>([])

    var all: [String] { list.withLock { $0 } }

    func add(_ failure: String) {
        list.withLock { $0.append(failure) }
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
        "AXUIElement" + "PostKeyboardEvent", "(?i)tap" + "PostEvent\\(",
        "CGEventCreate" + "MouseEvent",
        "(?i)System" + " Events", "(?i)\\bkey" + "stroke\\s+\"", "(?i)\\bkey" + " code\\s+\\d",
        "(?i)\\bclick" + " at\\s*\\{", "\\bcli" + "click\\b", "\\bpyauto" + "gui\\b",
        "\\bpyn" + "put", "\\bhs\\.event" + "tap", "\\bhs\\.mou" + "se",
        "\\bpost" + "\\s*\\(\\s*tap\\b", "keyboard" + "EventSource",
    ]
    static let binaries: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "tiff", "pdf", "flac", "wav", "caf", "m4a", "mp3",
        "f64",
    ]

    static func walk(_ folders: [String], in root: URL) throws -> [String] {
        let unread = Unread()
        var found: [String] = []
        let rootPath = root.resolvingSymlinksInPath().path(percentEncoded: false)
        func relative(_ url: URL) -> String {
            let real = url.deletingLastPathComponent().resolvingSymlinksInPath()
                .appending(path: url.lastPathComponent)
            return String(
                String(real.path(percentEncoded: false).dropFirst(rootPath.count)).trimmingPrefix(
                    "/"))
        }
        for folder in folders {
            let url = root.appending(path: folder, directoryHint: .isDirectory)
            guard
                let files = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                    errorHandler: { url, _ in
                        unread.add(relative(url))
                        return true
                    })
            else {
                found.append("\(folder): does not open")
                continue
            }
            for case let file as URL in files {
                let path = relative(file)
                let kind = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                let isLink = kind.isSymbolicLink == true
                guard isLink || kind.isRegularFile == true || flaggedByName(path) else { continue }
                found += try findings(at: path, isLink: isLink) { try Data(contentsOf: file) }
                    .map { "\(path): \($0)" }
            }
        }
        return found + unread.all.map { "\($0): does not open" }
    }

    static func findings(
        at path: String, isLink: Bool, contents: () throws -> Data
    ) throws
        -> [String]
    {
        if isLink { return ["a link the scan does not follow"] }
        if flaggedByName(path) { return ["a compiled AppleScript"] }
        guard path != exempt, !isKnownBinary(path) else { return [] }
        guard let text = String(data: try contents(), encoding: .utf8) else {
            return ["not UTF-8 and not a known binary type"]
        }
        return try stray(in: text)
    }

    static func flaggedByName(_ path: String) -> Bool {
        path.split(separator: "/").contains { part in
            let name = part.lowercased()
            return name.hasSuffix(".scpt") || name.hasSuffix(".scptd")
        }
    }

    static func isKnownBinary(_ path: String) -> Bool {
        binaries.contains(URL(filePath: path).pathExtension.lowercased())
    }

    static func stray(in text: String) throws -> [String] {
        try patterns.filter { text.contains(try Regex($0)) }
    }
}
