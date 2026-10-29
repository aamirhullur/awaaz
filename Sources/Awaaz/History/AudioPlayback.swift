import AVFAudio
import Foundation
import Observation

/// Plays one take's decrypted audio straight from memory, so nothing lands on disk.
@Observable
final class AudioPlayback {
    /// The take that is loaded, playing or paused.
    private(set) var takeID: UUID?
    private(set) var isPlaying = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    /// How often the elapsed time is read while playing.
    private static let tick: Duration = .milliseconds(100)

    /// Position in 0...1.
    var progress: Double {
        duration > 0 ? elapsed / duration : 0
    }

    /// Plays the take, or pauses and resumes it when it is the one loaded.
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
        let player = try AVAudioPlayer(data: try audio())
        player.prepareToPlay()
        self.player = player
        takeID = id
        duration = player.duration
        elapsed = 0
        resume()
    }

    func seek(to fraction: Double) {
        guard let player else { return }
        player.currentTime = fraction * player.duration
        elapsed = player.currentTime
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        player?.stop()
        player = nil
        takeID = nil
        isPlaying = false
        elapsed = 0
        duration = 0
    }

    private func pause() {
        ticker?.cancel()
        ticker = nil
        player?.pause()
        isPlaying = false
    }

    private func resume() {
        guard let player else { return }
        player.play()
        isPlaying = true
        ticker?.cancel()
        ticker = Task {
            while !Task.isCancelled, let player = self.player, player.isPlaying {
                elapsed = player.currentTime
                try? await Task.sleep(for: Self.tick)
            }
            guard !Task.isCancelled else { return }
            isPlaying = false
            elapsed = 0
        }
    }
}
