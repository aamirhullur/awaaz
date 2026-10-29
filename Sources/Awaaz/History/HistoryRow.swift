import AwaazAudio
import AwaazCore
import AwaazStore
import Foundation

/// One take as the History window shows it, built from a `TakeRecord`.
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
    /// The stored trace: one byte per 80 ms bucket.
    let levels: [UInt8]
    /// Words in the final text, for the day's count.
    let wordCount: Int
    /// The microphone's name; nil for takes saved before it was kept.
    let microphone: String?
    /// How the microphone was connected; nil when not kept or not a kind AwaazAudio names.
    let microphoneTransport: AudioDevice.Transport?
    /// How much of the start the Mac's microphone carried for a Bluetooth headset; nil when
    /// no bridge ran.
    let bridged: Duration?
    /// What the dictionary changed as the take was shaped, for the lines under its text.
    let dictionaryChanges: [DictionaryChange]
    /// Whether the take's text never went into a field, by `MissedTake`.
    let didNotLand: Bool
    /// How the take found its field when nothing had focus, for its line in the detail.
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

    /// `14:32`, in the person's clock format.
    var time: String {
        startedAt.formatted(date: .omitted, time: .shortened)
    }

    /// `12 s`.
    var durationLabel: String {
        "\(Int(duration.seconds.rounded())) s"
    }

    /// The chip and filter name: the app, or Unknown when the take could not tell.
    var appLabel: String {
        appName ?? "Unknown"
    }

    /// The detail's microphone line: the name, then how it was connected unless it is the
    /// Mac's own, then the bridge's share when it rounds to a tenth of a second or more, as
    /// `AirPods Pro, Bluetooth (first 0.7 s on the Mac mic)`. Nil for takes saved before the
    /// microphone was kept.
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

    /// The list's microphone symbol, for a take not heard on the Mac's own microphone: a
    /// headset for Bluetooth, a microphone for any other. Nil for the built-in microphone and
    /// for takes saved before the microphone was kept.
    var microphoneSymbol: String? {
        switch microphoneTransport {
        case nil, .builtIn: nil
        case .bluetooth: Brand.Symbol.takeHeadset
        case .usb, .continuity, .virtual, .other: Brand.Symbol.takeMicrophone
        }
    }

    /// How the microphone was connected, as the line names it; nil for the built-in one, whose
    /// name already says so.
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

    /// Short takes draw their fingerprint quietly.
    var isShort: Bool {
        duration < Self.shortTake
    }

    /// The writing profile the take's app resolves to by `resolver`.
    func profile(in resolver: AppProfileResolver) -> AppProfile {
        resolver.profile(for: appBundleID)
    }

    /// Takes under this length draw their fingerprint in textTertiary at 60 percent.
    static let shortTake: Duration = .seconds(5)
}
