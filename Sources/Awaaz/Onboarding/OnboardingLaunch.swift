enum OnboardingLaunch: Equatable {
    case full
    case step(OnboardingStep)

    static let current = parse(CommandLine.arguments)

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
