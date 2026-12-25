import Accelerate
import Foundation
import Testing

@testable import AwaazSpeakers

@Suite(
    .serialized,
    .enabled(
        if: Fixture.models != nil && ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct LongMeetingBenchmark {
    struct Size {
        let hours: Double
        let voices: Int
        let runs: Int
    }

    static let clock = ContinuousClock()

    static let sizes = [
        Size(hours: 0.5, voices: 6, runs: 3),
        Size(hours: 1, voices: 2, runs: 3), Size(hours: 1, voices: 6, runs: 3),
        Size(hours: 1, voices: 20, runs: 3), Size(hours: 1.5, voices: 6, runs: 2),
        Size(hours: 2, voices: 6, runs: 1), Size(hours: 3, voices: 2, runs: 1),
        Size(hours: 3, voices: 6, runs: 1), Size(hours: 3, voices: 20, runs: 1),
        Size(hours: 8, voices: 6, runs: 1),
    ]

    @Test func fastLinkageMatchesTheFixtures() throws {
        for name in ["synth", "ties", "random"] {
            let points = try Fixture.points("linkage-\(name).f64")
            let rows = try Fixture.doubles("linkage-\(name)-rows.f64")
            let fast = FastLinkage.linkage(
                points.values, count: points.count, dimension: points.dimension)
            print("BENCH fast linkage \(name): same bits \(Self.same(fast.rows, rows))")
        }
    }

    @Test func aRealShortCall() async throws {
        let pass = SpeakerPass(models: try #require(Fixture.models))
        let samples = try Fixture.synth()
        for start in stride(from: 0, to: samples.count, by: 160_000) {
            let piece = Array(samples[start..<min(start + 160_000, samples.count)])
            try await pass.add(piece, at: Double(start) / 16_000)
        }
        let began = LongMeetingBenchmark.clock.now
        let sorting = try await pass.finish()
        print(
            "BENCH real synth \(samples.count / 16_000) s: finish \(Self.ms(LongMeetingBenchmark.clock.now - began)), "
                + "\(sorting.speakers) voices, \(sorting.spans.count) spans")
    }

    @Test func theEndSort() async throws {
        let models = try await SpeakerModels.load(from: try #require(Fixture.models))
        let config = OfflineDiarizerConfig.default
        let plda = PLDATransform(pldaRhoModel: models.pldaRhoModel, psi: models.pldaPsi)
        for size in Self.sizes {
            let name = "\(size.hours) h, \(size.voices) voices"
            let (findings, live) = try await MadeUpCall.make(size.hours, size.voices, plda)
            print(
                "BENCH \(name): \(findings.windows) windows, \(findings.embeddings.count) embeddings"
            )
            print(
                "BENCH \(name) live voices take, one window: \(Self.spread(live.times)), "
                    + "last tenth median \(Self.ms(Self.median(Array(live.times.suffix(live.times.count / 10))))), "
                    + "\(live.voices.voices.count) live voices")
            var times: [String: [Duration]] = [:]
            func time<T>(_ stage: String, _ work: () throws -> T) rethrows -> T {
                let began = LongMeetingBenchmark.clock.now
                let value = try work()
                times[stage, default: []].append(LongMeetingBenchmark.clock.now - began)
                return value
            }
            var sorting: SpeakerSorting?
            for _ in 0..<size.runs {
                let manager = OfflineDiarizerManager(config: config)
                manager.initialize(models: models)
                sorting = try time("0 whole end sort") {
                    let prepared = findings.prepared
                    return SpeakerSorting(
                        try manager.cluster(prepared), until: size.hours * 3600)
                }
            }
            let features = findings.embeddings.map { $0.embedding256.map(Double.init) }
            let points = Self.normalized(features)
            let count = features.count
            for _ in 0..<size.runs {
                let prepared = time("1 unpack masks") { findings.prepared }
                let rows = time("2 linkage") {
                    CentroidLinkage.linkage(points, count: count, dimension: 256)
                }
                let fast = time("2 linkage, fast") {
                    FastLinkage.linkage(points, count: count, dimension: 256)
                }
                #expect(Self.same(fast.rows, rows ?? []))
                print(
                    "BENCH \(name) fast linkage: same bits \(Self.same(fast.rows, rows ?? [])), "
                        + "\(fast.exact) exact distances, \(fast.rescans) rescans, "
                        + "nearest \(Self.ms(fast.nearest))")
                let clusters = Self.clusters(cutting: fast.rows, count: count, at: 0.6)
                let vbx = time("3 VBx") {
                    VBxClustering(config: config, pldaTransform: plda).refine(
                        rhoFeatures: findings.embeddings.map(\.rho128), initialClusters: clusters)
                }
                let (centroids, assigned) = time("4 assign") {
                    OfflineDiarizerManager(config: config).clusterAssignments(
                        vbxOutput: vbx, trainingEmbeddings: features, embeddingFeatures: features,
                        initialClusters: clusters,
                        chunkIndices: findings.embeddings.map(\.chunkIndex))
                }
                var hard = Array(
                    repeating: Array(repeating: -2, count: findings.speakers),
                    count: findings.windows)
                for (found, cluster) in zip(findings.embeddings, assigned) {
                    hard[found.chunkIndex][found.speakerIndex] = cluster
                }
                let segments = time("5 reconstruct") {
                    OfflineReconstruction(config: config).buildSegments(
                        segmentation: prepared.segmentation, hardClusters: hard,
                        centroids: centroids)
                }
                let flat = time("5 reconstruct, flat") {
                    FlatReconstruction.segments(
                        findings, hard: hard, centroids: centroids, config: config)
                }
                #expect(Self.alike(segments, flat))
                print(
                    "BENCH \(name) flat reconstruction: same \(Self.alike(segments, flat)), "
                        + "\(segments.count) segments, \(Set(clusters).count) first clusters, "
                        + "\(vbx.elbos.count) VBx rounds, \(centroids.count) centroids")
            }
            if let sorting {
                let lines = stride(from: 0, to: size.hours * 3600, by: 4.5).map { ($0, $0 + 4) }
                for _ in 0..<3 {
                    _ = time("6 voice of every line, \(lines.count) lines") {
                        lines.reduce(0) { $0 + (sorting.speaker(from: $1.0, to: $1.1) ?? 0) }
                    }
                }
            }
            for (stage, spent) in times.sorted(by: { $0.key < $1.key }) {
                print("BENCH \(name) \(stage): \(Self.spread(spent))")
            }
            fflush(stdout)
        }
    }

    static func normalized(_ features: [[Double]]) -> [Double] {
        features.flatMap { row in
            let scale = 1 / vDSP.sumOfSquares(row).squareRoot()
            return row.map { $0 * scale }
        }
    }

    static func same(_ one: [Double], _ other: [Double]) -> Bool {
        one.map(\.bitPattern) == other.map(\.bitPattern)
    }

    static func alike(_ one: [TimedSpeakerSegment], _ other: [TimedSpeakerSegment]) -> Bool {
        one.count == other.count
            && zip(one, other).allSatisfy {
                $0.speakerId == $1.speakerId && $0.startTimeSeconds == $1.startTimeSeconds
                    && $0.endTimeSeconds == $1.endTimeSeconds && $0.qualityScore == $1.qualityScore
                    && $0.embedding == $1.embedding
            }
    }

    static func clusters(cutting rows: [Double], count: Int, at threshold: Double) -> [Int] {
        var labels = [Int](repeating: 0, count: count)
        var stack = [(node: 2 * count - 2, label: -1)]
        var next = 0
        while let (node, given) = stack.popLast() {
            var label = given
            if label < 0, node < count || rows[(node - count) * 4 + 2] <= threshold {
                label = next
                next += 1
            }
            if node < count {
                labels[node] = label
            } else {
                stack.append((Int(rows[(node - count) * 4]), label))
                stack.append((Int(rows[(node - count) * 4 + 1]), label))
            }
        }
        var order: [Int: Int] = [:]
        return labels.map { label in
            if order[label] == nil { order[label] = order.count }
            return order[label] ?? 0
        }
    }

    static func median(_ durations: [Duration]) -> Duration {
        durations.isEmpty ? .zero : durations.sorted()[durations.count / 2]
    }

    static func spread(_ durations: [Duration]) -> String {
        "median \(ms(median(durations))) worst \(ms(durations.max() ?? .zero)) of \(durations.count)"
    }

    static func ms(_ duration: Duration) -> String {
        String(format: "%.3f ms", duration / .milliseconds(1))
    }
}

enum MadeUpCall {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func normal() -> Float {
            let u = Double.random(in: 1e-12..<1, using: &self)
            let v = Double.random(in: 0..<1, using: &self)
            return Float((-2 * log(u)).squareRoot() * cos(2 * .pi * v))
        }
        mutating func vector(_ length: Float) -> [Float] {
            (0..<256).map { _ in normal() * length / 16 }
        }
    }

    static let frames = 589
    static let frame = 10.0 / 589

    static func make(
        _ hours: Double, _ voices: Int, _ plda: PLDATransform
    ) async throws -> (Findings, (voices: LiveVoices, times: [Duration])) {
        var random = Random(state: UInt64(voices) &* 7919)
        let total = hours * 3600
        let shared = random.vector(0.5)
        let centers = (0..<voices).map { _ in
            zip(shared, random.vector(0.87)).map { $0 + $1 }
        }
        var drift = (0..<voices).map { _ in random.vector(0.55) }
        var turns: [(start: Double, end: Double, voice: Int)] = []
        var at = 0.0
        while at < total {
            let voice = Int.random(in: 0..<voices, using: &random)
            let long = Double.random(in: 1.5..<13, using: &random)
            turns.append((at, min(at + long, total), voice))
            at += long + Double.random(in: -0.4..<1, using: &random)
        }
        var findings = Findings()
        var live = LiveVoices()
        var times: [Duration] = []
        var first = 0
        var window = 0
        let windows = Int(total / 2)
        while window < windows {
            let batch = window..<min(window + 5, windows)
            var weights: [[[Float]]] = []
            var offsets: [Double] = []
            var found: [(chunk: Int, slot: Int, voice: [Float])] = []
            for index in batch {
                let offset = Double(index) * 2
                while first < turns.count, turns[first].end <= offset { first += 1 }
                var slots: [Int: Int] = [:]
                var active = [Int](repeating: 0, count: 3)
                var mask = [[Float]](repeating: [0, 0, 0], count: frames)
                for turn in turns[first...] {
                    guard turn.start < offset + 10 else { break }
                    let slot = slots[turn.voice] ?? slots.count
                    guard slot < 3 else { continue }
                    slots[turn.voice] = slot
                    let from = max(0, Int((turn.start - offset) / frame))
                    let to = min(frames, Int((turn.end - offset) / frame))
                    guard from < to else { continue }
                    for place in from..<to { mask[place][slot] = 1 }
                    active[slot] += to - from
                }
                for (voice, slot) in slots.sorted(by: { $0.value < $1.value })
                where Double(active[slot]) * frame >= 1 {
                    drift[voice] = zip(drift[voice], random.vector(0.55)).map {
                        0.7 * $0 + 0.714 * $1
                    }
                    let odd = Int.random(in: 0..<20, using: &random) == 0
                    let extra = random.vector(odd ? 1.1 : 0)
                    let heard = (0..<256).map { centers[voice][$0] + drift[voice][$0] + extra[$0] }
                    found.append((index - batch.lowerBound, slot, heard))
                }
                weights.append(mask)
                offsets.append(offset)
            }
            let rho = try await plda.transform(found.map(\.voice))
            let analysis = WindowAnalysis(
                SegmentationOutput(
                    logProbs: [], speakerWeights: weights, numChunks: batch.count,
                    numFrames: frames, numSpeakers: 3, chunkOffsets: offsets, frameDuration: frame),
                zip(found, rho).map { item, rho in
                    TimedEmbedding(
                        chunkIndex: item.chunk, speakerIndex: item.slot, startFrame: 0,
                        endFrame: frames, frameWeights: [], startTime: offsets[item.chunk],
                        endTime: offsets[item.chunk] + 10, embedding256: item.voice, rho128: rho)
                })
            findings.keep(analysis)
            let began = LongMeetingBenchmark.clock.now
            live.take(analysis)
            times.append((LongMeetingBenchmark.clock.now - began) / batch.count)
            window = batch.upperBound
        }
        return (findings, (live, times))
    }
}

struct FastLinkage {
    struct Output {
        var rows: [Double] = []
        var exact = 0
        var rescans = 0
        var nearest: Duration = .zero
    }

    static let slack: Float = 1.2e-4

    static func linkage(_ data: [Double], count n: Int, dimension d: Int) -> Output {
        var output = Output()
        guard n > 1, d > 0 else { return output }
        var nodes = data + [Double](repeating: 0, count: (n - 1) * d)
        var alive = data.map(Float.init)
        var ids = Array(0..<n)
        var slots = [Int](repeating: -1, count: 2 * n - 1)
        for i in 0..<n { slots[i] = i }
        var norms = (0..<n).map { i in
            alive.withUnsafeBufferPointer { p in
                cblas_sdot(Int32(d), p.baseAddress! + i * d, 1, p.baseAddress! + i * d, 1)
            }
        }
        var members = [Double](repeating: 1, count: 2 * n - 1)
        var neighbor = [Int](repeating: 0, count: 2 * n - 1)
        var minimum = [Double](repeating: .infinity, count: 2 * n - 1)
        var near = [Float](repeating: 0, count: n)
        let began = LongMeetingBenchmark.clock.now

        func exact(_ i: Int, _ j: Int) -> Double {
            nodes.withUnsafeBufferPointer { p in
                let a = p.baseAddress! + i * d
                let b = p.baseAddress! + j * d
                var sum = 0.0
                for k in 0..<d {
                    let difference = a[k] - b[k]
                    sum.addProduct(difference, difference)
                }
                return sum
            }
        }

        let block = 256
        var products = [Float](repeating: 0, count: block * n)
        for from in stride(from: 0, to: n, by: block) {
            let to = min(from + block, n)
            alive.withUnsafeBufferPointer { p in
                cblas_sgemm(
                    CblasRowMajor, CblasNoTrans, CblasTrans, Int32(to - from), Int32(to), Int32(d),
                    -2, p.baseAddress! + from * d, Int32(d), p.baseAddress!, Int32(d), 0, &products,
                    Int32(n))
            }
            for i in max(from, 1)..<max(to, 1) {
                products.withUnsafeMutableBufferPointer { p in
                    let row = p.baseAddress! + (i - from) * n
                    vDSP_vadd(row, 1, norms, 1, row, 1, vDSP_Length(i))
                    var least: Float = 0
                    vDSP_minv(row, 1, &least, vDSP_Length(i))
                    each(row, i, within: least + slack) { j in
                        output.exact += 1
                        let distance = exact(i, j)
                        if distance < minimum[i] {
                            minimum[i] = distance
                            neighbor[i] = j
                        }
                    }
                }
            }
        }
        output.nearest = LongMeetingBenchmark.clock.now - began

        func search(_ node: Int, _ query: UnsafePointer<Float>, before limit: Int) {
            let count = ids.count
            alive.withUnsafeBufferPointer { p in
                cblas_sgemv(
                    CblasRowMajor, CblasNoTrans, Int32(count), Int32(d), -2, p.baseAddress!,
                    Int32(d), query, 1, 0, &near, 1)
            }
            near.withUnsafeMutableBufferPointer { p in
                vDSP_vadd(p.baseAddress!, 1, norms, 1, p.baseAddress!, 1, vDSP_Length(count))
            }
            var least = Float.infinity
            if limit > (ids.max() ?? 0) {
                vDSP_minv(near, 1, &least, vDSP_Length(count))
            } else {
                for slot in 0..<count where ids[slot] < limit { least = min(least, near[slot]) }
            }
            var best = Double.infinity
            var nearest = 0
            near.withUnsafeBufferPointer { p in
                each(p.baseAddress!, count, within: least + slack) { slot in
                    let j = ids[slot]
                    guard j < limit else { return }
                    output.exact += 1
                    let distance = exact(node, j)
                    if distance < best || (distance == best && j < nearest) {
                        best = distance
                        nearest = j
                    }
                }
            }
            minimum[node] = best
            neighbor[node] = nearest
        }

        func remove(_ node: Int) {
            let slot = slots[node]
            let last = ids.count - 1
            if slot != last {
                alive.withUnsafeMutableBufferPointer { p in
                    (p.baseAddress! + slot * d).update(from: p.baseAddress! + last * d, count: d)
                }
                norms[slot] = norms[last]
                ids[slot] = ids[last]
                slots[ids[slot]] = slot
            }
            ids.removeLast()
            slots[node] = -1
        }

        var size = n - 1
        var heap = Array(1..<n)
        var position = [Int](repeating: 0, count: 2 * n - 1)
        for slot in 0..<(n - 1) { position[slot + 1] = slot }
        func key(_ slot: Int) -> Double { minimum[heap[slot]] }
        func swapSlots(_ i: Int, _ j: Int) {
            heap.swapAt(i, j)
            position[heap[i]] = i
            position[heap[j]] = j
        }
        func up(_ from: Int) {
            var i = from
            while i > 0 {
                let parent = (i - 1) >> 1
                guard key(i) < key(parent) else { break }
                swapSlots(i, parent)
                i = parent
            }
        }
        func down(_ from: Int) {
            var i = from
            while true {
                var j = 2 * i + 1
                guard j < size else { break }
                if key(j) >= key(i) {
                    j += 1
                    if j >= size || key(j) >= key(i) { break }
                } else if j + 1 < size, key(j + 1) < key(j) {
                    j += 1
                }
                swapSlots(i, j)
                i = j
            }
        }
        var slot = size >> 1
        while slot > 0 {
            slot -= 1
            down(slot)
        }

        var start = 0
        var gone = [Bool](repeating: false, count: 2 * n)
        var merges: [(Int, Int, Double)] = []
        var query = [Float](repeating: 0, count: d)
        for i in n..<(2 * n - 1) {
            var first = heap[0]
            while gone[neighbor[first]] {
                output.rescans += 1
                for k in 0..<d { query[k] = Float(nodes[first * d + k]) }
                search(first, query, before: first)
                down(position[first])
                first = heap[0]
            }
            let second = neighbor[first]
            gone[first] = true
            gone[second] = true
            remove(first)
            remove(second)
            while gone[start] { start += 1 }
            merges.append((first, second, minimum[first]))
            guard i < 2 * (n - 1) else { continue }
            let a = members[first]
            let b = members[second]
            for k in 0..<d {
                let value =
                    (nodes[second * d + k] * b).addingProduct(nodes[first * d + k], a) / (a + b)
                nodes[i * d + k] = value
                query[k] = Float(value)
            }
            members[i] = a + b
            search(i, query, before: i)
            let place = ids.count
            alive.withUnsafeMutableBufferPointer { p in
                (p.baseAddress! + place * d).update(from: query, count: d)
            }
            norms[place] = cblas_sdot(Int32(d), query, 1, query, 1)
            ids.append(i)
            slots[i] = place

            let leaving = second < start ? start : second
            size -= 1
            position[heap[size]] = position[leaving]
            heap[position[leaving]] = heap[size]
            if key(size) <= minimum[leaving] {
                up(position[leaving])
            } else {
                down(position[leaving])
            }
            position[i] = position[first]
            heap[position[i]] = i
            if minimum[i] <= minimum[first] { up(position[i]) } else { down(position[i]) }
        }
        output.rows.reserveCapacity((n - 1) * 4)
        for (left, right, distance) in merges {
            let count =
                (left < n ? 1 : output.rows[(left - n) * 4 + 3])
                + (right < n ? 1 : output.rows[(right - n) * 4 + 3])
            output.rows += [
                Double(min(left, right)), Double(max(left, right)), distance.squareRoot(), count,
            ]
        }
        return output
    }

    private static func each(
        _ values: UnsafePointer<Float>, _ count: Int, within limit: Float, _ body: (Int) -> Void
    ) {
        var index = 0
        let raw = UnsafeRawPointer(values)
        while index + 16 <= count {
            let some = raw.loadUnaligned(fromByteOffset: index * 4, as: SIMD16<Float>.self)
            if any(some .<= limit) {
                for lane in 0..<16 where some[lane] <= limit { body(index + lane) }
            }
            index += 16
        }
        while index < count {
            if values[index] <= limit { body(index) }
            index += 1
        }
    }
}

enum FlatReconstruction {
    static func segments(
        _ findings: Findings, hard: [[Int]], centroids: [[Double]], config: OfflineDiarizerConfig
    ) -> [TimedSpeakerSegment] {
        let clusters = max(centroids.count, 1)
        let step = findings.frameDuration
        let end = findings.offsets.map { $0 + Double(findings.frames) * step }.max() ?? 0
        let total = max(1, Int(ceil(end / step)))
        var votes = [Int32](repeating: 0, count: total * clusters)
        var speaking = [Double](repeating: 0, count: total)
        var windows = [Double](repeating: 0, count: total)
        var masks = [Int](repeating: 0, count: 256)
        for (window, mask) in findings.masks.enumerated() {
            for bits in 0..<(1 << findings.speakers) {
                masks[bits] = (0..<findings.speakers).reduce(0) { all, speaker in
                    let cluster = hard[window][speaker]
                    return bits >> speaker & 1 == 1 && cluster >= 0 && cluster < clusters
                        ? all | 1 << cluster : all
                }
            }
            let offset = findings.offsets[window]
            for place in mask.indices {
                let time = offset + Double(place) * step
                let frame = min(max(Int((time / step).rounded()), 0), total - 1)
                let bits = Int(mask[place])
                speaking[frame] += Double(bits.nonzeroBitCount)
                windows[frame] += 1
                var on = masks[bits]
                while on != 0 {
                    votes[frame * clusters + on.trailingZeroBitCount] += 1
                    on &= on - 1
                }
            }
        }
        let most = min(clusters, findings.speakers)
        let embeddings = centroids.map { $0.map { Float($0) } }
        var open = [Int](repeating: -1, count: clusters)
        var score = [Double](repeating: 0, count: clusters)
        var raw: [TimedSpeakerSegment] = []
        func close(_ cluster: Int, at end: Double, frame: Int) {
            let start = Double(open[cluster]) * step
            guard end > start else { return }
            raw.append(
                TimedSpeakerSegment(
                    speakerId: "S\(cluster + 1)", embedding: embeddings[cluster],
                    startTimeSeconds: Float(start), endTimeSeconds: Float(end),
                    qualityScore: Float(
                        min(max(score[cluster] / Double(frame - open[cluster]), 0), 1))))
            open[cluster] = -1
            score[cluster] = 0
        }
        for frame in 0..<total {
            var chosen = 0
            if windows[frame] > 0 {
                let mean = (speaking[frame] / windows[frame]).rounded(.toNearestOrEven)
                for _ in 0..<min(max(Int(mean), 0), most) {
                    var best = -1
                    for cluster in 0..<clusters where chosen >> cluster & 1 == 0 {
                        if best < 0
                            || votes[frame * clusters + cluster] > votes[frame * clusters + best]
                        {
                            best = cluster
                        }
                    }
                    chosen |= 1 << best
                }
            }
            for cluster in 0..<clusters {
                if chosen >> cluster & 1 == 1 {
                    if open[cluster] < 0 { open[cluster] = frame }
                    if votes[frame * clusters + cluster] > 0 { score[cluster] += 1 }
                } else if open[cluster] >= 0 {
                    close(cluster, at: Double(frame) * step, frame: frame)
                }
            }
        }
        for cluster in 0..<clusters where open[cluster] >= 0 {
            close(cluster, at: Double(total - 1) * step + step, frame: total)
        }
        return joined(raw, config)
    }

    private static func before(_ one: TimedSpeakerSegment, _ other: TimedSpeakerSegment) -> Bool {
        (one.startTimeSeconds, one.endTimeSeconds, one.speakerId)
            < (other.startTimeSeconds, other.endTimeSeconds, other.speakerId)
    }

    private static func joined(
        _ raw: [TimedSpeakerSegment], _ config: OfflineDiarizerConfig
    ) -> [TimedSpeakerSegment] {
        let gap = max(config.minGapDuration, config.segmentationMinDurationOff)
        var joined: [TimedSpeakerSegment] = []
        for next in raw.sorted(by: before) {
            guard let last = joined.last, last.speakerId == next.speakerId,
                Double(next.startTimeSeconds) - Double(last.endTimeSeconds) <= gap
            else {
                joined.append(next)
                continue
            }
            let one = Double(last.durationSeconds)
            let two = Double(next.durationSeconds)
            let weighted = Double(last.qualityScore) * one + Double(next.qualityScore) * two
            let quality =
                one + two > 0
                ? weighted / (one + two) : Double((last.qualityScore + next.qualityScore) / 2)
            joined[joined.count - 1] = TimedSpeakerSegment(
                speakerId: last.speakerId, embedding: last.embedding,
                startTimeSeconds: last.startTimeSeconds,
                endTimeSeconds: max(last.endTimeSeconds, next.endTimeSeconds),
                qualityScore: Float(min(max(quality, 0), 1)))
        }
        let least = max(Float(config.minSegmentDuration), Float(config.segmentationMinDurationOn))
        return joined.sorted(by: before).filter {
            $0.endTimeSeconds - $0.startTimeSeconds >= least
        }
    }
}
