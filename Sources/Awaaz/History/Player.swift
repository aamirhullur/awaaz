import Foundation

protocol Player: AnyObject {
    var currentTime: TimeInterval { get set }
    var duration: TimeInterval { get }
    var isPlaying: Bool { get }
    func play()
    func pause()
    func stop()
}
