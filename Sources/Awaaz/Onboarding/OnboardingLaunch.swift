/// The launch arguments that open the first launch window for screenshots: `--onboarding` shows
/// the full flow whatever the defaults say, `--onboarding-step <1-5>` opens at one step with
/// sample state and never marks the flow completed.
enum OnboardingLaunch: Equatable {
    case full
    case step(OnboardingStep)

    /// The arguments this process was launched with, parsed once.
    static let current = parse(CommandLine.arguments)

    /// The request in `arguments`, if any; a step outside 1 to 5 is no request.
    static func parse(_ arguments: [String]) -> OnboardingLaunch? {
        if let index = arguments.firstIndex(of: "--onboarding-step") {
            guard arguments.indices.contains(index + 1),
                let number = Int(arguments[index + 1]),
                let step = OnboardingStep(rawValue: number)
            else { return nil }
            return .step(step)
        }
        return arguments.contains("--onboarding") ? .full : nil
    }
}
