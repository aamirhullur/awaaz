import AwaazCore
import Foundation

// ADR 0017 D34
/// Decides, from the apps using a microphone, which are calls and whether to ask, start or stay silent for each: values in, decisions out.
public struct CallWatch: Sendable {
    /// An app using a microphone, as the app reads it from the HAL and the running app.
    public struct MicUser: Hashable, Sendable {
        public let bundleID: String
        public let name: String
        public let isBrowser: Bool
        /// The call service the browser's tab shows, nil when none is known or for an app that is not a browser.
        public let tab: CallApps.Service?
        /// Whether it has held a microphone for 2 s in a row, as an app must before it is asked about or started.
        public let isSteady: Bool

        public init(
            bundleID: String, name: String, isBrowser: Bool = false, tab: CallApps.Service? = nil,
            isSteady: Bool = false
        ) {
            self.bundleID = bundleID
            self.name = name
            self.isBrowser = isBrowser
            self.tab = tab
            self.isSteady = isSteady
        }
    }

    /// A call on the microphone.
    public struct Call: Hashable, Sendable {
        public let bundleID: String
        public let appName: String
        public let service: CallApps.Service?

        public init(bundleID: String, appName: String, service: CallApps.Service?) {
            self.bundleID = bundleID
            self.appName = appName
            self.service = service
        }

        /// How the call is named, as in Record Slack Huddle or Record Parley Call.
        public var name: String { service?.callName ?? "\(appName) Call" }

        // ADR 0017 D35
        /// The key its rule is kept under: the service for a call in a browser, so Always for Google Meet holds in any browser, else the app.
        public var ruleKey: String {
            if let service, CallApps.service(ofApp: bundleID) != service { return service.rawValue }
            return bundleID
        }

        // ADR 0017 D34
        /// The call's identity: its app and its service, so a browser tab that moves from one service to another is a new call.
        public var id: String { "\(bundleID)#\(service?.rawValue ?? "")" }
    }

    /// What the app does about a call.
    public enum Decision: Equatable, Sendable {
        /// Ask the person whether to record it.
        case ask(Call)
        /// Record it without asking.
        case start(Call)
        /// Take back the ask showing: a meeting started, its service changed or its rule became Never.
        case withdraw(Call)
        /// The call left the microphone: start the end grace, then tell `graceEnded(_:rules:)`.
        case grace(Call)
        /// The call took the microphone back inside its grace: cancel the grace.
        case resume(Call)
        /// The call is over: its grace ran out off the microphone or its app quit; an ask about it goes, and so does its grace.
        case ended(Call)
    }

    /// The calls on the microphone now, by name, the ones the Record menu offers.
    public private(set) var calls: [Call] = []
    /// The ask showing now, if any.
    public private(set) var asking: Call?
    private let ownBundleID: String
    private let recorders: Set<String>
    private var known: [String: Call] = [:]
    private var ending: Set<String> = []
    private var meetingRuns = false
    private var starting = false
    private var waiting: [String] = []
    private var steady: Set<String> = []
    private var unnamedInBrowser: Set<String> = []
    private var rules: [String: CallRule] = [:]

    /// A watch that never takes `ownBundleID`, a build of it, or an app in `recorders` for a call; recorders are matched without regard to case, and so are their Setapp builds, whose ids end in -setapp.
    public init(ownBundleID: String, recorders: Set<String> = []) {
        self.ownBundleID = ownBundleID
        self.recorders = Set(recorders.map { $0.lowercased() })
    }

    /// Takes the apps using a microphone now and the person's rules, and returns what to do.
    public mutating func micUsers(_ users: [MicUser], rules: [String: CallRule]) -> [Decision] {
        self.rules = rules
        let found = users.compactMap { user in call(of: user).map { (call: $0, user: user) } }
        calls = found.map { $0.call }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let onMicrophone = Dictionary(
            calls.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // ADR 0017 D34
        steady = Set(found.filter { $0.user.isSteady }.map { $0.call.id })
        // ADR 0017 D35
        unnamedInBrowser.formUnion(
            found.filter { $0.user.isBrowser && $0.call.service == nil }.map { $0.call.id })
        var decisions: [Decision] = []
        // ADR 0017 D34
        if let asking {
            let moved =
                onMicrophone[asking.id] == nil && calls.contains { $0.bundleID == asking.bundleID }
            if moved || rules[asking.ruleKey] == .never {
                self.asking = nil
                decisions.append(.withdraw(asking))
            }
        }
        for (id, call) in known.sorted(by: { $0.key < $1.key }) {
            if onMicrophone[id] == nil, ending.insert(id).inserted {
                decisions.append(.grace(call))
            } else if onMicrophone[id] != nil, ending.remove(id) != nil {
                decisions.append(.resume(call))
            }
        }
        // ADR 0017 D34
        for call in calls where steady.contains(call.id) && known[call.id] == nil {
            known[call.id] = call
            if !meetingRuns, !waiting.contains(call.id) { waiting.append(call.id) }
        }
        return decisions + next()
    }

    /// Takes the end of a call's grace, and returns that the call is over if it is still off the microphone.
    public mutating func graceEnded(_ call: Call, rules: [String: CallRule]) -> [Decision] {
        self.rules = rules
        guard ending.remove(call.id) != nil, known.removeValue(forKey: call.id) != nil else {
            return []
        }
        unnamedInBrowser.remove(call.id)
        waiting.removeAll { $0 == call.id }
        if asking?.id == call.id { asking = nil }
        return [.ended(call)] + next()
    }

    // ADR 0017 D34
    /// Takes an app quitting: its calls are over at once, with no grace, so a relaunch is a new call.
    public mutating func quit(_ bundleID: String, rules: [String: CallRule]) -> [Decision] {
        self.rules = rules
        let over = known.values.filter { $0.bundleID == bundleID }.sorted { $0.id < $1.id }
        for call in over {
            known[call.id] = nil
            ending.remove(call.id)
            unnamedInBrowser.remove(call.id)
            waiting.removeAll { $0 == call.id }
            if asking?.id == call.id { asking = nil }
        }
        calls.removeAll { $0.bundleID == bundleID }
        return over.map(Decision.ended) + next()
    }

    /// Takes whether a meeting is starting or recording, as it stands once a start the watch asked for or the person kept has begun or failed, and returns the ask it takes back while one runs, or else the ask for the next call waiting.
    public mutating func meeting(isRunning: Bool, rules: [String: CallRule]) -> [Decision] {
        self.rules = rules
        meetingRuns = isRunning
        starting = false
        guard isRunning else { return next() }
        // ADR 0017 D34
        waiting = []
        guard let asking else { return [] }
        self.asking = nil
        return [.withdraw(asking)]
    }

    /// Takes the person's answer to the ask showing, under the rules now: the card is gone either way, and unless the person kept the call, returns the ask for the next call waiting.
    @discardableResult
    public mutating func answered(
        _ call: Call, keeps: Bool = false, rules: [String: CallRule]
    ) -> [Decision] {
        guard asking == call else { return [] }
        asking = nil
        self.rules = rules
        // ADR 0017 D40
        if keeps {
            starting = true
            return []
        }
        return next()
    }

    // ADR 0017 D39
    /// Takes a start the watch asked for that was never made, as the call's rule was no longer Always once it could be: the call goes back to the head of the line, to be asked about while it holds the microphone, or passed over if its rule is now Never.
    public mutating func notStarted(_ call: Call) {
        guard known[call.id] != nil, !waiting.contains(call.id) else { return }
        waiting.insert(call.id, at: 0)
    }

    // ADR 0017 D35
    /// Whether Always can hold for the call: not for a call in a browser with no service, whose rule would be the whole browser's.
    public func takesAlways(_ call: Call) -> Bool { !unnamedInBrowser.contains(call.id) }

    // ADR 0017 D34
    private mutating func next() -> [Decision] {
        guard asking == nil, !meetingRuns, !starting else { return [] }
        var index = waiting.startIndex
        while index < waiting.endIndex {
            let id = waiting[index]
            guard steady.contains(id), let call = calls.first(where: { $0.id == id }) else {
                index += 1
                continue
            }
            waiting.remove(at: index)
            switch rule(for: call) {
            case .ask:
                asking = call
                return [.ask(call)]
            case .always:
                starting = true
                return [.start(call)]
            case .never:
                continue
            }
        }
        return []
    }

    // ADR 0017 D35
    private func rule(for call: Call) -> CallRule {
        let rule = rules[call.ruleKey] ?? .ask
        return rule == .always && !takesAlways(call) ? .ask : rule
    }

    // ADR 0017 D24
    private func isRecorder(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        let setapp = "-setapp"
        return recorders.contains(id.hasSuffix(setapp) ? String(id.dropLast(setapp.count)) : id)
    }

    private func call(of user: MicUser) -> Call? {
        guard user.bundleID != ownBundleID, !user.bundleID.hasPrefix(ownBundleID + "."),
            !isRecorder(user.bundleID)
        else { return nil }
        guard user.isBrowser else {
            return Call(
                bundleID: user.bundleID, appName: user.name,
                service: CallApps.service(ofApp: user.bundleID))
        }
        // ADR 0017 D34
        return Call(bundleID: user.bundleID, appName: user.name, service: user.tab)
    }
}
