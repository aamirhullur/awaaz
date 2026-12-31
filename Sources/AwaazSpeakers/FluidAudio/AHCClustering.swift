// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Clustering/AHCClustering.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

import Accelerate
import OSLog

struct AHCClustering {
    /// The cluster of each embedding, numbered as they first appear, cut from the dendrogram at
    /// `threshold` from the root down, as pyannote cuts it. Throws `CancellationError` soon after
    /// its task is cancelled. ADR 0016 D32
    func cluster(embeddingFeatures: [[Double]], threshold: Double) throws -> [Int] {
        let count = embeddingFeatures.count
        guard
            let rows = try CentroidLinkage.linkage(
                embeddingFeatures.flatMap(Self.normalized), count: count,
                dimension: embeddingFeatures[0].count)
        else {
            // Every embedding its own cluster, as after an error of fastcluster's. ADR 0016 D4
            Log.speakers.error("centroid linkage failed: an embedding value is not finite")
            return Array(0..<count)
        }
        var cluster = Array(0..<2 * count - 1)
        for merge in (0..<count - 1).reversed() {
            let node = count + merge
            guard cluster[node] != node || rows[merge * 4 + 2] <= threshold else { continue }
            cluster[Int(rows[merge * 4])] = cluster[node]
            cluster[Int(rows[merge * 4 + 1])] = cluster[node]
        }
        var numbers: [Int: Int] = [:]
        return cluster.prefix(count).map { node in
            let number = numbers[node] ?? numbers.count
            numbers[node] = number
            return number
        }
    }

    static func normalized(_ vector: [Double]) -> [Double] {
        let square = dot(vector, vector)
        let scale = square > 0 ? 1 / square.squareRoot() : 0
        return vector.map { $0 * scale }
    }

    static func dot(_ lhs: [Double], _ rhs: [Double]) -> Double {
        var sum = 0.0
        vDSP_dotprD(lhs, 1, rhs, 1, &sum, vDSP_Length(lhs.count))
        return sum
    }
}
