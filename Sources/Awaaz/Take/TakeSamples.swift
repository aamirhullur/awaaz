import AVFAudio
import AwaazAudio
import Foundation
import os

// ADR 0003 D19
nonisolated struct TakeSamples {
    let takeID: UUID
    private var converter: FormatConverter?
    private var values: [Float] = []
    private var failed = false

    init(takeID: UUID) {
        self.takeID = takeID
    }

    mutating func append(_ buffer: AVAudioPCMBuffer) {
        guard !failed else { return }
        do {
            if converter == nil {
                converter = try FormatConverter(from: buffer.format)
            }
            if let converter {
                append(converted: try converter.convert(buffer))
            }
        } catch {
            fail(error)
        }
    }

    mutating func finish() -> [Float] {
        if !failed, let converter {
            do {
                append(converted: try converter.flush())
            } catch {
                fail(error)
            }
        }
        return failed ? [] : values
    }

    private mutating func append(converted: AVAudioPCMBuffer) {
        guard let channel = converted.floatChannelData?[0] else { return }
        values.append(
            contentsOf: UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
    }

    private mutating func fail(_ error: any Error) {
        failed = true
        values = []
        let id = takeID
        Logger.app.error(
            "take \(id, privacy: .public) samples dropped: \(error)")
    }
}
