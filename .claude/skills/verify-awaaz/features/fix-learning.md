# Fix learning

When the person changes the words a take pasted, Awaaz decides whether it was a mishearing and, if so, learns it. A rule (heard to written) or a dictionary word then shows in Dictionary as learned, with where it was learned, and a notice in the pill offers Undo. Inside the app, Fix a word on a take rewrites the take's text, and with Always it saves the rule as one the person typed, not a learned one.

## Sub-features

- `fix-always` is in the app. Takes, Fix a word, select the words, write them, then Always. The take's text changes and Dictionary gains `replacement:<heard>`, marked Added by you.
- `fix-once` is in the app. The same path with Once changes only the take's text.
- `fix-learn-rule` comes from pasted text. An unusual heard word fixed once in another app is learned at once (Learned in <app>), with the notice.
- `fix-learn-word` comes from pasted text. A common heard word fixed to an unusual one that sounds like it adds the written word to Dictionary as a word, with the notice.
- `fix-pending` comes from pasted text. A known English heard word needs the same fix in a second take.
- `fix-undo` comes from pasted text. Undo on the notice removes the rule or word. A second undo of the same pair puts it on Never learn, and the pill says it was undone twice.

## How to get to it (user POV)

- In the app: Takes, open a take, Fix a word (`takes.fix`), select the words, write them, then Always or Once.
- Menu bar: Fix a Word... opens Takes on the last take.
- Pasted text: dictate into any app, then edit the pasted words there. The notice comes in the pill when the message is sent or the field is left.

## Driving it with the E2E harness

Preconditions:

- The fixture includes today's take `Buy oat milk, coffee beans and a new notebook.` (Notes), and Dictionary has 6 entries, 3 of them learned.
- Suite `E2E.Takes` in `Tests/AwaazE2ETests/TakesTests.swift`.

- **Always write as.** Run `drive.sh --i-am-away --filter 'Takes/alwaysWriteAsFixesTheTakeAndSavesTheRule'`. The test opens the oat milk take, presses `takes.fix`, selects "oat milk" in the take text through `AXSelectedTextRange`, posts Return to the process, enters `Avenly` into `takes.fix.writeAs` and presses `takes.fix.always`. The detail then reads `Buy Avenly, ...`. Dictionary has `dictionary.replacements.row.replacement:oat milk`, `page.subtitle` reads `7 words`, the tab reads `All, 7`, and `Learned, 3` is unchanged. Both still hold after `app.relaunch()`.
- **Proof.** The screenshot `fix-always-dictionary` shows the Dictionary with oat milk written as Avenly, Added by you.
- **Learning from pasted text.** This cannot be driven here. It needs a real take pasted into another app and an edit there, which the field watcher reads (`FixLearning.watched`), and the E2E build has no hotkey and no models. `FixLearnerTests` and `TakeCoordinatorLearningTests` cover it. Report it as not proven live.

## Gotchas

- The in-app fix never goes through `FixLearner`. Its rule is typed, so it never shows the learned notice or counts under Learned. Do not cite it as proof of learning.
- Return is posted to the process only, so the test carries `.keysToProcess` and skips, rather than fails, when a background app drops the key. The Fix bar appears only after a mouse selection, so an Accessibility selection needs Return.
- The popover is its own window. Look for `takes.fix.writeAs` and `takes.fix.always` in `app.app`, not in the main window.
- Always stays off until the written words differ from the heard ones. Wait for it to turn on before pressing it.
