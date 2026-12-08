# Testing

## Test design

Use `try #require` for a clock wait that gates a later step. If the wait fails, the test must stop before trying to await a sleep that the clock never reached.

A new element on the pill, card or notice needs a layout probe and an entry for each state that draws it in [LayoutCollisionTests](../Tests/AwaazUITests/LayoutCollisionTests.swift).

## Visual review

After an intentional change to how a screen looks, run `SNAPSHOT_TESTING_RECORD=all swift test --filter AwaazUITests` and inspect every changed snapshot. Revert changes caused solely by another Mac's installed app icons.

Compare the snapshots with `script/snapshot-review.sh`. A small pixel change can pass the snapshot tolerance, and motion needs intermediate frames from `script/motion-strip.sh` or [the offscreen renderer](../Tests/AwaazUITests/Harness/Offscreen.swift).

## End to end

Read [verify-awaaz](../.claude/skills/verify-awaaz/SKILL.md) before running the app on a shared Mac. Accessibility sees only the front Space, so a full-screen app can leave window journeys unverified.

In a worktree, set `AWAAZ_SCRATCH_PATH=.build` so verify.py and E2E share the same build. Pass `--scratch-path .build` to direct SwiftPM invocations there too.

## Replay

Get permission before exporting takes with `script/dictionary-replay.py`. Clean the decrypted export when finished. This replay omits screen words and can apply learned replacements the user changed back.
