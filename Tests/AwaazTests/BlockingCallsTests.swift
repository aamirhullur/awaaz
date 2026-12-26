import Foundation
import Testing

// ADR 0012 D43
@Suite(.scan) nonisolated struct BlockingCallsTests {
    static let reviewed: [String: (count: Int, why: String)] = [
        "AwaazAudio/DeviceInput.swift": (
            3,
            "stop waits for the consumer thread's last buffer and is never called on the main "
                + "thread or in a handler; the consumer and watcher threads wait for their own work"
        ),
        "AwaazStore/KeychainKeyCustody.swift": (
            1, "keychain retries back off while the store opens, off the main actor"
        ),
        "AwaazStore/StoreQueue.swift": (
            1,
            "work done in many short accesses lets the access in flight and those waiting go "
                + "first, off the main actor but for Don't keep's delete at quit, which waited "
                + "for the store's lock the same"
        ),
        "Awaaz/Reliability/HangWatchdog.swift": (
            3,
            "the watchdog's own thread, outside Swift concurrency: its sleep, sample and footprint"
        ),
        "Awaaz/App/AwaazApp.swift": (
            1, "the freeze drill, Dev only, blocks the main thread on purpose"
        ),
        "AwaazStore/TakeStore.swift": (
            1,
            "a search over takes asks for a pause of 100 microseconds when a save or a read waits for the "
                + "store, on a Dispatch queue, never on the main thread or the pool (ADR 0007 D99)"
        ),
        "AwaazRelaunch/RelaunchWatch.swift": (
            3,
            "the relaunch helper's own process, with no main thread or handler to keep free: it "
                + "waits for the crashed app to be reaped, between tries at open, and for open"
        ),
    ]

    // ADR 0012 D72
    static let accessibilityRequests: [String: (count: Int, why: String)] = [
        "AwaazCore/AccessibilityStart.swift": (
            2,
            "the focused application on the main thread only, looked up there for each request "
                + "AccessibilityRequests runs off it; the ring and drop hit tests in a detached "
                + "task after OwnWindows (ADR 0005 D255)"
        ),
        "AwaazContext/SystemAccessibility.swift": (
            2,
            "the window's text for screen words, off the main thread (screenWords); the take's "
                + "context at hotkey down is still read on the main actor (#4)"
        ),
        "AwaazInsert/AccessibilityFieldEditor.swift": (
            2, "the undo's select and delete, asked through AccessibilityRequests"
        ),
        "AwaazInsert/AccessibilityFocusReader.swift": (
            4,
            "the reads every reader shares, asked through AccessibilityRequests or on the "
                + "watcher thread; the take's context at hotkey down on the main actor (#4)"
        ),
        "AwaazInsert/AccessibilityWatchSystem.swift": (3, "the field watcher's, on its thread"),
        "AwaazInsert/AccessibilityWatchedField.swift": (3, "the field watcher's, on its thread"),
        "AwaazInsert/ElementChanges.swift": (
            2,
            "added in the caller's request and removed through AccessibilityRequests; only the "
                + "run loop source sits on the main run loop, and its callback asks nothing"
        ),
        "AwaazInsert/LandingFinder.swift": (
            2, "landing lookups and the focus request through AccessibilityRequests"
        ),
    ]

    static var mainActorDeclaration: Regex<AnyRegexOutput> {
        SourceScan.regex(mainActorDeclarationPattern)
    }

    // ADR 0012 D72
    static let accessibilityHelper =
        #"(AccessibilityFocusReader|AccessibilityLandingFinder|SystemAccessibility)(\(\))?\.(?!owner\()[a-z]\w*\("#
        + #"|\.(snapshot\(\)|surroundings\(\)|focusedField\(\)|select\(\w+,\s*in:|selections\(of:"#
        + #"|replaceSelection\(with:|field\((at|matching):|focusedPrint\(\)|site\(in:|focus\(\w+\)"#
        + #"|focusChanges\(in:|clickFocusedField\(at:|windowTitle\(pid:"#
        + #"|focusedText\(\)|windowText\(pid:)"#

    // ADR 0012 D72
    static let reviewedHelperCalls: [String: (count: Int, why: String)] = [
        "Awaaz/FixAWord/FixLearning.swift": (
            1,
            "the put back's focus read, a closure called only inside its AccessibilityRequests.ask"
        ),
        "Awaaz/Take/TakeCoordinator.swift": (
            5,
            "the take's context at hotkey down, read before the take arms (#4); the landing's two "
                + "lookups, closures land runs through Blocking.run; and a read whose app cannot be "
                + "named, which stays on the main actor (readTarget, ADR 0005 D254)"
        ),
        "AwaazInsert/Undoer.swift": (
            3,
            "the select, watch and deletion, asked through Undoer.ask, which is "
                + "AccessibilityRequests.ask on the field's owner"
        ),
    ]

    static let offTheMainActor =
        #"AccessibilityRequests\s*\.\s*ask(Focused)?\b|Blocking\s*\.\s*run\b|Task\s*\.\s*detached\b"#

    static let onTheMainActor = #"MainActor\s*\.\s*(run|assumeIsolated)\b"#

    static let mainActorDeclarationPattern =
        #"@MainActor\s+((public|private|fileprivate|internal|package|final|static|nonisolated|override|convenience)\s+)*(class|struct|enum|actor|protocol|extension|func|init|var|let)\b"#

    static let nonisolatedDeclaration =
        #"\bnonisolated\s+((public|private|fileprivate|internal|package|final|static|override|convenience)\s+)*(class|struct|enum|actor|protocol|extension|func|init|var|let)\b|@concurrent\b"#

    // ADR 0012 D72
    static func runsOnTheMainActor(_ headers: [String], in file: String) -> Bool {
        for header in headers {
            let last = lastLine(header)
            if last.contains(SourceScan.regex(offTheMainActor)) { return false }
            if last.contains(SourceScan.regex(onTheMainActor))
                || header.contains(SourceScan.regex(mainActorDeclarationPattern))
            {
                return true
            }
            if header.contains(SourceScan.regex(nonisolatedDeclaration)) { return false }
        }
        return file.hasPrefix("Awaaz/")
    }

    static func helperCallsOnTheMainActor(in text: String, file: String) -> Int {
        let code = SourceScan.code(text)
        return SourceScan.offsets(of: SourceScan.regex(accessibilityHelper), in: code).filter {
            runsOnTheMainActor(SourceScan.headers(around: $0, in: code), in: file)
        }.count
    }

    static var accessibilityRequest: Regex<AnyRegexOutput> {
        try! Regex(
            #"AXUIElement(Copy[A-Za-z]+|SetAttributeValue|IsAttributeSettable|PerformAction|GetAttributeValueCount)\(|AXObserver(Add|Remove)Notification\("#
        )
    }

    // ADR 0013 D222
    static var pattern: Regex<AnyRegexOutput> {
        try! Regex(
            #"\.wait\(|Thread\.sleep|usleep\(|[^.\w]sleep\(|\.sync[ ({]|waitUntilExit|\.lock\(\)"#)
    }

    static func found() throws -> [String: Int] {
        try SourceScan.count(Self.pattern) { !$0.contains("Task.sleep") }
    }

    @Test func everyBlockingCallIsReviewed() throws {
        let found = try Self.found()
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
    static let processWaits: [String: SourceScan.Review] = [
        "AwaazContext/SystemAccessibility.swift": .init(
            [
                "AXUIElementCopyMultipleAttributeValues(element, names, [], &values) == .success, let values = values as? [AnyObject], values.count == 4",
                "guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {",
            ],
            "reads a window's text; the take's screen and window words run it through Blocking.run"),
        "AwaazCore/AccessibilityStart.swift": .init(
            [
                "AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &value) == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID()",
                "AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit)",
            ],
            "the focused application, on the main thread only, and the ring and drop hit tests, which the carry outline and the take run through Blocking.run (ADR 0005 D255)"
        ),
        "AwaazInsert/LandingFinder.swift": .init(
            [
                "AXUIElementCopyParameterizedAttributeValue(webArea, as CFString, predicate as CFDictionary, &result) == .success, let found = result as? [AXUIElement]"
            ],
            "finds and clicks the landing field; the take and the carry outline run it through Blocking.run"
        ),
        "AwaazInsert/AccessibilityFocusReader.swift": .init(
            [
                "guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {",
                "AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value)",
            ],
            "the focus reader's reads, each bounded by its 0.2 s messaging timeout (ADR 0005 D213)"),
        "AwaazInsert/AccessibilityWatchedField.swift": .init(
            [
                "let result = AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &value)",
                "let result = AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value)",
                "let result = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)",
            ], "reads the watched field, only on the field watcher's own thread"),
        "AwaazStore/SystemKeychain.swift": .init(
            [
                "let status = SecItemCopyMatching(query as CFDictionary, &result)",
                "SecItemAdd(attributes as CFDictionary, nil)",
            ], "the keychain, read while the store opens through Blocking.run (StoreOpener)"),
        "AwaazParakeet/ModelHome.swift": .init(
            [
                "static func settle(_ bundled: URL, into home: URL?, whileWaiting: () -> Void = {}, locking: (Int32, Int32) -> Int32 = { flock($0, $1) }) -> URL {"
            ],
            "the lock on the models' cache folder, taken in settle, which runs through Blocking.run"
        ),
        "AwaazRemote/RemoteServer.swift": .init(
            ["guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {"],
            "takes its socket's lock with LOCK_NB, which never waits"),
        "AwaazAudio/DeviceInput.swift": .init(
            [
                "status = AudioDeviceStart(device, procID)",
                "AudioDeviceStop(device, stopped.procID)",
            ],
            "starts and stops a device only on a Dispatch queue: the capture's device queue, each meeting track's queue (SourceSwitch), and the system audio check's queue for its own tap (SystemAudioGrant.checking)"
        ),
        "AwaazAudio/ProcessTap.swift": .init(
            [
                "var status = AudioHardwareCreateProcessTap(description, &tap)",
                "status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)",
                "AudioHardwareDestroyProcessTap(tap)",
                "AudioHardwareDestroyAggregateDevice(device)",
                "AudioHardwareDestroyProcessTap(tap)",
                "AudioHardwareDestroyAggregateDevice(device)",
                "AudioHardwareDestroyProcessTap(tap)",
            ],
            "makes and ends the call tap on the call track's Dispatch queue (SourceSwitch), and the system audio check's and probe's taps on the check's serial Dispatch queue through Blocking.run (SystemAudioGrant.checking)"
        ),
        "AwaazAudio/SystemAudioProbe.swift": .init(
            [
                "let made = AudioHardwareCreateProcessTap(description, &tap)",
                "defer { AudioHardwareDestroyProcessTap(tap) }",
                "let built = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)",
                "defer { AudioHardwareDestroyAggregateDevice(device) }",
                "let started = AudioDeviceStart(device, procedure)",
                "if started == noErr { AudioDeviceStop(device, procedure) }",
            ],
            "the probe's tap steps, which report(scratch:) runs only through Blocking.run on the system audio check's serial Dispatch queue (SystemAudioGrant.checking)"
        ),
        "AwaazAudio/OtherAudioMuter.swift": .init(
            [
                "var status = AudioHardwareCreateProcessTap(description, &active.tap)",
                "status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &active.device)",
                "status = AudioDeviceStart(active.device, active.proc)",
                "AudioDeviceStop(active.device, proc)",
                "AudioHardwareDestroyAggregateDevice(active.device)",
                "AudioHardwareDestroyProcessTap(active.tap)",
            ], "starts and ends the muting tap on the muter's own serial Dispatch queue"),
    ]

    static var processWait: Regex<AnyRegexOutput> {
        SourceScan.regex(
            SourceScan.name(
                #"AXUIElementCopy\w*|SecItem(?:CopyMatching|Add|Update|Delete)|AudioDevice(?:Start|Stop)|AudioHardware(?:Create|Destroy)\w*|flock"#
            ) + #"\s*\("#)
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
            func held() async {
                _ = Darwin.flock(fd, LOCK_EX)
                _ = Security.SecItemCopyMatching(query, &result)
            }
            // func x() async { AudioDeviceStart(device, proc) }
            """
        #expect(Self.onTheSwiftPool(in: code) == 6)
    }

    @Test func noWaitOnAnotherProcessHoldsAThreadOfTheSwiftPool() throws {
        for file in SourceScan.files() {
            let count = Self.onTheSwiftPool(in: try SourceScan.text(of: file))
            #expect(
                count == 0,
                "\(file) waits on another process \(count) times in an async function or task; run each through Blocking.run or a Dispatch queue (ADR 0012 D65; a synchronous helper that waits and is called from a task is out of this scan's reach)"
            )
        }
    }

    // ADR 0012 D75
    static func storeMethods() throws -> Set<String> {
        let declared = SourceScan.regex(#"\b(?:public|package)\s+(?:static\s+)?func\s+(\w+)"#)
        var methods: Set<String> = []
        for file in SourceScan.files() where file.hasPrefix("AwaazStore/TakeStore") {
            for match in SourceScan.code(try SourceScan.text(of: file)).matches(of: declared) {
                if let name = match.output[1].substring { methods.insert(String(name)) }
            }
        }
        return methods.subtracting(["onQueue"])
    }

    static var storeCall: Regex<AnyRegexOutput> {
        SourceScan.regex(#"\b\w*[sS]tore\s*\??\s*\.\s*(\w+)\s*\("#)
    }

    // ADR 0012 D75
    static func runsOnTheSwiftPool(_ headers: [String]) -> Bool {
        let nonisolated = SourceScan.regex(#"\bnonisolated\b"#)
        var inTask = false
        for (index, header) in headers.enumerated() {
            let last = lastLine(header)
            if last.contains(
                SourceScan.regex(
                    #"Blocking\s*\.\s*run\b|\.\s*onQueue\b|\.(async|sync|asyncAfter)\s*(\(|$)|\bThread\s*(\(|\{)"#
                )
            ) {
                return false
            }
            if let function = header.ranges(
                of: SourceScan.regex(#"\b(func\s+\w+|init[?!]?)\s*[<(]"#)
            ).last {
                let attributes = declaration(before: header[..<function.lowerBound])
                if attributes.contains("@concurrent") { return true }
                if attributes.contains("@MainActor") { return false }
                let offTheMainActor =
                    attributes.contains(nonisolated)
                    || headers.dropFirst(index + 1).contains { outer in
                        outer.contains(SourceScan.regex(#"\b(struct|enum|class|extension)\s+\w"#))
                            && lastLine(outer).contains(nonisolated)
                            || outer.contains(SourceScan.regex(#"\bactor\s+\w"#))
                    }
                return offTheMainActor
                    && (inTask
                        || header[function.lowerBound...].contains(
                            SourceScan.regex(#"\basync\b"#)))
            }
            if last.contains(SourceScan.regex(#"\bTask\s*\.\s*detached\b"#)) { return true }
            if last.contains(SourceScan.regex(#"\bTask\s*(\(.*\))?\s*$"#)) { inTask = true }
        }
        return false
    }

    static func declaration(before function: Substring) -> String {
        let lines = function.split(separator: "\n", omittingEmptySubsequences: false)
        var kept = [lines.last ?? ""]
        for line in lines.dropLast().reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.isEmpty || trimmed.hasPrefix("@") else { break }
            kept.append(line)
        }
        return kept.joined(separator: " ")
    }

    static func storeAccessOnTheSwiftPool(in text: String, methods: Set<String>) -> Int {
        let code = SourceScan.code(text)
        return code.matches(of: storeCall).filter { call in
            guard let name = call.output[1].substring, methods.contains(String(name)) else {
                return false
            }
            let offset = code.utf8.distance(from: code.startIndex, to: call.range.lowerBound)
            return runsOnTheSwiftPool(SourceScan.headers(around: offset, in: code))
        }.count
    }

    @Test func aStoreAccessFromCodeOnTheSwiftPoolIsFound() {
        let code = """
            @concurrent
            private nonisolated static func saved(in store: TakeStore) async throws -> Int {
                try store.count()
            }
            nonisolated static func sort(in store: TakeStore) async {
                _ = try? store.meeting(id: id)
                _ = try? await store.onQueue { store in try store.meeting(id: id) }
            }
            func reload() async {
                _ = try? store.count()
            }
            nonisolated func later() {
                Task { _ = try? opened.store.count() }
                DispatchQueue.global().async { _ = try? store.count() }
                _ = try? store.forget()
            }
            nonisolated struct Sorter {
                func run(_ store: TakeStore?) async { _ = try? store?.count() }
                func now(_ store: TakeStore) { _ = try? store.count() }
            }
            actor Keeper {
                func keep(_ store: TakeStore) { Task.detached { _ = try? store.count() } }
            }
            // nonisolated func x() async { _ = try? store.count() }
            """
        #expect(Self.storeAccessOnTheSwiftPool(in: code, methods: ["count", "meeting"]) == 5)
    }

    // ADR 0012 D75
    @Test func noStoreAccessHoldsAThreadOfTheSwiftPool() throws {
        let methods = try Self.storeMethods()
        try #require(methods.isSuperset(of: ["save", "vocabulary", "replacementRecords"]))
        for file in SourceScan.files() where !file.hasPrefix("AwaazStore/") {
            let count = Self.storeAccessOnTheSwiftPool(
                in: try SourceScan.text(of: file), methods: methods)
            #expect(
                count == 0,
                "\(file) reaches the store \(count) times from code on the Swift pool; reach it through TakeStore.onQueue, which waits on a Dispatch queue (ADR 0012 D75; a synchronous helper called from such code is out of this scan's reach)"
            )
        }
    }

    static func foundProcessWaits() throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        for file in SourceScan.files() {
            let waits = SourceScan.statements(of: try SourceScan.text(of: file)).filter {
                $0.code.contains(Self.processWait)
            }.map(\.code)
            if !waits.isEmpty { found[file] = waits }
        }
        return found
    }

    @Test func everyWaitOnAnotherProcessIsReviewed() throws {
        for difference in SourceScan.differences(
            try Self.foundProcessWaits(), Self.processWaits,
            rule:
                "it waits on another process; say in BlockingCallsTests which Dispatch queue or Blocking.run reaches it (ADR 0012 D65)",
            list: "BlockingCallsTests.processWaits")
        {
            Issue.record(Comment(rawValue: difference))
        }
    }

    static func foundAccessibilityRequests() throws -> [String: Int] {
        try SourceScan.count(Self.accessibilityRequest)
    }

    @Test func everyAccessibilityRequestIsReviewed() throws {
        let found = try Self.foundAccessibilityRequests()
        for (file, count) in found {
            #expect(
                Self.accessibilityRequests[file]?.count == count,
                "\(file) has \(count) Accessibility requests; review them and update BlockingCallsTests"
            )
            let text = try SourceScan.text(of: file)
            let isMainActor = file.hasPrefix("Awaaz/") || text.contains(Self.mainActorDeclaration)
            #expect(
                !isMainActor,
                "\(file) asks another app's Accessibility from main actor code, which waits at that app's pace; ask it through AccessibilityRequests"
            )
        }
        for file in Self.accessibilityRequests.keys where found[file] == nil {
            Issue.record("\(file) no longer asks Accessibility; remove it from BlockingCallsTests")
        }
    }

    @Test func aHelperCallInMainActorCodeIsFound() {
        let app = """
            func paste() async {
                let now = focus.snapshot()
                let around = await AccessibilityRequests.ask(pid) { focus.surroundings() }
                let field = await Blocking.run { fieldEditor.focusedField() }
                let changes = AccessibilityLandingFinder().focusChanges(in: pid)
                let element = AccessibilityFocusReader.focusedUIElement()
                let owner = AccessibilityLandingFinder.owner(of: element)
                guard await AccessibilityRequests.ask(pid, { landing.focus(field) }) else { return }
                history.select(id, scroll: true)
                let value = await MainActor.run { fieldEditor.focusedField() }
            }
            nonisolated struct Reader {
                func read() -> FocusSnapshot? { focus.snapshot() }
            }
            // let x = focus.snapshot()
            """
        #expect(Self.helperCallsOnTheMainActor(in: app, file: "Awaaz/Sample.swift") == 4)
        let library = """
            struct Undo {
                @MainActor func undo() async {
                    _ = field.select(range, in: target)
                }
                func check() -> Bool { field.focusedField() != nil }
                func later() {
                    Task.detached { _ = field.focusedField() }
                }
            }
            """
        #expect(Self.helperCallsOnTheMainActor(in: library, file: "AwaazInsert/Sample.swift") == 1)
    }

    static func foundHelperCalls() throws -> [String: Int] {
        var found: [String: Int] = [:]
        for file in SourceScan.files() {
            let count = Self.helperCallsOnTheMainActor(
                in: try SourceScan.text(of: file), file: file)
            if count > 0 { found[file] = count }
        }
        return found
    }

    @Test func noMainActorCodeReachesTheAccessibilityHelpers() throws {
        let found = try Self.foundHelperCalls()
        for (file, count) in found {
            #expect(
                Self.reviewedHelperCalls[file]?.count == count,
                "\(file) calls a synchronous Accessibility helper or reader \(count) times from main actor code; ask it through AccessibilityRequests, or review it in BlockingCallsTests.reviewedHelperCalls"
            )
        }
        for file in Self.reviewedHelperCalls.keys where found[file] == nil {
            Issue.record(
                "\(file) no longer calls an Accessibility helper from main actor code; remove it from BlockingCallsTests"
            )
        }
    }
}
