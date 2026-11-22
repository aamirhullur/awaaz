import AwaazCore
import AwaazSpeech
import Foundation

// ADR 0011 D175
struct OnboardingFlow: Equatable {
    static let sampleSentence =
        "Can we do Thursday instead? I have the doctor on Wednesday afternoon and would rather not rush it."

    let mode: OnboardingMode
    private(set) var step: OnboardingStep
    // ADR 0013 D66
    let isSample: Bool
    var text: String
    private(set) var hasLanded = false
    private(set) var travel = OnboardingTravel.forward
    // ADR 0011 D176
    private(set) var keepsGlobeRow = false
    private(set) var keepsSpeechRow = false

    init(mode: OnboardingMode, step: OnboardingStep = .welcome, isSample: Bool = false) {
        self.mode = mode
        self.step = mode == .somethingChanged ? .permissions : step
        self.isSample = isSample
        text = isSample && step == .done ? Self.sampleSentence : ""
        hasLanded = isSample && step == .done
    }

    static func start(launch: OnboardingLaunch?, completed: Bool) -> OnboardingFlow {
        switch launch {
        case .step(let step): OnboardingFlow(mode: .firstLaunch, step: step, isSample: true)
        case .full: OnboardingFlow(mode: .firstLaunch)
        case nil: OnboardingFlow(mode: completed ? .somethingChanged : .firstLaunch)
        }
    }

    static func showsAtLaunch(
        permissionsMissing: Bool, completed: Bool, launch: OnboardingLaunch?
    ) -> Bool {
        permissionsMissing || !completed || launch != nil
    }

    var showsProgress: Bool {
        mode == .firstLaunch && step != .welcome
    }

    var showsBack: Bool {
        mode == .firstLaunch && (step == .permissions || step == .key)
    }

    var showsSkip: Bool {
        mode == .firstLaunch && step == .tryIt
    }

    // ADR 0011 D177
    var page: OnboardingStep {
        step == .done && hasLanded ? .tryIt : step
    }

    var marksCompleted: Bool {
        mode == .firstLaunch && !isSample
    }

    func canContinue(_ grants: OnboardingGrants) -> Bool {
        switch mode {
        case .somethingChanged:
            return grants.microphone && grants.accessibility
                && (!showsGlobeRow(grants) || grants.isGlobeKeyDone)
        case .firstLaunch:
            switch step {
            case .welcome, .done: return true
            case .permissions: return grants.microphone && grants.accessibility
            case .key: return grants.isGlobeKeyDone
            case .tryIt: return false
            }
        }
    }

    func showsGlobeRow(_ grants: OnboardingGrants) -> Bool {
        guard PermissionsModel.showsGlobeKey(hotkey: grants.hotkey) else { return false }
        return switch mode {
        case .firstLaunch: step == .key
        case .somethingChanged: keepsGlobeRow || grants.globeKey != .doNothing
        }
    }

    // ADR 0011 D178
    func showsSpeechRow(_ grants: OnboardingGrants) -> Bool {
        switch mode {
        case .firstLaunch: step == .permissions
        case .somethingChanged:
            keepsSpeechRow
                || (grants.hearsWithApple && grants.speech.map { $0 != .installed } ?? false)
        }
    }

    mutating func note(_ grants: OnboardingGrants) {
        guard mode == .somethingChanged else { return }
        keepsGlobeRow = showsGlobeRow(grants)
        keepsSpeechRow = showsSpeechRow(grants)
    }

    @discardableResult
    mutating func advance(_ grants: OnboardingGrants) -> Bool {
        guard mode == .firstLaunch, step != .tryIt, canContinue(grants), let next = step.next
        else { return false }
        step = next
        travel = .forward
        return true
    }

    mutating func back() {
        guard showsBack, let previous = step.previous else { return }
        step = previous
        travel = .back
    }

    mutating func skip() {
        guard showsSkip else { return }
        text = ""
        hasLanded = false
        step = .done
        travel = .forward
    }

    // ADR 0011 D179
    mutating func land(take: String?) {
        guard mode == .firstLaunch, step == .tryIt else { return }
        text = Self.landedText(field: text, take: take)
        hasLanded = true
        step = .done
        travel = .landed
    }

    static func landedText(field: String, take: String?) -> String {
        field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (take ?? field) : field
    }

    // ADR 0011 D180
    static func isNewTake(
        baseline: UUID?, newestID: UUID?, newestStartedAt: Date?, arrivedAt: Date
    ) -> Bool {
        guard let newestID, let newestStartedAt, newestID != baseline else { return false }
        return newestStartedAt >= arrivedAt
    }

    // ADR 0011 D181
    static func isFirstText(old: String, new: String) -> Bool {
        old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
