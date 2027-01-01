import CoreAudio
import Foundation

enum AudioProperty {
    typealias Listener =
        @Sendable @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void

    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T>(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID, initial: T,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> T? {
        var address = address(selector, scope: scope)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    static func number(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> UInt32? {
        value(selector, of: object, initial: 0, scope: scope)
    }

    static func isSet(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> Bool {
        number(selector, of: object).map { $0 != 0 } ?? false
    }

    static func string(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID
    ) -> String? {
        let none: Unmanaged<CFString>? = nil
        guard let read = value(selector, of: object, initial: none), let text = read else {
            return nil
        }
        // ADR 0003 D21
        return text.takeRetainedValue() as String
    }

    static func objects(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID] {
        var address = address(selector, scope: scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else {
            return []
        }
        var objects = [AudioObjectID](
            repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &objects) == noErr
        else { return [] }
        return objects
    }

    static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        number(selector, of: system).flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
    }

    static func outputFormat(
        _ selector: AudioObjectPropertySelector, of device: AudioObjectID
    ) -> AudioStreamBasicDescription? {
        objects(kAudioDevicePropertyStreams, of: device, scope: kAudioObjectPropertyScopeOutput)
            .first.flatMap { value(selector, of: $0, initial: AudioStreamBasicDescription()) }
    }

    static func listen(
        to address: AudioObjectPropertyAddress, of object: AudioObjectID,
        on queue: DispatchQueue, _ listener: @escaping Listener
    ) -> OSStatus {
        var address = address
        return AudioObjectAddPropertyListenerBlock(object, &address, queue, listener)
    }

    static func unlisten(
        to address: AudioObjectPropertyAddress, of object: AudioObjectID,
        on queue: DispatchQueue, _ listener: @escaping Listener
    ) {
        var address = address
        AudioObjectRemovePropertyListenerBlock(object, &address, queue, listener)
    }

    static func describe(_ status: OSStatus) -> String {
        guard status != noErr else { return "0 (no error)" }
        return "\(status)" + (letters(UInt32(bitPattern: status)).map { " \($0)" } ?? "")
    }

    static func code(_ value: UInt32) -> String { letters(value) ?? "\(value)" }

    private static func letters(_ value: UInt32) -> String? {
        let bytes = withUnsafeBytes(of: value.bigEndian) { Array($0) }
        guard bytes.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return "'\(String(decoding: bytes, as: UTF8.self))'"
    }
}
