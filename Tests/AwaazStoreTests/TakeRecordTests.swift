import AwaazCore
import Foundation
import Testing

@testable import AwaazStore

@Suite struct TakeRecordTests {
    static let modes: [TakeMode] = [.dictate, .raw, .rewrite(selection: "make this shorter")]

    @Test(arguments: modes)
    func roundTripsThroughJSON(mode: TakeMode) throws {
        let record = TakeRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: 780_000_000.5),
            durationMs: 4200,
            rawText: "um hello there",
            finalText: "Hello there.",
            mode: mode,
            appBundleID: "com.apple.Notes",
            appName: "Notes",
            windowTitle: "Untitled",
            audioPath: "takes/x.m4a.enc",
            receipt: Receipt(
                appName: "Notes", bundleID: "com.apple.Notes", text: "Hello there.",
                insertedAt: Date(timeIntervalSinceReferenceDate: 780_000_004.25), anchorCaret: 12),
            levels: [42, 0, 255, 128]
        )
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(TakeRecord.self, from: data) == record)
    }

    @Test func encodesModeAsKindAndSelection() throws {
        let record = TakeRecord(
            startedAt: .now, durationMs: 1, rawText: "", finalText: "",
            mode: .rewrite(selection: "the old words"))
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record))
        let object = try #require(json as? [String: Any])
        let mode = try #require(object["mode"] as? [String: Any])
        #expect(mode["kind"] as? String == "rewrite")
        #expect(mode["selection"] as? String == "the old words")
        #expect(object["receipt"] == nil)
        #expect(object["appName"] == nil)
        #expect(object["levels"] == nil)
    }

    @Test func encodesLevelsAsBase64() throws {
        let record = TakeRecord(
            startedAt: .now, durationMs: 240, rawText: "", finalText: "", mode: .dictate,
            levels: [0, 127, 255])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record))
        let object = try #require(json as? [String: Any])
        #expect(object["levels"] as? String == Data([0, 127, 255]).base64EncodedString())
    }

    @Test func encodesTheLiveTextOnlyWhenThePassRan() throws {
        let passed = TakeRecord(
            startedAt: .now, durationMs: 240, rawText: "um so", finalText: "So.", mode: .dictate,
            liveText: "Um, so.")
        let live = TakeRecord(
            startedAt: .now, durationMs: 240, rawText: "so", finalText: "So.", mode: .dictate)
        let passedJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(passed))
        let liveJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(live))
        #expect((passedJSON as? [String: Any])?["liveText"] as? String == "Um, so.")
        #expect((liveJSON as? [String: Any])?.keys.contains("liveText") == false)
        let decoded = try JSONDecoder().decode(
            TakeRecord.self, from: JSONEncoder().encode(passed))
        #expect(decoded == passed)
    }

    @Test func encodesTheMicrophoneOnlyWhenKept() throws {
        let heard = TakeRecord(
            startedAt: .now, durationMs: 240, rawText: "so", finalText: "So.", mode: .dictate,
            microphone: "AirPods Pro", microphoneTransport: "bluetooth", bridgedMs: 700)
        let old = TakeRecord(
            startedAt: .now, durationMs: 240, rawText: "so", finalText: "So.", mode: .dictate)
        let object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(heard)) as? [String: Any])
        #expect(object["microphone"] as? String == "AirPods Pro")
        #expect(object["microphoneTransport"] as? String == "bluetooth")
        #expect(object["bridgedMs"] as? Int == 700)
        let oldObject = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        #expect(oldObject.keys.contains("microphone") == false)
        #expect(oldObject.keys.contains("bridgedMs") == false)
        #expect(
            try JSONDecoder().decode(TakeRecord.self, from: JSONEncoder().encode(heard)) == heard)
    }

    @Test func decodesARecordWithoutLevels() throws {
        let json = """
            {"id": "6F1E1E2A-6C1B-4C43-9F0B-3E4B8C2D7A10", "startedAt": 780000000, \
            "durationMs": 10, "rawText": "a", "finalText": "A.", "mode": {"kind": "dictate"}}
            """
        let record = try JSONDecoder().decode(TakeRecord.self, from: Data(json.utf8))
        #expect(record.levels.isEmpty)
        #expect(record.liveText == nil)
        #expect(record.microphone == nil)
        #expect(record.bridgedMs == nil)
    }

    @Test func plainModesCarryNoSelection() throws {
        let record = TakeRecord(
            startedAt: .now, durationMs: 1, rawText: "", finalText: "", mode: .raw)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record))
        let object = try #require(json as? [String: Any])
        #expect(object["mode"] as? [String: String] == ["kind": "raw"])
    }
}
