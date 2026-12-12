import SwiftUI
import Testing
import ViewInspector

@testable import Awaaz

extension OffscreenUI {
    @MainActor
    @Suite("Playback motion")
    struct PlaybackMotion {
        final class ClockPlayer: Player {
            let duration: TimeInterval
            private(set) var isPlaying = false
            private(set) var timeReads = 0
            private var base: TimeInterval = 0
            private var playedFrom: ContinuousClock.Instant?
            private let finished: () -> Void

            init(duration: TimeInterval, finished: @escaping () -> Void) {
                self.duration = duration
                self.finished = finished
            }

            var currentTime: TimeInterval {
                get {
                    timeReads += 1
                    guard let playedFrom else { return base }
                    return min(base + (ContinuousClock.now - playedFrom) / .seconds(1), duration)
                }
                set {
                    base = newValue
                    playedFrom = isPlaying ? .now : nil
                }
            }

            func play() {
                isPlaying = true
                playedFrom = .now
            }

            func pause() {
                base = currentTime
                isPlaying = false
                playedFrom = nil
            }

            func stop() { pause() }

            func reachEnd() {
                pause()
                base = 0
                finished()
            }

            func cutOff() { pause() }
        }

        final class Players {
            var made: [ClockPlayer] = []
        }

        static func detail(_ world: UIWorld, playback: AudioPlayback) throws -> some View {
            let row = try #require(world.take(6))
            return world.environment(
                HistoryDetailView(row: row, model: world.appState.history, playback: playback)
                    .padding(20))
        }

        static func playback(duration: TimeInterval = 15) -> (AudioPlayback, Players) {
            let players = Players()
            let playback = AudioPlayback { _, finished in
                let player = ClockPlayer(duration: duration, finished: finished)
                players.made.append(player)
                return player
            }
            return (playback, players)
        }

        static func schedules(_ view: some View) throws -> [AnimationTimelineSchedule] {
            try view.inspect().findAll(ViewType.TimelineView.self).map {
                try #require(
                    Mirror(reflecting: $0).descendant("content", "view", "schedule")
                        as? AnimationTimelineSchedule)
            }
        }

        static func ticks(_ schedule: AnimationTimelineSchedule) -> Int {
            schedule.entries(from: .now, mode: .normal).prefix(10).reduce(0) { count, _ in count + 1
            }
        }

        static func changed(_ a: CGImage, _ b: CGImage) -> Int {
            Sheet.difference(Sheet.Pixels(a), Sheet.Pixels(b)).changed
        }

        @Test func theTimelinesTickOnlyWhilePlaying() async throws {
            try await UIWorld.run { world in
                let (playback, players) = Self.playback()
                let take = try #require(world.take(6)).id
                @MainActor func ticks() throws -> [Int] {
                    try Self.schedules(Self.detail(world, playback: playback)).map {
                        Self.ticks($0)
                    }
                }
                let stopped = try ticks()
                #expect(stopped == [0, 0], "stopped")
                try playback.toggle(take: take) { Data() }
                let playing = try ticks()
                #expect(playing == [10, 10], "playing")
                try playback.toggle(take: take) { Data() }
                let paused = try ticks()
                #expect(paused == [0, 0], "paused")
                try playback.toggle(take: take) { Data() }
                try #require(players.made.first).reachEnd()
                let ended = try ticks()
                #expect(ended == [0, 0], "reached the end")
            }
        }

        @Test func aPausedTakeReadsAndDrawsNothingNew() async throws {
            try await UIWorld.run { world in
                let (playback, players) = Self.playback()
                let take = try #require(world.take(6)).id
                try playback.toggle(take: take) { Data() }
                try playback.toggle(take: take) { Data() }
                let player = try #require(players.made.first)
                #expect(!playback.isPlaying)
                var readsAtStart = 0
                let frames = Offscreen.frames(
                    of: try Self.detail(world, playback: playback), size: .width(620),
                    appearance: .dark, change: { readsAtStart = player.timeReads },
                    every: .milliseconds(50), for: .milliseconds(600))
                try Offscreen.writeStrip(frames, named: "takes-playhead-paused")

                // ADR 0013 D428
                let covered = try #require(frames.last).elapsed
                #expect(
                    frames.count >= 2 && covered >= .milliseconds(600),
                    "the strip ends at \(covered)")
                #expect(
                    player.timeReads == readsAtStart,
                    "read the player \(player.timeReads - readsAtStart) times while paused")
                let first = try #require(frames.first?.image)
                for frame in frames.dropFirst() {
                    #expect(Self.changed(first, frame.image) == 0, "a paused frame changed")
                }
            }
        }

        @Test func thePlayheadMovesWhilePlaying() async throws {
            try await UIWorld.run { world in
                let (playback, players) = Self.playback()
                let take = try #require(world.take(6)).id
                let frames = Offscreen.frames(
                    of: try Self.detail(world, playback: playback), size: .width(620),
                    appearance: .dark, change: { try? playback.toggle(take: take) { Data() } },
                    every: .milliseconds(100), for: .milliseconds(1000))
                try Offscreen.writeStrip(frames, named: "takes-playhead-playing")

                let player = try #require(players.made.first)
                #expect(player.timeReads >= frames.count / 2, "read \(player.timeReads) times")
                let images = frames.map(\.image)
                let moved = zip(images.dropFirst(), images.dropFirst(2)).filter {
                    Self.changed($0, $1) > 0
                }
                #expect(moved.count >= images.count / 2, "moved in \(moved.count) frames")
            }
        }

        @Test func aCutOffTakeStopsTheTimeline() async throws {
            try await UIWorld.run { world in
                let (playback, players) = Self.playback()
                let take = try #require(world.take(6)).id
                try playback.toggle(take: take) { Data() }
                let player = try #require(players.made.first)
                let frames = Offscreen.frames(
                    of: try Self.detail(world, playback: playback), size: .width(620),
                    appearance: .dark, change: { player.cutOff() },
                    every: .milliseconds(50), for: .milliseconds(400))

                // ADR 0013 D428
                let covered = try #require(frames.last).elapsed
                #expect(
                    frames.count >= 2 && covered >= .milliseconds(400),
                    "the strip ends at \(covered)")
                #expect(!playback.isPlaying, "still playing after the player stopped")
                #expect(playback.takeID == take)
                let ticks = try Self.schedules(Self.detail(world, playback: playback)).map {
                    Self.ticks($0)
                }
                #expect(ticks == [0, 0], "cut off")
            }
        }
    }
}
