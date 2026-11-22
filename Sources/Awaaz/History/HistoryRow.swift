import AwaazAudio
import AwaazCore
import AwaazStore
import Foundation

struct HistoryRow: Identifiable, Equatable {
    let id: UUID
    let startedAt: Date
    let duration: Duration
    let finalText: String
    let rawText: String
    let appName: String?
    let appBundleID: String?
    let windowTitle: String?
    let mode: HistoryMode
    let hasAudio: Bool
    // ADR 0007 D16
    let levels: [UInt8]
    let wordCount: Int
    // ADR 0007 D17
    let microphone: String?
    let microphoneTransport: AudioDevice.Transport?
    // ADR 0003 D1
    let bridged: Duration?
    let dictionaryChanges: [DictionaryChange]
    let didNotLand: Bool
    let landing: Landing?

    init(_ record: TakeRecord) {
        id = record.id
        startedAt = record.startedAt
        duration = .milliseconds(record.durationMs)
        finalText = record.finalText
        rawText = record.rawText
        appName = record.appName
        appBundleID = record.appBundleID
        windowTitle = record.windowTitle
        mode =
            switch record.mode {
            case .dictate: .dictate
            case .raw: .raw
            case .rewrite: .rewrite
            }
        hasAudio = record.audioPath != nil
        levels = record.levels
        wordCount = record.finalText.split(whereSeparator: \.isWhitespace).count
        microphone = record.microphone
        microphoneTransport = record.microphoneTransport.flatMap(AudioDevice.Transport.init)
        bridged = record.bridgedMs.map { .milliseconds($0) }
        dictionaryChanges = record.dictionaryChanges
        didNotLand = MissedTake.didNotLand(record)
        landing = record.landing
    }

    var time: String {
        startedAt.formatted(date: .omitted, time: .shortened)
    }

    var durationLabel: String {
        "\(Int(duration.seconds.rounded())) s"
    }

    var appLabel: String {
        appName ?? "Unknown"
    }

    var microphoneLabel: String? {
        guard let microphone else { return nil }
        var label = microphone
        if let kind = microphoneKind {
            label += ", \(kind)"
        }
        let tenths = Int(((bridged?.seconds ?? 0) * 10).rounded())
        if tenths > 0 {
            label += " (first \(tenths / 10).\(tenths % 10) s on the Mac mic)"
        }
        return label
    }

    var microphoneSymbol: String? {
        switch microphoneTransport {
        case nil, .builtIn: nil
        case .bluetooth: Brand.Symbol.takeHeadset
        case .usb, .continuity, .virtual, .other: Brand.Symbol.takeMicrophone
        }
    }

    // ADR 0011 D152
    private var microphoneKind: String? {
        switch microphoneTransport {
        case nil, .builtIn: nil
        case .usb: "USB"
        case .bluetooth: "Bluetooth"
        case .continuity: "Continuity"
        case .virtual: "Virtual"
        case .other: "External"
        }
    }

    var isShort: Bool {
        duration < Self.shortTake
    }

    func profile(in resolver: AppProfileResolver) -> AppProfile {
        resolver.profile(for: appBundleID)
    }

    static let shortTake: Duration = .seconds(5)
}
