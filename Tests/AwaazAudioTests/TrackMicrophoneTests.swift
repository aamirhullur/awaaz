import AVFoundation
import AwaazTestSupport
import CoreAudio
import Synchronization
import Testing

@testable import AwaazAudio

final class Room: Sendable {
    let sources = OpenedSources()
    private let reports: SourceReports<[AudioDevice]>
    private let lid: Atomic<Bool>

    init(_ devices: [AudioDevice], lidClosed: Bool = false) {
        reports = SourceReports(devices)
        lid = Atomic(lidClosed)
    }

    func change(to devices: [AudioDevice]) {
        reports.change(to: devices)
    }

    func track(
        priority: [String] = [], authorization: AVAuthorizationStatus = .authorized
    ) -> TrackMicrophone {
        TrackMicrophone(
            priority: priority, devices: reports.changes,
            lidClosed: { [self] in lid.load(ordering: .relaxed) },
            authorization: { authorization },
            open: { [sources] id throws(CaptureError) in try sources.open(String(id)) })
    }
}

@Suite struct TrackMicrophoneTests {
    static let builtIn = AudioDevice(
        id: 3, uid: "builtin", name: "MacBook Air Microphone", isDefault: true,
        transport: .builtIn)
    static let usb = AudioDevice(
        id: 5, uid: "usb", name: "Yeti", isDefault: false, transport: .usb)
    static let airPods = AudioDevice(
        id: 7, uid: "airpods", name: "AirPods", isDefault: false, transport: .bluetooth)

    static func defaulting(_ device: AudioDevice) -> AudioDevice {
        AudioDevice(
            id: device.id, uid: device.uid, name: device.name, isDefault: true,
            transport: device.transport)
    }

    static func notDefault(_ device: AudioDevice) -> AudioDevice {
        AudioDevice(
            id: device.id, uid: device.uid, name: device.name, isDefault: false,
            transport: device.transport)
    }

    // ADR 0003 D191
    @Test func theTrackOpensTheDefaultInput() async throws {
        let room = Room([Self.builtIn, Self.usb])
        let track = room.track()
        _ = try await track.start()
        #expect(room.sources.latest("3")?.isRunning == true)
        #expect(room.sources.count == 1)
        await track.stop()
        #expect(room.sources.latest("3")?.isRunning == false)
    }

    @Test func theTrackOpensFromTheFirstWatchedDeviceList() async throws {
        let sources = OpenedSources()
        let (reports, report) = AsyncStream<[AudioDevice]>.makeStream()
        report.yield([Self.builtIn])
        let track = TrackMicrophone(
            priority: [], devices: { reports },
            lidClosed: { false }, authorization: { .authorized },
            open: { id throws(CaptureError) in try sources.open(String(id)) })

        _ = try await track.start()
        #expect(sources.log.all.first == "start 3")
        await track.stop()
    }

    @Test func aNewDefaultInputTakesTheTrackOver() async throws {
        let room = Room([Self.builtIn, Self.usb])
        let track = room.track()
        _ = try await track.start()
        room.change(to: [Self.notDefault(Self.builtIn), Self.defaulting(Self.usb)])
        try #require(await eventually { room.sources.latest("5")?.isRunning == true })
        let builtIn = try #require(room.sources.latest("3"))
        #expect(builtIn.stops == 0, "the Mac's microphone runs until the new one is heard")
        for buffer in buffers(from: 0, to: 0.1) { builtIn.deliver(buffer) }
        for buffer in buffers(from: 0, to: 0.1) {
            try #require(room.sources.latest("5")).deliver(buffer)
        }
        try #require(await eventually { builtIn.stops == 1 })
        await track.stop()
    }

    // ADR 0003 D192
    @Test(arguments: [(false, "3"), (true, "7")])
    func aBluetoothDefaultGivesWayToTheMacsMicrophoneWhileTheLidIsOpen(
        lidClosed: Bool, opened: String
    ) async throws {
        let room = Room(
            [Self.defaulting(Self.airPods), Self.notDefault(Self.builtIn)], lidClosed: lidClosed)
        let track = room.track()
        _ = try await track.start()
        #expect(room.sources.latest(opened)?.isRunning == true)
        #expect(room.sources.count == 1)
        await track.stop()
    }

    @Test func aMicrophoneInThePriorityListWins() async throws {
        let room = Room([Self.builtIn, Self.usb])
        let track = room.track(priority: ["Yeti"])
        _ = try await track.start()
        #expect(room.sources.latest("5")?.isRunning == true)
        await track.stop()
    }

    // ADR 0003 D185
    @Test func aMicrophoneThatChangesRateIsOpenedAgain() async throws {
        let room = Room([Self.defaulting(Self.airPods)], lidClosed: true)
        let track = room.track()
        _ = try await track.start()
        try #require(room.sources.latest("7")).end(.formatChanged)
        try #require(await eventually { room.sources.opened("7").count == 2 })
        try #require(await eventually { room.sources.latest("7")?.isRunning == true })
        #expect(room.sources.opened("7").first?.stops == 1)
        await track.stop()
    }

    @Test func aMicrophoneThatGoesAwayGivesWayToTheNextPick() async throws {
        let room = Room([Self.notDefault(Self.builtIn), Self.defaulting(Self.usb)])
        let track = room.track()
        _ = try await track.start()
        room.sources.refuse("5")
        try #require(room.sources.latest("5")).end(.gone)
        try #require(await eventually { room.sources.opened("5").count >= 2 })
        room.change(to: [Self.builtIn])
        try #require(await eventually { room.sources.latest("3")?.isRunning == true })
        #expect(room.sources.opened("5").first?.stops == 1)
        await track.stop()
    }

    @Test func aMissingInitialInputRefusesStart() async throws {
        let room = Room([])
        let track = room.track()
        await #expect(throws: CaptureError.engineFailed("no input device")) {
            try await track.start()
        }
        #expect(room.sources.count == 0)

        room.change(to: [Self.builtIn])
        _ = try await track.start()
        #expect(room.sources.latest("3")?.isRunning == true)
        await track.stop()
    }

    @Test func withoutTheGrantNothingOpens() async {
        let room = Room([Self.builtIn])
        let track = room.track(authorization: .denied)
        await #expect(throws: CaptureError.microphoneNotAuthorized(.denied)) {
            try await track.start()
        }
        #expect(room.sources.count == 0)
    }

    @Test func aSecondStartIsRefusedAndStopEndsTheStream() async throws {
        let room = Room([Self.builtIn])
        let track = room.track()
        let stream = try await track.start()
        await #expect(throws: CaptureError.alreadyRunning) { try await track.start() }
        await track.stop()
        _ = await gather(stream)
        let restarted = try await track.start()
        #expect(room.sources.opened("3").count == 2, "a stopped track starts again")
        await track.stop()
        _ = await gather(restarted)
    }

    @Test func aStartIsRefusedUntilThePreviousMicrophoneFinishesStopping() async throws {
        let room = Room([Self.builtIn])
        try await expectStartDuringTeardownRefused(room.track(), sources: room.sources, name: "3")
    }
}
