# ADR 0007: Store

Status: accepted.

Context: The encrypted history in AwaazStore: SQLCipher, sealed audio, the key, migrations, retention and export. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0007 Dn`, where the comment was.

## Decisions

### D1. GRDB SQLCipher fork pinned by commit

Where: `Package.swift` (GRDB.swift dependency)

DuckDuckGo's GRDB plus SQLCipher fork, pinned by commit: its release tags collide with the upstream GRDB tags it inherited, so a version range resolves to the wrong package.

### D2. Ask before a shorter retention deletes takes

Where: `Sources/Awaaz/App/AppState.swift` (AppState.keepTakesQuestion)

A shorter Keep takes for that would delete takes, waiting on the History tab's question.

### D3. Shorter retention that deletes asks first

Where: `Sources/Awaaz/App/AppState.swift` (AppState.chooseKeepTakes)

Picks Keep takes for: a longer window, or a shorter one that deletes nothing, applies at once; a shorter one that would delete takes waits on `keepTakesQuestion`.

### D4. Store opens off the main actor

Where: `Sources/Awaaz/App/AppState.swift` (AppState.openStore)

Opens the store off the main actor, since the keychain can wait at login, then hands it out.

### D5. Store opens off the main actor

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener)

Opens the encrypted history with the key custody this build can use. Runs off the main actor because loading the key can wait on the keychain for over a second at login.

### D6. Keychain custody needs the profile

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.Custody.keychain)

The data-protection keychain, when the provisioning profile grants it.

### D7. Enclave key lives in a file beside the store

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.Custody.enclave)

A key wrapped by the Secure Enclave, in a file beside the store.

### D8. Each flavor has its own data folder

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.directory)

The flavor's folder in Application Support: Awaaz, Awaaz Dev, or for an unbundled build (swift run, the test host) its own, so no two builds share a database or an enclave key.

### D9. Scratch audio inside the store folder

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.scratchDirectory)

Where takes record their m4a until the store seals it: inside the store directory, owner only, and emptied by every sweeping open.

### D10. Custody order and scratch sweep on open

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.open)

Opens or creates the store: keychain custody when the profile is embedded, falling back to the Secure Enclave when the keychain refuses the entitlement, enclave custody otherwise. First it empties the scratch folder, which a crash or force quit mid-take leaves holding plaintext audio; `sweepsScratch` false keeps it, and leaves the store's sweep of unclaimed sealed audio (D101) to the app, for a replay or a command-line flag that runs beside the app.

### D11. Store folder tightened to owner only

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.prepare, StoreOpener.prepareFolder)

Creates the store directory and its scratch folder, owner only, tightening a store directory an older build made, and empties the scratch folder first when asked. Returns how many leftovers it removed. `prepareFolder` makes and tightens only the store directory, for the door to other apps, which opens while the store is opening (ADR 0010 D100).

### D12. Sweep legacy temp recordings

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.sweepLegacyRecordings)

Removes the `awaaz-*.m4a` recordings that builds before the scratch folder left in the system temporary folder. Returns how many it removed.

### D13. Take audio plays from memory only

Where: `Sources/Awaaz/History/AudioPlayback.swift` (AudioPlayback)

Plays one take's decrypted audio straight from memory, so nothing lands on disk.

### D14. Delete all clears pending fixes too

Where: `Sources/AwaazStore/TakeStore+DeleteAll.swift` (TakeStore.historyTables)

A fix that was not yet enough to learn from holds words of a take too.

### D15. Take audio is stored encrypted

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.audio)

The decrypted m4a of one take.

### D16. Stored trace is one byte per 80 ms

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.levels)

The stored trace: one byte per 80 ms bucket.

### D17. Older takes have no microphone name

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.microphoneLabel)

The microphone's name; nil for takes saved before it was kept.

### D18. Replacement dates are optional for old rows

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRow.swift` (DictionaryRow.History.createdAt)

When it was added; nil for a row saved before awaaz kept track.

### D19. Row history nil for snippets, edits, old words

Where: `Sources/Awaaz/Pages/Dictionary/DictionaryRow.swift` (DictionaryRow.history)

Nil for a snippet, a row as edited, and a word saved before awaaz kept track.

### D20. Shorter retention asks before deleting

Where: `Sources/Awaaz/Pages/Settings/SettingsHistorySection.swift` (SettingsHistorySection)

The History group: how long takes are kept, and whether their audio is. A shorter Keep takes for that would delete takes asks first, with how many; a longer one never asks.

### D21. Legacy temp recordings swept once

Where: `Sources/Awaaz/Pages/Settings/SettingsKey.swift` (SettingsKey.legacyRecordingsSwept)

Set once the recordings older builds left in the system temporary folder are removed.

### D22. Boxes migrate from preferences into the store

Where: `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel.store)

The store, once open: the remembered boxes are read from it, and an earlier build's boxes in plain preferences move into it.

### D23. Box migration keeps boxes learned before open

Where: `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel.attach)

Moves boxes from an earlier build's preferences into the store once (D116), then reads the store, keeping anything learned before it opened.

### D24. Deleted take kept in memory for Undo

Where: `Sources/Awaaz/Take/RemovedTake.swift` (RemovedTake)

A deleted take kept in memory until the History window closes, so Undo can put it back with its audio and what fixes to it did.

### D25. Takes insert without store but show unsaved

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.store)

The history store once AppState opened it; without it a take is inserted but reported as not saved.

### D26. Pruning runs after store and session end

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator.stored)

Runs with each take's id once it is stored and its session is over; Keep takes for prunes from here.

### D27. Takes store their dictionary changes

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator store record)

For the Takes line that traces a word to the rule that wrote it.

### D28. Late drop patched after the save

Where: `Sources/Awaaz/Take/TakeCoordinator.swift` (TakeCoordinator store)

A drop that came while the save ran is not in the saved record.

### D29. Don't keep leaves the last take until next

Where: `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.lastStored)

The take this launch stored last, which Don't keep leaves until the next.

### D30. No pruning while a take is in flight

Where: `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.isTakeInFlight)

Whether a take is recording, being heard or being stored; nothing is pruned then.

### D31. Pruner waits once for oldest take, no polling

Where: `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.wake)

The one wait for the oldest kept take to come due; no polling.

### D32. No wake for frozen clock or Don't keep

Where: `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.scheduleWake)

Waits until the oldest kept take comes due, then prunes again. A frozen test clock and Don't keep, whose takes go as the next one lands, wait for nothing.

### D33. Replay leaves the scratch folder alone

Where: `Sources/Awaaz/Tools/Replay.swift` (Replay.run)

The app may be recording into the scratch folder right now: leave it be.

### D34. Vocabulary sync between Awaaz and Awaaz Dev

Where: `Sources/Awaaz/Tools/VocabularySync.swift` (VocabularySync)

`--export-vocabulary <file>` writes the dictionary, replacements, snippets, which replacements were learned and the pairs never to learn as JSON; `--import-vocabulary <file>` merges such a file into this build's store, adding and updating, and deleting only the rules for pairs the file never learns. A file from before learning from fixes still imports. script/dev-sync.sh runs the first in Awaaz and the second in Awaaz Dev, so dev takes hear the same words, and a rule removed in Awaaz goes from Awaaz Dev too, while the two never share a database. `--remove-words <file>` removes the dictionary words listed in it, one per line.

### D36. A stored setting that cannot be read takes its default, and the rest stay

Where: `Sources/AwaazCore/Settings.swift` (Settings.load(from:fallback:), Settings.init(olderKeysIn:)), `Tests/AwaazCoreTests/SettingsTests.swift` (SettingsTests.oneUnreadableValueKeepsTheRest())

A value that does not decode takes its default rather than throwing every other setting back to the defaults, such as a time to keep takes that only a newer build knows. Each setting used to see to that in its own line of the decoder, and nine did not, so one of them unreadable lost the hotkey, the microphones and everything else, for good at the next change (found by reading, 2026-12-29). Now `load` sees to it for all of them, the ones added later too: it starts from the defaults, puts each stored value over them in turn, and drops one that leaves the whole unreadable. So a key this build cannot read, the hotkey's too, falls back to its default (Fn) and nothing else is lost. The test damages every stored key in turn. Builds before the switch stored one choice of three, which maps onto it.

### D37. Legacy retention days map to longer choice

Where: `Sources/AwaazCore/Settings.swift` (Settings.init(olderKeysIn:))

Builds before the five choices stored days, which the nearest longer choice stands for.

### D38. Legacy settings keys kept

Where: `Sources/AwaazCore/Settings.swift` (Settings.init(olderKeysIn:))

Keys older builds stored that no setting has now.

### D39. Database and audio keys are derived separately

Where: `Sources/AwaazStore/DataKey.swift` (DataKey.databaseKey)

Unlocks awaaz.sqlite; derived so the database and the audio files never share a key.

### D40. Wrapping key from the enclave key agreeing with itself

Where: `Sources/AwaazStore/EnclaveKeyCustody.swift` (EnclaveKeyCustody.wrappingKey())

A symmetric key only this enclave key can reproduce: HKDF over its agreement with itself.

### D41. Key file written under a temporary name

Where: `Sources/AwaazStore/EnclaveKeyCustody.swift` (EnclaveKeyCustody.write(_:to:))

Creates the file owner only under a temporary name in the owner-only directory, then renames it into place, so the key never sits under its own name readable by others. The rename refuses to replace a key that is already there.

### D42. Keychain seam for tests

Where: `Sources/AwaazStore/KeychainItems.swift` (KeychainItems)

The two SecItem calls KeychainKeyCustody makes, so tests can stand in for the keychain.

### D43. Keychain not-ready backoff

Where: `Sources/AwaazStore/KeychainKeyCustody.swift` (backoff)

Seconds to wait before each retry of a read the keychain refused as not ready.

### D44. Lost key-creation race uses the other key

Where: `Sources/AwaazStore/KeychainKeyCustody.swift` (KeychainKeyCustody)

Another instance created the key between the read and the add; use theirs.

### D45. Keychain not-ready statuses are retried

Where: `Sources/AwaazStore/KeychainKeyCustody.swift` (KeychainKeyCustody.read())

Statuses the keychain returns while it is still unlocking at login.

### D46. Pre-v4 replacements count as typed

Where: `Sources/AwaazStore/Migrations.swift` (Migrations.migrator (v4))

Learning from fixes: where each replacement came from and how it has fared, the pairs never to learn, and the fixes not yet enough to learn from. Every replacement saved before this was typed by the person, and when is not known.

### D47. v6 microphone columns empty for old takes

Where: `Sources/AwaazStore/Migrations.swift` (Migrations v6)

Which microphone each take was heard on, and how much of a Bluetooth take the Mac's own microphone carried before the headset took over. Takes saved before have neither.

### D48. v7 learning columns empty for old takes

Where: `Sources/AwaazStore/Migrations.swift` (Migrations v7)

The Takes line of learning from fixes: what the dictionary changed in each take as it was shaped, and what each fix to a take's paste taught. Takes saved before have neither.

### D49. v8 landing column empty for old takes

Where: `Sources/AwaazStore/Migrations.swift` (Migrations v8)

Smart landing: how a take found its field when nothing had focus, for its line in Takes. Takes saved before have none.

### D50. Landing boxes are sealed with the takes

Where: `Sources/AwaazStore/Migrations.swift` (Migrations.migrator (v9))

Smart landing's remembered boxes, one row per app or browser site, sealed with the takes rather than left in plain preferences.

### D51. Keep the replaced learned rule history

Where: `Sources/AwaazStore/Migrations.swift` (Migrations.migrator (v10))

The rest of the learned rule a later fix replaced, beside its written side, so undo brings back the rule as it was, not with the replacing rule's history. Rules replaced before this come back with no history.

### D52. Dictionary words record their origin

Where: `Sources/AwaazStore/Migrations.swift` (Migrations.migrator (v11))

Where each dictionary word came from, as a replacement has: a word a fix added was indistinguishable from one the person typed ("abaz" and a digit word, 2026-11-16), so it sat in the dictionary unseen. Words saved before have none.

### D53. Missing combined box is a programmer error

Where: `Sources/AwaazStore/SealedFile.swift` (SealedFile.seal(_:key:))

`combined` is nil only for a non-standard nonce size; AES.GCM.Nonce() is 12 bytes.

### D54. Stored and exported take mode shape

Where: `Sources/AwaazStore/StoredTakeMode.swift` (StoredTakeMode)

The stored and exported shape of a TakeMode: its kind, plus the selection for a rewrite.

### D55. Lowercase hex for SQLCipher raw key

Where: `Sources/AwaazStore/SymmetricKey+Hex.swift` (hexString)

The key bytes as lowercase hex, the form SQLCipher's raw key takes.

### D56. Take dates stored as reference-date seconds

Where: `Sources/AwaazStore/TakeRow.swift` (TakeRow), `Sources/AwaazStore/StoredColumns.swift` (Row.date(_:))

A row of the takes table: a TakeRecord flattened to columns. Dates are stored as seconds since the reference date so they round-trip exactly; mode, receipt, the dictionary's changes and the landing are JSON text, levels a blob, each NULL when the take has none.

### D57. Unreadable landing dropped, not the take

Where: `Sources/AwaazStore/TakeRow.swift` (TakeRow.record())

A landing this build cannot read is dropped rather than the whole take.

### D58. Imported rules are not counted as learning

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.learn(_:appBundleID:appName:takeID:at:_:))

Saves a learned rule as `learnReplacement` does, without counting it toward the health line, so an import is not counted as learning.

### D59. Second undo adds never learn

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (countUndo)

Counts one undo of a learned pair; the second undo of the same change, in this phrase or another, adds the pair to never learn, and says so.

### D60. Clear undos under every heard spelling

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.removeLearnedReplacements())

Every undo of what each one heard: a rule that was undone back to the spelling it replaced keeps its undo under the spelling that went.

### D61. Leaving never learn resets undos

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (deleteNeverLearn)

Lets a pair be learned again with its undos forgotten, so every way out of never learn starts the pair from no undos.

### D62. Pairs let back in start from no undos

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.deleteNeverLearn(heard:written:_:))

Forgets every undo of the change from `heard` to `written`, in any phrase, as `countUndo` sums them, when a pair leaves never learn: a pair let back in starts from no undos, or its next single undo would be counted as the third and put it straight back on never learn.

### D63. Undos count by the change alone

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.undoRows(of:_:))

The undo counts of `pair`'s change in any phrase, which `countUndo` sums and `deleteNeverLearn` deletes. Never learn matches the change alone, so undos count by it too: "squash march" to "squash merge" undone once and "please march" to "please merge" once is the same change undone twice.

### D65. Every open restores owner-only permissions

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.init(directory:custody:))

Every open puts the folder back to owner only, the database it just made included: the folder itself, everything directly in it (the database, its journals, the key files, the takes folder) before the store is handed over, and the files deeper down in the background after it (D122).

### D66. Deleting a take deletes its pending fixes

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.delete(ids:))

A pending fix holds the take's heard and written words.

### D67. Fake keychain models a lost add race

Where: `Tests/AwaazStoreTests/FakeKeychain.swift` (storedOnAdd)

What lands in the slot when a scripted add runs, as if another process won a race.

### D68. Files set to exactly 0600

Where: `Tests/AwaazStoreTests/FolderLockTests.swift` (FolderLockTests.setsTheExactModes)

A file locked tighter than 0600 is set to 0600, which the database needs to be written.

### D69. Folder lock never follows links

Where: `Tests/AwaazStoreTests/FolderLockTests.swift` (FolderLockTests.neverFollowsALink)

A link in the folder is skipped, so what it points to outside keeps its mode.

### D70. Opening a store locks old folders

Where: `Tests/AwaazStoreTests/FolderLockTests.swift` (FolderLockTests.openingAStoreLocksIt)

Opening a store an older build left readable by others puts its folders, its database and its key files right, and a take's sealed audio is owner only from the start. The older audio files follow in the background (D122).

### D71. Retention removes takes, keeps learning

Where: `Tests/AwaazStoreTests/TakeRetentionStoreTests.swift` (TakeRetentionStoreTests)

Keep takes for in the store: counting and removing the takes that started before a moment, with their audio and what fixes to them did, and nothing the dictionary learned.

### D72. Deleting a take keeps what was learned

Where: `Tests/AwaazStoreTests/TakeRetentionStoreTests.swift` (deletingKeepsWhatWasLearned)

What fixes to a removed take did goes with it, and so does an outcome whose take was already gone; the replacement learned from the take, the dictionary and the pending fixes stay.

### D73. Take in flight holds prunes off

Where: `Tests/AwaazTests/TakePrunerTests.swift` (TakePrunerTests)

Keep takes for applied: what a prune deletes, what Don't keep leaves, and that a take in flight holds every prune off. The clock is frozen, so no wait is scheduled.

### D74. Shorter retention asks with the count

Where: `Tests/AwaazUITests/FeatureTests.swift` (aShorterKeepTakesForAsksWithTheCount)

24 hours would delete the three fixture takes from before yesterday evening, so it asks, with that count, and the setting holds until the answer.

### D75. Retention asks only when takes would go

Where: `Tests/AwaazUITests/FeatureTests.swift` (keepTakesForAsksOnlyWhenTakesWouldGo)

A longer window never asks, and nor does a shorter one with nothing to delete: the fixture's oldest take is three days old.

### D76. Don't keep keeps only the last take

Where: `Tests/AwaazUITests/FeatureTests.swift` (dontKeepAsksForEveryTake)

Don't keep counts every take, and once on, only the take stored last stays.

### D77. Unknown never-learn reason decodes as removed

Where: `Sources/AwaazCore/NeverLearnPair.swift` (NeverLearnPair.init(from:))

so a file from a newer build still imports.

### D78. Legacy 90 days maps to keeping every take

Where: `Sources/AwaazCore/TakeRetention.swift` (TakeRetention.init(legacyDays:))

90 days, no longer offered, keeps every take.

### D79. Don't keep holds the last take until quit

Where: `Sources/AwaazCore/TakeRetention.swift` (TakeRetention.dontKeep)

Only the take this launch stored last stays, until the next one is stored or the app quits, so Copy Last Take, Paste again and Fix a word still have it; every other take is deleted, all of them at launch and at quit.

### D80. Retention never touches the dictionary or profiles

Where: `Sources/AwaazCore/TakeRetention.swift` (TakeRetention)

The dictionary, what it learned and the profiles are never part of it.

### D81. Enclave custody files are bound to this Mac

Where: `Sources/AwaazStore/EnclaveKeyCustody.swift` (EnclaveKeyCustody)

Bound to this machine: the files are useless anywhere else. `enclave.key` holds the enclave private key's data representation, which only this Mac's enclave can use. `data.key.sealed` holds the DataKey sealed under a key derived from the enclave key's agreement with its own public key. Both live in the store directory.

### D82. Export folder layout and file formats

Where: `Sources/AwaazStore/Exporter.swift` (Exporter.export)

Each export makes a fresh folder named for the local date, with a unique suffix if the dated name already exists. A selected export can then be shared without any files from an earlier Export All. The folder holds `takes.json` (an array of TakeRecord with ISO 8601 dates) and `<uuid>.m4a` for every take with audio. `takes.json` and `meetings.json` are written in parts (D123). With `includingDictionary`, as Export All asks, it also holds `dictionary.json`, the vocabulary as `--export-vocabulary` writes it, and `fixes.json`. The fixes file contains replacement history and the pending fixes and fix outcomes for the exported takes. Export All includes all pending fixes, including evidence retained after take pruning. With `includingMeetings`, as Export All also asks, it holds `meetings.json`: every meeting, newest first, with its speakers, its lines with their word times, the names its call showed and its speaking marks. That is text only, since no meeting audio exists. Returns that folder. An unknown id throws `TakeStoreError.notFound` before anything is written. Files are written to a private staging folder in the destination and moved to the dated name only when complete. An export failure attempts to remove its staging folder and logs any cleanup failure.

### D83. Every launch relocks, skips links, tolerates vanishing

Where: `Sources/AwaazStore/FolderLock.swift` (FolderLock.apply(to:descends:while:file:))

as every launch does so a folder an older build or another tool loosened is put right. Symbolic links are skipped, never followed. An item that vanishes on the way (a journal SQLite just removed) is not an error; one that refuses is logged and the rest go on. The walk reads each folder entry by entry and stops between two when the store closes (D122); the next launch starts it again.

### D84. Journals inherit modes, protection classes untouched

Where: `Sources/AwaazStore/FolderLock.swift` (FolderLock)

(the database and its journal, the sealed audio, the key files, the scratch recordings). SQLite gives a journal or WAL file the mode of its database, so a database locked here keeps its later journals locked too. File protection classes are left alone. On this Mac (Apple silicon, macOS 27, checked 2026-10-06) every file in the user's folders already reports `completeUntilFirstUserAuthentication`, and asking for `.none` or writing with `.noFileProtection` still gives that class, so setting it changes nothing; `.complete` would make the store unreadable while the screen is locked, under a take or a prune.

### D85. Which keychain statuses fall back to enclave

Where: `Sources/AwaazStore/KeyCustodyError.swift` (KeyCustodyError.keychainUnavailable)

either for lack of the entitlement (errSecMissingEntitlement) or because there is no keychain to talk to (errSecNotAvailable).

### D86. Keychain item attributes and login retry

Where: `Sources/AwaazStore/KeychainKeyCustody.swift` (KeychainKeyCustody)

The item is a generic password for service "com.razah.awaaz", account "data-key", in the app's default data-protection access group (the application identifier from the embedded provisioning profile), readable after first unlock on this device only. Reads retry with backoff while the keychain is briefly locked at login. A missing entitlement surfaces as `KeyCustodyError.keychainUnavailable` so the app can fall back to `EnclaveKeyCustody`.

### D87. Sealed blob layout, fresh nonce per seal

Where: `Sources/AwaazStore/SealedFile.swift` (SealedFile)

A sealed blob is `AES.GCM.SealedBox.combined`: a 12-byte nonce, then the ciphertext (the same length as the plaintext), then the 16-byte authentication tag. Every call to `seal` draws a fresh random nonce, so sealing the same bytes twice gives different blobs.

### D88. Level byte is point height times 255

Where: `Sources/AwaazStore/TakeRecord.swift` (TakeRecord.levels)

the drawn point's height as a fraction of the slot times 255.

### D89. Which pass replaced the live text, by date

Where: `Sources/AwaazStore/TakeRecord.swift` (TakeRecord.liveText)

Parakeet v3's final pass until 2026-10-19, and from 2026-10-26 Unified's whole-take pass, whose text is `rawText` while the preview showed this (with the dictionary put back). Nil when the two agree or on takes saved between those dates.

### D90. Take JSON keeps mode readable, levels base64

Where: `Sources/AwaazStore/TakeRecord.swift` (TakeRecord)

Encodes `mode` as `{"kind": "dictate" | "raw" | "rewrite", "selection": ...}` so exports stay readable whatever shape TakeMode takes in Swift, and `levels` as base64 so a long take does not become hundreds of numbers.

### D91. Blank text is never a miss

Where: `Sources/AwaazStore/TakeStats.swift` (TakeStats.didNotLand)

blank text has nothing to paste, so it is never a miss.

### D92. Stats count every take in the span

Where: `Sources/AwaazStore/TakeStats.swift` (TakeStats)

read by `TakeStore.stats(from:to:calendar:)` over every stored take in the span, not only the newest the history lists.

### D93. Import keeps learned status, carries removals

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.merge)

words, replacements and snippets are added or updated, a learned replacement stays learned and never overwrites a typed one, and each pair the file never learns is added here and deletes the rule for it, so a removal on the exporting side carries over.

### D94. Merge count skips learned rules typed ones keep

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (VocabularyMerge)

a learned replacement a typed one kept out not counted.

### D95. Next prune is oldest take plus window

Where: `Sources/AwaazStore/TakeStore+Retention.swift` (TakeStore.oldestTakeStart)

the next moment Keep takes for has anything to remove is this plus its window.

### D96. Retention drops orphan outcomes, keeps vocabulary

Where: `Sources/AwaazStore/TakeStore+Retention.swift` (TakeStore.deleteTakes(startedBefore:keeping:))

as Keep takes for does, a few takes at a time (D124). Fix outcomes left by takes already gone and noted before `date` go too, since they hold the pasted and typed text. The dictionary, the replacements learned from these takes, the pending fixes and the profiles stay.

### D97. Stats fold words and hours in Swift

Where: `Sources/AwaazStore/TakeStore+Stats.swift` (TakeStore.stats(from:to:calendar:))

Count, time spoken, words, hours and misses are folded in Swift over a narrow projection of the span (start, length, final text, whether a receipt is there, whether it was cancelled), so they split and trim exactly as the history does: SQLite has no whitespace split, and its local time is the process's zone, not `calendar`'s. A week of heavy use is under a thousand short texts read through the startedAt index, so no stored word count and no migration.

### D98. Late receipts: Paste again and carried takes

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.update(id:receipt:landing:))

as Paste again on the Takes page does for a take that did not land, and a carried take dropped by a click, which also says so in `landing`. Everything else stays as it was.

### D99. Search is ASCII case-blind, wildcards literal

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.takes(matching:limit:before:), TakeStore.likePattern(_:), TakeStore.holds(_:_:)), `Sources/AwaazStore/StoreQueue.swift` (StoreQueue.isWanted), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.meetings(matching:limit:before:beforeID:)), `Tests/AwaazStoreTests/TakeSearchStoreTests.swift`

ASCII letters match in either case; `%` and `_` in the query stand for themselves. Meeting lines are searched with the same pattern.

The search over takes has no index, so a word few takes hold is looked for in every one of them. The store has one connection, and whatever else wants it waits for the access before it, the main thread's reads and a take's save included. So the search reads 500 takes at a time (`searchSlice`), newest first, and lets go of the store after each slice. When something else runs or waits for the store by then (`StoreQueue.isWanted`), the search first stands back (`searchPause`), a blocking pause on its Dispatch thread that asks for 100 microseconds and lasted about 1 ms on a GitHub runner: without it the next slice could take the store back before the waiting thread had woken, and a main thread read behind a search waited 220 ms or more in one case in twenty with 20,000 takes there, against 3 to 4 ms with a pause (two runs, 2026-12-25 and 2026-12-26). The pause gives the waiting access its chance and does not promise it: the store's lock keeps no order. `Task.sleep` lasts several milliseconds however little is asked, so it made the answer later for nothing. When nothing waits there is no pause. With 20,000 takes, slices of 1,000 and 2,000 brought the answer 8 to 19 ms sooner of about 135, and made the main thread's read wait two and four times as long, so 500 stayed. A slice ends at a start time, never between two takes that started together, so what the slices find, put together, is what one scan finds, in the same order (`aSearchInSlicesFindsWhatOneScanFinds` compares them over made-up takes with accents, other scripts, emoji, wildcards, quotes and backslashes). A cancelled search ends after the slice it is in. Takes changed between two slices change nothing about the others: each is still found once (`takesChangedBetweenSlicesLoseAndRepeatNoOtherTake`).

### D100. Store layout, derived keys, caller thread

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore)

Layout: `<directory>/awaaz.sqlite` and `<directory>/takes/<uuid>.m4a.enc`. The database key and the file key are both derived from the custody's DataKey. Every method runs synchronously on the caller's thread; the app calls it from a background task.

### D101. Sealed audio owner only, unclaimed files go

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.save(_:audioData:), TakeStore.writeOwnerOnly(_:to:)), `Sources/AwaazStore/TakeStore+Retention.swift` (TakeStore.removeUnclaimedAudio(among:changedBefore:reached:), TakeStore.sweepUnclaimedAudio(among:changedBefore:reached:))

A sealed file is created 0600 in one step (an exclusive create), inside the save's transaction, so it is never readable by others and a failed write rolls the row back. A file already at that name can only be a leftover whose row is gone, since the insert before it refuses a take id that is stored: a history undo re-saves a deleted take whose file did not delete, so the save removes the leftover first. A save that fails once its file is begun (a write that stops partway when the disk fills, a commit that fails after the write) removes the file before it throws, so a failed save leaves nothing.

A file whose row is gone (a delete that could not remove it, a crash between commit and removal, a failed save whose removal also failed) has no other owner: every open, in the background (D122), and every retention pass of the app's store, whether or not it deleted a row, removes each `takes/*.m4a.enc` that no row claims. A row claims the file named for its id and the file its `audioPath` names. The folder is listed first, with no lock held. The ids are then read from their own index, 500 at a time, and take the claimed names off the list; at almost every launch nothing is left and the sweep ends there. When something is left, the `audioPath` of every row is read too, 500 rows at a time. Each file still left is removed under SQLite's write lock (an immediate transaction), after its id is looked up again under that same lock, so no save on any connection, the app's or a replay's on the same folder (D10), can sit between the look and the removal: a save writes its file only after its insert holds the lock, so a file with no committed row is never one in flight, and a take saved or put back by an undo since the list was made is found by its id, which is the name every save gives its file. A file made after the list was made is not on it, and the pass at open also leaves every file made or changed since the store opened (D122). When another connection already holds the lock, the sweep skips the rest of that pass rather than wait. A row kept without audio claims the file of its id too, where the sweep before D122 removed it: no save makes that pair, and keeping a file is the safe answer until the row goes.

Only the app's store sweeps automatically: opening a store beside it (`sweepsAudio` false, from `sweepsScratch` false) skips the sweep at open and after retention, because the store sets no busy timeout and a save that meets a held lock fails rather than waits, so a sweep in an export or a replay would make the app fail to save a person's take. A busy timeout is not the fix: SQLite's busy handler sleeps and retries, which Awaaz does not do, and the history page calls the store on the main actor, which a wait would block. A file that will not go is logged and tried again next time. An explicit Delete All request still takes the lock to read which files are named (D108).

### D102. Meeting tables hold text only, in the store's column style

Where: `Sources/AwaazStore/Migrations.swift` (v12), `Sources/AwaazStore/MeetingRow.swift` (MeetingRecord.init(row:), MeetingRecord.insert(_:))

Five tables in the encrypted database: `meetings`, `meeting_speakers`, `meeting_lines`, `meeting_names` and `meeting_marks`. No column or file holds audio; a meeting's audio never reaches the store. Columns are camelCase like every other table's (`startedAt`, `appBundleID`, `meetingID`), and dates are reference-date seconds as in D56. Times inside a meeting are seconds from its start, in `startSeconds` and `endSeconds`: `end` is an SQL keyword every statement would have to quote, and the unit in the name follows `durationMs`. Writes reject non-finite times and dates that cannot round-trip through the export's ISO 8601 format to millisecond precision. Speakers, lines, names and marks belong to their meeting with ON DELETE CASCADE, so deleting a meeting's row removes everything stored for it in one statement. A line points at its speaker with ON DELETE SET NULL, so a speaker that goes leaves its lines as text with no speaker, and a rename reaches every line of that voice through one row. A label is unique within its meeting. Line ids autoincrement, so a deleted line's id is never given again. The indexes serve the reads: meetings by start for the list, lines by meeting and start for a transcript and the list's counts, lines by speaker so removing a speaker does not scan every line, marks by meeting and start. An unnamed speaker has no name source. An unknown state or track fails its row as `corruptRow`, as a take's mode does; an unknown name source reads leniently instead (D117).

### D103. Word times stored compact, to the millisecond

Where: `Sources/AwaazStore/MeetingLineRow.swift` (StoredWords)

A line's words are one flat JSON array, each word's text then its start and end in whole milliseconds: `["hello",1500,1875]`. Keyed JSON, as the takes' JSON columns are, came to about 50 bytes a word against about 22 for this, on a modelled hour of 9,000 words timed on the recognizer's 80 ms frames: about 440 KB an hour against about 200 KB, beside about 45 KB of text. A millisecond is finer than the frames the times come from. A time that is not a finite number throws, and the line is not stored. The export writes words keyed, for reading.

### D104. Meeting search pages by meeting

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.meetings(limit:before:beforeID:), TakeStore.meetings(matching:limit:before:beforeID:))

The limit counts meetings and each search result comes with every line that matched. Both list and search order by start time and id. The next page takes the last meeting's start and id, so it includes the remaining meetings with the same start even if that last meeting was deleted. A line matches on its text or its heard words, as a take matches on its final or raw text.

### D105. The speaker pass replaces every speaker in one transaction

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.replaceSpeakers(of:with:lines:), TakeStore.completeSpeakerSorting(of:speakers:lines:))

The pass hands over its whole answer: every speaker the meeting has, and the speaker of every line it sorted. A line it does not name ends with no speaker, so nothing from an earlier pass survives by accident; a speaker it keeps, such as You, comes back with the same id and its lines named again. It is one transaction: a speaker in `lines` that is not in `speakers`, a line that is not the meeting's, or two speakers with one label throws and leaves the old speakers and lines as they were. When finishing a pass, the same transaction changes sorting to ready (ADR 0016 D16).

### D106. Pruning skips meetings still recording or sorting

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.deleteMeetings(startedBefore:))

Lines and speakers are still being written to a meeting in those states, and a line for a meeting that is gone would fail. After the meeting coordinator runs recovery (D107), the interrupted meetings can be pruned. Delete All removes every meeting whatever its state, since the person asked for everything to go.

### D107. A crash leaves meetings interrupted, lines kept

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.interruptUnfinishedMeetings())

Lines are stored as they arrive, so a meeting the app stopped in keeps every line it had. The store cannot tell a meeting being recorded now from one a crash left. The meeting coordinator must call this at launch before a meeting can start. Opening the store alone leaves all meeting states as they were. Recovery marks every meeting still recording or sorting as interrupted. If recording had already stopped, the existing end is kept. Otherwise the end stays empty and the list reads the duration from the latest line end across both tracks.

### D108. Delete All and Export All cover meetings

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.deleteAll, HistoryModel.exportAll), `Sources/Awaaz/Pages/PrivacyPage.swift` (PrivacyPage), `Sources/AwaazStore/TakeStore.swift` (TakeStore.hasHistory), `Sources/AwaazStore/TakeStore+DeleteAll.swift` (TakeStore.deleteHistory(), TakeStore.removeDeletedAudio(betweenSteps:), TakeStore.cutDeletedPages(_:)), `Sources/AwaazStore/StoreQueue.swift` (StoreQueue.replace(with:)), `Sources/Awaaz/App/AppState.swift` (AppState.quit), `Tests/AwaazStoreTests/DeleteAllTests.swift` (DeleteAllTests), `Tests/AwaazStoreTests/DeletedPagesTests.swift` (DeletedPagesTests)

The Privacy page's history actions are available when there are take or meeting rows, pending fixes, or sealed take audio, even if the history view cannot read their contents. Its confirmation covers both. When retention expires pending fixes, history reloads even if no takes were pruned. Export All reads and writes the archive off the main actor and adds `meetings.json` (D82). It reads the takes, meetings, dictionary and fixes from a copy of the database made when it starts (D123), so the archive shows one moment. A take deleted after that (by retention, or from the Takes page) and before it is written is left out of the archive rather than failing it; a meeting deleted after that is still in it. The two actions cannot run together. Ordinary app quit waits for an in-progress Export All to publish or clean up its staging folder. The Takes page exports chosen takes, and `--export-takes` exports takes from the command line. Both leave meetings out.

Delete All removes every take, fix outcome, pending fix and meeting, with its speakers, lines, names, marks and bookmarks, in one transaction, so it removes all of them or, when it cannot commit, none. It does not delete rows. SQLCipher keeps secure delete on, so deleting rows journals every page they are on and writes it again as zeros, which held the main thread for seconds on a large history. `deleteHistory` builds a second database in memory with the same key, the same schema and every row of the tables that are not history, each under its own rowid, then commits it over the store with SQLite's backup, which writes only those pages and cuts the file to them. Nothing of a take or a meeting is left in the file, there are no free pages, and the journal is deleted as after any commit. `sqlite_sequence` is copied too, so an id is never used again. Each table is read from `main` by name, since SQLite looks for a bare name among the connection's temporary tables first, and a temporary table with AUTOINCREMENT brings a `sqlite_sequence` of its own. A new table must be put on one side or the other: `everyTableIsEitherHistoryOrKept` fails until it is.

SQLite commits before it cuts the file. A process that ends between the two leaves the deleted pages, still encrypted, past the end of the database, where nothing reads them and no later write removes them: in 1,000 replacements in plain SQLite that ended at a random moment, every store read back whole or emptied, and 6 kept such pages. Every open of the app's store therefore compares the file's length with the pages the database has and cuts what is past them (`cutDeletedPages`). It cannot cut a page of the database: it runs under SQLite's write lock, after SQLite has rolled back a journal a crash left, and takes the count from SQLite in that transaction, past which SQLite itself reads nothing. When SQLite does not trust the count in the header it counts the whole file, and then nothing is cut. It acts only on a store in rollback journal mode, the only mode the app uses, since with a write-ahead log a reader may still need pages past the count. A cut that fails, or a store another connection is writing to, is logged and tried again at the next open: leftover pages never keep a history shut. `DeletedPagesTests` holds each of these, and ends a process at random moments of a delete, the audio's removal, a write and an open on the real encrypted store.

The pages the replaced database leaves are freed, not written over with zeros, so their encrypted bytes stay on the disk until it reuses them. The journal of a delete by row left a full copy of the same pages in the same way. Reading them takes the raw disk and the store's key.

The sealed audio goes after the commit, off the main actor. The files are listed first and the rows are read after, so a file whose save was still under way when it was listed has its row by then and stays. The store is held only for that read, not for the listing, which takes seconds for 100,000 files on a busy disk, so a take that ends meanwhile saves and lists as always, and stays. From that read until the removal ends, every save marks its file's name before it writes the file, and the removal leaves a marked file alone, so an undo that puts a take back under a name already listed keeps its audio (D101). The Takes page, the Meetings page and the menu show the history gone at once. Undo is the one place that still holds deleted text: a take or meeting deleted on its own before Delete All stays in the window's undo stack until the window closes, and undoing that delete puts it back, as before; Delete All and Export All stay off until the audio is gone, and an ordinary quit waits for it, however long it takes, before the 3 s limit on closing the store starts (ADR 0012 D73). After a crash the next open removes the rest (D101). A file that will not go, or a takes folder that cannot be read, is reported as before and keeps the Privacy actions available for a retry.

### D109. Meetings have their own keeping, forever by default

Where: `Sources/AwaazCore/Settings.swift` (Settings.keepMeetings), `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.meetingRetention), `Tests/AwaazTests/TakePrunerTests.swift` (TakePrunerTests.meetingsPastTheirKeepingGoAndOneStillRecordingStays)

How long transcripts stay is a separate choice from takes, with the same windows, and it defaults to forever like takes do: a transcript is text a person records on purpose and can delete one by one on the Meetings page (ADR 0011 D365). Settings stored by an older build read as forever. The take pruner applies it on the same occasions it prunes takes (launch, a change of setting, a stored take) and when a meeting ends; meetings still recording or sorting are skipped (D106). Under "Don't keep" a meeting is removed at the first prune after it ends, and no wake is scheduled for meetings, so the app stays idle between calls. Removing meetings reloads history and the Meetings page even if no takes or fixes were pruned, so the Privacy actions reflect what is left.

### D110. A deleted meeting comes back under its own ids

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.restore(_:))

Undo puts a deleted meeting back as `storedMeeting(id:)` read it: the meeting, its speakers, lines, names, speaking marks and bookmarks (D112), in one transaction, the lines under their own ids so anything naming a line still finds it. Line ids are AUTOINCREMENT, so no line stored since can have taken one. A meeting or line id already stored throws and stores nothing, so restoring twice cannot duplicate a meeting. The E2E and UI fixtures seed their meetings the same way.

### D111. A voice with no speaker gets one when the person names it

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.nameUnsortedLines(of:track:speaker:to:), TakeStore.meetings(limit:before:beforeID:)), `Sources/AwaazStore/MeetingSummary.swift` (MeetingSummary.you)

The You track's lines and the call lines no pass has sorted point at no speaker, and a name lives on a speaker row. Naming them stores, in one transaction, the person's name on the given speaker, or on a new one labelled after the meeting's others since a label is unique within its meeting, and points every line of that track with no speaker at it. Lines that already have a speaker keep it. Once the You track's lines point at a speaker, that speaker is the person's own voice even after its name source becomes the person, so the list reads with each meeting which speaker the You track points at, and leaves it out of the people it lists as it leaves out a speaker named as you. The list takes the speaker of the earliest You line with one, ordered by start and then id as the open meeting's lines are, so the row and the open meeting name the same speaker You even if the You track's lines ever point at two.

### D112. Marks are kept in their own table and go with their meeting

Where: `Sources/AwaazStore/Migrations.swift` (Migrations v13), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.addBookmark(at:to:)), `Tests/AwaazStoreTests/MeetingStoreTests.swift` (MeetingStoreTests.bookmarksMigratePreserveSpeakingMarksAndFollowMeetingDeletion)

A person's marks (ADR 0017 D21) are rows of `meeting_bookmarks`, apart from `meeting_marks`, which hold the speaking spans the speaker sorting reads; the store calls them bookmarks so the two never mix. Each is the seconds since the meeting began. The table cascades from `meetings`, so deleting a meeting, Delete All (D108) and meeting keeping (D109) take its marks with it, and undoing a delete puts them back (D110), and Export All writes them under `bookmarks` with their meeting. Migration v13 adds the table and leaves every earlier row as it was.

### D113. A title from the calendar fills only an untitled meeting

Where: `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.titleUntitledMeeting(id:_:)), `Tests/AwaazStoreTests/MeetingStoreTests.swift` (MeetingStoreTests.aTitleFillsOnlyAnUntitledMeeting)

A meeting starts with no title and the page reads it as its app's call. The calendar's title (ADR 0017 D26) is written in one statement that changes the row only while its title is empty, so a title the person typed, before or during the lookup, is never replaced, and a second lookup changes nothing.

### D114. A speaker keeps its voice, and voiceprints are read from the voices Meet or the person named

Where: `Sources/AwaazStore/Migrations.swift` (Migrations v14), `Sources/AwaazStore/MeetingSpeakerRow.swift` (MeetingSpeakerRow.data(_:), MeetingSpeakerRow.voice(_:)), `Sources/AwaazStore/MeetingSpeakerRecord.swift` (MeetingSpeakerRecord.voice, MeetingSpeakerRecord.speech), `Sources/AwaazStore/TakeStore+Voiceprints.swift` (TakeStore.voiceprints()), `Sources/Awaaz/Meetings/SpeakerAssignment.swift` (SpeakerAssignment.voice(of:in:)), `Tests/AwaazStoreTests/VoiceprintStoreTests.swift` (VoiceprintStoreTests)

Migration v14 gives each meeting speaker the voice the speaker pass heard, its 256 numbers as little-endian 32-bit floats (1 KB), and the seconds of speech it was heard over. A voiceprint has no table of its own: it is read, when a meeting's voices are named, from every speaker with a voice whose name came from Meet or from the person, who gives a name by typing it or by taking one a voiceprint offered (ADR 0011 D402), grouped by name, as their unit voices averaged by speech, and a name heard for under 30 s has none (ADR 0016 D10). A Meet name is whatever the participant typed into Meet, so anyone can call themselves by another's name; once the person has given a name to 30 s of voice, that name's voiceprint is learned from the person's voices alone, and a Meet name cannot blend another voice into it. Until then Meet's voices count too, so a voice Meet named under someone else's name can be named that on a later call, until the person renames it. So renaming a speaker teaches its voice, undoing the rename or deleting the meeting forgets it, and restoring the meeting brings it back, with nothing to keep in step. A voice a voiceprint named teaches nothing, so a wrong match can never make itself stronger. Voices stay on the Mac: Export All and `awaaz meetings show` leave them out, and meeting keeping (D109) deletes them with their meetings. Reading them costs one query, about 1 KB a named speaker, at each meeting end, and on the Meetings page each time a finished meeting with an unnamed voice of 30 s or more is opened or changes (ADR 0011 D402).

### D115. A meeting keeps why it stopped on its own

Where: `Sources/AwaazStore/MeetingRecord.swift` (MeetingRecord.Ending, MeetingRecord.ending), `Sources/AwaazStore/MeetingRow.swift` (MeetingRecord.init(row:), MeetingRecord.insert(_:)), `Sources/AwaazStore/Migrations.swift` (Migrations.migrator), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.endMeeting(id:at:state:ending:)), `Tests/AwaazStoreTests/MeetingStoreTests.swift` (MeetingStoreTests.aMeetingKeepsWhyItEndedOnItsOwn(), MeetingStoreTests.anEndingThisBuildDoesNotKnowReadsAsNoReason())

A meeting that ends without the person asking (ADR 0017 D53) says why when it is read back, so the reason is stored with the meeting rather than kept only in memory, where a relaunch would lose it. Migration v15 adds a nullable `ending` text column to `meetings`; the one value is `quiet`, and a meeting the person or the call ended stores none, so every earlier meeting reads as before. `endMeeting` writes it with the end time and the state in one statement, and the later move from sorting to ready leaves it alone, so it holds whether or not the voices were sorted. An unknown value, such as one a later build wrote before the person went back to this one, reads as no reason: the reason is only shown, so it must not stop the meeting, the list, Export All or the read before a delete from reading the row, which a corrupt row would. The export carries it on the meeting only when there is one, so earlier exports and an export of meetings that all ended by hand are unchanged.

### D116. Boxes from preferences come into the store once

Where: `Sources/AwaazStore/Migrations.swift` (Migrations.migrator), `Sources/AwaazStore/TakeStore+Boxes.swift` (TakeStore.importLegacyBoxes(_:)), `Sources/Awaaz/Take/BoxesModel.swift` (BoxesModel.attach), `Tests/AwaazStoreTests/BoxStoreTests.swift` (BoxStoreTests.boxesFromPreferencesComeInOnce(), BoxStoreTests.aStoreThatFoundNoBoxesInPreferencesTakesNoneLater()), `Tests/AwaazTests/LandingTakeTests.swift` (BoxStorageTests.boxesMoveOutOfPreferencesIntoTheStoreOnce())

The store, not preferences, records that the boxes an earlier build kept in preferences have been taken in, so it takes them in once. Attaching the store used to copy whatever the preferences key held every time and then remove the key, which made the removal the only thing that kept the copy from running again. A removal is not always read back at once: a sweep of about 3,700 attaches under load (Sweep 48804051714) read the removed key back 6 times, and each time a box the person had forgotten came back on the next attach. Migration v16 adds an `imports` table with one row per finished one-time import, and `importLegacyBoxes` checks for the `landing_boxes` row, copies the boxes and writes the row in one transaction, so a crash between the copy and the row leaves neither. A store that found no boxes in preferences also writes the row, so a key that reads back later brings nothing in. The model still removes the key after each attach, only to tidy preferences; nothing reads it as a sign of whether the import ran. A store upgraded to v16 runs the import once more on its first attach, when the key was cleared long ago and reads as nothing.

### D117. A name source this build does not know reads as none

Where: `Sources/AwaazStore/MeetingSpeakerRow.swift` (MeetingSpeakerRow.record()), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.meetingNames(of:_:)), `Tests/AwaazStoreTests/MeetingStoreTests.swift` (aNameSourceThisBuildDoesNotKnowReadsAsNone, aMeetingNameFromASourceThisBuildDoesNotKnowIsLeftOut)

A speaker's name source and a meeting name's source are stored as text, and a later build may store a value this one has no case for. Read strictly, one such row failed the whole read it was in: the meeting list reads the speakers of up to 201 meetings in one query, and the Meetings page, its search, `awaaz meetings list` and `show last`, and Export All read through it, so one row from a newer build hid every meeting. Every development build shares one data folder, so one new value written by one branch's build would have broken the others (found in review of ADR 0011 D402, 2026-12-09, before any such value was written outside CI). A speaker's name now keeps its name and reads with no source: it shows as before, is never taken for the person's own naming, and so teaches no voiceprint (D114), whatever the newer source meant. A meeting name from a source this build does not know is left out of that meeting's names. Stored meeting names are read only to put a deleted meeting back on Edit > Undo and for Export All's meetings.json, so those two lose that name: the export leaves it out, and a meeting deleted and put back comes back without it. Rewriting a speaker with an unknown source, as an Undo of a rename in the same meeting or a restored meeting does, stores what was read, so the unknown value is lost there too. This follows D77, where an unknown never-learn reason decodes as removed.

### D118. A take's heard words stored compact beside its text

Where: `Sources/AwaazStore/StoredHeardWords.swift` (StoredHeardWords), `Sources/AwaazStore/TakeRow.swift` (TakeRow.words, TakeRow.listed, TakeRow.init(_:createdAt:), TakeRow.record()), `Sources/AwaazStore/TakeRecord.swift` (TakeRecord.words, TakeRecord.init(from:)), `Sources/AwaazStore/TakeStore.swift` (TakeStore.takes(limit:before:), TakeStore.takes(since:), TakeStore.takes(matching:limit:before:), TakeStore.take(id:)), `Sources/AwaazStore/Migrations.swift` (v17), `Tests/AwaazStoreTests/TakeWordsStoreTests.swift`, `Tests/AwaazTests/HistoryModelTests.swift` (undoingADeleteRestoresTheTakesWords)

A take's heard words (ADR 0002 D192) are a `words` column of the `takes` table, in the same encrypted database as the take's text and nowhere else; migration v17 adds it, and every take saved before reads as having none. They are stored as D103 stores a meeting line's words, one flat JSON array, with two more numbers: each word's text, its start and end in whole milliseconds, its confidence in thousandths, the number of alternatives, then each alternative's text and score in thousandths: `["sink",1500,1820,412,1,"sync",305]`. A thousandth is finer than the confidences are read at. On a modelled 60-word take with two alternatives on every third word this is about 33 bytes a word, about 2 KB a take, against about 99 bytes a word keyed; `aTakesWordsCostFewBytesAndLittleTime` measures it on CI and reports the time words add to saving and reading a take, and the time to decode the words of 200 takes. The reads of many takes leave the column out (`TakeRow.listed`): the history list's newest 200, its search, and its read of every take since a day, which after Load Older has no row limit, show no words, so decoding them there would cost time for nothing. A take from those reads has nil words whether or not it has any, so it must never be saved or exported as it is; only `take(id:)` reads them, and every use of the words goes through it: the export, and a delete, which reads each take by id before removing it, so Edit > Undo puts the words back. The rounding to whole thousandths is the same function as D103's. Unlike a meeting line, a take whose words cannot be encoded (a time that is not a finite number) is stored without them rather than not at all, and a words value this build cannot read reads as none rather than failing the take, from the store or from an exported `takes.json`, as `landing` does (D57): the words are evidence for measuring, and losing a take to them would cost the person their text. The export writes them keyed in `takes.json`, as `TakeRecord` encodes them, for an evaluation script to read.

Migration v17 only adds a column with no foreign key, so it is registered with `foreignKeyChecks: .immediate`: foreign keys stay on while it runs and GRDB skips its check of every foreign key in the database after it. That check reads every meeting's lines, speakers, names, marks and bookmarks, and one orphan row anywhere, which nothing reads, would fail the migration and leave the store unopened (`migratingToSeventeenIgnoresAnOrphanRowElsewhere`). The earlier migrations are left as they are: they have run on every store already.

### D120. The name the talk points at is kept with the voice until the voice has a name

Where: `Sources/AwaazStore/SpeakerClue.swift` (SpeakerClue), `Sources/AwaazStore/MeetingSpeakerRecord.swift` (MeetingSpeakerRecord.clue), `Sources/AwaazStore/MeetingSpeakerRow.swift` (MeetingSpeakerRow), `Sources/AwaazStore/Migrations.swift` (v18), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.renameSpeaker(id:to:source:), TakeStore.nameUnsortedLines(of:track:speaker:to:)), `Tests/AwaazStoreTests/SpeakerClueStoreTests.swift`

The end sort can point at a name for a voice that has none (ADR 0017 D72), and it reads the invite list to do so, which is gone once the call is over (ADR 0017 D31). So the answer is kept, and only the answer: migration v18 adds four columns to `meeting_speakers`, the name, the kind of clue, the line the words are in and the words, with three dots where a long sentence was cut (ADR 0017 D57). Who said them is not a column, since the line already says it, and a name given to that voice later then shows in the reason too. Of everyone invited, only the one person offered for that voice is written down.

They are columns of the speaker rather than a table of their own because the clue has the speaker's life: it goes with the meeting by the same cascade (delete, Delete All, meeting keeping), it is in `StoredMeeting` and so comes back when a deleted meeting is put back, and the Undo of a rename, which puts whole speakers back (ADR 0011 D373), brings the question back with the old name. A table that followed the speaker would lose its row whenever a changed speaker is deleted and written again.

A voice with a name has no clue: a rename clears the four columns in the same statement, and a speaker written with a name stores none, so an answered question is not on the disk either. A build from before v18 that names the voice leaves the columns filled; they read as no clue, since the voice has a name. A kind this build does not know reads as no clue, as D117 does for a name's source.

Export All and `awaaz meetings show` leave the clue out. They write the names a meeting's speakers have, and this is a question nobody has answered; the words themselves are in the exported lines.

The migration only adds columns with no foreign key, so it is registered with `foreignKeyChecks: .immediate`, for the reason in D118.

### D121. The meetings list reads a meeting again only after a write to it

Where: `Sources/AwaazStore/ListedMeetings.swift` (ListedMeetings), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.meetings(limit:before:beforeID:), TakeStore.summary(of:speakers:_:), TakeStore.meeting(id:words:)), `Sources/AwaazStore/MeetingLineRow.swift` (MeetingLineRecord.wordless), `Sources/AwaazStore/MeetingSpeakerRow.swift` (MeetingSpeakerRow.voiceless), `Tests/AwaazStoreTests/MeetingStoreTests.swift`

A row of the list needs the end of the last line, for a meeting with no end time, and which speaker the You track points at. No index holds either, so each reads every line row of the meeting, and for 201 meetings of 600 lines that was most of a 280 to 420 ms read (2026-12-24, on CI's runner). Three things make it cheap. The last line's end is read only for a meeting with no end time, and the You speaker only for one with speakers. The voices, 1 KB each, are not read for the list, which shows none. And the store keeps each summary it has read and gives it back until something is written to that meeting.

What was written to is noted by SQLite, not by the code that writes, so no writer can forget to say so. Each time the store opens, `ListedMeetings.watch(_:)` makes a temporary table of changed meetings and temporary triggers on every insert, update and delete of `meetings`, `meeting_speakers` and `meeting_lines`. They fire for every statement on the store's connection, cascades and set-null included, and the rows a REPLACE removes too, which SQLite tells triggers about only with `PRAGMA recursive_triggers` on. A write rolled back takes its note with it. A write through another connection, which these triggers do not see, changes `PRAGMA data_version`, and then every summary is dropped. The table and triggers live only as long as the connection, so there is no migration and nothing in the file. A summary read from a column of any other table has to add that table to the triggers; `noWriteToAMeetingCanLeaveTheListAsItWas` writes to the meeting in every way there is, in plain SQL, and compares the list with the meetings read whole. An earlier draft compared the record and speakers instead and left it to every future writer to know that.

Two indexes, on a meeting's line ends and on its You lines with a speaker, would make the first read cheap as well. They took 1.3 s to build at 500 meetings and 8.5 s at 3,000, during which the store is not open, and slow every stored line, for a read that now happens once a launch and off the main thread (ADR 0011 D364), so there are none.

`meeting(id:words:)` can leave the lines' word times (D103) unread, as the list reads of takes do (D118): decoding them took most of the time to open a meeting, and the page shows none. A transcript read that way is never stored or exported.

### D122. The store is handed over before its files are checked

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.init(directory:custody:sweepsAudio:), TakeStore.removeIfPresent(_:)), `Sources/AwaazStore/TakeStore+Housekeeping.swift` (TakeStore.startHousekeeping(), TakeStore.keepHouse(reached:)), `Sources/AwaazStore/TakeStore+Retention.swift` (TakeStore.sweepUnclaimedAudio(among:changedBefore:reached:), TakeStore.wasChanged(_:before:)), `Sources/AwaazStore/FolderLock.swift` (FolderLock.apply(to:descends:while:file:)), `Sources/AwaazStore/StoreQueue.swift` (StoreQueue.waitForOthers(), StoreQueue.isClosing), `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.open, StoreOpener.Opened.housekeeping), `Sources/Awaaz/App/AppState.swift` (AppState.reloadHistory(after:)), `Tests/AwaazStoreTests/HousekeepingTests.swift` (HousekeepingTests), `Tests/AwaazStoreTests/HousekeepingStressTests.swift` (HousekeepingStressTests)

Opening the store checked the mode of every audio file (D83) and swept for audio no take names (D101) before it returned. Until then the Takes and Meetings pages were empty, the dictionary was not loaded, and a take that finished was typed but not saved. On a GitHub runner (run 51700893720) that took 123 ms at 5,000 takes, 1.1 s at 40,000 and 3.5 s at 80,000, and 4.6 to 12 s at 40,000 with a cold disk, where the database and its migrations alone took under 1 ms, and about 0.1 s cold.

The open now does only what must be true before the store is used: the database is open and migrated, and the folder and everything directly in it is owner only. `StoreOpener.open` then starts the housekeeping on a utility Dispatch queue: one walk that checks every mode and lists the sealed audio, then the sweep of D101. The walk does not follow a link (D69), so when it saw no sealed audio the takes folder is listed once by itself, which finds the leftovers of a person who moved that folder and left a link. While it runs, an audio file that something loosened may still say 0644. No other user can open it by its path in the store: reaching a file needs search permission on every folder above it, and the store's folder and the takes folder are 0700 by then. The owner's own programs and root could read it, and 0600 stops neither. What is left is another user who made a hard link to a loosened file from outside, while the folder was open too; that link is closed when the walk reaches the file rather than before the open returns. The audio is sealed (D87) all the while.

The housekeeping must not freeze what it made room for, since the store has one connection and the main thread reads through it. The walk holds no lock. The claims are read in short pages, and files go in transactions that end after about 4 ms. Before each of these accesses `StoreQueue.waitForOthers` waits until no other access runs or waits, because the store's lock is not fair and a loop that lets go and takes it again could keep a read waiting for the whole sweep. On a GitHub runner (run 51853481035, 5,000 to 80,000 takes, warm, cold, a busy disk, a loaded machine) no one access of the housekeeping held the store for more than 2.3 ms with nothing to remove; with 5,000 leftovers most held it for 4 to 5 ms and the longest, a removal the disk was slow to do, for 57 ms. Retention's sweep takes the same path (D96). Delete All does not wait, since the person is waiting for it.

A save beside the housekeeping can still be slow, and a main-thread read then waits behind it. Traced on a GitHub runner with each wait matched to what held the store (runs 51895077291 and 51903334596), the slow part of most slow saves is writing the audio and the commit, and with the walk above no read over 16 ms waited for the housekeeping. With a cold disk the first save after the open could also be slow to start and insert. With the files in memory on a mounted disk image, 27 of 2,453 saves took over 50 ms with no housekeeping, 323 of 2,947 with a walk that never paused and 72 of 2,222 with the walk above, which calls `waitForOthers` before each file. On the runner's own disk no walk showed a steady effect. A cold disk can make the housekeeping last longer than the old open did, a median of 8 to 10 s by run at 40,000 takes beside the test's saves. What the disk does under the commit was not traced. Two other ways were measured and left out. Resting 1 ms every 32 files made the housekeeping last a median of 12 to 26 s in place of a median under 2 s with the files in memory. Reading names and modes hundreds at a time with getattrlistbulk made the warm walk shorter and the cold one much worse for the person: 554 of 696 saves over 50 ms.

With a cold disk the walk was measured again in random order (run 51998011452), since the first cold rounds were too few. While one kind of housekeeping ran and the test saved all the time, at 40,000 takes (20 rounds) 119 of 5,280 saves took over 50 ms with none, 499 of 5,293 with the walk that never pauses and 188 of 5,035 with the walk above; at 80,000 (14 rounds) 562 of 10,109, 292 of 9,957 and 444 of 11,760. Pausing was better at 40,000 and not clearly different at 80,000, so it stays. In neither was it clearly different from no housekeeping, though the rounds vary so much that at 40,000 up to about 5 points more slow saves cannot be ruled out.

Waiting until the app is quiet was built, measured in the same run and left out. It started the housekeeping after 30 s without a take, a meeting or an open window, and held it between two files while one was under way; after 30 minutes only a take held it. Only its takes were measured, not meetings or windows. For takes 1, 10, 33 and 60 s after a cold launch, at both sizes, 68 of 3,211 saves took over 50 ms with no housekeeping, 56 of 3,352 with the housekeeping started at once and 54 of 3,254 with the wait. One second after launch, when the housekeeping started at once was always running, it was 2 of 876, 1 of 969 and 6 of 860. None of these differences is clear. The wait has a sure cost, a loosened file and a leftover that stay for longer and a launch shorter than the wait that checks nothing, and no gain that could be measured.

Removing a file rests on the claim checked under the write lock (D101). The housekeeping has a second check that does not depend on it: `wasChanged` leaves any file made or written since this store opened, by the file system's own times, so a mistake in the claim check could not reach a take saved, or put back by an undo, since launch. Such a leftover goes at the next launch or the next retention pass. Retention and Delete All do not have this check, because they must remove takes saved since the open. It does not protect older takes, and a clock set back after the open and before a save weakens it; the claim check still stands in both cases.

`TakeStore.close` marks the store as closing before it waits for the access in flight, so the walk ends at its next file and the sweep's next access throws `closed` (ADR 0012 D73). Being cut off anywhere, by a quit or a crash, leaves only work the next launch does again: a mode not yet set, a leftover not yet removed. A delete removes its file after its row is gone, so the sweep can get there first; a file already gone is what the delete wanted and no longer an error.

An error is logged as it was. One that is not a busy lock used to fail the open and now leaves the store open, with the files for the next launch to try. If the housekeeping removed something, history reloads, because leftover audio alone keeps the Privacy page's actions on (D108).

A store opened with `TakeStore.init` alone starts nothing, so a test's store has no work of its own running behind it. A test calls `keepHouse()`, which returns when it is done, and the app and the command line tools can await the task `StoreOpener.open` gives with the store. A headless job's store checks modes and never sweeps, as before. `HousekeepingTests` run every kind of save, undo, delete, prune, second store and close at each point of the work and then open the audio of every take, once with the housekeeping and once with the sweep that has no check of file times, since the second check hides a broken first one. `HousekeepingStressTests` run real threads that save, delete, undo and prune from random seeds while two sweeps loop, one of them without the check of file times, which stops before each removal until the savers have taken twelve more steps, so the claim check is tested by itself and in the gap it guards. One of the four savers has a connection of its own, and a save that meets a held lock is refused at once (D101), so a saver tries again until its save is in: when each refused save was given up, one slow hold on a runner could refuse nearly all of them and leave no take to check. They also end a child process with SIGKILL at each point, after a counted number of removals, and in the middle of saves, then reopen the store: every saved take's audio opens and the next run finishes the work. SIGKILL is a crash of the app; a power cut, which can lose what the disk had not written, is not tested.

### D123. Export All streams from a clone of the database

Where: `Sources/AwaazStore/Exporter.swift` (Exporter.exportAll, Exporter.writeTakes, Exporter.writeMeetings), `Sources/AwaazStore/JSONArrayFile.swift` (JSONArrayFile), `Sources/AwaazStore/TakeStore+Export.swift` (TakeStore.moment()), `Sources/AwaazStore/StoreQueue+Copy.swift` (StoreQueue.copy(_:to:cloning:)), `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.fixOutcomes(takes:), TakeStore.pendingFixes(takes:)), `Sources/AwaazStore/StoredColumns.swift` (TakeStore.list(of:)), `Tests/AwaazStoreTests/ExportStreamTests.swift`, `Tests/AwaazStoreTests/StoreCloneTests.swift`

Export All read every line and word of every meeting in one database read, made a second set of records from them and encoded one block of JSON, so its memory grew by about 10 MB for each hour of meetings (+1,979 MB of heap at 200 one-hour meetings of 900 lines, run 51710554738), and the read held the store's one queue, so another read waited 1.7 s at 500 meetings (run 51692948986). `JSONArrayFile` writes `takes.json` and `meetings.json` one part at a time: one meeting, or 100 takes, which are read, encoded and written together because each of those steps cost more one take at a time. It encodes each part as an array and drops that array's brackets, so the encoder does the indenting and the file has the bytes it had when the whole array was encoded at once. That only holds for an encoder that pretty prints, as `Exporter.encoder` does.

The archive must still show one moment, and reading one record at a time from the live store would not. A second connection that holds a read transaction for the whole export is not safe: the store uses SQLite's rollback journal and sets no busy timeout (D101), so a take saved during the export would fail at its commit. So the export reads a copy. `StoreQueue.copy` starts a read, which takes SQLite's shared lock, so no connection, in this process or another, can be part way through writing the file, and a journal a crashed writer left is rolled back first, and calls `clonefile`, which on APFS shares the file's blocks instead of copying them. The queue is held for that call only, 1 to 23 ms in run 51860475027. In that run Export All took 11 MB of heap at 200 and at 500 one-hour meetings, against 1,982 and 3,903 MB before, and 24 MB at 100,000 takes. The copy is as encrypted as the store and opens with the same key, for reading only. It sits in the scratch folder, which the app empties at launch, and its name is removed as soon as it is open, so a crash or a quit leaves no copy of the history behind, deleted takes included. On a volume that cannot clone, SQLite's backup makes the copy, and the queue is held while it does. The copy holds only the main file, so if the store ever moves to a write-ahead log, `copy` must checkpoint first; a test checks the journal mode.

Sealed audio is not in the database and is read from the store's own folder. Before each hundred takes are written the export asks the live store, in one query, which are gone (one query for each take took about 2 s of an export of 30,000, run 51889136986), and again for a take whose audio cannot be read, which keeps D108's rule for deleted takes, and which also ends the export with `TakeStoreError.closed`, its staging folder removed, if the store was closed (ADR 0012 D73).

The fixes of a list of takes are looked up by one JSON list of ids. One variable for each id failed with "too many SQL variables" past 99,999 takes, the limit of the SQLCipher build the store uses, and Export All with it.

### D124. Retention lets go of the store between a few takes

Where: `Sources/AwaazStore/TakeStore+Retention.swift` (TakeStore.deleteTakes(startedBefore:keeping:), TakeStore.deleteOldestTakes(startedBefore:keeping:), TakeStore.removeAudio(of:), TakeStore.remove(_:changedBefore:reached:)), `Sources/AwaazStore/TakeStore+Meetings.swift` (TakeStore.deleteMeetings(startedBefore:)), `Sources/AwaazStore/StoreQueue.swift` (StoreQueue.giveWay()), `Sources/Awaaz/Take/TakePruner.swift` (TakePruner.prune()), `Tests/AwaazStoreTests/RetentionHoldsTests.swift`

A pass deletes the oldest takes past keeping in transactions of at most 50 takes, and starts no further take once 4 ms have gone by. In one transaction a shorter Keep takes for held the store for as long as the whole delete took, since a deleted row's pages are written twice, once to the journal and once as zeros, and every page the app opens or saves waited behind it; removing the audio files under the lock took longer still, 6 s of 10 for 39,000 takes on a GitHub runner. A meeting goes with everything stored for it in a transaction of its own, so the longest meeting is the longest hold. Before each hold the pass lets every access in flight and those waiting go first: the store's lock is not fair, so a thread that lets go and asks again at once can win over one that was waiting.

The takes left are always the newest ones, each whole: a take and what its fixes did go in the same transaction. The lists are read again when the pass ends, also after one that stopped halfway. The audio of the takes just deleted goes after their transaction, in holds of at most 4 ms that look each id up again under SQLite's write lock (D101).

A quit, a crash or an error halfway leaves the older part deleted and the rest stored, and the next pass, at the next launch at the latest, deletes the rest. A quit no longer waits for the whole pass. Each transaction overwrites what it deleted before it ends, as one transaction for all did, so the text of the takes that are gone is not in the file at any step.

### D125. A selection of takes goes and comes back in one transaction

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.delete(ids:), TakeStore.restore(_:outcomes:pendingFixes:)), `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.delete, HistoryModel.restore), `Tests/AwaazTests/HistoryDeleteTests.swift`, `Tests/AwaazStoreTests/SelectionKilledTests.swift`

Every transaction waits for the disk, so one for each take of a selection froze the window for as long as the selection was big. The takes, their fix outcomes and their pending fixes now go in one, and an undo puts them back in one. Either all of the selection is gone or none of it, also after a crash.

The audio is read before anything is deleted, since an undo needs it (D24). A take whose audio cannot be read stays, and the others go. The files go after the transaction; one that will not go is told to the person and swept later (D101), and its take can still be undone.

An undo is asked for only once, so when its one transaction fails the takes are put back one at a time, oldest first, up to the one that fails: a full disk costs as few takes as it can. An error of a delete or an undo is set after the lists are read again, since reading them clears it.

### D126. v19 marks the takes the person cancelled

Where: `Sources/AwaazStore/Migrations.swift` (Migrations v19), `Sources/AwaazStore/TakeRow.swift` (TakeRow.cancelled), `Sources/AwaazStore/TakeRecord.swift` (TakeRecord.cancelled), `Sources/AwaazStore/TakeStore+Stats.swift` (TakeStore.stats(from:to:calendar:)), `Tests/AwaazStoreTests/TakeStoreTests.swift` (aCancelledTakeStaysCancelledInTheStoreAndItsExport), `Tests/AwaazStoreTests/TakeStatsTests.swift` (onlyATakeWithTextAndNoReceiptDidNotLand)

A cancelled take is saved without a receipt (ADR 0001 D83), and so is a take that found no field, so the receipt cannot tell them apart. The `cancelled` column does. Every take saved before was not cancelled, since cancelled takes were not saved, so the column defaults to false. The export writes the key only for a cancelled take, and a file without it reads as not cancelled. Stats count a cancelled take's words and time as spoken, and never count it as one that did not land. The migration adds a column with no foreign key, so it skips the check of every foreign key as v17 does (D118).
