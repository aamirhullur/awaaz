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

        public init(
            bundleID: String, name: String, isBrowser: Bool = false, tab: CallApps.Service? = nil
        ) {
            self.bundleID = bundleID
            self.name = name
            self.isBrowser = isBrowser
            self.tab = tab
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

        /// Whether it is a call Awaaz asks about on its own: a call app on the table or a call service in a browser tab; any other app on the microphone is only offered in the Record menu.
        public var isKnown: Bool { service != nil }
    }

    /// What the app does about a call.
    public enum Decision: Equatable, Sendable {
        /// Ask the person whether to record it.
        case ask(Call)
        /// Record it without asking.
        case start(Call)
        /// Take back the ask showing: a meeting started.
        case withdraw(Call)
        /// The call left the microphone: start the end grace, then tell `graceEnded(_:)`.
        case wait(Call)
        /// The call took the microphone back inside its grace: cancel the grace.
        case resume(Call)
        /// The call is over: its grace ran out off the microphone; an ask about it goes.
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
    private var recording: String?

    /// A watch that never takes `ownBundleID`, a build of it, or an app in `recorders` for a call; recorders are matched without regard to case.
    public init(ownBundleID: String, recorders: Set<String> = []) {
        self.ownBundleID = ownBundleID
        self.recorders = Set(recorders.map { $0.lowercased() })
    }

    /// Takes the apps using a microphone now and the person's rules, and returns what to do.
    public mutating func micUsers(_ users: [MicUser], rules: [String: CallRule]) -> [Decision] {
        calls = users.compactMap(call(of:)).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        let onMicrophone = Dictionary(
            calls.filter(\.isKnown).map { ($0.bundleID, $0) },
            uniquingKeysWith: { first, _ in first })
        var decisions: [Decision] = []
        // ADR 0017 D34
        for (id, call) in known.sorted(by: { $0.key < $1.key }) {
            if onMicrophone[id] == nil, ending.insert(id).inserted {
                decisions.append(.wait(call))
            } else if onMicrophone[id] != nil, ending.remove(id) != nil {
                decisions.append(.resume(call))
            }
        }
        for call in calls where call.isKnown && known[call.bundleID] == nil {
            known[call.bundleID] = call
            guard recording == nil, asking == nil else { continue }
            switch rules[call.ruleKey] ?? .ask {
            case .ask:
                asking = call
                decisions.append(.ask(call))
            case .always:
                recording = call.bundleID
                decisions.append(.start(call))
            case .never:
                break
            }
        }
        return decisions
    }

    /// Takes the end of a call's grace, and returns that the call is over if it is still off the microphone.
    public mutating func graceEnded(_ bundleID: String) -> [Decision] {
        guard ending.remove(bundleID) != nil, let call = known.removeValue(forKey: bundleID) else {
            return []
        }
        if asking?.bundleID == bundleID { asking = nil }
        return [.ended(call)]
    }

    /// Takes which app a meeting is recording, nil once none is, and returns the ask it takes back.
    public mutating func recording(_ bundleID: String?) -> [Decision] {
        recording = bundleID
        guard bundleID != nil, let asking else { return [] }
        self.asking = nil
        return [.withdraw(asking)]
    }

    /// Takes the person's answer to the ask showing: the card is gone either way.
    public mutating func answered(_ call: Call) {
        if asking == call { asking = nil }
    }

    private func call(of user: MicUser) -> Call? {
        guard user.bundleID != ownBundleID, !user.bundleID.hasPrefix(ownBundleID + "."),
            !recorders.contains(user.bundleID.lowercased())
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
