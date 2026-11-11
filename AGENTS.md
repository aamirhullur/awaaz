# Awaaz

Awaaz is a macOS dictation app. Hold a key, speak, let go: the words are heard on the Mac, cleaned up, and pasted into the field you were typing in. Nothing leaves the Mac. It lives in the menu bar, with one window for takes, the dictionary and settings.

This file is for anyone changing the code, people and agents alike. The runbooks are in [docs/](docs/).

## Ground rules

- Swift 6 language mode on the Swift 6.2 toolchain (tools version 6.2 in Package.swift), with the approachable concurrency features turned on one by one in Package.swift. The app target defaults to the main actor; libraries ship `nonisolated` APIs.
- macOS 27 and Apple Silicon only.
- Structs and enums first, `let` before `var`, `some P` before `any P`, concrete types before protocols. A protocol exists only where two implementations do, a fake in tests counting as one.
- Main actor before `async`, `async` before `@concurrent`, `@concurrent` before `actor`. Every way around the race and isolation checks (`MainActor.assumeIsolated`, `@unchecked Sendable`, `nonisolated(unsafe)`, `Task.detached` in the app) is listed with its reason in `ConcurrencyEscapesTests`; a new one fails the suite until it is reviewed there.
- Idle costs nothing: no timers, no polling, event driven only. Nothing that blocks runs on the main thread (`BlockingCallsTests`).
- `Logger` from `os`, subsystem the bundle id, one category per module. Never `print` in library code. Private data is interpolated with the default redaction.
- Every module with pure logic has Swift Testing tests. No hardware in unit tests: capture, recognition, Accessibility and the pasteboard sit behind small protocols with fakes. Deadlines and holds sleep on an injected clock, so tests move time themselves (`TestClock`).
- Names: no type prefixes, no `get` prefixes, no `Manager` or `Helper`. A file is named after the main type it holds.
- Public API gets a one-line doc comment. No file headers or license banners, except the notice on code copied from another project.
- ASCII only in code, comments, docs and commits: no em dashes, arrows or middle dots. Markdown paragraphs are one line each.
- Format with `swift-format` from the Xcode toolchain and the repo's `.swift-format` before committing.

## Where code lives

| Target | Holds |
|---|---|
| `Awaaz` | the app: menu bar, the window and its pages, the preview pill, the take pipeline (`TakeCoordinator`) |
| `AwaazCore` | the take state machine, settings, app profiles, landing rules |
| `AwaazAudio` | microphone capture, devices, format conversion, levels, muting other audio |
| `AwaazSpeech` | the `SpeechRecognizing` protocol and Apple's recognizer |
| `AwaazParakeet` | Parakeet Unified on CoreML, the English engine |
| `AwaazHotkey` | the global hotkey and its event tap |
| `AwaazInsert` | where text lands, pasting, the focused field |
| `AwaazContext` | the app in front, its window, the selection and field text |
| `AwaazStore` | the encrypted history: SQLCipher, sealed audio, the key, export |
| `AwaazWriting` | the shaper (spoken commands, replacements, snippets), the dictionary matcher, learning from fixes |
| `AwaazRelaunch` | the helper that reopens the app after a crash and says so |

Tests sit in `Tests/<Target>Tests`, with shared doubles in `Tests/AwaazTestSupport`.

## Proving a change

`script/can-verify.sh` says which checks this machine can run; the session start hook prints it.

- Every change is reported as one of: **proven live** (seen in the running app: the `verify-awaaz` skill for the window and menu bar, Awaaz Dev, built with `script/build.sh && script/run.sh`, for the hotkey and take path), **tested** (`script/verify.py` passed), or **not verified** (name the missing check and why). Never more than was seen.
- A bug fix comes with a test that fails on the old code. Run it red before the fix.
- Where two parts meet across threads or tasks (the hotkey tap and the take, the recognizer, the store), test the real parts together, with one side running ahead of the other, as `HotkeyTakeTests` does. Tests of each part alone pass while the two disagree.
- Where nothing can be built (not macOS 27 on Apple Silicon, as in a cloud session), edit only and report not verified.

Before committing: `xcrun swift-format format --configuration .swift-format -i` on the Swift files changed; `script/verify.py` (tests, Thread and Address Sanitizer, only targets whose inputs changed); after a deliberate change to a screen's look, `SNAPSHOT_TESTING_RECORD=failed swift test --filter AwaazUITests` and a look at every changed image; a line under Unreleased in `CHANGELOG.md` for anything a user would notice. Ship the installed app (`script/release.sh`) only when asked.

## Commits

One line, `type(scope): 3-5 word summary`, no body and no trailers. The scope is the area changed, lowercase: a module (`audio`, `store`, `writing`) or `app`, `build`, `docs`.

## Documentation

- The code says what it does. A comment says why, where the reason is not plain from the code: a measurement, a past bug, a constraint.
- [docs/](docs/) holds how to build, test and release. Keep it in step with the scripts.
- Plans, research, eval results and design explorations stay out of this repo.
