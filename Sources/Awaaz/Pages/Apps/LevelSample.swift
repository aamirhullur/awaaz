import AwaazCore

nonisolated struct LevelSample: Equatable {
    let said: String
    let written: [AppProfile.RewriteLevel: String]

    func changes(at level: AppProfile.RewriteLevel) -> WordChanges {
        WordChanges(said: said, written: written[level] ?? said)
    }

    // ADR 0008 D4
    static let fixed = LevelSample(
        said:
            "um so can you uh check why the pill jumps when I drag it near the dock like look at "
            + "fix bar placement first",
        written: [
            .light:
                "Can you check why the pill jumps when I drag it near the Dock? Look at "
                + "FixBarPlacement first.",
            .standard:
                "Can you check why the pill jumps when I drag it near the Dock? Start with "
                + "FixBarPlacement.",
            .full:
                "Find out why the pill jumps when dragged near the Dock, starting with "
                + "FixBarPlacement.",
        ])
}
