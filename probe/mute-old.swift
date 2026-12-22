import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
let hold = Double(CommandLine.arguments[1])!
let muter = OtherAudioMuter()
print("press \(Date().timeIntervalSince1970)")
let route = muter.muteIfAudible(sparing: []) as Bool?
print(
    "route \(String(describing: route)) in \(OtherAudioMuter.processes().map { "\($0.pid) \($0.bundleID) app=\($0.app) playing=\($0.isPlaying) mic=\($0.isRecording)" })"
)
Thread.sleep(forTimeInterval: hold)
print("release \(Date().timeIntervalSince1970)")
if route == true { muter.unmute() }
Thread.sleep(forTimeInterval: 1.5)
