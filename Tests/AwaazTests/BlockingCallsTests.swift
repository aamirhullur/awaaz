import Foundation
import Testing

// ADR 0012 D43
@Suite nonisolated struct BlockingCallsTests {
    static let reviewed: [String: (count: Int, why: String)] = [
        "AwaazAudio/DeviceInput.swift": (
            3,
            "stop waits for the consumer thread's last buffer and is never called on the main "
                + "thread or in a handler; the consumer and watcher threads wait for their own work"
        ),
        "AwaazStore/KeychainKeyCustody.swift": (
            1, "keychain retries back off while the store opens, off the main actor"
        ),
        "Awaaz/Reliability/HangWatchdog.swift": (
            3,
            "the watchdog's own thread, outside Swift concurrency: its sleep, sample and footprint"
        ),
        "Awaaz/App/AwaazApp.swift": (
            1, "the freeze drill, Dev only, blocks the main thread on purpose"
        ),
        "AwaazRelaunch/RelaunchWatch.swift": (
            3,
            "the relaunch helper's own process, with no main thread or handler to keep free: it "
                + "waits for the crashed app to be reaped, between tries at open, and for open"
        ),
    ]

    // ADR 0013 D222
    static var pattern: Regex<AnyRegexOutput> {
        try! Regex(
            #"\.wait\(|Thread\.sleep|usleep\(|[^.\w]sleep\(|\.sync[ ({]|waitUntilExit|\.lock\(\)"#)
    }

    @Test func everyBlockingCallIsReviewed() throws {
        let found = try SourceScan.count(Self.pattern) { !$0.contains("Task.sleep") }
        for (file, count) in found {
            #expect(
                Self.reviewed[file]?.count == count,
                "\(file) has \(count) blocking calls; review them and update BlockingCallsTests")
        }
        for file in Self.reviewed.keys where found[file] == nil {
            Issue.record("\(file) no longer blocks; remove it from BlockingCallsTests")
        }
    }

    // ADR 0012 D65
    static let processWaits: [String: (count: Int, why: String)] = [
        "AwaazContext/SystemAccessibility.swift": (
            2,
            "reads a window's text; the take's screen and window words run it through Blocking.run"
        ),
        "AwaazInsert/LandingFinder.swift": (
            2,
            "finds and clicks the landing field; the take and the carry outline run it through Blocking.run"
        ),
        "AwaazInsert/AccessibilityFocusReader.swift": (
            2,
            "the focus reader's reads, each bounded by its 0.2 s messaging timeout (ADR 0005 D213)"
        ),
        "AwaazInsert/AccessibilityWatchedField.swift": (
            3, "reads the watched field, only on the field watcher's own thread"
        ),
        "AwaazStore/SystemKeychain.swift": (
            2, "the keychain, read while the store opens through Blocking.run (StoreOpener)"
        ),
        "AwaazParakeet/ModelHome.swift": (
            1,
            "the lock on the models' cache folder, taken in settle, which runs through Blocking.run"
        ),
        "AwaazRemote/RemoteServer.swift": (
            1, "takes its socket's lock with LOCK_NB, which never waits"
        ),
        "AwaazAudio/DeviceInput.swift": (
            2,
            "starts and stops a device only on a Dispatch queue: the capture's device queue and each meeting track's queue (SourceSwitch)"
        ),
        "AwaazAudio/ProcessTap.swift": (
            7, "makes and ends the call tap on the call track's Dispatch queue (SourceSwitch)"
        ),
        "AwaazAudio/OtherAudioMuter.swift": (
            6, "starts and ends the muting tap on the muter's own serial Dispatch queue"
        ),
    ]

    static var processWait: Regex<AnyRegexOutput> {
        try! Regex(
            #"AXUIElementCopy\w*\s*\(|SecItem(CopyMatching|Add|Update|Delete)\s*\(|AudioDevice(Start|Stop)\s*\(|AudioHardware(Create|Destroy)\w*\s*\(|(^|[^\w.])flock\s*\("#
        )
    }

    static func lastLine(_ header: String) -> Substring {
        header.split(separator: "\n").last ?? ""
    }

    static func holdsTheSwiftPool(_ headers: [String]) -> Bool {
        for header in headers {
            let last = lastLine(header)
            if last.contains(
                SourceScan.regex(
                    #"Blocking\s*\.\s*run\b|\.(async|sync|asyncAfter)\s*(\(|$)|\bThread\s*(\(|\{)"#)
            ) {
                return false
            }
            if let function = header.ranges(
                of: SourceScan.regex(#"\b(func\s+\w+|init[?!]?)\s*[<(]"#)
            ).last {
                let signature = header[function.lowerBound...]
                let attributes = header[..<function.lowerBound].split(separator: "\n").last ?? ""
                return signature.contains(SourceScan.regex(#"\basync\b"#))
                    || attributes.contains("@concurrent")
            }
            if last.contains(SourceScan.regex(#"\bTask(\.detached)?\s*(\(.*\))?\s*$"#)) {
                return true
            }
        }
        return false
    }

    static func onTheSwiftPool(in text: String) -> Int {
        let code = SourceScan.code(text)
        return SourceScan.offsets(of: processWait, in: code).filter {
            holdsTheSwiftPool(SourceScan.headers(around: $0, in: code))
        }.count
    }

    @Test func aWaitOnAnotherProcessInAnAsyncContextIsFound() {
        let code = """
            func read() -> String? {
                AXUIElementCopyAttributeValue(element, name, &value)
            }
            func load() async {
                SecItemCopyMatching(query, &result)
                await Blocking.run { SecItemCopyMatching(query, &result) }
                queue.async { AudioDeviceStart(device, proc) }
            }
            @concurrent
            func start() async throws {
                AudioDeviceStart(device, proc)
            }
            func later() {
                Task { _ = flock(fd, LOCK_EX) }
                Task.detached(priority: .utility) { AudioDeviceStop(device, proc) }
                DispatchQueue.global().async { _ = flock(fd, LOCK_EX) }
            }
            // func x() async { AudioDeviceStart(device, proc) }
            """
        #expect(Self.onTheSwiftPool(in: code) == 4)
    }

    @Test func noWaitOnAnotherProcessHoldsAThreadOfTheSwiftPool() throws {
        for file in SourceScan.files() {
            let count = Self.onTheSwiftPool(in: try SourceScan.text(of: file))
            #expect(
                count == 0,
                "\(file) waits on another process \(count) times in an async function or task; run each through Blocking.run or a Dispatch queue (ADR 0012 D65)"
            )
        }
    }

    @Test func everyWaitOnAnotherProcessIsReviewed() throws {
        let found = try SourceScan.count(Self.processWait)
        for (file, count) in found.sorted(by: { $0.key < $1.key }) {
            #expect(
                Self.processWaits[file]?.count == count,
                "\(file) has \(count) waits on another process; say in BlockingCallsTests which Dispatch queue or Blocking.run reaches each (ADR 0012 D65)"
            )
        }
        for file in Self.processWaits.keys where found[file] == nil {
            Issue.record(
                "\(file) no longer waits on another process; remove it from BlockingCallsTests")
        }
    }
}
