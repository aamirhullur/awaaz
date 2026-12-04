# Awaaz verification map

This folder is the maintained source for verifying what a person sees and does in Awaaz. Read this index before driving the app. Then use the matching feature file as the recipe.

## Baseline preconditions

- `.claude/skills/verify-awaaz/scripts/doctor.sh` exits 0.
- The person has said in this conversation that they are away, or that windows on screen are fine for this run.
- Each test launches a fresh `Awaaz E2E.app` with `--e2e <throwaway folder>`, seeded with `E2EFixture` around the moment of launch. Today holds 6 takes (52 words, most to Mail, 1 did not land). Earlier days hold 3 more. The dictionary holds 6 entries: the words Parakeet and SwiftUI, the typed `awaz` written as `awaaz`, and three learned rules including `get hub`, `flicker pro` and `tail scale`. There are 2 snippets (`my address`, `sign off`) and one never-learn pair (`their` written as `there`). TextEdit has a profile. Three meetings: today's Safari call with You, Priya and Speaker 3, yesterday's FaceTime call, and an interrupted call three days back.
- Nothing else is running from `.build-e2e/dist/Awaaz E2E.app`.

## Driving conventions

- Run journeys with `.claude/skills/verify-awaaz/scripts/drive.sh --i-am-away --filter '<Suite>/<test>'`, one feature at a time.
- A new journey is an `@Test` in `Tests/AwaazE2ETests/<Suite>Tests.swift` built on `withApp` and `AppSession`. Its file and suite are named in the feature file.
- Address elements by AX identifier (`.id("dictionary.addWord")`). Use exact text only for what the person reads (`page.subtitle`, tab labels).
- Wait for an effect with `Wait.until`. Never sleep a fixed time.
- Every launch starts from the fixture, so a mutation needs no restore. A test that changes the clipboard holds a `ClipboardGuard` and restores it.

## Proof and skip reporting

- Cite `proof.md` from the evidence folder, the test names that passed, and the screenshots you opened and checked.
- UI proof is the visible change (a row, a count, a tab label) plus a screenshot of the window with `comparesWithReference: false`.
- Mutation proof is a second view: the same state after `app.relaunch()`, or the file the app wrote under `roots/`.
- A test reported skipped (keys posted to the process, a menu item a background app ignored, or a full-screen app in front) is unverified. Report its reason, and never count it as passing through another path.
- An entry point that has no test is unverified until you write one.

## Not covered by this harness

The core take is covered from the key's edges on ([Hotkey and takes](./hotkey.md)): keys the harness posts go through the real key reader and the app's own decoder, and the take runs through the real coordinator, shaping, store and pill, on a tone, fixed words and a pretend field whose pastes land in a log. The journeys cover both modes, Tap to start and stop (the default) and hold to talk. So a change to the lock gesture, Escape, a burst of keys, or how a take ends, is stored and shows can be proven live here. What is still not covered: the real event tap and the person's keyboard, recording from the real microphone, the real models hearing real speech, and pasting into another app (its focus, landing and the clipboard round trip). Those have unit tests behind fakes (`HotkeyMonitor` and `KeyEdgeReader`, `TakeCoordinator`, the shaper, `AwaazInsert`). `HotkeyTakeTests` in `AwaazTests` puts posted keys through a real `KeyEdgeReader` into the real `TakeCoordinator` and the `HotkeyDecoder` it owns, with a fake microphone and recognizer, a throwaway store and a test clock, but no event tap. `docs/testing.md` documents `--replay` and `--read-screen` on Awaaz Dev. But `--replay` stores its take in Awaaz Dev's real history, so it is not isolated. Use it only when the person agrees, and say so in the report. A change to those parts verified only here and in unit tests should be reported as not proven live.

## Feature entry contract

Each feature file starts with an H1 and one paragraph on what the person sees. Then come four H2s, in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with the E2E harness` (starting with `Preconditions:`, then labeled bullets that pair an action with the exact call and the observable result), and `Gotchas`.

## Features

- [Hotkey and takes](./hotkey.md): a tap (toggle mode) or a double tap (hold to talk) locks a take, the next tap stops and lands it, Escape keeps nothing, another key abandons, and bursts of keys faster than the app reads them.
- [Dictionary](./dictionary.md): words, replacements and snippets added by hand, learned rules, undo, never learn, search.
- [Takes](./takes.md): the history list by day, search, the open take, copy, delete and undo.
- [Meetings](./meetings.md): recorded calls by day, the open transcript with who said what and when, search, Copy as Markdown, delete and undo.
- [Today](./today.md): the day's headline, numbers, trace, recent takes, Paste again, today's learned words.
- [Privacy](./privacy.md): export everything to a folder, and delete everything.
- [Fix learning](./fix-learning.md): Fix a word on a take in the app, and what can and cannot be proven live about learning from pasted text.
- [Menu bar](./menu-bar.md): the status menu, pause and resume, copy the last take, Fix a Word, open Takes and Settings.
