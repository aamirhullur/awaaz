# Awaaz

## Product and architecture

Awaaz is a macOS menu bar app for on-device dictation and meeting transcripts. Dictation shapes the recognized words and pastes them into the focused field. Speech, transcripts and personal data stay on the Mac. Model files can be downloaded.

The app coordinates takes and meetings. AwaazCore owns take state and settings, AwaazHotkey captures key edges, and AwaazAudio captures sound. AwaazSpeech and AwaazParakeet recognize speech, AwaazSpeakers and AwaazMeetings assemble meeting transcripts, and AwaazWriting shapes takes and learns from fixes. AwaazContext reads the focused app, AwaazInsert lands text, and AwaazStore owns encrypted history. AwaazCommand talks to the running app through AwaazRemote over a local socket. AwaazRelaunch reopens the app after a crash.

The app defaults to the main actor and libraries expose nonisolated APIs. Prefer the main actor, then async, then @concurrent, then an actor. Prefer structs, enums and concrete types, `let` before `var`, and use opaque types before existentials. Log with `Logger`, one category per module.

Awaaz and Awaaz Dev have separate settings, grants and encrypted stores. Tests and E2E runs use throwaway stores and never touch either app's data. Dictation history can hold sealed audio. Meeting transcripts keep their lines without the call audio.

## Process

- Use `script/check.sh` for compile checks under the shared build lock. See [development, testing and release guides](docs/README.md).
- Label each claim **proven live**, **tested** or **not verified**, with evidence or a reason. Use the verification skill for the window and menu bar, and Awaaz Dev for the real hotkey and take path. **Tested** means `script/verify.py tests` passed locally. PR CI skips UI snapshots and sanitizers.
- Run a bug's regression test against the old code and the fix. Across threads or tasks, drive the real parts together with one running ahead, as `HotkeyTakeTests` does.
- Have another reviewer inspect [review sheets and motion strips](docs/testing.md#visual-review) for visual changes before opening the PR.
- Use invented names and text in fixtures, docs, screenshots and PRs. Keep real takes, dictionary entries, colleague or employer details and data from this Mac out.
- Keep capture, recognition, Accessibility and the pasteboard behind small protocols with fakes, so tests need no hardware. Introduce a protocol only when it has two implementations, including test fakes. Add tests for each module with pure logic.
- Name files for their main type, skip type prefixes and give public API a one-line doc comment.
- Use 3 to 6 words for a commit summary and name the area changed in the scope. Open PRs ready for review. When passing a PR body directly, copy the applicable headings from the [template](.github/pull_request_template.md).
- Record reasons the code cannot show in the relevant [ADR](docs/adr/README.md) and add its pointer beside the code. Update both when the reasoning changes. Track workarounds that need a fix in issues.
- Keep plans, research and eval results outside the repo. If a project rule conflicts with the task, ask before changing it.
