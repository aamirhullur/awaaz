import Foundation
import Observation

// ADR 0007 D13
@Observable
final class AudioPlayback {
    typealias Factory = (_ audio: Data, _ finished: @escaping () -> Void) throws -> any Player

    private(set) var takeID: UUID?
    private(set) var isPlaying = false
    private(set) var duration: TimeInterval = 0
    private var position: TimeInterval = 0
    @ObservationIgnored private var player: (any Player)?
    @ObservationIgnored private let makePlayer: Factory

    init(makePlayer: @escaping Factory = { try SystemPlayer(data: $0, finished: $1) }) {
        self.makePlayer = makePlayer
    }

    var elapsed: TimeInterval {
        guard isPlaying, let player else { return position }
        return player.currentTime
    }

    var progress: Double {
        duration > 0 ? elapsed / duration : 0
    }

    func toggle(take id: UUID, audio: () throws -> Data) throws {
        if takeID == id, let player {
            if player.isPlaying {
                pause()
            } else {
                resume()
            }
            return
        }
        try play(take: id, audio: audio)
    }

    private func play(take id: UUID, audio: () throws -> Data) throws {
        stop()
        weak var made: (any Player)?
        let player = try makePlayer(try audio()) { [weak self] in
            guard let self, let made, made === self.player else { return }
            finished()
        }
        made = player
        self.player = player
        takeID = id
        duration = player.duration
        position = 0
        resume()
    }

    func seek(to fraction: Double) {
        guard let player else { return }
        player.currentTime = fraction * player.duration
        position = player.currentTime
    }

    func stop() {
        player?.stop()
        player = nil
        takeID = nil
        isPlaying = false
        position = 0
        duration = 0
    }

    private func pause() {
        guard let player else { return }
        player.pause()
        position = player.currentTime
        isPlaying = false
    }

    private func resume() {
        guard let player else { return }
        player.play()
        isPlaying = player.isPlaying
    }

    func reconcile() {
        guard isPlaying, let player, !player.isPlaying else { return }
        position = player.currentTime
        isPlaying = false
    }

    private func finished() {
        isPlaying = false
        position = 0
    }
}
