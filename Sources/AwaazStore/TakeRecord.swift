import AwaazCore
import Foundation

/// One saved take: what was said, what was inserted, where it went, which microphone heard it,
/// and where its audio is.
///
/// Encodes `mode` as `{"kind": "dictate" | "raw" | "rewrite", "selection": ...}` so exports
/// stay readable whatever shape TakeMode takes in Swift, and `levels` as base64 so a long take
/// does not become hundreds of numbers.
public struct TakeRecord: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    /// When the hotkey went down.
    public var startedAt: Date
    /// Length of the recording in milliseconds.
    public var durationMs: Int
    /// The transcript the writer received, before shaping and writing.
    public var rawText: String
    /// The live transcript when another pass replaced it: Parakeet v3's final pass until
    /// 2026-10-19, and from 2026-10-26 Unified's whole-take pass, whose text is `rawText` while
    /// the preview showed this (with the dictionary put back). Nil when the two agree or on
    /// takes saved between those dates.
    public var liveText: String?
    /// The text that was inserted, or left on the clipboard.
    public var finalText: String
    public var mode: TakeMode
    public var appBundleID: String?
    public var appName: String?
    public var windowTitle: String?
    /// The sealed audio's path relative to the store, `takes/<id>.m4a.enc`; nil without audio.
    public var audioPath: String?
    public var receipt: Receipt?
    /// The level trace: one byte per 80 ms of audio, the drawn point's height as a fraction of
    /// the slot times 255. Empty for takes saved before levels were kept.
    public var levels: [UInt8]
    /// The microphone the take was heard on, by the name System Settings shows; nil for takes
    /// saved before the microphone was kept.
    public var microphone: String?
    /// How that microphone was connected: `builtIn`, `usb`, `bluetooth`, `continuity`,
    /// `virtual` or `other`, the transport kinds AwaazAudio names.
    public var microphoneTransport: String?
    /// The milliseconds at the start of a Bluetooth take that the Mac's own microphone carried
    /// while the headset switched to its call profile; nil when no bridge ran.
    public var bridgedMs: Int?
    /// What the dictionary changed as the take was shaped, each with where it sits in the shaped
    /// text; empty when it changed nothing, and for takes saved before the changes were kept.
    public var dictionaryChanges: [DictionaryChange]
    /// How the take found its field when nothing had focus at release; nil for a paste into the
    /// focused field, a take that never landed, and takes saved before landing was kept.
    public var landing: Landing?

    /// Creates a record; `save` fills `audioPath` when audio is given.
    public init(
        id: UUID = UUID(),
        startedAt: Date,
        durationMs: Int,
        rawText: String,
        finalText: String,
        mode: TakeMode,
        appBundleID: String? = nil,
        appName: String? = nil,
        windowTitle: String? = nil,
        audioPath: String? = nil,
        receipt: Receipt? = nil,
        levels: [UInt8] = [],
        liveText: String? = nil,
        microphone: String? = nil,
        microphoneTransport: String? = nil,
        bridgedMs: Int? = nil,
        dictionaryChanges: [DictionaryChange] = [],
        landing: Landing? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.durationMs = durationMs
        self.rawText = rawText
        self.finalText = finalText
        self.mode = mode
        self.appBundleID = appBundleID
        self.appName = appName
        self.windowTitle = windowTitle
        self.audioPath = audioPath
        self.receipt = receipt
        self.levels = levels
        self.liveText = liveText
        self.microphone = microphone
        self.microphoneTransport = microphoneTransport
        self.bridgedMs = bridgedMs
        self.dictionaryChanges = dictionaryChanges
        self.landing = landing
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case startedAt
        case durationMs
        case rawText
        case finalText
        case mode
        case appBundleID
        case appName
        case windowTitle
        case audioPath
        case receipt
        case levels
        case liveText
        case microphone
        case microphoneTransport
        case bridgedMs
        case dictionaryChanges
        case landing
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        durationMs = try container.decode(Int.self, forKey: .durationMs)
        rawText = try container.decode(String.self, forKey: .rawText)
        finalText = try container.decode(String.self, forKey: .finalText)
        mode = try container.decode(StoredTakeMode.self, forKey: .mode).mode
        appBundleID = try container.decodeIfPresent(String.self, forKey: .appBundleID)
        appName = try container.decodeIfPresent(String.self, forKey: .appName)
        windowTitle = try container.decodeIfPresent(String.self, forKey: .windowTitle)
        audioPath = try container.decodeIfPresent(String.self, forKey: .audioPath)
        receipt = try container.decodeIfPresent(Receipt.self, forKey: .receipt)
        levels = Array(try container.decodeIfPresent(Data.self, forKey: .levels) ?? Data())
        liveText = try container.decodeIfPresent(String.self, forKey: .liveText)
        microphone = try container.decodeIfPresent(String.self, forKey: .microphone)
        microphoneTransport = try container.decodeIfPresent(
            String.self, forKey: .microphoneTransport)
        bridgedMs = try container.decodeIfPresent(Int.self, forKey: .bridgedMs)
        dictionaryChanges =
            try container.decodeIfPresent([DictionaryChange].self, forKey: .dictionaryChanges)
            ?? []
        landing = try? container.decodeIfPresent(Landing.self, forKey: .landing)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(durationMs, forKey: .durationMs)
        try container.encode(rawText, forKey: .rawText)
        try container.encode(finalText, forKey: .finalText)
        try container.encode(StoredTakeMode(mode), forKey: .mode)
        try container.encodeIfPresent(appBundleID, forKey: .appBundleID)
        try container.encodeIfPresent(appName, forKey: .appName)
        try container.encodeIfPresent(windowTitle, forKey: .windowTitle)
        try container.encodeIfPresent(audioPath, forKey: .audioPath)
        try container.encodeIfPresent(receipt, forKey: .receipt)
        if !levels.isEmpty {
            try container.encode(Data(levels), forKey: .levels)
        }
        try container.encodeIfPresent(liveText, forKey: .liveText)
        try container.encodeIfPresent(microphone, forKey: .microphone)
        try container.encodeIfPresent(microphoneTransport, forKey: .microphoneTransport)
        try container.encodeIfPresent(bridgedMs, forKey: .bridgedMs)
        if !dictionaryChanges.isEmpty {
            try container.encode(dictionaryChanges, forKey: .dictionaryChanges)
        }
        try container.encodeIfPresent(landing, forKey: .landing)
    }
}
