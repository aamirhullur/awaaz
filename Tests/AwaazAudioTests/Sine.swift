import AVFAudio

/// Synthesized Float32 test signals, one amplitude per channel.
enum Sine {
    static func buffer(
        sampleRate: Double, frames: AVAudioFrameCount, amplitudes: [Float], frequency: Double = 440,
        interleaved: Bool = false
    ) -> AVAudioPCMBuffer? {
        let channels = AVAudioChannelCount(amplitudes.count)
        guard
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: channels,
                interleaved: interleaved),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
            let data = buffer.floatChannelData
        else { return nil }
        buffer.frameLength = frames
        for (channel, amplitude) in amplitudes.enumerated() {
            for frame in 0..<Int(frames) {
                let value =
                    amplitude * Float(sin(2 * Double.pi * frequency * Double(frame) / sampleRate))
                if interleaved {
                    data[0][frame * amplitudes.count + channel] = value
                } else {
                    data[channel][frame] = value
                }
            }
        }
        return buffer
    }

    /// RMS of channel 0 of an Int16 buffer, scaled to 0...1.
    static func rms(int16 buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.int16ChannelData, buffer.frameLength > 0 else { return 0 }
        var sum: Double = 0
        for frame in 0..<Int(buffer.frameLength) {
            let sample = Double(data[0][frame]) / 32768
            sum += sample * sample
        }
        return Float((sum / Double(buffer.frameLength)).squareRoot())
    }
}
