import CoreAudio
import Foundation

func ids() -> [AudioObjectID] {
    var a = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: 0)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size)
    var out = [AudioObjectID](repeating: 0, count: Int(size) / 4)
    AudioObjectGetPropertyData(system, &a, 0, nil, &size, &out)
    return out
}
func text(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> String {
    var a = AudioObjectPropertyAddress(
        mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var v: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr, let v else { return "?" }
    return v.takeRetainedValue() as String
}
func number(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 {
    var a = AudioObjectPropertyAddress(
        mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var v: UInt32 = 0
    var size: UInt32 = 4
    AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v)
    return v
}
setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if args.count < 4 {
    let out = number(1, kAudioHardwarePropertyDefaultOutputDevice)
    let input = number(1, kAudioHardwarePropertyDefaultInputDevice)
    for id in ids() {
        let t = number(id, kAudioDevicePropertyTransportType).bigEndian
        let code = withUnsafeBytes(of: t) { String(decoding: $0, as: UTF8.self) }
        print(
            id, text(id, kAudioObjectPropertyName), text(id, kAudioDevicePropertyDeviceUID), code,
            id == out ? "DEFAULT OUTPUT" : "", id == input ? "DEFAULT INPUT" : "")
    }
    exit(0)
}
guard let device = ids().first(where: { text($0, kAudioObjectPropertyName) == args[1] }) else {
    print("no device \(args[1])")
    exit(1)
}
FileManager.default.createFile(atPath: args[3], contents: nil)
let file = FileHandle(forWritingAtPath: args[3])!
let queue = DispatchQueue(label: "rec")
var first = true
var proc: AudioDeviceIOProcID?
var made = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, inputTime, _, _ in
    let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    guard let b = list.first, let data = b.mData else { return }
    if first {
        first = false
        let ago =
            Double(
                AudioConvertHostTimeToNanos(AudioGetCurrentHostTime() - inputTime.pointee.mHostTime)
            ) / 1e9
        print("start \(Date().timeIntervalSince1970 - ago) channels \(b.mNumberChannels)")
    }
    let n = Int(b.mNumberChannels)
    let count = Int(b.mDataByteSize) / 4 / n
    let p = data.assumingMemoryBound(to: Float.self)
    var mono = [Float](repeating: 0, count: count)
    for i in 0..<count { mono[i] = p[i * n] }
    file.write(mono.withUnsafeBytes { Data($0) })
}
made = AudioDeviceStart(device, proc)
var rateAddress = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal,
    mElement: 0)
var rate = 0.0
var rateSize: UInt32 = 8
AudioObjectGetPropertyData(device, &rateAddress, 0, nil, &rateSize, &rate)
print("status \(made) rate \(rate)")
Thread.sleep(forTimeInterval: Double(args[2])!)
AudioDeviceStop(device, proc!)
queue.sync {}
