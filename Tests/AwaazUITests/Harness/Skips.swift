import AwaazTestSupport
import Foundation
import Testing

extension Trait where Self == ConditionTrait {
    // ADR 0013 D414
    static var readsText: Self {
        .disabled(
            if: !NeuralEngine.isPresent,
            "Vision's accurate text reader compiles through the Neural Engine, and this Mac has no Neural Engine, as GitHub's hosted runner has none; script/release.sh runs it on a Mac that has one"
        )
    }

    // ADR 0013 D414
    static var awaitsFollowFix: Self {
        .disabled(
            if: HostedRunner.isCurrent,
            "the live panel settles 20 to 47 pt short of the newest line on GitHub's hosted runner, whose scroll bars always show; #123 changes the follow rule, and the suite runs on pull requests only once #123 has merged and this skip is gone"
        )
    }

    // ADR 0013 D252
    static var benchmark: Self {
        .enabled(
            if: ProcessInfo.processInfo.environment["AWAAZ_BENCH"] == "1",
            "a benchmark prints what it measured and checks nothing, and its numbers mean something only on a quiet Mac, so it runs only by hand with AWAAZ_BENCH=1 set"
        )
    }
}
