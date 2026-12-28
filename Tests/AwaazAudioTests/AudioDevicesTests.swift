import AwaazTestSupport
import CoreAudio
import Dispatch
import Synchronization
import Testing

@testable import AwaazAudio

@Suite struct AudioDevicesTests {
    private let devices = [
        AudioDevice(id: 1, uid: "builtin", name: "MacBook Air Microphone", isDefault: false),
        AudioDevice(id: 2, uid: "usb-1", name: "Studio Microphone", isDefault: true),
        AudioDevice(id: 3, uid: "teams", name: "Microsoft Teams Audio", isDefault: false),
    ]

    @Test func uidInPriorityWins() {
        #expect(AudioDevices.pick(priority: ["teams", "usb-1"], from: devices) == devices[2])
    }

    @Test func nameInPriorityWins() {
        #expect(AudioDevices.pick(priority: ["Studio Microphone"], from: devices) == devices[1])
    }

    @Test func priorityOrderBeatsListOrder() {
        #expect(
            AudioDevices.pick(priority: ["missing", "usb-1", "builtin"], from: devices)
                == devices[1])
    }

    @Test func fallsBackToTheDefault() {
        #expect(AudioDevices.pick(priority: ["missing"], from: devices) == devices[1])
        #expect(AudioDevices.pick(priority: [], from: devices) == devices[1])
    }

    @Test func fallsBackToTheFirstWithoutADefault() {
        let noDefault = devices.map {
            AudioDevice(id: $0.id, uid: $0.uid, name: $0.name, isDefault: false)
        }
        #expect(AudioDevices.pick(priority: [], from: noDefault) == noDefault[0])
    }

    @Test func nothingToPickFrom() {
        #expect(AudioDevices.pick(priority: ["builtin"], from: []) == nil)
    }

    private let headset = [
        AudioDevice(
            id: 1, uid: "builtin", name: "MacBook Air Microphone", isDefault: false,
            transport: .builtIn),
        AudioDevice(
            id: 4, uid: "airpods", name: "AirPods", isDefault: true, transport: .bluetooth),
    ]

    @Test func aBluetoothDefaultGivesWayToTheMacsMicrophone() {
        #expect(AudioDevices.pick(priority: [], from: headset) == headset[0])
    }

    @Test func aBluetoothDefaultIsTheMicrophoneWithTheLidClosed() {
        #expect(AudioDevices.pick(priority: [], from: headset, lidClosed: true) == headset[1])
    }

    @Test func aHeadsetChosenByNameIsUsed() {
        #expect(AudioDevices.pick(priority: ["airpods"], from: headset) == headset[1])
    }

    @Test func aBluetoothDefaultWithoutABuiltInMicrophoneIsUsed() {
        #expect(AudioDevices.pick(priority: [], from: [headset[1]]) == headset[1])
    }

    private let many = [
        AudioDevice(
            id: 5, uid: "loop", name: "Loopback", isDefault: false, transport: .virtual),
        AudioDevice(
            id: 2, uid: "usb-1", name: "Studio Microphone", isDefault: true, transport: .usb),
        AudioDevice(
            id: 6, uid: "usb-2", name: "Travel Microphone", isDefault: false, transport: .usb),
        AudioDevice(
            id: 1, uid: "builtin", name: "MacBook Air Microphone", isDefault: false,
            transport: .builtIn),
    ]

    private func next(
        _ priority: [String], without left: Set<String>, lidClosed: Bool = false
    ) -> String? {
        AudioDevices.next(priority: priority, without: left, from: many, lidClosed: lidClosed)?.uid
    }

    // ADR 0003 D230
    @Test func theNextMicrophoneFollowsThePriorityWithoutTheLostOne() {
        #expect(next(["usb-1", "usb-2"], without: ["usb-1"]) == "usb-2")
        #expect(next(["usb-1", "usb-2"], without: ["usb-1", "usb-2"]) == "builtin")
        #expect(next(["usb-2"], without: ["usb-2"]) == "usb-1")
    }

    // ADR 0003 D230
    @Test func theMacsMicrophoneIsNextWhileTheDefaultIsStillTheLostOne() {
        #expect(next([], without: ["usb-1"]) == "builtin")
        #expect(next([], without: ["usb-1"], lidClosed: true) == "usb-2")
    }

    // ADR 0003 D230
    @Test func aVirtualInputIsNextOnlyWhenChosen() {
        #expect(next([], without: ["usb-1", "usb-2", "builtin"]) == nil)
        #expect(next(["loop"], without: ["usb-1"]) == "loop")
        #expect(next(["Loopback"], without: ["usb-1"]) == "loop")
    }

    @Test func aBluetoothTakeIsBridgedByTheBuiltInMicrophone() {
        #expect(AudioDevices.bridge(for: headset[1], from: headset, lidClosed: false) == headset[0])
    }

    @Test func aClosedLidHasNoBridge() {
        #expect(AudioDevices.bridge(for: headset[1], from: headset, lidClosed: true) == nil)
    }

    @Test func onlyBluetoothIsBridged() {
        #expect(AudioDevices.bridge(for: headset[0], from: headset, lidClosed: false) == nil)
        #expect(AudioDevices.bridge(for: headset[1], from: [headset[1]], lidClosed: false) == nil)
    }

    @Test func halInputsAreWellFormed() {
        let inputs = AudioDevices.inputs()
        for device in inputs {
            #expect(!device.uid.isEmpty)
            #expect(!device.name.isEmpty)
            #expect(device.id != 0)
        }
        #expect(inputs.filter(\.isDefault).count <= 1)
        #expect(Set(inputs.map(\.uid)).count == inputs.count)
    }

    @Test func theInitialSnapshotRunsOnTheListenerQueue() async throws {
        let queue = DispatchQueue(label: "test.audio.devices")
        let reads = Mutex(0)
        let inputs = devices
        queue.suspend()
        let stream = AudioDevices.changes(
            on: queue,
            read: {
                reads.withLock { $0 += 1 }
                return inputs
            },
            observe: { _, _ in {} })

        #expect(reads.withLock { $0 } == 0)
        queue.resume()

        let first = Mutex<[AudioDevice]?>(nil)
        let watching = Task {
            var iterator = stream.makeAsyncIterator()
            let snapshot = await iterator.next()
            first.withLock { $0 = snapshot }
        }
        defer { watching.cancel() }
        try #require(await eventually { first.withLock { $0 != nil } })
        #expect(first.withLock { $0 } == inputs)
    }

    @Test(
        "the HAL transport type folds into the kinds the app names",
        arguments: [
            (kAudioDeviceTransportTypeBuiltIn, AudioDevice.Transport.builtIn),
            (kAudioDeviceTransportTypeUSB, .usb),
            (kAudioDeviceTransportTypeBluetoothLE, .bluetooth),
            (kAudioDeviceTransportTypeContinuityCaptureWireless, .continuity),
            (kAudioDeviceTransportTypeAggregate, .virtual),
            (kAudioDeviceTransportTypeHDMI, .other),
            (0, .other),
        ])
    func transportKinds(type: UInt32, expected: AudioDevice.Transport) {
        #expect(AudioDevices.transport(type) == expected)
    }
}
