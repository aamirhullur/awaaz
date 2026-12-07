# Awaaz

Awaaz is a macOS dictation app. Tap a key, speak, tap it again: the words are heard on the Mac, cleaned up, and pasted into the field you were typing in. It lives in the menu bar, with one window for takes, the dictionary and settings.

This file is for anyone changing the code, people and agents alike.

## Proving a change

`script/can-verify.sh` says which checks this machine can run; the session start hook prints it.

- Report every change as **proven live** (seen in the running app: the `verify-awaaz` skill for the window and menu bar, Awaaz Dev via `script/build.sh && script/run.sh` for the hotkey and take path), **tested** (`script/verify.py` passed), or **not verified** (name the missing check and why). Never claim more than was seen.
- A bug fix comes with a test that fails on the old code. Run it red before the fix.
- Where two parts meet across threads or tasks (the hotkey tap and the take, the recognizer, the store), test the real parts together with one running ahead of the other, as `HotkeyTakeTests` does. Each part's own tests pass while the two disagree.
- Off macOS 27 on Apple Silicon, as in a cloud session, nothing builds: edit only and report not verified.
- A change to how a screen looks or moves gets a design review before the PR opens, by a reviewer who did not make the change, applying the `emil-design-eng` skill to the `script/snapshot-review.sh` sheets and, for motion, a strip from `script/motion-strip.sh` or `Offscreen.frames`; the sheets go in the PR's before and after. On 2026-11-12 Done sat on the countdown bar and two captions overlapped, and both passed every test.

To check that a change compiles, run `script/check.sh`: it builds the app and its helpers in debug, under a lock every worktree shares, in about 40 s the first time in a worktree and seconds after; `--tests` adds the test targets, about seven times the work.

Before committing: `xcrun swift-format format --configuration .swift-format -i` on the Swift files changed; `script/verify.py tests` (only targets whose inputs changed; once the repo is public CI runs it on each PR without the UI snapshots and Thread Sanitizer nightly, and `script/release.sh` runs both sanitizers before shipping); after a deliberate change to a screen's look, `SNAPSHOT_TESTING_RECORD=all swift test --filter AwaazUITests` and a look at every image git shows changed (`=failed` keeps a change under the 0.5% tolerance out of git and out of review); a line under Unreleased in `CHANGELOG.md` for anything a user would notice. `script/release.sh` ships the installed app, only when asked.

## What defines Awaaz

- **Local-only.** Nothing leaves the Mac.
- **Idle-free.** No timers, no polling, event driven only. Nothing that blocks runs on the main thread (`BlockingCallsTests`).
- **Two apps, never crossing.** Awaaz and Awaaz Dev keep their own data, settings and grants. Tests and E2E runs use throwaway stores and never touch either app's data.
- **Main actor first.** The app target defaults to the main actor; libraries ship `nonisolated` APIs. Main actor before `async`, `async` before `@concurrent`, `@concurrent` before `actor`. Every escape from the race and isolation checks is listed with its reason in `ConcurrencyEscapesTests`, which fails on a new one.
- **Values first.** Structs and enums, `let` before `var`, `some P` before `any P`, concrete types before protocols. A protocol exists only where two implementations do, a test fake counting as one.
- **Hardware-free tests.** Capture, recognition, Accessibility and the pasteboard sit behind small protocols with fakes. Deadlines sleep on an injected clock (`TestClock`). Every module with pure logic has Swift Testing tests.
- **Redacted logs.** `Logger` from `os`, subsystem the bundle id, one category per module, private data with the default redaction. Never `print` in library code.
- **Made-up test data.** Names of people, companies, apps and machines, and the sentences in tests, docs, screenshots and PRs, are invented for them. Never take them from real takes, a real dictionary or meeting, the people you work with, an employer or its customers, or this Mac.
- **Plain names.** No type prefixes, `get` prefixes, `Manager` or `Helper`. A file is named after its main type. Public API gets a one-line doc comment; no file headers except the notice on copied code.
- **ASCII-only.** Code, comments, docs and commits: no em dashes, arrows or middle dots. Markdown paragraphs are one line each.

When one of these fights the task, say so and ask first.

## Commits

One line, `type(scope): 3-5 word summary`, no body and no trailers. The scope is the area changed, lowercase: a module (`audio`, `store`, `writing`) or `app`, `build`, `docs`.

## Pull requests

- Open every PR ready, not as a draft. The title follows the commit format, in plain words.
- The description follows [the PR template](.github/pull_request_template.md), which `gh pr create --body` skips: Why, How it works, What changed, Scope, Blast radius, Verification. Write it for a reviewer who has not seen the work, in plain words before code names.
- A sequence or flow gets a mermaid diagram. A change to how a screen looks gets before and after screenshots, uploaded to the PR on GitHub, never committed.

## Documentation

- The code says what it does, without comments. The only comments are the one-line doc comment on public API, the notice on copied code (which keeps its upstream comments), tool directives, and ADR pointers.
- A reason the code cannot show (a measurement, a past bug, a constraint, an ordering between threads or tasks) is a decision in its area's record in [docs/adr/](docs/adr/README.md), with a pointer such as `// ADR 0002 D9` beside the code it governs. A change that makes a decision untrue edits or removes the decision and its pointer with it.
- A comment that defends a workaround is an issue to fix the workaround, not a comment.
- [docs/](docs/) holds how to build, test and release, and the decision records. Keep it in step with the scripts.
- Plans, research, eval results and design explorations stay out of this repo.

## Read when relevant

- Which module holds what, the two apps, models and signing: [docs/development.md](docs/development.md).
- The test suites, `verify.py`, E2E and the test doubles: [docs/testing.md](docs/testing.md).
- Proving a window, sheet or menu change in the running app: the `verify-awaaz` skill.
