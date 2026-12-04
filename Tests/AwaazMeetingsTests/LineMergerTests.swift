import Testing

@testable import AwaazMeetings

@Suite struct LineMergerTests {
    static func line(
        _ track: Track, _ text: String, from start: Double, to end: Double, level: Float
    ) -> HeardLine {
        let parts = text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(max(parts.count, 1))
        let words = parts.enumerated().map { index, word in
            HeardLine.Word(
                text: word, start: start + Double(index) * step,
                end: start + Double(index + 1) * step)
        }
        return HeardLine(
            track: track, start: start, end: end, words: words, text: text, level: level)
    }

    static let call = line(
        .call, "So the build is green, and we can ship it on Tuesday.", from: 10, to: 13.4,
        level: 0.08)

    // ADR 0017 D5
    struct Fixture: CustomTestStringConvertible, Sendable {
        let name: String
        let you: HeardLine
        let onSpeakers: Bool
        let share: Double
        let echo: Bool

        var testDescription: String { name }
    }

    static let fixtures: [Fixture] = [
        Fixture(
            name: "the call's words 0.15 s later, quieter",
            you: line(
                .you, "so the build is green and we can ship it on tuesday", from: 10.15,
                to: 13.55, level: 0.012),
            onSpeakers: true, share: 1, echo: true),
        Fixture(
            name: "the call misheard in two words",
            you: line(
                .you, "so the bill is green and we can shift on tuesday", from: 10.1, to: 13.5,
                level: 0.012),
            onSpeakers: true, share: 9.0 / 11, echo: true),
        Fixture(
            name: "the call's second half, cut at a piece edge",
            you: line(.you, "we can ship it on tuesday", from: 11.9, to: 13.5, level: 0.01),
            onSpeakers: true, share: 1, echo: true),
        Fixture(
            name: "the call's words emitted 0.8 s late",
            you: line(
                .you, "so the build is green and we can ship it on tuesday", from: 10.8,
                to: 14.2, level: 0.012),
            onSpeakers: true, share: 1, echo: true),
        Fixture(
            name: "the call through a reverberant room, half its words wrong",
            you: line(
                .you, "so they built his green and we can sip it on choose day", from: 10.1,
                to: 13.5, level: 0.012),
            onSpeakers: true, share: 7.0 / 13, echo: false),
        Fixture(
            name: "the person answering over the call, louder",
            you: line(.you, "great, ship it on Tuesday then", from: 12.6, to: 14.4, level: 0.1),
            onSpeakers: true, share: 4.0 / 6, echo: false),
        Fixture(
            name: "the person talking over the call, quieter",
            you: line(
                .you, "I think we should wait for QA, the build is green though", from: 10.4,
                to: 13.8, level: 0.05),
            onSpeakers: true, share: 5.0 / 12, echo: false),
        Fixture(
            name: "the call's words on headphones",
            you: line(
                .you, "so the build is green and we can ship it on tuesday", from: 10.15,
                to: 13.55, level: 0.012),
            onSpeakers: false, share: 1, echo: false),
        Fixture(
            name: "the same words said half a minute later",
            you: line(.you, "ship it on tuesday", from: 40, to: 41.2, level: 0.01),
            onSpeakers: true, share: 0, echo: false),
    ]

    @Test(arguments: fixtures)
    func echoFixtures(_ fixture: Fixture) {
        #expect(abs(LineMerger.share(of: fixture.you, saidIn: [Self.call]) - fixture.share) < 1e-9)
        var merger = LineMerger()
        var kept = merger.add(Self.call, onSpeakers: fixture.onSpeakers)
        kept += merger.add(fixture.you, onSpeakers: fixture.onSpeakers)
        kept += merger.finish()
        #expect(kept.contains(fixture.you) == !fixture.echo)
        #expect(kept.contains(Self.call))
        #expect(merger.echoes == (fixture.echo ? 1 : 0))
    }

    @Test func linesHeardOnHeadphonesComeOutAtOnce() {
        var merger = LineMerger()
        let you = Self.line(.you, "hello everyone", from: 2, to: 3, level: 0.01)
        let call = Self.line(.call, "hello everyone", from: 2.1, to: 3.1, level: 0.08)
        #expect(merger.add(you, onSpeakers: false) == [you])
        #expect(merger.add(call, onSpeakers: false) == [call])
        #expect(merger.echoes == 0)
    }

    @Test func onSpeakersAYouLineWaitsUntilTheCallIsHeardPastIt() {
        var merger = LineMerger()
        let you = Self.line(.you, "can everyone hear me", from: 4, to: 5.5, level: 0.05)
        #expect(merger.add(you, onSpeakers: true).isEmpty)
        #expect(merger.callHeard(through: 6).isEmpty)
        #expect(merger.callHeard(through: 6.5) == [you])
        #expect(merger.finish().isEmpty)
    }

    @Test func anEchoHeardBeforeItsCallLineIsDroppedWhenTheCallLineArrives() {
        var merger = LineMerger()
        let echo = Self.line(
            .you, "so the build is green and we can ship it on tuesday", from: 10.15, to: 13.55,
            level: 0.012)
        #expect(merger.add(echo, onSpeakers: true).isEmpty)
        #expect(merger.add(Self.call, onSpeakers: true) == [Self.call])
        #expect(merger.echoes == 1)
        #expect(merger.callHeard(through: 100).isEmpty)
    }

    @Test func settledLinesComeOutInStartOrder() {
        var merger = LineMerger()
        let first = Self.line(.you, "morning all", from: 1, to: 2, level: 0.05)
        let second = Self.line(.you, "shall we start", from: 3, to: 4, level: 0.05)
        let call = Self.line(.call, "yes let's go", from: 2.2, to: 2.9, level: 0.01)
        #expect(merger.add(second, onSpeakers: true).isEmpty)
        #expect(merger.add(first, onSpeakers: true).isEmpty)
        #expect(merger.add(call, onSpeakers: true) == [call])
        #expect(merger.callHeard(through: 10) == [first, second])
    }

    @Test func endingTheMeetingSettlesEveryHeldLine() {
        var merger = LineMerger()
        let you = Self.line(.you, "thanks everyone", from: 50, to: 51, level: 0.05)
        #expect(merger.add(you, onSpeakers: true).isEmpty)
        #expect(merger.finish() == [you])
    }

    @Test func wordsCompareWithoutCaseOrPunctuation() {
        #expect(LineMerger.keys(of: "Tuesday.") == ["tuesday"])
        #expect(LineMerger.keys(of: "don't,") == ["don't"])
        #expect(LineMerger.keys(of: "follow-up") == ["follow", "up"])
        #expect(LineMerger.keys(of: "--").isEmpty)
    }
}
