// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Core/OfflineDiarizerManager.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import Accelerate

enum OfflineDiarizerManager {
    /// Who speaks when over all the windows of a call, and each speaker's voice; some window holds a
    /// voice. It reads no audio. ADR 0016 D2
    static func cluster(
        _ windows: [WindowAnalysis], psi: [Double], config: OfflineDiarizerConfig
    ) throws -> DiarizationResult {
        let voices = windows.flatMap(\.voices)
        let finite = voices.filter { $0.embedding.allSatisfy(\.isFinite) }
        let training = finite.isEmpty ? voices : finite
        let points = training.map { $0.embedding.map { Double($0) } }
        let initialClusters = try AHCClustering().cluster(
            embeddingFeatures: points, threshold: config.clusteringThreshold)
        let (gamma, pi) = VBxClustering.refine(
            rhoFeatures: training.map(\.rho), initialClusters: initialClusters, psi: psi,
            config: config)
        let centroids = pi.indices.filter { pi[$0] > 1e-7 }.map { speaker -> [Double] in
            var sum = [Double](repeating: 0, count: points[0].count)
            var total = 0.0
            for (place, point) in points.enumerated() {
                let share = gamma[place * pi.count + speaker]
                total += share
                cblas_daxpy(Int32(point.count), share, point, 1, &sum, 1)
            }
            return sum.map { $0 / total }
        }
        let segments = OfflineReconstruction.segments(
            windows: windows, clusters: assign(windows, to: centroids),
            clusterCount: centroids.count, minDuration: config.minSegmentDuration)

        var database: [String: [Float]] = [:]
        for (cluster, centroid) in centroids.enumerated() {
            let id = "S\(cluster + 1)"
            let count = segments.count(where: { $0.speakerId == id })
            guard count > 0 else { continue }
            // Upstream averages one copy per segment; added up one by one, the rounding is its own.
            let scale = 1 / Float(count)
            database[id] = centroid.map { value in
                (0..<count).reduce(Float(0)) { sum, _ in sum + Float(value) } * scale
            }
        }
        return DiarizationResult(segments: segments, speakerDatabase: database)
    }

    /// The cluster of each window's speakers. As pyannote's `constrained_argmax`, the speakers of
    /// one window go to distinct clusters, unless there is only one.
    private static func assign(
        _ windows: [WindowAnalysis], to centroids: [[Double]]
    ) -> [[Int?]] {
        let units = centroids.map(AHCClustering.normalized)
        return windows.map { window in
            var clusters = [Int?](repeating: nil, count: WindowAnalysis.speakers)
            let scores = window.voices.map { voice -> [Double] in
                let unit = AHCClustering.normalized(voice.embedding.map { Double($0) })
                return units.map { AHCClustering.dot(unit, $0) }
            }
            let assigned: [Int?] =
                centroids.count > 1
                ? HungarianAssignment.maxScoreAssignment(scores: scores) : scores.map { _ in 0 }
            for (voice, cluster) in zip(window.voices, assigned) {
                clusters[voice.speaker] = cluster
            }
            return clusters
        }
    }
}
