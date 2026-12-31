// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/ASR/Parakeet/Unified/UnifiedMelExtractor.swift and
// Sources/FluidAudio/Shared/AudioMelSpectrogram.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Awaaz: the two in one type, with
// only the configuration Parakeet Unified was trained on. The arithmetic is as upstream.

import Accelerate
@preconcurrency import CoreML
import Foundation

/// NeMo's `AudioToMelSpectrogramPreprocessor` as `nvidia/parakeet-unified-en-0.6b` configures it:
/// 25 ms symmetric Hann windows every 10 ms, centered, a 512 point FFT, 128 Slaney mel bins,
/// pre-emphasis 0.97, log(x + 2^-24), and each bin normalized over the valid frames.
final class UnifiedMelExtractor {
    private static let fftSize = 512
    private static let hop = 160
    private static let windowLength = 400
    private static let mels = 128
    private static let bins = fftSize / 2 + 1

    /// Samples in the encoder window the features fill.
    let windowSamples: Int
    private var frames: Int { windowSamples / Self.hop + 1 }
    private let hann = UnifiedMelExtractor.makeHann()
    private let filterbank = UnifiedMelExtractor.makeFilterbank()
    private let fft: vDSP_DFT_Setup = vDSP_DFT_zop_CreateSetup(
        nil, vDSP_Length(UnifiedMelExtractor.fftSize), .FORWARD)!

    init(windowSamples: Int) {
        self.windowSamples = windowSamples
    }

    deinit {
        vDSP_DFT_DestroySetup(fft)
    }

    /// The `[1, mels, frames]` features of `audio`, padded with silence to the window, and how
    /// many frames hold audio: `count / hop`, one less than the tensor's, as NeMo counts.
    func features(of audio: [Float]) throws -> (mel: MLMultiArray, length: MLMultiArray) {
        let frames = self.frames
        var features = logMel(of: audio)
        let valid = min(audio.count / Self.hop, frames)
        for mel in 0..<Self.mels {
            Self.normalize(&features, row: mel * frames, frames: frames, valid: valid)
        }
        let mel = try MLMultiArray(
            shape: [1, NSNumber(value: Self.mels), NSNumber(value: frames)], dataType: .float32)
        mel.withUnsafeMutableBufferPointer(ofType: Float.self) { pointer, _ in
            for index in features.indices { pointer[index] = features[index] }
        }
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: valid)
        return (mel, length)
    }

    private func logMel(of audio: [Float]) -> [Float] {
        let frames = self.frames
        let padding = Self.fftSize / 2
        let window = audio + [Float](repeating: 0, count: windowSamples - audio.count)
        var emphasized = [Float](repeating: 0, count: windowSamples + 2 * padding)
        emphasized[padding] = window[0]
        emphasized.withUnsafeMutableBufferPointer { output in
            window.withUnsafeBufferPointer { input in
                var factor: Float = -0.97
                vDSP_vsma(
                    input.baseAddress!, 1, &factor, input.baseAddress! + 1, 1,
                    output.baseAddress! + padding + 1, 1, vDSP_Length(windowSamples - 1))
            }
        }

        let offset = (Self.fftSize - Self.windowLength) / 2
        let bins = vDSP_Length(Self.bins)
        let zeros = [Float](repeating: 0, count: Self.fftSize)
        var frame = zeros
        var real = zeros
        var imaginary = zeros
        var realSquares = zeros
        var imaginarySquares = zeros
        var power = zeros
        var energies = [Float](repeating: 0, count: Self.mels)
        var features = [Float](repeating: 0, count: Self.mels * frames)
        let logFloor: Float = powf(2, -24)
        for index in 0..<frames {
            emphasized.withUnsafeBufferPointer { input in
                frame.withUnsafeMutableBufferPointer { output in
                    vDSP_vmul(
                        input.baseAddress! + index * Self.hop + offset, 1, hann, 1,
                        output.baseAddress! + offset, 1, vDSP_Length(Self.windowLength))
                }
            }
            vDSP_DFT_Execute(fft, frame, zeros, &real, &imaginary)
            vDSP_vsq(real, 1, &realSquares, 1, bins)
            vDSP_vsq(imaginary, 1, &imaginarySquares, 1, bins)
            vDSP_vadd(realSquares, 1, imaginarySquares, 1, &power, 1, bins)
            vDSP_mmul(filterbank, 1, power, 1, &energies, 1, vDSP_Length(Self.mels), 1, bins)
            for mel in 0..<Self.mels {
                features[mel * frames + index] = log(energies[mel] + logFloor)
            }
        }
        return features
    }

    /// Takes the mean of the row's `valid` frames from them and divides them by their unbiased
    /// deviation, and zeroes the rest.
    private static func normalize(_ values: inout [Float], row: Int, frames: Int, valid: Int) {
        let heard = row..<(row + valid)
        var mean: Float = 0
        for index in heard { mean += values[index] }
        mean /= Float(max(valid, 1))
        var squares: Float = 0
        for index in heard {
            let distance = values[index] - mean
            squares += distance * distance
        }
        let deviation = (squares / Float(max(valid - 1, 1))).squareRoot() + 1e-5
        for index in row..<(row + frames) {
            values[index] = index < heard.upperBound ? (values[index] - mean) / deviation : 0
        }
    }

    private static func makeHann() -> [Float] {
        (0..<windowLength).map { index -> Float in
            let phase = 2.0 * Float.pi * Float(index) / Float(windowLength - 1)
            return 0.5 * (1.0 - cos(phase))
        }
    }

    /// Triangular filters over the FFT's bins, spaced and normalized as librosa does (Slaney):
    /// linear below 1000 Hz, logarithmic above.
    private static func makeFilterbank() -> [Float] {
        let linearStep: Float = 200.0 / 3.0
        let logHertz: Float = 1000.0
        let logMel: Float = logHertz / linearStep
        let logStep: Float = log(6.4) / 27.0
        let topHertz: Float = 8000
        let topMel: Float = logMel + log(topHertz / logHertz) / logStep
        let edges = (0..<(mels + 2)).map { index -> Float in
            let mel = Float(index) * topMel / Float(mels + 1)
            return mel < logMel ? linearStep * mel : logHertz * exp(logStep * (mel - logMel))
        }
        var filterbank = [Float](repeating: 0, count: mels * bins)
        for mel in 0..<mels {
            let (left, center, right) = (edges[mel], edges[mel + 1], edges[mel + 2])
            let norm = 2.0 / (right - left)
            for bin in 0..<bins {
                let hertz = Float(bin) * Float(UnifiedConfig.sampleRate) / Float(fftSize)
                if hertz >= left && hertz < center {
                    filterbank[mel * bins + bin] = norm * (hertz - left) / (center - left)
                } else if hertz >= center && hertz <= right {
                    filterbank[mel * bins + bin] = norm * (right - hertz) / (right - center)
                }
            }
        }
        return filterbank
    }
}
