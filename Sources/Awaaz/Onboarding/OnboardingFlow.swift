import AwaazCore
import AwaazSpeech
import Foundation

/// Where the first launch window is and what each button may do there. Pure: the model feeds it
/// the grants, the history and the field, and it answers.
struct OnboardingFlow: Equatable {
    /// The sentence the done step shows when `--onboarding-step 5` opens it for a screenshot.
    static let sampleSentence =
        "Can we do Thursday instead? I have the doctor on Wednesday afternoon and would rather not rush it."

    let mode: OnboardingMode
    private(set) var step: OnboardingStep
    /// Opened by `--onboarding-step`: the grants read as granted and Done marks nothing.
    let isSample: Bool
    /// The try-it field's text, and the sentence the done step shows.
    var text: String
    /// Whether the first take landed in the try-it field; false after Skip.
    private(set) var hasLanded = false
    /// Which way the last step change went, which the step's transition reads.
    private(set) var travel = OnboardingTravel.forward
    /// Something changed keeps a row once it has shown, so it turns to done in place rather
    /// than vanishing the moment the setting changes.
    private(set) var keepsGlobeRow = false
    private(set) var keepsSpeechRow = false

    init(mode: OnboardingMode, step: OnboardingStep = .welcome, isSample: Bool = false) {
        self.mode = mode
        self.step = mode == .somethingChanged ? .permissions : step
        self.isSample = isSample
        text = isSample && step == .done ? Self.sampleSentence : ""
        hasLanded = isSample && step == .done
    }

    /// The flow a showing of the window starts: a launch argument first, then the full flow
    /// until it has been completed once, then Something changed.
    static func start(launch: OnboardingLaunch?, completed: Bool) -> OnboardingFlow {
        switch launch {
        case .step(let step): OnboardingFlow(mode: .firstLaunch, step: step, isSample: true)
        case .full: OnboardingFlow(mode: .firstLaunch)
        case nil: OnboardingFlow(mode: completed ? .somethingChanged : .firstLaunch)
        }
    }

    /// Whether the launch shows the window: a grant missing, the flow never completed, or a
    /// launch argument asking for it.
    static func showsAtLaunch(
        permissionsMissing: Bool, completed: Bool, launch: OnboardingLaunch?
    ) -> Bool {
        permissionsMissing || !completed || launch != nil
    }

    // MARK: Chrome

    /// The progress line: every step of the full flow but the welcome.
    var showsProgress: Bool {
        mode == .firstLaunch && step != .welcome
    }

    /// Back, at the bottom trailing corner beside the primary button, on the permissions and key
    /// steps only: the try-it step has Skip and the done step its
    /// own two buttons.
    var showsBack: Bool {
        mode == .firstLaunch && (step == .permissions || step == .key)
    }

    /// Skip, on the try-it step only.
    var showsSkip: Bool {
        mode == .firstLaunch && step == .tryIt
    }

    /// The page the step is drawn on, which the step's transition keys on. The done step after a
    /// landing is the try-it page changed in place, so the field is drawn once and settles; after
    /// Skip it is a page of its own that slides in.
    var page: OnboardingStep {
        step == .done && hasLanded ? .tryIt : step
    }

    /// Whether finishing records the flow as completed in defaults.
    var marksCompleted: Bool {
        mode == .firstLaunch && !isSample
    }

    // MARK: Rules

    /// Whether the primary button is enabled: Set up always, Continue on the permissions step
    /// once both grants are in, Continue on the key step unless Fn still opens the emoji picker,
    /// and Done. The try-it step has no primary button; it completes itself. Something changed
    /// enables Done once every row it shows is done.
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

    /// The Globe key row: on the key step while the key is Fn, and in Something changed while
    /// the key is Fn and the setting is not Do Nothing, kept once shown.
    func showsGlobeRow(_ grants: OnboardingGrants) -> Bool {
        guard PermissionsModel.showsGlobeKey(hotkey: grants.hotkey) else { return false }
        return switch mode {
        case .firstLaunch: step == .key
        case .somethingChanged: keepsGlobeRow || grants.globeKey != .doNothing
        }
    }

    /// The speech model row: always on the permissions step of the full flow, and in Something
    /// changed while Apple's recognizer hears the language and its model is missing, kept once
    /// shown, since nothing else leads to it.
    func showsSpeechRow(_ grants: OnboardingGrants) -> Bool {
        switch mode {
        case .firstLaunch: step == .permissions
        case .somethingChanged:
            keepsSpeechRow
                || (grants.hearsWithApple && grants.speech.map { $0 != .installed } ?? false)
        }
    }

    /// Records which rows Something changed has shown, after each read of the grants.
    mutating func note(_ grants: OnboardingGrants) {
        guard mode == .somethingChanged else { return }
        keepsGlobeRow = showsGlobeRow(grants)
        keepsSpeechRow = showsSpeechRow(grants)
    }

    /// Set up and Continue: moves on when the rule allows. Returns whether it moved.
    @discardableResult
    mutating func advance(_ grants: OnboardingGrants) -> Bool {
        guard mode == .firstLaunch, step != .tryIt, canContinue(grants), let next = step.next
        else { return false }
        step = next
        travel = .forward
        return true
    }

    /// Back: one step back, from the permissions or the key step.
    mutating func back() {
        guard showsBack, let previous = step.previous else { return }
        step = previous
        travel = .back
    }

    /// Skip: to the done step with the field empty.
    mutating func skip() {
        guard showsSkip else { return }
        text = ""
        hasLanded = false
        step = .done
        travel = .forward
    }

    /// The first take landed: to the done step with the field's text, or the take's own text
    /// when the paste has not reached the field.
    mutating func land(take: String?) {
        guard mode == .firstLaunch, step == .tryIt else { return }
        text = Self.landedText(field: text, take: take)
        hasLanded = true
        step = .done
        travel = .landed
    }

    /// The sentence the done step shows: what the field holds, else what the take stored.
    static func landedText(field: String, take: String?) -> String {
        field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (take ?? field) : field
    }

    /// Whether history's newest take is one made since the try-it step appeared: history reloads
    /// after every stored take, so a new first row is the landed take.
    static func isNewTake(
        baseline: UUID?, newestID: UUID?, newestStartedAt: Date?, arrivedAt: Date
    ) -> Bool {
        guard let newestID, let newestStartedAt, newestID != baseline else { return false }
        return newestStartedAt >= arrivedAt
    }

    /// Whether the field went from empty to holding words: the landing signal when the store is
    /// closed and history never gains a row.
    static func isFirstText(old: String, new: String) -> Bool {
        old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
