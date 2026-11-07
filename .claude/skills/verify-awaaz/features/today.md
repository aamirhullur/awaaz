# Today

Today is the window's first page. It shows a headline of how much was said today and the app it went to most, a line of numbers, a trace of the day with a burst per take, recent takes newest first (a missed take is marked and offers Paste again), the words learned today with Undo, and this week's totals.

## Sub-features

- `today-headline` shows today's words and the top app.
- `today-numbers` shows takes, wpm, did not land, and words learned.
- `today-trace` shows one burst per take, and marks the miss.
- `today-recent` lists recent takes newest first.
- `today-missed` shows the marker and Paste again on the missed take.
- `today-paste-again` falls back to the clipboard when the take cannot be pasted, and the row reads `Copied, paste with Cmd-V`.
- `today-learned` lists today's learned words newest first, with Undo.
- `today-week` shows this week's takes, words and busiest hour.
- `today-links` has All takes, which opens Takes, and the Dictionary link, which opens Dictionary.

## How to get to it (user POV)

- Open the window from the Dock icon, the app menu or the menu bar menu. Today is the first sidebar row (`sidebar.today`).

## Driving it with the E2E harness

Preconditions:

- The fixture's today: 6 takes, 52 words over 66 s of speech, most to Mail, 1 did not land, 2 words learned.
- Suite `E2E.Today` in `Tests/AwaazE2ETests/TodayTests.swift`. Every launch opens on Today, so no navigation is needed.

- **Headline.** Run `drive.sh --i-am-away --filter 'Today/headlineCountsTodaysWordsAndTopApp'`. `today.headline` has the label `Today you said 52 words, the most to Mail`.
- **Numbers.** Use `numbersLineMatchesTheFixture`. `page.subtitle` reads `6 takes, 47 wpm, 1 did not land, 2 words learned`.
- **Trace.** Use `dayTraceHasABurstForEveryTakeAndMarksTheMiss`. Each `today.trace.burst` reads `Take at <time>, <app>`, plus `, did not land` on the miss.
- **Recent and missed.** Use `recentTakesListNewestFirst` and `missedTakeShowsTheMarkerAndPasteAgain`, which use the `today.take` rows.
- **Paste again.** Use `pasteAgainFallsBackToTheClipboard`. `perform(named: "Paste again")` on the `today.take` row containing `Did not land` puts `Paste this sentence back where it belongs.` on the clipboard, and the row then contains `Copied, paste with Cmd-V`.
- **Learned today.** Use `learnedListShowsTodaysWordsNewestFirst`, which uses `today.learned.word` and `today.learned.undo`.
- **Week.** Use `thisWeekMatchesTheFixture`, which uses `today.week.takes`, `today.week.words` and `today.week.busiest hour`.
- **Links.** Use `allTakesLinkOpensTakes` (`today.link.takes`) and `dictionaryLinkOpensDictionary` (`today.link.learned on its own`).
- **Proof.** Screenshot the window on Today. The headline and numbers must be readable in it.

## Gotchas

- The fixture is laid out around the moment of launch (`--e2e-now`). Near midnight, today and this week can split differently. Rerun rather than loosen a count.
- Paste again in an E2E run cannot paste into another app, so it proves only the clipboard fallback. A real paste is part of the core take, which this harness does not cover.
- Identifiers with spaces (`today.link.learned on its own`, `today.week.busiest hour`) are literal and must be written exactly.
