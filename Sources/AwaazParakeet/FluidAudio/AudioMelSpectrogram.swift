// Copied from FluidAudio 0.17.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Shared/AudioMelSpectrogram.swift.
// Awaaz copies the parts of FluidAudio it uses rather than link the package, which brings
// speech synthesis, diarization and a prebuilt Rust library with it. Changes are marked Awaaz;
// the rest is as upstream.

import Accelerate
import Foundation

/// Native Swift mel spectrogram implementation matching NeMo's AudioToMelSpectrogramPreprocessor.
/// This replaces the CoreML preprocessor to ensure exact numerical parity with PyTorch.
///
/// Config (matches nvidia/parakeet_realtime_eou_120m-v1):
/// - sample_rate: 16000
/// - window_size: 0.025 (400 samples)
/// - window_stride: 0.01 (160 samples / hop)
/// - n_fft: 512
/// - features: 128 mel bins
/// - window: hann (symmetric)
/// - preemph: 0.97 (high-pass preemphasis filter)
/// - center: True with pad_mode='constant' (zero padding)
/// - normalize: "NA" (no normalization)
/// - dither: 0.0 (disabled for determinism)
final class AudioMelSpectrogram {
    public enum PaddingMode: Sendable {
        case center
        case prePadded
    }

    public enum LogFloorMode: Sendable {
        case additive
        case clamped
    }

    // Config
    private let sampleRate: Int
    public let nFFT: Int
    public let hopLength: Int  // window_stride * sample_rate
    public let winLength: Int  // window_size * sample_rate
    private let fMin: Float = 0.0
    private let fMax: Float  // sample_rate / 2
    internal let preemph: Float  // NeMo preemphasis coefficient
    private let logFloor: Float
    private let logFloorMode: LogFloorMode
    private let padValue: Float = 0
    private let nMels: Int
    private let padTo: Int
    private let windowPeriodic: Bool

    // Pre-computed
    private let hannWindow: [Float]
    private let melFilterbank: [[Float]]  // [nMels, nFFT/2 + 1]
    private let melFilterbankFlat: [Float]  // Flat [nMels * (nFFT/2 + 1)] for vDSP
    private var fftSetup: vDSP_DFT_Setup?

    // Reusable buffers to avoid allocations in hot path
    private var realIn: [Float]
    private var imagIn: [Float]
    private var realOut: [Float]
    private var imagOut: [Float]
    private var powerSpec: [Float]
    private var imagSq: [Float]
    private var frame: [Float]

    /// NeMo's default pre-emphasis coefficient.
    public static let defaultPreemph: Float = 0.97

    public init(
        sampleRate: Int = 16000,
        nMels: Int = 128,
        nFFT: Int = 512,
        hopLength: Int = 160,
        winLength: Int = 400,
        preemph: Float = AudioMelSpectrogram.defaultPreemph,
        padTo: Int = 0,
        logFloor: Float = powf(2, -24),
        logFloorMode: LogFloorMode = .additive,
        windowPeriodic: Bool = false
    ) {
        self.nMels = nMels
        self.padTo = max(1, padTo)
        self.sampleRate = sampleRate
        self.nFFT = nFFT
        self.hopLength = hopLength
        self.winLength = winLength
        self.preemph = preemph
        self.logFloor = logFloor
        self.logFloorMode = logFloorMode
        self.windowPeriodic = windowPeriodic
        self.fMax = Float(sampleRate) / 2.0

        // 1. Create Hann window. NeMo defaults to a symmetric window, while
        // librosa/STFT paths use a periodic window.
        self.hannWindow = Self.createHannWindow(length: winLength, periodic: windowPeriodic)

        // 2. Create mel filterbank with Slaney normalization
        self.melFilterbank = Self.createMelFilterbank(
            nFFT: nFFT,
            nMels: nMels,
            sampleRate: sampleRate,
            fMin: fMin,
            fMax: fMax
        )

        // 3. Flatten filterbank for vDSP matrix multiply: [nMels, numFreqBins] row-major
        let numFreqBins = nFFT / 2 + 1
        var flat = [Float](repeating: 0, count: nMels * numFreqBins)
        for m in 0..<nMels {
            for f in 0..<numFreqBins {
                flat[m * numFreqBins + f] = melFilterbank[m][f]
            }
        }
        self.melFilterbankFlat = flat

        // 4. Setup FFT
        self.fftSetup = vDSP_DFT_zop_CreateSetup(
            nil,
            vDSP_Length(nFFT),
            .FORWARD
        )

        // 5. Pre-allocate reusable buffers
        self.realIn = [Float](repeating: 0, count: nFFT)
        self.imagIn = [Float](repeating: 0, count: nFFT)
        self.realOut = [Float](repeating: 0, count: nFFT)
        self.imagOut = [Float](repeating: 0, count: nFFT)
        self.powerSpec = [Float](repeating: 0, count: numFreqBins)
        self.imagSq = [Float](repeating: 0, count: numFreqBins)
        self.frame = [Float](repeating: 0, count: nFFT)
    }

    deinit {
        if let setup = fftSetup {
            vDSP_DFT_DestroySetup(setup)
        }
    }
    // Awaaz: only the flat, transposed mel `UnifiedMelExtractor` asks for; the nested and
    // flat forms, the debug accessors and the per-frame helpers are left out.

    /// Compute mel spectrogram and return as a flat [T * nMels] buffer.
    /// - Parameters:
    ///   - audio: Input audio samples.
    ///   - lastAudioSample: Previous sample used to seed preemphasis.
    ///   - paddingMode: `.center` applies librosa/NeMo-style symmetric padding.
    ///     `.prePadded` assumes the caller already supplied the left/right padding
    ///     and avoids adding another centered pad.
    ///   - expectedFrameCount: Exact number of frames to emit. This is useful for
    ///     streaming paths that already know the STFT frame span they need.
    /// - Returns: `(mel, melLength, numFrames)` where `mel` is `[T * nMels]`.
    public func computeFlatTransposed<C>(
        audio: C,
        lastAudioSample: Float = 0,
        paddingMode: PaddingMode,
        expectedFrameCount: Int?
    ) -> (mel: [Float], melLength: Int, numFrames: Int)
    where
        C: AccelerateBuffer & Collection,
        C.Element == Float, C.Index == Int
    {
        let audioCount = audio.count
        let computedFrames: Int
        switch paddingMode {
        case .center:
            // Frame count matches NeMo's center-padded mel: audio is zero-padded by nFFT/2 on each side
            // before windowing, so numFrames = 1 + (paddedCount - winLength) / hopLength.
            let padLength = nFFT / 2
            let paddedCount = audioCount + 2 * padLength
            computedFrames = 1 + (paddedCount - winLength) / hopLength
        case .prePadded:
            computedFrames = max(0, (audioCount - nFFT) / hopLength + 1)
        }
        let numFrames = expectedFrameCount ?? computedFrames

        guard numFrames > 0, let firstSample = audio.first else {
            return (mel: [Float](repeating: padValue, count: nMels), melLength: 0, numFrames: 1)
        }

        // Ceil(numFrames / padTo) * padTo
        let numPaddedFrames: Int = ((numFrames + padTo - 1) / padTo) * padTo

        // Step 1: Apply preemphasis filter using vDSP (y[n] = x[n] - preemph * x[n-1])
        // This will be copied into an already padded buffer to save time.

        let padLength = paddingMode == .center ? (nFFT / 2) : 0
        let paddedCount = audioCount + 2 * padLength
        var paddedAudio = [Float](repeating: 0, count: paddedCount)

        if preemph == 0 {
            paddedAudio.withUnsafeMutableBufferPointer { dstPtr in
                audio.withUnsafeBufferPointer { srcPtr in
                    guard let src = srcPtr.baseAddress, let dst = dstPtr.baseAddress else {
                        return
                    }
                    memcpy(dst + padLength, src, audioCount * MemoryLayout<Float>.size)
                }
            }
        } else {
            paddedAudio[padLength] = firstSample - preemph * lastAudioSample

            if audioCount > 1 {
                paddedAudio.withUnsafeMutableBufferPointer { dstPtr in
                    audio.withUnsafeBufferPointer { srcPtr in
                        let src = srcPtr.baseAddress!
                        let dst = dstPtr.baseAddress! + padLength + 1
                        var negPreemph = -preemph
                        vDSP_vsma(
                            src, 1,
                            &negPreemph,
                            src + 1, 1,
                            dst, 1,
                            vDSP_Length(audioCount - 1)
                        )
                    }
                }
            }
        }

        // Allocate output: [nMels, numFrames] in row-major order
        var mel = [Float](repeating: padValue, count: nMels * numPaddedFrames)
        let numFreqBins = nFFT / 2 + 1

        // Window centering offset
        let windowOffset = (nFFT - winLength) / 2

        // Temporary buffer for mel values of current frame
        var melFrame = [Float](repeating: 0, count: nMels)

        // Process each frame
        for frameIdx in 0..<numFrames {
            let startIdx = frameIdx * hopLength

            // Clear frame buffer
            vDSP_vclr(&frame, 1, vDSP_Length(nFFT))

            // Extract and window using vDSP_vmul
            let audioStart = startIdx + windowOffset
            let availableSamples = min(winLength, paddedCount - audioStart)

            if availableSamples > 0 {
                paddedAudio.withUnsafeBufferPointer { paddedPtr in
                    hannWindow.withUnsafeBufferPointer { windowPtr in
                        frame.withUnsafeMutableBufferPointer { framePtr in
                            vDSP_vmul(
                                paddedPtr.baseAddress! + audioStart, 1,
                                windowPtr.baseAddress!, 1,
                                framePtr.baseAddress! + windowOffset, 1,
                                vDSP_Length(availableSamples)
                            )
                        }
                    }
                }
            }

            // Compute power spectrum using reusable buffers
            computePowerSpectrumInPlace()

            // Apply mel filterbank using vDSP matrix-vector multiply
            // melFrame = melFilterbankFlat * powerSpec (matrix [nMels x numFreqBins] * vector [numFreqBins])
            melFilterbankFlat.withUnsafeBufferPointer { filterPtr in
                powerSpec.withUnsafeBufferPointer { specPtr in
                    melFrame.withUnsafeMutableBufferPointer { outPtr in
                        vDSP_mmul(
                            filterPtr.baseAddress!, 1,
                            specPtr.baseAddress!, 1,
                            outPtr.baseAddress!, 1,
                            vDSP_Length(nMels),
                            vDSP_Length(1),
                            vDSP_Length(numFreqBins)
                        )
                    }
                }
            }

            // Apply log(x + guard_value) and store in output
            for melIdx in 0..<nMels {
                mel[frameIdx * nMels + melIdx] = logValue(melFrame[melIdx])
            }
        }

        return (mel: mel, melLength: numFrames, numFrames: numPaddedFrames)
    }

    /// Compute power spectrum in-place using pre-allocated buffers
    private func computePowerSpectrumInPlace() {
        guard let setup = fftSetup else { return }

        // Copy frame to real input and clear imaginary
        frame.withUnsafeBufferPointer { src in
            realIn.withUnsafeMutableBufferPointer { dst in
                _ = memcpy(dst.baseAddress!, src.baseAddress!, nFFT * MemoryLayout<Float>.size)
            }
        }
        vDSP_vclr(&imagIn, 1, vDSP_Length(nFFT))

        // Execute FFT
        vDSP_DFT_Execute(setup, realIn, imagIn, &realOut, &imagOut)

        // Compute power: real^2 + imag^2 using vDSP
        let numFreqBins = nFFT / 2 + 1
        // real^2
        vDSP_vsq(realOut, 1, &powerSpec, 1, vDSP_Length(numFreqBins))
        // imag^2 into pre-allocated buffer
        vDSP_vsq(imagOut, 1, &imagSq, 1, vDSP_Length(numFreqBins))
        // powerSpec += imagSq
        vDSP_vadd(powerSpec, 1, imagSq, 1, &powerSpec, 1, vDSP_Length(numFreqBins))
    }

    private func logValue(_ value: Float) -> Float {
        switch logFloorMode {
        case .additive:
            return log(value + logFloor)
        case .clamped:
            return log(max(value, logFloor))
        }
    }

    // MARK: - Static Factory Methods

    private static func createHannWindow(length: Int, periodic: Bool) -> [Float] {
        var window = [Float](repeating: 0, count: length)
        // Symmetric Hann window: divide by (length - 1) for symmetric, by length for periodic
        let divisor = periodic ? Float(length) : Float(length - 1)
        for i in 0..<length {
            let phase = 2.0 * Float.pi * Float(i) / divisor
            window[i] = 0.5 * (1.0 - cos(phase))
        }
        return window
    }

    private static func createMelFilterbank(
        nFFT: Int,
        nMels: Int,
        sampleRate: Int,
        fMin: Float,
        fMax: Float
    ) -> [[Float]] {
        let numFreqBins = nFFT / 2 + 1

        // Convert Hz to Mel scale using Slaney formula (librosa default)
        // Below 1000 Hz: linear, Above 1000 Hz: logarithmic
        func hzToMel(_ hz: Float) -> Float {
            let fSp: Float = 200.0 / 3.0  // ~66.67 Hz
            let minLogHz: Float = 1000.0
            let minLogMel: Float = minLogHz / fSp  // 15.0
            let logStep: Float = log(6.4) / 27.0  // log(6400/1000) / 27

            guard hz >= minLogHz else {
                return hz / fSp
            }
            return minLogMel + log(hz / minLogHz) / logStep
        }

        func melToHz(_ mel: Float) -> Float {
            let fSp: Float = 200.0 / 3.0
            let minLogHz: Float = 1000.0
            let minLogMel: Float = minLogHz / fSp
            let logStep: Float = log(6.4) / 27.0

            guard mel >= minLogMel else {
                return fSp * mel
            }
            return minLogHz * exp(logStep * (mel - minLogMel))
        }

        let melMin = hzToMel(fMin)
        let melMax = hzToMel(fMax)

        // Create mel points evenly spaced in mel scale
        var melPoints = [Float](repeating: 0, count: nMels + 2)
        for i in 0..<(nMels + 2) {
            let mel = melMin + Float(i) * (melMax - melMin) / Float(nMels + 1)
            melPoints[i] = melToHz(mel)
        }

        // FFT frequency bins
        var fftFreqs = [Float](repeating: 0, count: numFreqBins)
        for i in 0..<numFreqBins {
            fftFreqs[i] = Float(i) * Float(sampleRate) / Float(nFFT)
        }

        // Create filterbank matrix with Slaney normalization
        var filterbank = [[Float]](
            repeating: [Float](repeating: 0, count: numFreqBins), count: nMels)

        for melIdx in 0..<nMels {
            let fLeft = melPoints[melIdx]
            let fCenter = melPoints[melIdx + 1]
            let fRight = melPoints[melIdx + 2]

            // Slaney normalization factor: 2 / (fRight - fLeft)
            let norm = 2.0 / (fRight - fLeft)

            for freqIdx in 0..<numFreqBins {
                let freq = fftFreqs[freqIdx]

                if freq >= fLeft && freq < fCenter {
                    // Rising slope
                    filterbank[melIdx][freqIdx] = norm * (freq - fLeft) / (fCenter - fLeft)
                } else if freq >= fCenter && freq <= fRight {
                    // Falling slope
                    filterbank[melIdx][freqIdx] = norm * (fRight - freq) / (fRight - fCenter)
                }
            }
        }

        return filterbank
    }
}
