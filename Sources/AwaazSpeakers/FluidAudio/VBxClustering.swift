// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Clustering/VBxClustering.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import Accelerate
import Foundation

/// Variational Bayes clustering (VBx) for speaker diarization.
///
/// This implementation is based on the VBx algorithm from BUT Speech@FIT
/// (Brno University of Technology Speech@FIT group).
///
/// Reference:
///   - Original paper: "Improved Speaker Diarization Using a Deep Learning-based Approach"
///   - GitHub repository: https://github.com/BUTSpeechFIT/VBx
///   - License: Apache License 2.0
///   - Copyright 2021-2024 BUT Speech@FIT
///
/// It starts from the first clustering's hard assignments and re-estimates each speaker's voice and
/// weight in turn, which drives the weight of a speaker the voices do not need to zero.
enum VBxClustering {
    static let dimension = 128

    /// How much of each voice each speaker spoke (a row of speakers per voice), and each speaker's
    /// share of the voices.
    static func refine(
        rhoFeatures: [[Double]], initialClusters: [Int], psi: [Double],
        config: OfflineDiarizerConfig
    ) -> (gamma: [Double], pi: [Double]) {
        let voices = rhoFeatures.count
        let speakers = Set(initialClusters).count
        let (voicesBlas, speakersBlas) = (Int32(voices), Int32(speakers))
        let dimensionBlas = Int32(dimension)

        let phi = psi.map { max($0, 1e-12) }
        let rootPhi = phi.map { $0.squareRoot() }
        let rho = rhoFeatures.flatMap { row in zip(row, rootPhi).map { $0 * $1 } }
        let logConstant = Double(dimension) * log(2 * Double.pi)
        let logNorms = rhoFeatures.map { -0.5 * (vDSP.sumOfSquares($0) + logConstant) }

        var gamma = initialClusters.flatMap { cluster -> [Double] in
            softmax((0..<speakers).map { $0 == cluster ? 7 : 0 }).weights
        }
        for first in stride(from: 0, to: gamma.count, by: speakers) {
            // Added up in place: where a row starts in memory can change its sum's rounding.
            let scale = 1 / vDSP.sum(gamma[first..<first + speakers])
            for place in first..<first + speakers { gamma[place] *= scale }
        }
        let ones = [Double](repeating: 1, count: voices)
        func perSpeaker(_ gamma: [Double]) -> [Double] {
            var sums = [Double](repeating: 0, count: speakers)
            cblas_dgemv(
                CblasRowMajor, CblasTrans, voicesBlas, speakersBlas, 1, gamma, speakersBlas, ones,
                1, 0, &sums, 1)
            return sums
        }
        var spoken = perSpeaker(gamma)
        var pi = [Double](repeating: 1 / Double(speakers), count: speakers)
        let ratio = config.Fa / config.Fb
        var weighted = [Double](repeating: 0, count: speakers * dimension)
        var logP = [Double](repeating: 0, count: voices * speakers)
        var previousElbo = -Double.greatestFiniteMagnitude

        for _ in 0..<20 {
            let inverse = spoken.flatMap { sum -> [Double] in
                let weight = ratio * sum
                return phi.map { 1 / (1 + weight * $0) }
            }
            cblas_dgemm(
                CblasRowMajor, CblasTrans, CblasNoTrans, speakersBlas, dimensionBlas, voicesBlas, 1,
                gamma, speakersBlas, rho, dimensionBlas, 0, &weighted, dimensionBlas)
            let alpha = zip(weighted, inverse).map { $0 * $1 * ratio }
            cblas_dgemm(
                CblasRowMajor, CblasNoTrans, CblasTrans, voicesBlas, speakersBlas, dimensionBlas, 1,
                rho, dimensionBlas, alpha, dimensionBlas, 0, &logP, speakersBlas)
            let offsets = (0..<speakers).map { speaker -> Double in
                let terms = (0..<dimension).map { place -> Double in
                    let value = alpha[speaker * dimension + place]
                    return (value * value + inverse[speaker * dimension + place]) * phi[place]
                }
                return -0.5 * vDSP.sum(terms)
            }

            let logPi = vForce.log(pi.map { max($0, 1e-8) })
            var logLikelihood = 0.0
            for voice in 0..<voices {
                let first = voice * speakers
                let row = softmax(
                    (0..<speakers).map { speaker -> Double in
                        let likelihood = logP[first + speaker] + offsets[speaker] + logNorms[voice]
                        return likelihood * config.Fa + logPi[speaker]
                    })
                for speaker in 0..<speakers { gamma[first + speaker] = row.weights[speaker] }
                logLikelihood += row.logSum
            }
            spoken = perSpeaker(gamma)
            let scale = 1 / vDSP.sum(spoken)
            pi = spoken.map { $0 * scale }

            let sumOfLogs: Double = vDSP.sum(vForce.log(inverse))
            let sumOfInverse: Double = vDSP.sum(inverse)
            let sumOfSquares: Double = vDSP.sumOfSquares(alpha)
            let spread = sumOfLogs - sumOfInverse - sumOfSquares + Double(inverse.count)
            let elbo = logLikelihood + config.Fb * 0.5 * spread
            if abs(elbo - previousElbo) < 1e-4 { break }
            previousElbo = elbo
        }
        return (gamma, pi)
    }

    private static func softmax(_ logs: [Double]) -> (weights: [Double], logSum: Double) {
        let most = logs.max() ?? 0
        let powers = vForce.exp(logs.map { $0 - most })
        let sum = vDSP.sum(powers)
        guard sum > 0, sum.isFinite else {
            return ([Double](repeating: 1 / Double(logs.count), count: logs.count), most)
        }
        let scale = 1 / sum
        return (powers.map { $0 * scale }, most + log(sum))
    }
}
