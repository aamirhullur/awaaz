# Dictionary

The Dictionary page lists what Awaaz knows: words to spell right, replacements (heard to written), and snippets. Each shows whether the person typed it or Awaaz learned it from a fix. The person can add, edit, search and remove entries, undo the latest learned rule, and put a learned pair on never learn so it is not learned again.

## Sub-features

- `dict-summary` shows the count of entries in the subtitle and the learned summary in the learn strip.
- `dict-tabs` lists All, Learned, Snippets and Never learn, each with its count.
- `dict-add-word` adds a word (Written as only, which reads "Any spelling").
- `dict-add-replacement` adds a heard and written pair, and refuses a heard side that is already taken.
- `dict-add-snippet` adds a trigger and its text.
- `dict-edit` edits a word's written side.
- `dict-search` filters rows and counts.
- `dict-undo-learned` takes out the latest learned rule from the learn strip.
- `dict-never-learn` uses Remove and Never Learn on a learned row, which moves it to Never learn.
- `dict-remove-all-learned` asks first, then removes every learned rule. Cancel keeps them.

## How to get to it (user POV)

- Choose Dictionary in the window's sidebar.
- Choose the Dictionary link on Today (`today.link.learned on its own`).
- Add a word, Add a snippet, and the search field are in the page header. Right-click a row, or use its actions, for Edit, Remove, and Remove and Never Learn.

## Driving it with the E2E harness

Preconditions:

- The fixture dictionary: 6 entries, of which 3 are learned and 1 was put back by the person. Never learn holds 1 pair.
- Suite `E2E.Dictionary` in `Tests/AwaazE2ETests/DictionaryTests.swift`.

- **Summary.** Run `drive.sh --i-am-away --filter 'Dictionary/summaryStripMatchesTheFixture'`. `page.subtitle` reads `6 words`, and `dictionary.learnStrip.counts` reads `3 learned from your fixes, 1 put back by you`.
- **Tabs.** Use `tabsShowTheirCountsAndLists`. `dictionary.tab.all` reads `All, 6` and `dictionary.tab.learned` reads `Learned, 3`.
- **Add a word.** Use `addAWordThroughTheSheet`. `app.press(.id("dictionary.addWord"))` opens `dictionary.addWord.sheet`, where `dictionary.addWord.confirm` is off. Enter `Kubernetes` into `dictionary.addWord.written`, and `dictionary.addWord.preview` reads `Any spelling, written as Kubernetes`. After `confirmSheet`, row `dictionary.replacements.row.word:Kubernetes` exists and the subtitle reads `7 words`.
- **Add a replacement.** Use `addAReplacementThroughTheSheet` (heard `cube control`, written `kubectl`) and `aTakenHeardSideIsRefused`, where `dictionary.addWord.problem` shows and confirm stays off.
- **Add a snippet.** Use `addASnippetThroughTheSheet`, which goes through `dictionary.addSnippet`, `dictionary.addSnippet.heard` and `dictionary.addSnippet.written`.
- **Edit.** Use `editAWordsWrittenSideThroughTheSheet`, which goes through `dictionary.editWord.sheet` and `dictionary.editWord.written`.
- **Search.** Use `searchFiltersTheRowsAndCounts`. Entering `scale` into `dictionary.search` leaves one row starting `tail scale` and `All, 1`. Clearing the field brings back 6 rows.
- **Undo latest learned.** Use `undoLatestLearnedTakesItOut`. Pressing `dictionary.learnStrip.undo` gives `Learned, 2` and `All, 5`, and the strip moves to `tail scale, written as Tailscale`.
- **Never learn.** Use `removingALearnedRowPutsItOnNeverLearn`. `perform(named: "Remove and Never Learn")` on `dictionary.replacements.row.replacement:get hub` removes the row, and `dictionary.tab.neverLearn` reads `Never learn, 2`.
- **Remove all learned.** Use `removeAllLearnedAsksFirst` and `cancellingRemoveAllLearnedKeepsThem`, which go through `dictionary.removeAllLearned` and `dictionary.removeAllLearned.sheet`.
- **Persistence (write it when needed).** After any mutation, call `try await app.relaunch()`, then `app.show(.dictionary)`, and assert the same row and counts. None of the current tests relaunch here.
- **Proof.** Call `app.screenshot("dictionary-after", window: try await app.mainWindow(), comparesWithReference: false)` after the change. The screenshot shows the Dictionary page with the new row or counts.

## Gotchas

- Row keys are `word:<written>` for words and `replacement:<heard>` for replacements, inside the list `replacements`. Snippets and never learn have their own lists (`dictionary.snippets.row.`, `dictionary.neverLearn.row.`).
- `app.enter` writes through Accessibility. Wait for the preview or the confirm button to turn on before you confirm, because the sheet updates after the binding.
- Learning from a fix (a take edited in Takes and then learned) is not driven end to end here. `fixAWordOpensTheLastTakeInTakes` only opens the take. Fix learning has unit tests (`FixLearnerTests`, `TakeCoordinatorLearningTests`). A live fix-learning journey would need a new test that edits a take's text in Takes, and none exists yet.
- The fixture's counts are asserted exactly. If a change adds fixture entries, update `allCount` and every count in this file.
