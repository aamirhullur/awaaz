import AwaazCore
import Foundation
import GRDB
import Testing

@testable import AwaazStore

// ADR 0007 D114
@Suite struct VoiceprintStoreTests {
    private func withStore(_ body: (TakeStore) throws -> Void) throws {
        try withTemporaryDirectory { directory in
            try body(TakeStore(directory: directory, custody: InMemoryKeyCustody()))
        }
    }

    private func meeting(
        in store: TakeStore, at minutes: Double = 0, _ speakers: [MeetingSpeakerRecord]
    ) throws -> UUID {
        let record = MeetingRecord(
            startedAt: MeetingStoreTests.day.addingTimeInterval(minutes * 60), title: nil,
            appBundleID: "com.example.browser", appName: "Example Browser", state: .ready,
            locale: "en-US")
        try store.createMeeting(record, speakers: speakers)
        return record.id
    }

    @Test func aSpeakersVoiceReadsBackToTheBitAndAnOlderSpeakerHasNone() throws {
        try withStore { store in
            let voice: [Float] = [0.25, -1.5, .leastNonzeroMagnitude, 3e30]
            let id = try meeting(
                in: store,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Tamsin", nameSource: .meet, voice: voice, speech: 42),
                    MeetingSpeakerRecord(label: 2),
                ])
            let speakers = try #require(try store.meeting(id: id)).speakers
            #expect(speakers.map(\.voice) == [voice, nil])
            #expect(speakers.map(\.speech) == [42, nil])
        }
    }

    @Test func aVoiceprintIsTheVoicesNamedByMeetOrThePersonAveragedBySpeech() throws {
        try withStore { store in
            _ = try meeting(
                in: store,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Tamsin", nameSource: .meet, voice: [2, 0], speech: 30),
                    MeetingSpeakerRecord(
                        label: 2, name: "Odile", nameSource: .person, voice: [0, 1], speech: 40),
                    MeetingSpeakerRecord(
                        label: 3, name: "Bram", nameSource: .voiceprint, voice: [1, 1], speech: 90),
                    MeetingSpeakerRecord(label: 4, voice: [1, 0], speech: 90),
                ])
            _ = try meeting(
                in: store, at: 60,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Tamsin", nameSource: .meet, voice: [0, 3], speech: 30)
                ])
            let prints = try store.voiceprints()
            #expect(
                prints.map(\.name) == ["Odile", "Tamsin"], "a voiceprint's own match never teaches")
            #expect(prints.map(\.speech) == [40, 60])
            let tamsin = try #require(prints.last).embedding
            #expect(
                abs(tamsin[0] - tamsin[1]) < 1e-6, "two meetings of equal speech weigh the same")
            #expect(abs(tamsin[0] * tamsin[0] + tamsin[1] * tamsin[1] - 1) < 1e-5)
        }
    }

    @Test func aNameThePersonGaveIsLearnedFromTheirVoicesAloneOnceTheyAreEnough() throws {
        try withStore { store in
            _ = try meeting(
                in: store,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Wren", nameSource: .person, voice: [1, 0], speech: 20),
                    MeetingSpeakerRecord(
                        label: 2, name: "Wren", nameSource: .meet, voice: [0, 1], speech: 20),
                ])
            let early = try #require(try store.voiceprints().first)
            #expect(early.speech == 40, "under 30 s of their own, Meet's voices count too")
            _ = try meeting(
                in: store, at: 60,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Wren", nameSource: .person, voice: [1, 0], speech: 15),
                    MeetingSpeakerRecord(
                        label: 2, name: "Wren", nameSource: .meet, voice: [0, 1], speech: 200),
                ])
            let wren = try #require(try store.voiceprints().first)
            #expect(wren.speech == 35, "a Meet name cannot blend into a voice the person named")
            #expect(wren.embedding == [1, 0])
        }
    }

    // ADR 0011 D398
    @Test func aNameTakenFromAnOfferTeachesAsATypedOneDoes() throws {
        try withStore { store in
            let id = try meeting(
                in: store,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Wren", nameSource: .accepted, voice: [1, 0], speech: 20),
                    MeetingSpeakerRecord(
                        label: 2, name: "Wren", nameSource: .person, voice: [1, 0], speech: 15),
                    MeetingSpeakerRecord(
                        label: 3, name: "Wren", nameSource: .meet, voice: [0, 1], speech: 200),
                ])
            #expect(try store.meeting(id: id)?.speakers.first?.nameSource == .accepted)
            let wren = try #require(try store.voiceprints().first)
            #expect(wren.speech == 35, "a taken offer is the person's own, so Meet cannot blend in")
            #expect(wren.embedding == [1, 0])
        }
    }

    @Test func aNameWithTooLittleSpeechHasNoVoiceprint() throws {
        try withStore { store in
            _ = try meeting(
                in: store,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Juno", nameSource: .meet, voice: [1, 0], speech: 29)
                ])
            #expect(try store.voiceprints().isEmpty)
        }
    }

    @Test func renamingAVoiceTeachesItsNewNameAndUndoingTakesItBack() throws {
        try withStore { store in
            let speaker = MeetingSpeakerRecord(label: 1, voice: [1, 0], speech: 45)
            let id = try meeting(in: store, [speaker])
            #expect(try store.voiceprints().isEmpty)
            try store.renameSpeaker(id: speaker.id, to: "Wren")
            #expect(try store.voiceprints().map(\.name) == ["Wren"])
            try store.replaceSpeakers(of: id, with: [speaker], lines: [:])
            #expect(try store.voiceprints().isEmpty)
        }
    }

    @Test func deletingTheMeetingForgetsWhatItTaught() throws {
        try withStore { store in
            let id = try meeting(
                in: store,
                [
                    MeetingSpeakerRecord(
                        label: 1, name: "Bram", nameSource: .meet, voice: [1, 0], speech: 60)
                ])
            #expect(try store.voiceprints().map(\.name) == ["Bram"])
            let stored = try #require(try store.storedMeeting(id: id))
            try store.deleteMeeting(id: id)
            #expect(try store.voiceprints().isEmpty)
            try store.restore(stored)
            #expect(try store.voiceprints().map(\.name) == ["Bram"], "undo brings it back")
        }
    }

    @Test func theExportLeavesVoicesOut() throws {
        let speaker = MeetingSpeakerRecord(
            label: 1, name: "Bram", nameSource: .meet, voice: [0.5, 0.25], speech: 60)
        let json = String(decoding: try Exporter.encoder.encode(speaker), as: UTF8.self)
        #expect(!json.contains("voice\""))
        #expect(!json.contains("speech"))
        #expect(!json.contains("0.25"))
        let back = try Exporter.decoder.decode(MeetingSpeakerRecord.self, from: Data(json.utf8))
        #expect(back.name == "Bram" && back.voice == nil && back.speech == nil)
    }
}
