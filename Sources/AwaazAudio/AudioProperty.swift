import CoreAudio

enum AudioProperty {
    static func value<T>(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID, initial: T,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> T? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    static func streamFormat(
        _ selector: AudioObjectPropertySelector, of device: AudioObjectID
    ) -> AudioStreamBasicDescription? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
            size >= UInt32(MemoryLayout<AudioStreamID>.size)
        else { return nil }
        var streams = [AudioStreamID](
            repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr,
            let first = streams.first
        else { return nil }
        return value(selector, of: first, initial: AudioStreamBasicDescription())
    }

    static func describe(_ status: OSStatus) -> String {
        guard status != noErr else { return "0 (no error)" }
        let bytes = withUnsafeBytes(of: UInt32(bitPattern: status).bigEndian) { Array($0) }
        let printable = bytes.allSatisfy { (0x20...0x7E).contains($0) }
        return printable ? "\(status) '\(String(decoding: bytes, as: UTF8.self))'" : "\(status)"
    }

    static func code(_ value: UInt32) -> String {
        let bytes = withUnsafeBytes(of: value.bigEndian) { Array($0) }
        guard bytes.allSatisfy({ (0x20...0x7E).contains($0) }) else { return "\(value)" }
        return "'\(String(decoding: bytes, as: UTF8.self))'"
    }
}
