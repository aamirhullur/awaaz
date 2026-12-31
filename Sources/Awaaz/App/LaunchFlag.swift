import AwaazParakeet
import Foundation

// ADR 0010 D109
struct LaunchFlag {
    enum Kind {
        case job
        case detail
        case launch
    }

    enum Value {
        case nothing
        case text
        case number(ClosedRange<Double>)
        case whole(ClosedRange<Int>)
        case one(of: [String])

        var wanted: String? {
            switch self {
            case .nothing: nil
            case .text: "a value"
            case .number(let range):
                "a number from \(Int(range.lowerBound)) to \(Int(range.upperBound))"
            case .whole(let range):
                "a whole number from \(range.lowerBound) to \(range.upperBound)"
            case .one(let names):
                names.count == 1 ? names[0] : "one of \(names.joined(separator: ", "))"
            }
        }

        func accepts(_ word: String) -> Bool {
            switch self {
            case .nothing: false
            case .text: true
            case .number(let range): Double(word).map(range.contains) ?? false
            case .whole(let range): Int(word).map(range.contains) ?? false
            case .one(let names): names.contains(word)
            }
        }
    }

    let kind: Kind
    let value: Value

    init(_ kind: Kind, _ value: Value = .nothing) {
        self.kind = kind
        self.value = value
    }

    static let wait = Value.number(0...86_400)

    static let all: [String: LaunchFlag] = [
        "--replay": .init(.job, .text),
        "--transcribe": .init(.job, .text),
        "--transcribe-list": .init(.job, .text),
        "--listen": .init(.job, wait),
        "--read-screen": .init(.job, wait),
        "--prewarm": .init(.job),
        "--export-takes": .init(.job, .text),
        "--export-vocabulary": .init(.job, .text),
        "--import-vocabulary": .init(.job, .text),
        "--remove-words": .init(.job, .text),
        "--replay-app": .init(.detail, .text),
        "--screen-text": .init(.detail, .text),
        "--screen-out": .init(.detail, .text),
        "--heard": .init(.detail, .text),
        "--listen-save": .init(.detail, .text),
        "--listen-takes": .init(.detail, .whole(1...1_000)),
        "--locale": .init(.detail, .text),
        "--vocabulary": .init(.detail, .text),
        "--engine": .init(.detail, .one(of: ["dictation", "dictation-accent", "unified"])),
        "--latency": .init(.detail, .one(of: UnifiedLatency.allCases.map(\.rawValue))),
        "--updates": .init(.detail, .text),
        "--release-tail": .init(.detail, .number(0...60_000)),
        "--accurate": .init(.detail),
        "--realtime": .init(.detail),
        "--streaming-only": .init(.detail),
        "--rolling": .init(.detail),
        "--whole-take-wait": .init(.detail),
        "--no-head-start": .init(.detail),
        "--open": .init(.launch, .one(of: ["takes"])),
        "--history-day": .init(.launch, .whole(-100_000...100_000)),
        "--preview-demo": .init(.launch, .one(of: PreviewDemo.allCases.map(\.rawValue))),
        "--onboarding": .init(.launch),
        "--onboarding-step": .init(
            .launch, .whole(OnboardingStep.welcome.rawValue...OnboardingStep.done.rawValue)),
        "--freeze-drill": .init(.launch),
        "--crash-drill": .init(.launch),
        ProbeLaunch.flag: .init(.launch, .text),
        E2EMode.flag: .init(.launch, .text),
        E2EMode.appearanceFlag: .init(.launch, .text),
        E2EMode.nowFlag: .init(.launch, .text),
        E2EMode.exportFlag: .init(.launch, .text),
        E2EMode.heardFlag: .init(.launch, .text),
        E2EMode.holdToTalkFlag: .init(.launch),
        E2EMode.carryFlag: .init(.launch),
        E2EMode.answersOtherAppsFlag: .init(.launch),
        E2EMode.meetNamesFlag: .init(.launch),
        E2EMode.readsFocusFlag: .init(.launch),
        E2EFixture.asksNamesFlag: .init(.launch),
        MeetingFixture.flag: .init(.launch),
        MeetingFixture.unheardFlag: .init(.launch),
        MeetingFixture.askFlag: .init(.launch),
        MeetingFixture.frontFlag: .init(.launch),
        MeetingFixture.wideFrontFlag: .init(.launch),
        MeetingFixture.refusedFlag: .init(.launch),
        MeetingFixture.calendarFlag: .init(.launch, .text),
    ]

    static func startsJob(_ arguments: [String]) -> Bool {
        arguments.contains { all[$0]?.kind == .job }
    }

    static func refusal(of arguments: [String]) -> String? {
        var words = arguments.dropFirst()
        while let word = words.popFirst() {
            guard word.hasPrefix("--") else { continue }
            guard let flag = all[word] else { return "\(word) is not a flag Awaaz knows" }
            if flag.kind == .detail, !startsJob(arguments) {
                return "\(word) only goes with a job, such as --transcribe"
            }
            guard let wanted = flag.value.wanted else { continue }
            guard let value = words.first, all[value] == nil else {
                return "\(word) needs \(wanted)"
            }
            guard flag.value.accepts(value) else {
                return "\(word) needs \(wanted), not \(value)"
            }
            words.removeFirst()
        }
        return nil
    }

    static func refuseUnreadable() {
        guard let refusal = refusal(of: CommandLine.arguments) else { return }
        Quit.complain("Awaaz did not start: \(refusal).")
        Quit.end(64)
    }
}

nonisolated extension [String] {
    func argument(after flag: String) -> String? {
        guard let index = firstIndex(of: flag), indices.contains(index + 1) else { return nil }
        return self[index + 1]
    }

    func absolutePath(after flag: String) -> String? {
        guard let path = argument(after: flag), path.hasPrefix("/"), path.count > 1 else {
            return nil
        }
        return path
    }
}
