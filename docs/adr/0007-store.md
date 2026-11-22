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

Opens or creates the store: keychain custody when the profile is embedded, falling back to the Secure Enclave when the keychain refuses the entitlement, enclave custody otherwise. First it empties the scratch folder, which a crash or force quit mid-take leaves holding plaintext audio; `sweepsScratch` false keeps it, for a replay that runs beside the app.

### D11. Store folder tightened to owner only

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.prepare)

Creates the store directory and its scratch folder, owner only, tightening a store directory an older build made, and empties the scratch folder first when asked. Returns how many leftovers it removed.

### D12. Sweep legacy temp recordings

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.sweepLegacyRecordings)

Removes the `awaaz-*.m4a` recordings that builds before the scratch folder left in the system temporary folder. Returns how many it removed.

### D13. Take audio plays from memory only

Where: `Sources/Awaaz/History/AudioPlayback.swift` (AudioPlayback)

Plays one take's decrypted audio straight from memory, so nothing lands on disk.

### D14. Delete all clears pending fixes too

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.deleteAll)

A fix that was not yet enough to learn from holds words of a take too.

### D15. Take audio is stored encrypted

Where: `Sources/Awaaz/History/HistoryModel.swift` (HistoryModel.audio)

The decrypted m4a of one take.

### D16. Stored trace is one byte per 80 ms

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.levels)

The stored trace: one byte per 80 ms bucket.

### D17. Older takes have no microphone name

Where: `Sources/Awaaz/History/HistoryRow.swift` (HistoryRow.microphone)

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

Moves boxes from an earlier build's preferences into the store, then reads the store, keeping anything learned before it opened.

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

### D35. Settings hotkey decodes leniently to Fn

Where: `Sources/AwaazCore/Settings.swift` (Settings.init(from:))

Leniently, so a key this build cannot read falls back to Fn and nothing else is lost.

### D36. Settings lists and flags decode leniently

Where: `Sources/AwaazCore/Settings.swift` (Settings.init(from:))

Leniently: a list or flag that does not decode takes its default rather than throwing every other setting back to the defaults. Builds before the switch stored one choice of three, which maps onto it.

### D37. Legacy retention days map to longer choice

Where: `Sources/AwaazCore/Settings.swift` (Settings.init(from:))

Builds before the five choices stored days, which the nearest longer choice stands for.

### D38. Legacy settings keys kept

Where: `Sources/AwaazCore/Settings.swift` (LegacyKeys)

Keys older builds stored that no setting has now.

### D39. Database and audio keys are derived separately

Where: `Sources/AwaazStore/DataKey.swift` (DataKey.databaseKey)

Unlocks awaaz.sqlite; derived so the database and the audio files never share a key.

### D40. Wrapping key from the enclave key agreeing with itself

Where: `Sources/AwaazStore/EnclaveKeyCustody.swift` (EnclaveKeyCustody.wrappingKey(from:))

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

Where: `Sources/AwaazStore/KeychainKeyCustody.swift` (KeychainKeyCustody.isTransient(_:))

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

Where: `Sources/AwaazStore/TakeRow.swift` (TakeRow)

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

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.forgetUndos(heard:written:_:))

Forgets every undo of the change from `heard` to `written`, in any phrase, as `countUndo` sums them: a pair let back in starts from no undos, or its next single undo would be counted as the third and put it straight back on never learn.

### D63. Undos count by the change alone

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.undoRows(of:_:))

The undo counts of `pair`'s change in any phrase, which `countUndo` sums and `forgetUndos` deletes. Never learn matches the change alone, so undos count by it too: "squash march" to "squash merge" undone once and "please march" to "please merge" once is the same change undone twice.

### D64. Vocabulary import carries removals over

Where: `Sources/AwaazStore/TakeStore+Learning.swift` (TakeStore.merge(_:at:))

MARK: Import

### D65. Every open restores owner-only permissions

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.init(directory:custody:))

Every open puts the folder back to owner only, the database it just made included.

### D66. Deleting a take deletes its pending fixes

Where: `Sources/AwaazStore/TakeStore.swift` (TakeStore.delete(id:))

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

Opening a store an older build left readable by others puts it right, and a take's sealed audio is owner only from the start.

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
