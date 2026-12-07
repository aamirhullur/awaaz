---
name: verify-awaaz
description: Drive the real Awaaz macOS app (its window, sheets and menu bar menu) through Accessibility to prove a feature works, with screenshots, Accessibility dumps and on-disk side effects as evidence. Uses the isolated Awaaz E2E build on a throwaway store, never Awaaz or Awaaz Dev. Reach for it when a change to a page, sheet, menu or stored data needs proof in the running app beyond `swift test`, or when asked to verify, dogfood or screenshot Awaaz.
---

# Verify Awaaz

Awaaz is a menu bar dictation app with one window (Today, Takes, Meetings, Dictionary, Apps, Privacy, Settings). Verification drives `Awaaz E2E.app`: a debug Dev build under its own bundle id, `com.razah.awaaz.e2e.dev`, without models. Each launch gets `--e2e <throwaway folder>`, which holds its store, audio and key, and is seeded with `E2EFixture` (Sources/Awaaz/E2E/E2EFixture.swift). That build registers no hotkey tap, login item or crash helper: its hotkey hears only keys the harness posts to it. It never takes the focus. It cannot touch Awaaz or Awaaz Dev, their data or their settings, so it runs beside them.

The driver is the repo's own harness: Swift Testing tests in `Tests/AwaazE2ETests` drive the app through `AppSession` (Tests/AwaazE2ETests/Harness/AppSession.swift), using AX identifiers set in the views. `script/e2e.sh` builds the app, runs the tests and checks isolation. The helpers below wrap it. Paths are relative to the repo root.

## The one rule before driving

The run puts the app's windows on screen, behind the front app, for minutes. It also reads the clipboard and puts it back. `script/e2e.sh` refuses to run without `--i-am-away`. Pass that flag, or run `drive.sh`, only after the person says in this conversation that they are away or that windows on screen are fine. Their consent covers that one run, not later runs. If you lack it, do everything up to Drive, then ask. `swift test` alone (offscreen UI snapshots, no window) needs no such consent, but it is not proof in the real app.

## Launch

In a worktree, share one build folder with the tests: `export AWAAZ_SCRATCH_PATH=.build` before `script/verify.py tests`, `swift test --scratch-path .build` and any E2E run or helper here. Unset, E2E builds into `.build-e2e`, a second multi-GB build. The paths below say `.build-e2e`; read them as your build folder.

There is no long-lived server. Each test launches its own fresh instance and ends it, so launch means building the app once:

- `AWAAZ_FLAVOR=e2e AWAAZ_NO_MODELS=1 AWAAZ_CONFIG=debug AWAAZ_SCRATCH_PATH="$PWD/.build-e2e" AWAAZ_DIST_DIR="$PWD/.build-e2e/dist" script/build.sh > .build-e2e/build.log 2>&1`. This is the exact build `script/e2e.sh` does. Run it in the background (2 to 10 minutes cold). It is ready when the log ends `==> built .../.build-e2e/dist/Awaaz E2E.app`. It needs no consent: it opens nothing.
- `drive.sh` rebuilds by itself when any file in Sources, Resources or Package.swift is newer than the app. Pass `--rebuild` to force it.
- An instance is usable when its menu bar item exists, its main window is open and `today.headline` starts with `Today you said`, which means the fixture is seeded. `AppSession.launch` waits for all three (20 s each) before a test body runs. A launch with `opensWindow: false` (the `Hotkey` suite) opens no window and instead waits for `stored-takes.txt` in its throwaway folder, which the app writes once the fixture is seeded and the hotkey listens, so it runs with a full-screen app in front.
- The build is made from the working tree, including uncommitted changes. When Sources, Resources or Package.swift have uncommitted changes, `doctor.sh` marks the commit `-dirty` and `proof.md` writes `(dirty tree)` after it. To prove a commit on its own, commit first and run with `--rebuild`, or run from a clean worktree.

Teardown: each test ends its own pid (SIGTERM, then SIGKILL). `script/e2e.sh` then ends any E2E instance left over and deletes the E2E defaults domain and saved state. `cleanup.sh` does the same after a crashed or interrupted run.

## Doctor

`.claude/skills/verify-awaaz/scripts/doctor.sh` is read-only. Run it first, and again whenever something looks off. It checks Apple Silicon, the toolchain, the signing identity, the Accessibility and Screen Recording grants for the app that owns this shell, and whether the app in front is full screen. A full-screen app puts the E2E main window on another Space, where Accessibility cannot see it, so it WARNs: the `Hotkey` suite opens no window and runs as usual, while every test that opens the window skips before launching anything. To prove a window journey, wait for a run with no full-screen app in front, or ask the person; never change their windows yourself. Do not try to put the window on the full-screen Space: macOS shows another app's window there only above the full-screen app, on the person's screen (2026-11-18, every collection behavior and ordering tried). Never launch throwaway probe apps or debug builds that open windows to experiment with Spaces or ordering: they land on the person's screen. It also checks the E2E bundle id, and whether the app is fresh against HEAD and the sources. It also checks that no other E2E instance or E2E `swift test` is running. Exit 0 means fit to drive, and WARN lines do not fail it. If it reports an E2E instance or test you did not start, another agent may be driving: stop and ask. Two runs share one screen, pasteboard and bundle id.

## Drive

Run an existing journey:

```
.claude/skills/verify-awaaz/scripts/drive.sh --i-am-away --filter 'Dictionary/addAWordThroughTheSheet'
```

`--filter` is a Swift Testing regex. `script/e2e.sh` passes `AwaazE2ETests.*<filter>`, which is not anchored, so it runs every test whose id contains a match: `Takes` also runs `MenuBar/takesOpensTheWindowOnTakes`, and `Settings` also runs `Navigation/menuSettingsShowsTheSettingsPageInTheSameWindow`. To run one suite, end its name with a slash, as in `'Takes/'`, or name one test with `'Suite/testName'`. The suites are `Hotkey`, `Dictionary`, `Takes`, `Meetings`, `MeetingLive`, `RemoteMeetings`, `CalendarNames`, `Today`, `Privacy`, `Apps`, `Navigation`, `Settings`, `Window`, `Pill`, `MenuBar`, `Visual`, `Isolation` and `Leaks`. A filter that matches no test exits 3. Run it in the background with Bash `run_in_background`, since a whole suite takes minutes. Each feature file in `features/` names the tests for its journeys, not every test. `rg -n '@Test' Tests/AwaazE2ETests` lists them all.

To prove a new or changed behavior, write the journey as a test, then drive it. Add an `@Test` inside the matching `extension E2E { @Suite @MainActor struct <Page> { ... } }` in `Tests/AwaazE2ETests/<Page>Tests.swift`. A new page gets a new file with the same shape, and the outer `E2E` suite already carries `.serialized, .e2e`. Use only the harness's user-level calls:

- `try await withApp { app in ... }` launches a fresh seeded instance and ends it. `withApp(arguments: { root in [E2EMode.exportFlag, root.appending(path: "export").path(percentEncoded: false)] })` makes Export write into the throwaway folder, with no panel.
- `app.show(.dictionary)` selects a page in the sidebar. The pages are `.today .takes .meetings .dictionary .apps .privacy .settings`.
- `app.press(.id("dictionary.addWord"))`, `app.element(.id(...))`, `app.text(.id("page.subtitle"))`, `app.elements(.idPrefix("dictionary.replacements.row."))`, `app.waitGone(.id(...))`.
- `app.sheet("dictionary.addWord.sheet")`, `app.enter("Kubernetes", into: field)`, `app.confirmSheet(id, button:)`, `app.cancelSheet(id)`.
- `app.pressStatusMenuItem("Pause Listening")` for the menu bar menu, `app.pressMenuItem(["Edit", "Undo"], identifier: "undo:")` for the main menu, and `row.perform(named: "Remove and Never Learn")` for a context action.
- `Wait.until("what", timeout:) { ... }` and `Wait.value` instead of sleeps.
- Evidence: `try await app.screenshot("<name>", window: try await app.mainWindow(), comparesWithReference: false)` and `app.dumpTree("<name>")`.

Find handles with `rg -n 'accessibilityIdentifier' Sources/Awaaz`. Prefer an identifier over a label, and a label over position. Never write to app internals, call `@testable` setters or seed rows from the test to reach a state. Reach it through the UI, or add it to `E2EFixture` if a real user would have that data. A new test that covers a mapped feature stays in the suite and goes in that feature's file. A one-off probe gets deleted before committing.

- `app.keys(.doubleTap)`, `app.keys(.tap)`, `app.keys(.escape)` and bursts such as `app.keys(.tap, .press, .otherKey, .release, .doubleTap)` post keys to the launch's own hotkey. `app.pill` reads the pill (caption, hint, lock badge), `app.waitForLock()` and `app.waitForPillGone()` wait on it, and `app.landings` reads what each take pasted, and `app.storedTakes` how many takes the store holds.

The harness drives the core take from the key's edges on, through the real decoder, coordinator, shaping, store and pill, on stand-ins for the keyboard, the microphone, the models and the field in front (`features/hotkey.md`). It does not drive the real event tap, the real microphone or models, or a paste into another app. See `features/README.md` for what covers those instead.

## Evidence

Every run writes `<build folder>/artifacts/<YYYYMMDD-HHMMSS>-<random>/`, where the build folder is `$AWAAZ_SCRATCH_PATH`, or `.build-e2e` when it is unset. The folder is gitignored and survives cleanup. It holds:

- `proof.md`: the filter, commit (marked dirty when it is), app build, exit status, how many tests did not run, isolation result, each test's result, and every file below. Start the report from it.
- `events.jsonl`: Swift Testing's event stream, which decides whether every test ran.
- `skipped.tsv`, only when tests did not run: one line per skipped test or case, with its group, test id and reason.
- `test.log`: the full Swift Testing output. `build.log` appears only when this run built the app.
- `tests/<Test>-<appearance>/`: that test's screenshots, plus `failure.ax.txt`, its Accessibility tree, when the test threw. `screens/` holds a copy of every screenshot.
- `isolation-before.txt`, `isolation-after.txt`, and `isolation.diff` when they differ. These cover the data folders and defaults of Awaaz and Awaaz Dev, and `/Applications/Awaaz.app`. A running Awaaz or Awaaz Dev can change them by itself. Say which one before blaming the run.
- `roots/<test>-<appearance>-<id>/`: the throwaway store and exported files, kept by `--keep` so side effects can be read until cleanup.

Proof standards:

- Drive the user's path: a sidebar row, a button, a sheet or a menu item, as a person would. Do not drive an internal setter.
- Capture the action and the resulting state. Assert the visible change (a row, a count in `page.subtitle`, a tab label like `Learned, 2`) and the stored one. For a mutation, relaunch with `app.relaunch()` (same folder) and see it again. Or read the file it wrote under `roots/` (Export writes `takes.json`, `dictionary.json`, `fixes.json` and the `.m4a` files).
- Open every screenshot you cite (Read it) and check that it shows the window and the thing claimed at a normal size. Never cite one you have not looked at.
- A test that did not run is not verified. The run reads Swift Testing's event stream, prints `NOT VERIFIED: N test(s) did not run` with each reason, writes them to `skipped.tsv`, and exits 4 (failures exit 1). It also exits 4 when the stream is missing, malformed or never ended, and 3 when no test ran. `--allow-skips` turns only skipped tests beside tests that ran into a pass, never a run where no test ran (still 3) or an unfinished or malformed stream (still 4); a run with it that printed `NOT VERIFIED` is still not verified. Report such a run as "not verified: N window tests skipped" with the reason it printed (a full-screen app in front, `keysToProcess` keys or a menu item the background app ignored, a disabled test), and name the journeys it leaves unproven. Never write "E2E passed" for a run that exited 4, or that was run with `--allow-skips` and printed `NOT VERIFIED`. A 91-test skip went out as "E2E passed" on three PRs on 2026-12-04.
- The fixture and the throwaway store are the production boundary. Do not mock beyond them.

## Cleanup

`.claude/skills/verify-awaaz/scripts/cleanup.sh` ends only processes whose executable path starts with `<build folder>/dist/Awaaz E2E.app/Contents/MacOS/` (compared as plain text, not a pattern), deletes only real folders inside the build folder's artifacts (never through a symlink), refuses (exit 2) a build folder outside the checkout, the checkout itself, `.git` or anything in it, a folder holding tracked files, and any folder when git cannot answer that, and deletes the E2E defaults domain and saved window state. It also removes every `roots/` throwaway store. It keeps `proof.md`, the logs, `tests/` and `screens/`. Run it after every run, failed ones included, then `ls <build folder>/artifacts/<YYYYMMDD-HHMMSS>-<random>/proof.md` to confirm the evidence is still there. `cleanup.sh --all-evidence` also deletes the evidence folders. Use it only when the person asks. Never `pkill` Awaaz or Awaaz Dev, and never run `script/run.sh` for verification, since it ends every Awaaz Dev.

## Helpers

| Command | Does |
|---|---|
| `.claude/skills/verify-awaaz/scripts/doctor.sh` | read-only fitness check, exit 0 or 1 |
| `.claude/skills/verify-awaaz/scripts/drive.sh --i-am-away --filter <regex> [--rebuild] [--allow-skips] [--simulate-full-screen <app>]` | builds if stale, runs the matching E2E tests with `--keep`, writes `proof.md`, prints the evidence folder; exits 4 when tests did not run, 3 when the filter matched none |
| `.claude/skills/verify-awaaz/scripts/cleanup.sh [--all-evidence]` | ends leftover E2E instances, clears E2E settings and throwaway stores, keeps evidence |
| `script/e2e.sh --i-am-away [--rebuild] [--record] [--keep] [--allow-skips] [--simulate-full-screen <app>] [--filter <regex>]` | the underlying runner: exits 0 when every test ran and passed, 1 on a failure, 4 when tests did not run; `--allow-skips` turns that 4 into 0. `--record` rewrites `Tests/AwaazE2ETests/References`, so use it only for a deliberate visual change |

## Feature map

`features/README.md` indexes the user-facing features, with one recipe each. Drive every entry point a feature lists, not just the most convenient one.
