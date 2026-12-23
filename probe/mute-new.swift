import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let hold = Double(CommandLine.arguments[1])!
let calls = Set(CommandLine.arguments.dropFirst(2))
let muter = OtherAudioMuter()
if let many = CommandLine.arguments.firstIndex(of: "--many") {
    var order: [Bool] = []
    for _ in 0..<Int(CommandLine.arguments[many + 1])! {
        order += Bool.random() ? [true, false] : [false, true]
    }
    for mutes in order {
        Thread.sleep(forTimeInterval: 3.5)
        print("press \(mutes ? "mute" : "none") \(Date().timeIntervalSince1970)")
        let muted = mutes ? muter.muteIfAudible(sparing: [], calls: []) : nil
        Thread.sleep(forTimeInterval: hold)
        print("release \(mutes ? "mute" : "none") \(Date().timeIntervalSince1970) \(muted != nil)")
        if muted != nil { muter.unmute() }
    }
    Thread.sleep(forTimeInterval: 3.5)
    exit(0)
}
print("press \(Date().timeIntervalSince1970)")
let route = muter.muteIfAudible(sparing: [], calls: calls)
print(
    "route \(String(describing: route)) in \(OtherAudioMuter.processes().map { "\($0.pid) \($0.bundleID) app=\($0.app) playing=\($0.isPlaying) mic=\($0.isRecording)" })"
)
Thread.sleep(forTimeInterval: hold)
print("release \(Date().timeIntervalSince1970)")
if route != nil { muter.unmute() }
Thread.sleep(forTimeInterval: 1.5)
