// From FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FluidAudio/Diarizer/Offline/Utils/OfflineReconstruction.swift,
// rewritten by Awaaz to the part its speaker pass runs, with upstream's numbers. ADR 0016 D1

enum OfflineReconstruction {
    /// Who speaks when: each frame of the call takes the clusters most of the windows over it heard,
    /// as many as it has speakers. `clusters` holds the cluster of each window's speakers, nil for
    /// one with too little speech of their own to tell.
    static func segments(
        windows: [WindowAnalysis], clusters: [[Int?]], clusterCount: Int, minDuration: Double
    ) -> [TimedSpeakerSegment] {
        guard let duration = windows.first?.frameDuration else { return [] }
        let end = windows.reduce(0) { max($0, $1.offset + Double($1.mask.count) * duration) }
        let frames = max(1, Int((end / duration).rounded(.up)))
        // One array for all frames, a row of clusters each. ADR 0016 D33
        var votes = [Int32](repeating: 0, count: frames * clusterCount)
        var talking = [Int](repeating: 0, count: frames)
        var covering = [Int](repeating: 0, count: frames)
        for (window, assigned) in zip(windows, clusters) {
            let voted = (0..<1 << assigned.count).map { bits -> [Int] in
                Array(Set(assigned.indices.compactMap { bits >> $0 & 1 == 1 ? assigned[$0] : nil }))
            }
            for (place, bits) in window.mask.enumerated() {
                let time = window.offset + Double(place) * duration
                let frame = min(max(Int((time / duration).rounded()), 0), frames - 1)
                talking[frame] += bits.nonzeroBitCount
                covering[frame] += 1
                for cluster in voted[Int(bits)] { votes[frame * clusterCount + cluster] += 1 }
            }
        }

        var isActive = [Bool](repeating: false, count: clusterCount)
        var started = [Double?](repeating: nil, count: clusterCount)
        var found: [TimedSpeakerSegment] = []
        func stop(_ cluster: Int, at end: Double) {
            guard let start = started[cluster] else { return }
            started[cluster] = nil
            found.append(
                TimedSpeakerSegment(
                    speakerId: "S\(cluster + 1)", startTimeSeconds: Float(start),
                    endTimeSeconds: Float(end)))
        }
        for frame in 0..<frames {
            let row = frame * clusterCount
            let average = Double(talking[frame]) / Double(max(covering[frame], 1))
            for cluster in 0..<clusterCount { isActive[cluster] = false }
            // Take as many clusters as the frame has speakers, as pyannote does, even when a
            // second one has no votes (its local speaker had too little clean speech for an
            // embedding). In a real overlap a guess never scores worse than leaving the
            // speaker out: wrong turns a miss into confusion, right removes it. Requiring votes
            // raised DER on the AMI test set from 20.3% to 21.2% (#1049).
            for _ in 0..<min(Int(average.rounded(.toNearestOrEven)), clusterCount) {
                var most = -1
                for cluster in 0..<clusterCount where !isActive[cluster] {
                    if most < 0 || votes[row + cluster] > votes[row + most] { most = cluster }
                }
                isActive[most] = true
            }
            let time = Double(frame) * duration
            for cluster in 0..<clusterCount {
                if !isActive[cluster] {
                    stop(cluster, at: time)
                } else if started[cluster] == nil {
                    started[cluster] = time
                }
            }
        }
        for cluster in 0..<clusterCount {
            stop(cluster, at: Double(frames - 1) * duration + duration)
        }

        var merged: [TimedSpeakerSegment] = []
        for segment in found.sorted(by: TimedSpeakerSegment.startsBefore) {
            if let last = merged.last, last.speakerId == segment.speakerId,
                Double(segment.startTimeSeconds) - Double(last.endTimeSeconds) <= 0.1
            {
                merged[merged.count - 1].endTimeSeconds = max(
                    last.endTimeSeconds, segment.endTimeSeconds)
            } else {
                merged.append(segment)
            }
        }
        return merged.filter { $0.endTimeSeconds - $0.startTimeSeconds >= Float(minDuration) }
            .sorted(by: TimedSpeakerSegment.startsBefore)
    }
}
