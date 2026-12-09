import AwaazTestSupport
import Testing

// ADR 0013 D414
extension Trait where Self == ConditionTrait {
    static var readsText: Self {
        .disabled(
            if: HostedRunner.isCurrent,
            "Vision's text reader reads nothing on GitHub's hosted runner; script/release.sh runs it"
        )
    }

    static var awaitsFollowFix: Self {
        .disabled(
            if: HostedRunner.isCurrent,
            "the live panel does not reliably settle at the bottom on GitHub's hosted runner; #123 changes the follow rule, so it is checked again once #123 merges"
        )
    }
}
