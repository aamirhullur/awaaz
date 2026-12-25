import AwaazTestSupport
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AwaazParakeet

final class FileServer: Sendable {
    enum Cut: Sendable {
        case whole
        case drop(after: Int)
        case stall(after: Int)
    }

    struct Served: Sendable {
        var starts: [Int] = []
        var sent = 0
    }

    let port: UInt16
    private let listener: Int32
    private let file: Int32
    private let size: Int
    private let plan: @Sendable (Int) -> Cut
    private let state = Mutex(Served())

    var served: Served { state.withLock { $0 } }
    var url: URL { URL(string: "http://127.0.0.1:\(port)/model.aar")! }

    init(_ path: String, plan: @escaping @Sendable (Int) -> Cut) throws {
        file = open(path, O_RDONLY)
        size = Int(lseek(file, 0, SEEK_END))
        self.plan = plan
        let opened = socket(AF_INET, SOCK_STREAM, 0)
        listener = opened
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let made = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(opened, $0, length) == 0 && Darwin.listen(opened, 8) == 0
                    && getsockname(opened, $0, &length) == 0
            }
        }
        try #require(made)
        port = UInt16(bigEndian: address.sin_port)
        Thread.detachNewThread { [self] in
            while true {
                let peer = accept(listener, nil, nil)
                guard peer >= 0 else { return }
                Thread.detachNewThread { [self] in answer(peer) }
            }
        }
    }

    func stop() { Darwin.close(listener) }

    private func answer(_ peer: Int32) {
        defer { Darwin.close(peer) }
        var on: Int32 = 1
        _ = setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var head: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 256 * 1024)
        while !String(decoding: head, as: UTF8.self).contains("\r\n\r\n") {
            let count = Darwin.read(peer, &chunk, 4096)
            guard count > 0 else { return }
            head += chunk[..<count]
        }
        var start = 0
        let lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n")
        for line in lines where line.lowercased().hasPrefix("range: bytes=") {
            start = Int(line.dropFirst("range: bytes=".count).dropLast()) ?? 0
        }
        let index = state.withLock { state in
            state.starts.append(start)
            return state.starts.count - 1
        }
        let status = start > 0 ? "206 Partial Content" : "200 OK"
        let range = start > 0 ? "Content-Range: bytes \(start)-\(size - 1)/\(size)\r\n" : ""
        let reply = Array(
            "HTTP/1.1 \(status)\r\nContent-Length: \(size - start)\r\n\(range)Accept-Ranges: bytes\r\nConnection: close\r\n\r\n"
                .utf8)
        guard Darwin.write(peer, reply, reply.count) == reply.count else { return }
        let cut = plan(index)
        var left = size - start
        switch cut {
        case .whole: break
        case .drop(let after), .stall(let after): left = min(left, after)
        }
        var place = start
        while left > 0 {
            let count = pread(file, &chunk, min(chunk.count, left), off_t(place))
            guard count > 0 else { return }
            var written = 0
            while written < count {
                let sent = chunk[written..<count].withUnsafeBytes {
                    Darwin.write(peer, $0.baseAddress, $0.count)
                }
                guard sent > 0 else { return }
                written += sent
            }
            place += count
            left -= count
            state.withLock { $0.sent += count }
        }
        if case .stall = cut { _ = Darwin.read(peer, &chunk, 1) }
    }
}

@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1"))
struct NetworkDownloadBenchmark {
    struct Run {
        var download = Duration.zero
        var verify = Duration.zero
        var unpack = Duration.zero
        var total = Duration.zero
        var presses = 1
        var failures: [ModelDownloader.Failure] = []
        var ready = false
    }

    static func ms(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        return String(format: "%.1f ms", Double(seconds) * 1000 + Double(attoseconds) / 1e15)
    }

    static func usage() -> (cpu: Double, peak: Double) {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        var spent = Darwin.rusage()
        getrusage(RUSAGE_SELF, &spent)
        let cpu =
            Double(spent.ru_utime.tv_sec + spent.ru_stime.tv_sec)
            + Double(spent.ru_utime.tv_usec + spent.ru_stime.tv_usec) / 1e6
        return (cpu, Double(info.ri_lifetime_max_phys_footprint) / 1_048_576)
    }

    static func load(
        _ archive: ModelArchive, from source: URL, into folder: URL,
        configuration: URLSessionConfiguration = .default, presses limit: Int = 20
    ) async -> Run {
        try? FileManager.default.removeItem(at: folder)
        let loading = ModelDownloader(
            archive: archive, source: source, folder: folder, configuration: configuration)
        let clock = ContinuousClock()
        var run = Run()
        let began = clock.now
        var verifying = began
        var unpacking = began
        while true {
            let updates = await loading.updates()
            await loading.start()
            states: for await state in updates.dropFirst() {
                switch state {
                case .verifying:
                    verifying = clock.now
                    run.download = verifying - began
                case .unpacking:
                    unpacking = clock.now
                    run.verify = unpacking - verifying
                case .ready:
                    run.unpack = clock.now - unpacking
                    run.ready = true
                    break states
                case .failed(let failure):
                    run.failures.append(failure)
                    break states
                case .idle, .downloading: continue
                }
            }
            await loading.finished()
            if run.ready || run.presses >= limit { break }
            run.presses += 1
        }
        run.total = clock.now - began
        return run
    }

    static func report(_ name: String, _ run: Run, _ server: FileServer, size: Int64) {
        let served = server.served
        let percent = served.starts.map { Int(Double($0) / Double(size) * 100) }
        print(
            "BENCH download \(name): total \(ms(run.total)) download \(ms(run.download)) verify \(ms(run.verify)) unpack \(ms(run.unpack)) ready \(run.ready) presses \(run.presses) failures \(run.failures) requests \(served.starts.count) starts% \(percent) sent \(String(format: "%.3f", Double(served.sent) / Double(size)))x"
        )
    }

    @Test func theWholeDownload() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "awaaz-bench-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = root.appending(path: "source/model")
        try FileManager.default.createDirectory(at: model, withIntermediateDirectories: true)
        let weights = model.appending(path: "weights.bin")
        try #require(
            FileManager.default.createFile(
                atPath: weights.path(percentEncoded: false), contents: nil))
        let output = try FileHandle(forWritingTo: weights)
        var noise = Data(count: 8 << 20)
        for _ in 0..<66 {
            noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
            try output.write(contentsOf: noise)
        }
        try output.close()
        let packed = root.appending(path: "source/model.aar")
        let path = packed.path(percentEncoded: false)
        let aa = try await ChildProcess.run(
            URL(filePath: "/usr/bin/aa"),
            ["archive", "-d", model.path(percentEncoded: false), "-o", path])
        try #require(aa.succeeded, "\(aa.report)")
        let size = try #require(
            try FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64)
        let archive = ModelArchive(
            name: "bench-model", fileName: "bench.aar",
            sha256: try await ModelDownloader.sha256(of: packed), byteCount: size,
            url: URL(string: "https://example.invalid/m.aar")!)
        print("BENCH archive \(size) bytes, the pinned one is \(ModelArchive.english.byteCount)")
        let folder = root.appending(path: "models")

        for round in 1...3 {
            let server = try FileServer(path) { _ in .whole }
            let before = Self.usage()
            let run = await Self.load(archive, from: server.url, into: folder)
            let after = Self.usage()
            Self.report("clean \(round)", run, server, size: size)
            print(
                "BENCH download clean \(round): cpu \(String(format: "%.2f", after.cpu - before.cpu)) s, peak footprint \(Int(after.peak)) MB"
            )
            server.stop()
        }
        for share in [10, 50, 95] {
            let server = try FileServer(path) { index in
                index == 0 ? .drop(after: Int(size) * share / 100) : .whole
            }
            let run = await Self.load(archive, from: server.url, into: folder)
            Self.report("dropped once at \(share)%", run, server, size: size)
            server.stop()
        }
        for pieces in [5, 10, 20, 40] {
            let server = try FileServer(path) { _ in .drop(after: Int(size) / pieces + 1) }
            let run = await Self.load(archive, from: server.url, into: folder)
            Self.report("dropped every 1/\(pieces)", run, server, size: size)
            server.stop()
        }
        for timeout in [nil, 10.0] {
            let server = try FileServer(path) { index in
                index == 0 ? .stall(after: Int(size) / 2) : .whole
            }
            let configuration = URLSessionConfiguration.default
            if let timeout { configuration.timeoutIntervalForRequest = timeout }
            let run = await Self.load(
                archive, from: server.url, into: folder, configuration: configuration)
            Self.report(
                "silent at 50%, timeout \(configuration.timeoutIntervalForRequest) s", run, server,
                size: size)
            server.stop()
        }
    }
}
