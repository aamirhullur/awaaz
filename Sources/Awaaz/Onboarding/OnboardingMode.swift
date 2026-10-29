/// Which window the first launch window is: the whole guided first take, or step 2 alone after
/// a grant was lost.
enum OnboardingMode: Equatable {
    /// All five steps, until the flow is completed once.
    case firstLaunch
    /// The permissions step alone, titled Something changed.
    case somethingChanged
}
