/// The five steps of the first launch, in order.
enum OnboardingStep: Int, CaseIterable, Comparable {
    case welcome = 1
    case permissions
    case key
    case tryIt
    case done

    /// The step Continue leads to; nil on the last.
    var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }

    /// The step Back leads to; nil on the first.
    var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
    }

    static func < (lhs: OnboardingStep, rhs: OnboardingStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
