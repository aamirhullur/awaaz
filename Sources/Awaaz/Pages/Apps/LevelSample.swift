import AwaazCore

/// One take as said and as the writer would write it at each rewrite level, for the Apps page to
/// show what a level does. The page uses the fixed sample today; a real take from the profile's
/// app can stand in once there are outputs for every level to show.
nonisolated struct LevelSample: Equatable {
    /// What the person said, as the recognizer heard it.
    let said: String
    /// What the writer makes of it at each level.
    let written: [AppProfile.RewriteLevel: String]

    /// The changes at `level`; nothing changed when the sample has no output for it.
    func changes(at level: AppProfile.RewriteLevel) -> WordChanges {
        WordChanges(said: said, written: written[level] ?? said)
    }

    /// A take to a coding agent, filler and all, and what each level makes of it: light drops the
    /// fillers and fixes punctuation, standard also smooths the wording, full rewrites it for
    /// clarity. FixBarPlacement is spelled the way the dictionary knows it at every level.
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
