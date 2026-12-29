import Testing

@testable import Awaaz

@Suite struct OnboardingLaunchTests {
    @Test(
        "the launch arguments parse into a request",
        arguments: [
            ([], OnboardingLaunch?.none),
            (["Awaaz"], nil),
            (["Awaaz", "--onboarding"], .full),
            (["Awaaz", "--onboarding-step", "1"], .step(.welcome)),
            (["Awaaz", "--onboarding-step", "3"], .step(.key)),
            (["Awaaz", "--onboarding-step", "5"], .step(.done)),
            (["Awaaz", "--onboarding-step", "0"], nil),
            (["Awaaz", "--onboarding-step", "6"], nil),
            (["Awaaz", "--onboarding-step", "two"], nil),
            (["Awaaz", "--onboarding-step"], nil),
            (["Awaaz", "--preview-demo", "listening"], nil),
            (["Awaaz", "--onboarding", "--onboarding-step", "4"], .step(.tryIt)),
        ])
    func parse(arguments: [String], expected: OnboardingLaunch?) {
        #expect(OnboardingLaunch.parse(arguments) == expected)
    }
}
