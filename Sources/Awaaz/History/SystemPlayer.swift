import AVFAudio
import Foundation

final class SystemPlayer: NSObject, Player, AVAudioPlayerDelegate {
    private let player: AVAudioPlayer
    private let finished: () -> Void

    init(data: Data, finished: @escaping () -> Void) throws {
        player = try AVAudioPlayer(data: data)
        self.finished = finished
        super.init()
        player.delegate = self
        player.prepareToPlay()
    }

    var currentTime: TimeInterval {
        get { player.currentTime }
        set { player.currentTime = newValue }
    }

    var duration: TimeInterval { player.duration }
    var isPlaying: Bool { player.isPlaying }

    func play() { player.play() }
    func pause() { player.pause() }
    func stop() { player.stop() }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in finished() }
    }
}
