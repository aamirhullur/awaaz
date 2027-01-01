import AwaazAudio
import AwaazCore
import AwaazStore
import Foundation

struct HistoryRow: Identifiable, Equatable {
    private let record: TakeRecord
    let wordCount: Int

    init(_ record: TakeRecord) {
        self.record = record
        wordCount = TakeStats.wordCount(record.finalText)
    }

    var id: UUID { record.id }
    var startedAt: Date { record.startedAt }
    var finalText: String { record.finalText }
    var rawText: String { record.rawText }
    var appName: String? { record.appName }
    var appBundleID: String? { record.appBundleID }
    var windowTitle: String? { record.windowTitle }
    var mode: TakeMode { record.mode }
    // ADR 0007 D16
    var levels: [UInt8] { record.levels }
    var dictionaryChanges: [DictionaryChange] { record.dictionaryChanges }
    var landing: Landing? { record.landing }
    var durationMs: Int { record.durationMs }
    var duration: Duration { .milliseconds(durationMs) }
    var hasAudio: Bool { record.audioPath != nil }
    var didNotLand: Bool { MissedTake.didNotLand(record) }
    // ADR 0001 D83
    var isCancelled: Bool { record.cancelled && record.receipt == nil }
    var time: String { startedAt.formatted(date: .omitted, time: .shortened) }
    var durationLabel: String { "\(Int(duration.seconds.rounded())) s" }
    var appLabel: String { record.appName ?? "Unknown" }

    // ADR 0007 D17
    var microphoneLabel: String? {
        guard let microphone = record.microphone else { return nil }
        let named = connection.map { "\(microphone), \($0.kind)" } ?? microphone
        // ADR 0003 D1
        let bridged = Duration.milliseconds(record.bridgedMs ?? 0)
        let tenths = Int((bridged.seconds * 10).rounded())
        guard tenths > 0 else { return named }
        return "\(named) (first \(tenths / 10).\(tenths % 10) s on the Mac mic)"
    }

    var microphoneSymbol: String? { connection?.symbol }

    // ADR 0011 D152
    private var connection: (kind: String, symbol: String)? {
        switch record.microphoneTransport.flatMap(AudioDevice.Transport.init(rawValue:)) {
        case nil, .builtIn: nil
        case .bluetooth: ("Bluetooth", Brand.Symbol.takeHeadset)
        case .usb: ("USB", Brand.Symbol.takeMicrophone)
        case .continuity: ("Continuity", Brand.Symbol.takeMicrophone)
        case .virtual: ("Virtual", Brand.Symbol.takeMicrophone)
        case .other: ("External", Brand.Symbol.takeMicrophone)
        }
    }

    var isShort: Bool { duration < Self.shortTake }

    static let shortTake: Duration = .seconds(5)
}
