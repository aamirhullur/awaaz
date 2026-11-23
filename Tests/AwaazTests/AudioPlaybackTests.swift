import Foundation
import Testing

@testable import Awaaz

final class FakePlayer: Player {
    let duration: TimeInterval
    var refusesPlay = false
    private(set) var isPlaying = false
    private(set) var timeReads = 0
    private var time: TimeInterval = 0
    private let finished: () -> Void

    init(duration: TimeInterval, finished: @escaping () -> Void) {
        self.duration = duration
        self.finished = finished
    }

    var currentTime: TimeInterval {
        get {
            timeReads += 1
            return time
        }
        set { time = newValue }
    }

    func play() { isPlaying = !refusesPlay }
    func pause() { isPlaying = false }
    func stop() { isPlaying = false }

    func reachEnd() {
        isPlaying = false
        time = 0
        finished()
    }

    func cutOff() { isPlaying = false }
}

@MainActor
@Suite struct AudioPlaybackTests {
    final class Players {
        var made: [FakePlayer] = []
    }

    static func playback(duration: TimeInterval = 4) -> (AudioPlayback, Players) {
        let players = Players()
        let playback = AudioPlayback { _, finished in
            let player = FakePlayer(duration: duration, finished: finished)
            players.made.append(player)
            return player
        }
        return (playback, players)
    }

    static func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    @Test func playingReadsNothingFromThePlayerUntilAsked() async throws {
        let (playback, players) = Self.playback()
        try playback.toggle(take: UUID()) { Data() }
        await Self.settle()
        let player = try #require(players.made.first)
        #expect(playback.isPlaying)
        #expect(player.timeReads == 0, "read the player's time \(player.timeReads) times")
    }

    @Test func elapsedFollowsThePlayerWhilePlayingAndHoldsWhilePaused() throws {
        let (playback, players) = Self.playback()
        let take = UUID()
        try playback.toggle(take: take) { Data() }
        let player = try #require(players.made.first)
        player.currentTime = 1.5
        #expect(playback.elapsed == 1.5)
        #expect(playback.progress == 1.5 / 4)
        try playback.toggle(take: take) { Data() }
        #expect(!playback.isPlaying)
        #expect(playback.elapsed == 1.5)
        playback.seek(to: 0.5)
        #expect(playback.elapsed == 2)
    }

    @Test func reachingTheEndStopsAndRewinds() throws {
        let (playback, players) = Self.playback()
        let take = UUID()
        try playback.toggle(take: take) { Data() }
        let player = try #require(players.made.first)
        player.currentTime = 3
        player.reachEnd()
        #expect(!playback.isPlaying)
        #expect(playback.elapsed == 0)
        #expect(playback.takeID == take)
        try playback.toggle(take: take) { Data() }
        #expect(playback.isPlaying)
    }

    @Test func anEarlierTakeEndingLeavesTheNewOnePlaying() throws {
        let (playback, players) = Self.playback()
        try playback.toggle(take: UUID()) { Data() }
        let next = UUID()
        try playback.toggle(take: next) { Data() }
        try #require(players.made.count == 2)
        players.made[0].reachEnd()
        #expect(playback.isPlaying)
        #expect(playback.takeID == next)
    }

    final class Released {
        weak var player: FakePlayer?
    }

    static func watched(_ released: Released) -> AudioPlayback {
        AudioPlayback { _, finished in
            let player = FakePlayer(duration: 4, finished: finished)
            released.player = player
            return player
        }
    }

    @Test func aStoppedPlayerIsReleased() throws {
        let released = Released()
        let playback = Self.watched(released)
        try playback.toggle(take: UUID()) { Data() }
        #expect(released.player != nil)
        playback.stop()
        #expect(released.player == nil, "the stopped player is still alive")
    }

    @Test func switchingTakesReleasesTheEarlierPlayer() throws {
        let first = Released()
        let playback = Self.watched(first)
        try playback.toggle(take: UUID()) { Data() }
        let earlier = Released()
        earlier.player = first.player
        try playback.toggle(take: UUID()) { Data() }
        #expect(earlier.player == nil, "the earlier take's player is still alive")
        #expect(first.player != nil)
    }

    @Test func releasingThePlaybackReleasesItsPlayer() throws {
        let released = Released()
        var playback: AudioPlayback? = Self.watched(released)
        try playback?.toggle(take: UUID()) { Data() }
        #expect(released.player != nil)
        playback = nil
        #expect(released.player == nil, "the player outlived its playback")
    }

    @Test func aRefusedStartStaysStopped() throws {
        let players = Players()
        let playback = AudioPlayback { _, finished in
            let player = FakePlayer(duration: 4, finished: finished)
            player.refusesPlay = true
            players.made.append(player)
            return player
        }
        let take = UUID()
        try playback.toggle(take: take) { Data() }
        #expect(!playback.isPlaying, "shows Pause though the player refused to start")
        let player = try #require(players.made.first)
        player.refusesPlay = false
        try playback.toggle(take: take) { Data() }
        #expect(playback.isPlaying)
    }
}
