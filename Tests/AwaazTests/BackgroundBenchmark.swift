import AVFAudio
import Accelerate
import AwaazAudio
import AwaazCore
import AwaazMeetings
import AwaazSpeech
import AwaazTestSupport
import AwaazWriting
import Darwin
import Foundation
import Synchronization
import Testing

@testable import Awaaz
@testable import AwaazParakeet
@testable import AwaazSpeakers
@testable import AwaazStore

nonisolated enum Mem {
    static let clock = ContinuousClock()

    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1e6 : -1
    }

    static func heap() -> Double {
        var stats = malloc_statistics_t()
        malloc_zone_statistics(nil, &stats)
        return Double(stats.size_in_use) / 1e6
    }

    static func settle() { malloc_zone_pressure_relief(nil, 0) }

    static func ms(_ duration: Duration) -> String {
        String(format: "%.1f ms", duration / .milliseconds(1))
    }

    static func mb(_ value: Double) -> String { String(format: "%.1f MB", value) }

    static func say(_ line: String) {
        print("BENCH \(line)")
        fflush(stdout)
    }

    static func median(_ all: [Duration]) -> Duration { all.sorted()[all.count / 2] }
}

nonisolated final class Peak: Sendable {
    private let state = Mutex((most: 0.0, live: 0.0, stop: false))
    let base: Double
    let start: Double

    init() {
        Mem.settle()
        base = Mem.footprint()
        start = Mem.heap()
        Thread.detachNewThread { [weak self] in
            while let self, self.sample() { usleep(1000) }
        }
    }

    private func sample() -> Bool {
        let now = Mem.footprint()
        let heap = Mem.heap()
        return state.withLock {
            $0.most = max($0.most, now)
            $0.live = max($0.live, heap)
            return !$0.stop
        }
    }

    func end() -> String {
        _ = sample()
        return state.withLock {
            $0.stop = true
            return "heap +\(Mem.mb($0.live - start)) footprint +\(Mem.mb($0.most - base))"
        }
    }
}

nonisolated final class Sent: Sendable {
    private let count = Mutex(0)

    func next() -> Int {
        count.withLock {
            $0 += 1
            return $0 - 1
        }
    }
}

nonisolated struct WordsWhole: WholeTakeHearing {
    func transcribeWithTimings(
        _ samples: [Float]
    ) async throws -> WholeUnifiedEngine.TranscriptionWithTimings {
        let seconds = Double(samples.count) / 16_000
        let timings = stride(from: 0.1, to: seconds - 0.4, by: 0.4).map { start in
            TokenTiming(
                token: " word", tokenId: 0, startTime: start, endTime: start + 0.2, confidence: 1)
        }
        return WholeUnifiedEngine.TranscriptionWithTimings(text: "", tokenTimings: timings)
    }
}

nonisolated struct FastLinkage {
    static let slack: Float = 1e-4
    let n: Int
    let d: Int
    let exact: UnsafeMutablePointer<Double>
    let packed: UnsafeMutablePointer<Float>
    let square: UnsafeMutablePointer<Float>
    let scratch: UnsafeMutablePointer<Float>
    var nodes: [Int]
    var place: [Int]
    var used: Int
    var alive: [Bool]
    var members: [Double]
    var neighbor: [Int]
    var least: [Double]
    var heap: [Int]
    var position: [Int]
    var heapSize: Int

    init(_ data: [Double], count n: Int, dimension d: Int) {
        self.n = n
        self.d = d
        let all = 2 * n - 1
        exact = .allocate(capacity: all * d)
        exact.initialize(repeating: 0, count: all * d)
        packed = .allocate(capacity: all * d)
        packed.initialize(repeating: 0, count: all * d)
        square = .allocate(capacity: all)
        square.initialize(repeating: .infinity, count: all)
        scratch = .allocate(capacity: all)
        scratch.initialize(repeating: 0, count: all)
        for index in data.indices {
            exact[index] = data[index]
            packed[index] = Float(data[index])
        }
        nodes = Array(0..<n) + [Int](repeating: 0, count: n - 1)
        place = Array(0..<n) + [Int](repeating: 0, count: n - 1)
        used = n
        alive = [Bool](repeating: true, count: all)
        members = [Double](repeating: 1, count: all)
        neighbor = [Int](repeating: 0, count: all)
        least = [Double](repeating: 0, count: all)
        heap = Array(1..<n)
        position = [Int](repeating: 0, count: all)
        heapSize = n - 1
        for slot in 0..<(n - 1) { position[slot + 1] = slot }
        for index in 0..<n { square[index] = norm(at: index) }
    }

    func norm(at slot: Int) -> Float {
        var sum: Float = 0
        vDSP_svesq(packed + slot * d, 1, &sum, vDSP_Length(d))
        return sum
    }

    func distance(_ i: Int, _ j: Int) -> Double {
        let a = exact + i * d
        let b = exact + j * d
        var sum = 0.0
        for k in 0..<d {
            let difference = a[k] - b[k]
            sum.addProduct(difference, difference)
        }
        return sum
    }

    func nearest(_ node: Int, among count: Int) -> (Int, Double) {
        var minusTwo: Float = -2
        var lowest: Float = 0
        vDSP_vsma(scratch, 1, &minusTwo, square, 1, scratch, 1, vDSP_Length(count))
        vDSP_minv(scratch, 1, &lowest, vDSP_Length(count))
        let limit = lowest + Self.slack
        var best = Double.infinity
        var found = 0
        for slot in 0..<count where scratch[slot] <= limit {
            let value = distance(node, nodes[slot])
            if value < best {
                best = value
                found = nodes[slot]
            }
        }
        return (found, best)
    }

    func scan(_ node: Int, among count: Int) -> (Int, Double) {
        cblas_sgemv(
            CblasRowMajor, CblasNoTrans, Int32(count), Int32(d), 1, packed, Int32(d),
            packed + place[node] * d, 1, 0, scratch, 1)
        return nearest(node, among: count)
    }

    mutating func remove(_ node: Int) {
        alive[node] = false
        square[place[node]] = .infinity
    }

    mutating func compact(_ living: Int) {
        guard used > 64, living * 4 < used * 3 else { return }
        var next = 0
        for slot in 0..<used where alive[nodes[slot]] {
            if next != slot {
                memcpy(packed + next * d, packed + slot * d, d * MemoryLayout<Float>.size)
                nodes[next] = nodes[slot]
                square[next] = square[slot]
                place[nodes[next]] = next
            }
            next += 1
        }
        used = next
    }

    func key(_ slot: Int) -> Double { least[heap[slot]] }

    mutating func swapSlots(_ i: Int, _ j: Int) {
        heap.swapAt(i, j)
        position[heap[i]] = i
        position[heap[j]] = j
    }

    mutating func up(_ from: Int) {
        var i = from
        while i > 0 {
            let parent = (i - 1) >> 1
            guard key(i) < key(parent) else { break }
            swapSlots(i, parent)
            i = parent
        }
    }

    mutating func down(_ from: Int) {
        var i = from
        while true {
            var j = 2 * i + 1
            guard j < heapSize else { break }
            if key(j) >= key(i) {
                j += 1
                if j >= heapSize || key(j) >= key(i) { break }
            } else if j + 1 < heapSize, key(j + 1) < key(j) {
                j += 1
            }
            swapSlots(i, j)
            i = j
        }
    }

    mutating func run() -> [Double] {
        let block = 256
        let products = UnsafeMutablePointer<Float>.allocate(capacity: block * n)
        defer {
            products.deallocate()
            exact.deallocate()
            packed.deallocate()
            square.deallocate()
            scratch.deallocate()
        }
        for low in stride(from: 0, to: n, by: block) {
            let high = min(low + block, n)
            cblas_sgemm(
                CblasRowMajor, CblasNoTrans, CblasTrans, Int32(high - low), Int32(high), Int32(d),
                1, packed + low * d, Int32(d), packed, Int32(d), 0, products, Int32(n))
            for i in max(low, 1)..<high {
                scratch.update(from: products + (i - low) * n, count: i)
                let (near, best) = nearest(i, among: i)
                neighbor[i] = near
                least[i] = best
            }
        }
        for slot in stride(from: heapSize >> 1, to: 0, by: -1) { down(slot - 1) }
        var merges: [(Int, Int, Double)] = []
        var living = n
        for i in n..<(2 * n - 1) {
            var first = heap[0]
            while !alive[neighbor[first]] {
                let (near, best) = scan(first, among: place[first])
                neighbor[first] = near
                least[first] = best
                down(position[first])
                first = heap[0]
            }
            let second = neighbor[first]
            remove(first)
            remove(second)
            merges.append((first, second, least[first]))
            guard i < 2 * (n - 1) else { continue }
            living -= 1
            let a = members[first]
            let b = members[second]
            let slot = used
            for k in 0..<d {
                let value =
                    (exact[second * d + k] * b).addingProduct(exact[first * d + k], a) / (a + b)
                exact[i * d + k] = value
                packed[slot * d + k] = Float(value)
            }
            members[i] = a + b
            nodes[slot] = i
            place[i] = slot
            square[slot] = norm(at: slot)
            let (near, best) = scan(i, among: slot)
            used += 1
            neighbor[i] = near
            let start = nodes.first { alive[$0] }!
            drop(second < start ? start : second)
            position[i] = position[first]
            heap[position[i]] = i
            least[i] = best
            if best <= least[first] { up(position[i]) } else { down(position[i]) }
            compact(living)
        }
        var rows: [Double] = []
        for (left, right, distance) in merges {
            let size =
                (left < n ? 1 : rows[(left - n) * 4 + 3])
                + (right < n ? 1 : rows[(right - n) * 4 + 3])
            rows += [
                Double(min(left, right)), Double(max(left, right)), distance.squareRoot(), size,
            ]
        }
        return rows
    }

    mutating func drop(_ node: Int) {
        heapSize -= 1
        position[heap[heapSize]] = position[node]
        heap[position[node]] = heap[heapSize]
        if key(heapSize) <= least[node] {
            up(position[node])
        } else {
            down(position[node])
        }
    }
}

// ADR 0016 D28
@Suite(
    .serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct BackgroundBenchmark {

    nonisolated static func voices(_ count: Int, noise: Double) -> [Double] {
        var random = SystemSeed(state: 7)
        let d = 256
        func normal() -> Double {
            let u = Double.random(in: 1e-12..<1, using: &random)
            let v = Double.random(in: 0..<1, using: &random)
            return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
        }
        let people = (0..<6).map { _ in (0..<d).map { _ in normal() } }
        var data: [Double] = []
        data.reserveCapacity(count * d)
        for index in 0..<count {
            let person = people[(index / 9) % 6]
            let row = person.map { $0 + noise * normal() }
            let norm = row.reduce(0) { $0 + $1 * $1 }.squareRoot()
            data += row.map { Double(Float($0 / norm)) }
        }
        return data
    }

    nonisolated struct SystemSeed: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
    }

    // ADR 0016 D4
    @Test(arguments: [1170, 2340, 4680], [0.6, 2.0])
    nonisolated func endSortLinkage(count: Int, noise: Double) {
        let data = Self.voices(count, noise: noise)
        let repeats = count <= 2340 ? 5 : count <= 4680 ? 3 : 1
        var now: [Duration] = []
        var fast: [Duration] = []
        var rows: [Double]?
        var other: [Double] = []
        for _ in 0..<(count > 8000 ? 0 : repeats) {
            now.append(
                Mem.clock.measure {
                    rows = CentroidLinkage.linkage(data, count: count, dimension: 256)
                })
        }
        for _ in 0..<max(repeats, 3) {
            fast.append(
                Mem.clock.measure {
                    var linkage = FastLinkage(data, count: count, dimension: 256)
                    other = linkage.run()
                })
        }
        let present =
            now.isEmpty
            ? "not run"
            : "median \(Mem.ms(Mem.median(now))) max \(Mem.ms(now.max()!)) n=\(now.count), same rows \(rows == other)"
        Mem.say(
            "linkage \(count) embeddings noise \(noise): now \(present); blas median \(Mem.ms(Mem.median(fast))) max \(Mem.ms(fast.max()!)) n=\(fast.count)"
        )
    }

    // ADR 0001 D11
    @Test(arguments: [20, 600, 3600])
    nonisolated func takeMemory(seconds: Int) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: folder.appending(
                path: ModelNames.ParakeetUnified.offlineEncoderFile(precision: .int8)),
            withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let vocab = folder.appending(path: "vocab.json")
        try Data(#"{"0": "a"}"#.utf8).write(to: vocab)
        let gate = EncoderGate()
        await gate.release()
        let unified = UnifiedRecognizer(
            modelsDirectory: folder,
            loadLive: { @concurrent _, latency in
                try LiveUnifiedEngine(
                    config: latency.config, encoder: GatedEncoder(gate: gate), vocab: vocab)
            },
            loadWhole: { @concurrent _ in WordsWhole() })
        await unified.setRollingPass(true)
        await unified.warmUp()
        let peak = Peak()
        _ = try await unified.start(locale: Locale(identifier: "en_US"), vocabulary: [])
        let tone = ToneCapture.tone(seconds: 1)
        let sent = Sent()
        let stream = AsyncStream<CapturedBuffer> {
            let index = sent.next()
            guard index < seconds * 10 else { return nil }
            if index % 100 == 99 {
                let due = Int((Double(index) / 10 - 9) / 0.56)
                var tries = 0
                while await gate.calls < due, tries < 200_000 {
                    tries += 1
                    await Task.yield()
                }
            }
            return tone[index % 10]
        }
        let pump = AudioPump(
            takeID: UUID(), recognizer: unified, audioURL: nil, pressedAt: .now, levels: { _ in })
        let fed = Mem.clock.now
        let audio = await pump.run(stream)
        let feeding = Mem.clock.now - fed
        let held = Mem.heap() - peak.start
        let released = Mem.clock.now
        await unified.released()
        let text = try await unified.finish()
        let answer = Mem.clock.now - released
        await unified.untilPutAway()
        let most = peak.end()
        Mem.say(
            "take \(seconds) s: heap held at release \(Mem.mb(held)), peak \(most), feed \(Mem.ms(feeding)), release to text with instant engines \(Mem.ms(answer)), \(audio.samples.count / 16_000) s kept, \(text.count) characters"
        )
    }

    // ADR 0017 D2
    @Test nonisolated func meetingAudioHeldOverEightHours() throws {
        let step = 0.02
        let frames = AVAudioFrameCount(320)
        func buffer(_ loud: Bool) -> AVAudioPCMBuffer {
            let made = AVAudioPCMBuffer(pcmFormat: CaptureStream.format, frameCapacity: frames)!
            made.frameLength = frames
            for frame in 0..<320 {
                made.floatChannelData![0][frame] =
                    loud ? 0.3 * Float(sin(2 * Double.pi * 220 * Double(frame) / 16_000)) : 0
            }
            return made
        }
        let loud = buffer(true)
        let quiet = buffer(false)
        let loudLevel = AudioLevel(measuring: loud)
        let quietLevel = AudioLevel(measuring: quiet)
        let origin = 1_000.0
        let anchor = AVAudioTime.hostTime(forSeconds: origin)
        var cutter = PhraseCutter()
        var take = TrackTake()
        var most = 0.0
        var segments = 0
        let peak = Peak()
        let began = Mem.clock.now
        for index in 0..<(8 * 3600 * 50) {
            let at = Double(index) * step
            let speaks = at.truncatingRemainder(dividingBy: 6) < 5
            let captured = CapturedBuffer(
                buffer: speaks ? loud : quiet,
                time: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: origin + at)),
                level: speaks ? loudLevel : quietLevel)
            for event in cutter.add(captured) {
                switch event {
                case .audio(let start, let samples):
                    take.add(samples, at: MeetingCoordinator.seconds(start, since: anchor))
                case .opened(let start):
                    take.open(at: MeetingCoordinator.seconds(start, since: anchor))
                case .ended(let end, _):
                    take.end(at: MeetingCoordinator.seconds(end, since: anchor))
                case .cut(let start):
                    take.cut(at: MeetingCoordinator.seconds(start, since: anchor))
                }
            }
            _ = take.hold(atMost: 300)
            most = max(most, take.seconds)
            while let window = take.next {
                let seconds = Double(window.samples.count) / 16_000
                let words = stride(from: 0.1, to: max(seconds - 0.3, 0.1), by: 0.4).map {
                    HeardWord(text: "word", start: $0, end: $0 + 0.2, confidence: 1)
                }
                if take.heard(HeardPiece(words: words), in: window) != nil { segments += 1 }
            }
            let done = index + 1
            if done == 3600 * 50 || done == 3 * 3600 * 50 || done == 8 * 3600 * 50 {
                Mem.say(
                    "meeting track \(done / 180_000) h: heap grew \(Mem.mb(Mem.heap() - peak.start)), most audio held \(String(format: "%.1f", most)) s, \(segments) segments, wall \(Mem.ms(Mem.clock.now - began))"
                )
            }
        }
        Mem.say("meeting track 8 h: peak growth \(peak.end())")
    }

    // ADR 0017 D22
    @Test func panelRowsOverALongMeeting() {
        for lines in [900, 1800, 2700, 7200] {
            let base = Mem.heap()
            var excerpt = MeetingExcerpt()
            func line(_ index: Int) -> HeardLine {
                HeardLine(
                    track: index % 3 == 0 ? .you : .call, start: Double(index) * 4,
                    end: Double(index) * 4 + 3, words: [],
                    text: "a made up line of the call number \(index) with ten words",
                    level: 0.1, phrase: index)
            }
            for index in 0..<lines { excerpt.add([line(index)], stored: [Int64(index)]) }
            let held = Mem.heap() - base
            var each: [Duration] = []
            for index in lines..<(lines + 50) {
                let made = line(index)
                each.append(
                    Mem.clock.measure {
                        excerpt.add([made], stored: [Int64(index)])
                        _ = excerpt.shown
                        var labelled = excerpt
                        if labelled.label(by: LiveVoices()) { excerpt = labelled }
                        _ = excerpt.shown
                    })
            }
            Mem.say(
                "panel \(lines) lines: holds \(Mem.mb(held)), one new line median \(Mem.ms(Mem.median(each))) max \(Mem.ms(each.max()!))"
            )
        }
    }

    // ADR 0011 D140
    @Test func whatStaysInMemoryAtRest() throws {
        let words = (0..<2000).map { "Zor\($0 % 7)vex\(String($0, radix: 26))" }
        var base = Mem.heap()
        var small: DictionaryMatcher? = DictionaryMatcher(words: Array(words.prefix(200)))
        Mem.say("common word lists and a 200 word matcher: \(Mem.mb(Mem.heap() - base)) heap")
        base = Mem.heap()
        var large: DictionaryMatcher? = DictionaryMatcher(words: words)
        Mem.say("a 2000 word matcher: \(Mem.mb(Mem.heap() - base)) heap")
        _ = (small, large)
        small = nil
        large = nil
        try Self.withStore { store in
            let said = "please move the review to the later slot and tell the others about it "
            for index in 0..<4000 {
                let text = String(repeating: said, count: 1 + index % 4)
                try store.save(
                    TakeRecord(
                        startedAt: Date(timeIntervalSinceReferenceDate: Double(index) * 1800),
                        durationMs: 9000, rawText: text, finalText: text, mode: .dictate,
                        appBundleID: "com.example.notes", appName: "Notes", windowTitle: nil,
                        receipt: nil, levels: [UInt8](repeating: 90, count: 112),
                        microphone: "Built-in", microphoneTransport: "builtIn"),
                    audioData: nil)
            }
            Mem.settle()
            base = Mem.heap()
            let history = HistoryModel()
            history.store = store
            Mem.say(
                "history model, \(history.rows.count) rows of 4000 takes: \(Mem.mb(Mem.heap() - base)) heap"
            )
            while history.hasOlder, history.rows.count < 4000 { history.loadOlder() }
            Mem.say(
                "history model scrolled to \(history.rows.count) rows: \(Mem.mb(Mem.heap() - base)) heap"
            )
        }
    }

    nonisolated static func withStore(_ body: (TakeStore) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(TakeStore(directory: folder, custody: InMemoryKeyCustody()))
    }

    nonisolated static func hour(_ number: Int) -> StoredMeeting {
        let speakers = (1...4).map { MeetingSpeakerRecord(label: $0) }
        let said = "we said ten made up words on this single line"
        let lines = (0..<900).map { index in
            let start = Double(index) * 4
            return MeetingLineRecord(
                id: Int64(number * 900 + index + 1), track: .call,
                speakerID: speakers[index % 4].id, start: start, end: start + 3.5, heard: said,
                text: said,
                words: said.split(separator: " ").enumerated().map { place, word in
                    MeetingWord(
                        text: String(word), start: start + Double(place) * 0.35,
                        end: start + Double(place) * 0.35 + 0.3)
                })
        }
        let meeting = MeetingRecord(
            startedAt: Date(timeIntervalSinceReferenceDate: Double(number) * 86_400),
            title: "Standup", appBundleID: "com.example.call", appName: "Call", state: .ready,
            locale: "en-US")
        return StoredMeeting(
            meeting: meeting, speakers: speakers, lines: lines, names: [], marks: [])
    }

    // ADR 0007 D82
    @Test(arguments: [25, 100, 200])
    nonisolated func exportOfMeetings(hours: Int) throws {
        try Self.withStore { store in
            var ids: [UUID] = []
            for number in 0..<hours {
                let made = Self.hour(number)
                ids.append(made.meeting.id)
                try store.restore(made)
            }
            let folder = FileManager.default.temporaryDirectory.appending(
                path: "awaaz-export-bench-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let streamed = Peak()
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true)
            let output = folder.appending(path: "streamed.json")
            let fast = try Mem.clock.measure {
                FileManager.default.createFile(
                    atPath: output.path(percentEncoded: false), contents: Data("[".utf8))
                let handle = try FileHandle(forWritingTo: output)
                try handle.seekToEnd()
                for (index, id) in ids.enumerated() {
                    try autoreleasepool {
                        guard let one = try store.storedMeeting(id: id) else { return }
                        if index > 0 { try handle.write(contentsOf: Data(",\n".utf8)) }
                        try handle.write(contentsOf: Exporter.encoder.encode(one))
                    }
                }
                try handle.write(contentsOf: Data("]".utf8))
                try handle.close()
            }
            let least = streamed.end()

            let peak = Peak()
            var target = folder
            let took = try Mem.clock.measure {
                try autoreleasepool {
                    target = try Exporter(store: store).exportAll(to: folder)
                }
            }
            let most = peak.end()
            let file = target.appending(path: "meetings.json")
            let size =
                try FileManager.default.attributesOfItem(
                    atPath: file.path(percentEncoded: false))[.size] as? Int ?? 0
            Mem.say(
                "export \(hours) h of meetings: peak \(most) in \(Mem.ms(took)), meetings.json \(Mem.mb(Double(size) / 1e6)); one at a time peak \(least) in \(Mem.ms(fast))"
            )
        }
    }

    // ADR 0007 D13
    @Test nonisolated func savingAndReadingAnHourOfAudio() throws {
        try Self.withStore { store in
            let audio = Data((0..<16_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
            let take = TakeRecord(
                startedAt: Date(timeIntervalSinceReferenceDate: 0), durationMs: 3_600_000,
                rawText: "a", finalText: "a", mode: .dictate, appBundleID: nil, appName: nil,
                windowTitle: nil, receipt: nil, levels: [], microphone: nil,
                microphoneTransport: nil)
            let saving = Peak()
            let saved = try Mem.clock.measure { try store.save(take, audioData: audio) }
            let savePeak = saving.end()
            let reading = Peak()
            let read = try Mem.clock.measure { _ = try store.audio(for: take.id) }
            Mem.say(
                "16 MB take audio: save peak \(savePeak) in \(Mem.ms(saved)), read peak \(reading.end()) in \(Mem.ms(read))"
            )
        }
    }

    // ADR 0004 D59
    @Test func hundredsOfTakesLeaveNothing() async throws {
        let takes = 300
        try await HotkeyTakeTests().withRig(
            recognizer: FakeRecognizer(takes: ["please move the review to the later slot"])
        ) { rig in
            var marks: [String] = []
            for index in 0..<takes {
                let at = Double(index) * 20
                let fed = rig.recognizer.fed
                HotkeyTakeTests().doubleTap(rig.key, at: at)
                try #require(
                    await eventually { rig.showsLockedTake && rig.recognizer.fed >= fed + 10 },
                    "take \(index) did not start: \(rig.recognizer.sessionsStarted) sessions")
                rig.key.tap(at: at + 5)
                try #require(
                    await eventually {
                        rig.isAtRest && rig.recognizer.sessionsStarted == index + 1
                    },
                    "take \(index) did not end: \(rig.recognizer.sessionsStarted) sessions")
                if [50, 100, 200, 300].contains(index + 1) {
                    Mem.settle()
                    marks.append(
                        "\(index + 1): heap \(Mem.mb(Mem.heap())) footprint \(Mem.mb(Mem.footprint()))"
                    )
                }
            }
            Mem.say("takes \(marks.joined(separator: ", "))")
        }
    }
}
