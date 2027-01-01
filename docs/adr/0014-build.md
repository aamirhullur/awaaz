# ADR 0014: Build and release

Status: accepted.

Context: Scripts, CI, signing, models on disk and release. Each decision below was a comment beside the code it governs. The code keeps a pointer, `ADR 0014 Dn`, where the comment was.

## Decisions

### D1. CI runs by hand while repo private

Where: `.github/workflows/ci.yml` (ci.yml build job)

Free and unlimited once the repo is public. A private repo pays ten times the Linux rate for macOS minutes, so until then only a run started by hand goes.

### D2. CI needs Xcode 27 on macOS 27

Where: `.github/workflows/ci.yml` (ci.yml runs-on)

Xcode 27 on macOS 27: the package needs both to build and run. It stays on `xcode-27` when that pool is short: `macos-26` and `macos-latest` ship Xcode 26.6 at most and macOS 26, so there is no Xcode 27 to select, and the package does not compile against their SDK (2026-12-07: run 47943991497 on `macos-26` failed in the tests build with `cannot find type 'AVReadOnlyAudioPCMBuffer'`), while `xcode-27-xlarge` is a paid runner.

### D3. CI restores main's build and test record

Where: `.github/workflows/ci.yml` (ci.yml Restore build step)

The last build of main, and verify.py's record of which test targets passed on which inputs: a PR compiles only what it changed and runs only the targets it touched. v2: a build saved before script/restore-mtimes.py kept its manifest must never restore.

### D4. Only main and manual runs save cache

Where: `.github/workflows/ci.yml` (ci.yml Save build step), `.github/workflows/sanitizers.yml` (sanitizers.yml Save build steps)

Only main and runs started by hand save, so PR builds never crowd main's out of the repo's 10 GB cache. The sanitizer jobs save only on main: every run there is nightly or by hand, each save is about 745 MB keyed by commit, and a branch run by hand restores main's build anyway (2026-12-08: the repo's caches stood at 11.4 GB, over the 10 GB limit).

### D5. Sanitizers nightly, not per PR

Where: `.github/workflows/sanitizers.yml` (sanitizers.yml)

Thread and Address Sanitizer over main once a night, and by hand (D121). Each needs a build of its own and runs the suite 5 to 15 times slower, so they stay off each PR; Swift 6 already refuses most data races at compile time. script/release.sh runs both again before anything ships. A night with nothing new costs little: verify.py runs only targets whose inputs changed.

### D6. Visibility gate asks GitHub on Linux

Where: `.github/workflows/sanitizers.yml` (sanitizers.yml gate job), `.github/workflows/models.yml` (models.yml gate job)

A scheduled event may carry no repository in its payload, so the visibility is asked for, on Linux, where a minute costs a tenth of a macOS one. While the repo is private these gates are the only automatic runs: the sanitizers gate every night, and the models gate every Monday and Thursday and on each push or PR that touches the speaker build (ADR 0016 D20). Each is about a Linux minute, inside the included minutes.

### D7. Approachable concurrency features listed one by one

Where: `Package.swift` (concurrency settings)

The individual upcoming features behind Xcode's SWIFT_APPROACHABLE_CONCURRENCY setting that are not already on in Swift 6 language mode, plus MemberImportVisibility.

### D8. Silence GRDB incomplete umbrella warning

Where: `Package.swift` (grdbQuiet)

The prebuilt GRDB framework's umbrella header omits sqlite3.h, which clang reports once per target that loads the module. Silence that one third-party diagnostic so builds stay clean.

### D9. English model location precedence

Where: `Sources/Awaaz/App/EnglishModels.swift` (EnglishModels)

Where this build's English model is, and where a download puts it. The bundle's copy wins; else the one downloaded into the data folder's models folder; else, in a build made to download it (script/build.sh with AWAAZ_BUNDLE_MODELS=0), the app downloads it and Apple's recognizer hears English until it is ready.

### D10. Downloads key set by build.sh

Where: `Sources/Awaaz/App/EnglishModels.swift` (EnglishModels.downloadsKey)

The Info.plist key script/build.sh sets in a build that downloads the model.

### D11. No-models build uses Apple's recognizer

Where: `Sources/Awaaz/App/EnglishModels.swift` (EnglishModels.downloads)

Whether this build gets its English model by download rather than in the bundle. A build made with AWAAZ_NO_MODELS=1 does neither, and Apple's recognizer hears every take.

### D12. Models stored in data folder, not Caches

Where: `Sources/Awaaz/App/EnglishModels.swift` (EnglishModels.folder)

The models folder in the flavor's data folder, never Caches, which macOS purges; an E2E run's lives in its throwaway folder.

### D13. Provisioning profile found by path

Where: `Sources/Awaaz/App/StoreOpener.swift` (StoreOpener.hasProvisioningProfile)

Whether the bundle embeds the provisioning profile that grants the keychain access group. build.sh puts it in Contents/, beside Resources/, which is why this is a path check.

### D14. Prewarm compiles models before the app opens

Where: `Sources/Awaaz/Tools/Prewarm.swift` (Prewarm)

`--prewarm`: loads the English models as a launch does and quits, so the Neural Engine compiles a new model before the app opens rather than on the first takes after it. The build scripts run it from the installed bundle (script/run.sh, script/release.sh); the same bundle id means the same settled model folder and the same compile cache the app reads. Prints how long each load took; exit 0 when the streaming models are ready.

### D15. Model download part file survives quits

Where: `Sources/AwaazParakeet/Download/ModelArchive.swift` (ModelArchive.partName)

The download in progress, kept across launches so a quit resumes where it stopped.

### D16. Retired model entries naming

Where: `Sources/AwaazParakeet/Download/ModelArchive.swift` (isRetired)

Whether `entry`, a name in the models folder, is this model's under another pin, or a part or staging folder left by one: the model's name, a hyphen, then a digest prefix.

### D17. Archive marker written last in an unpacked model

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader.markerName)

The file inside an unpacked model that names the archive it came from, written last.

### D18. Damaged archive refetched from zero

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader)

A resume that stitched the wrong bytes, or a bad copy on the server: dropped, and fetched once more from zero.

### D19. Never write more than the pinned size

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader.fetch)

More than the pin is never written: a server that keeps sending would fill the disk. Leaving the loop ends the stream, which cancels the transfer.

### D20. Download progress steps once per percent

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader.fetch)

A step per percent: a 600 MB archive arrives in tens of thousands of pieces.

### D21. Model install unpacks beside then moves

Where: `Sources/AwaazParakeet/Download/ModelDownloader.swift` (ModelDownloader.install)

Unpacks the verified archive beside its final folder, marks it as this archive's and moves it into place, then drops the archive and every older model's leftovers.

### D22. PinnedModel is generated by package-model.sh

Where: `Sources/AwaazParakeet/Download/PinnedModel.swift` (PinnedModel)

Written by script/package-model.sh from the archive it packed; run it again rather than editing this by hand.

### D23. Transfer stream contract

Where: `Sources/AwaazParakeet/Download/Transfer.swift` (Transfer)

One HTTP or file transfer as a stream of what arrives: the response's status and the start of the range it carries, then the body in the pieces URLSession hands over. The stream ends with the transfer, throwing its error; ending the stream early cancels the transfer.

### D24. Response status nil for file URLs

Where: `Sources/AwaazParakeet/Download/Transfer.swift` (response)

The status, nil for a source that is not HTTP (file://), and the first byte of a 206's Content-Range.

### D25. Relay holds only the continuation

Where: `Sources/AwaazParakeet/Download/Transfer.swift` (Relay)

The session's delegate, handing each callback to the stream; it holds nothing else.

### D26. Bundled models settle outside the app bundle

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome)

Keeps the bundled models in one folder outside the app bundle, which a new build leaves alone unless the models themselves changed, so CoreML compiles them once per model rather than once per build. CoreML keys what it compiles to the model files themselves, and every build copies fresh ones into the bundle: each install then spent about a minute of full CPU and Neural Engine compiling on its first load, and the compile cache grew by tens of MB each time (203 entries, 774 MB on 2026-10-02).

### D27. Settled models live in per-app Caches

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.home(for:))

The folder `bundled` settles into: Caches/\<bundle id>/Models/\<model>, so Awaaz and Awaaz Dev each keep their own and the system may purge it, costing one copy and one compile.

### D28. Settlement takes turns across processes

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.settle(_:into:whileWaiting:locking:)), `Tests/AwaazParakeetTests/ModelHomeTests.swift` (aSettleWaitsWhileAnotherProcessStagesAndKeepsWhatItPublished)

The settled copy of `bundled`: the existing one when its files match the bundle's by relative path, size and every byte, otherwise a fresh clone that replaces it. Falls back to `bundled` itself for an unbundled build or when the copy fails, so the models always load. Every caller, in this process or another, holds an exclusive `flock` on `<model>.lock` beside the home from its first look at the settled copy through publishing a new one. The lock used to be a mutex inside one process, so a prewarm and the app, or two builds, settling at once could remove each other's staging folder or the home the other had just published. A caller that finds the lock held waits, then finds the other's copy and keeps it. English and speaker models have separate lock files, so settling the speaker models cannot gate a dictation model reload (ADR 0016 D17). A volume that cannot lock settles without taking turns (D108).

The settled files decide, never a marker beside them (D105). A missing component or a changed byte requires a fresh clone even if the bundle did not change.

### D29. Downloaded models are not settled

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.settle(_:))

A downloaded model already sits outside the bundle, in a folder no build replaces.

### D30. Settle by APFS clone

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.settle(_:into:))

A clone on APFS: no extra disk, and done in milliseconds.

### D31. Remove settled copies of retired models

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.removeRetired(beside:keeping:))

Drops the settled copies, fingerprints and staging folders beside `home` of models the bundle in `bundledModels` no longer carries: a model a newer build stopped shipping stayed in Caches for good, its blocks no longer shared with any bundle (461 MB of an old engine on 2026-10-28).

### D32. Match model files by name prefix and dot

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.removeRetired(beside:keeping:))

"name", "name.record", "name.lock", "name.fingerprint" and "name.partial-\<pid>" all belong to model "name", and a name may hold dots of its own ("parakeet-unified-en-0.6b").

### D33. Remove staging left by dead process

Where: `Sources/AwaazParakeet/ModelHome.swift` (removeLeftovers)

Drops the staging folders beside `home`. They are removed under the lock (D28), and every settle that stages holds it, so any staging folder found then was left by a process that died mid-settle.

### D34. Fingerprint by every byte

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.fingerprint(of:))

Every file under `directory` as its relative path, size and a SHA-256 digest of all its bytes, one per line, sorted; a file's digest hashes its 16 MB pieces in parallel. The path catches a file moved or renamed with its bytes unchanged (`aFileMovedWithItsBytesUnchangedMovesInTheSettledCopy`), and the digest any changed byte, so a model converted again to the same size is caught wherever it changed (D40, D41). It replaced a digest of each file's first and last 64 KB, which kept old weights when only bytes between them changed. Hashing is paid only when a file's identity changes, and D105 gives what it costs; each piece is read 1 MB at a time (D107).

### D35. Download resumes after a quit

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (aPartLeftByAQuitIsResumed)

A quit mid-download leaves the part file; the next launch's download asks for the rest.

### D36. Damaged part not resumed

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests)

From zero: the damaged bytes were dropped, not resumed from.

### D37. Download cut off at pinned size

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests.aBodyLongerThanThePinIsCutOff)

A server that sends more than the pinned size is cut off at it, never filling the disk.

### D38. Dropping connection resumes then fails

Where: `Tests/AwaazParakeetTests/ModelDownloaderTests.swift` (ModelDownloaderTests.aConnectionThatKeepsDroppingFailsAsInterrupted)

A connection that keeps dropping without getting further is resumed a few times, then the download fails with the bytes so far kept for the next try. One that gets further goes on (ADR 0002 D196).

### D39. Model rebuild leaves settled files alone

Where: `Tests/AwaazParakeetTests/ModelHomeTests.swift` (ModelHomeTests.aRebuildWithTheSameModelsLeavesTheSettledFilesAlone)

The point of the home: a rebuild that copies the same models leaves the settled files untouched, so CoreML's compiled programs for them still apply.

### D40. Same-size changed model replaces copy

Where: `Tests/AwaazParakeetTests/ModelHomeTests.swift` (ModelHomeTests.changedBytesOfTheSameSizeReplaceTheSettledCopy)

A model converted again to the same size, as a requantized encoder is, must replace the settled copy too: a size alone let it through, and the app loaded the old weights.

### D41. A changed byte anywhere replaces the copy

Where: `Tests/AwaazParakeetTests/ModelHomeTests.swift` (ModelHomeTests.aChangedByteDeepInABigFileReplacesTheSettledCopy)

A 192 KiB weights file with only the byte at offset 65,536 changed must replace the settled copy. The fingerprint used to sample a file's first and last 64 KB, saw no change there, and kept the old weights (2026-12-04). So must one changed byte in a file a little over one 16 MB piece, at the last byte of the first piece and just inside the second: every other test file fits in one piece and one 1 MB read (D107), so a piece count rounded down, or a piece that stopped after its first read, would leave most of the 400 MB encoder unhashed and still pass them all.

### D42. Stale staging folder cleared on settle

Where: `Tests/AwaazParakeetTests/ModelHomeTests.swift` (aStaleStagingFolderIsClearedAndTheModelsStillSettle)

A process that died mid-settle leaves a staging folder behind; the next settle clears it and still lands the models.

### D43. Dropped models removed on settle

Where: `Tests/AwaazParakeetTests/ModelHomeTests.swift` (aModelTheBundleNoLongerShipsIsRemoved)

A model a newer build stopped shipping leaves its settled copy and fingerprint behind; the next settle removes them and keeps every model the bundle still carries.

### D44. Build flavors and signing identity

Where: `script/build.sh` (script/build.sh header)

Builds Awaaz, in release unless AWAAZ_CONFIG names another configuration, assembles it in dist/ and signs it with the Apple Development identity from the keychain so Microphone and Accessibility grants survive rebuilds. AWAAZ_FLAVOR picks the app: dev (the default) builds dist/Awaaz Dev.app, com.razah.awaaz.dev, with its own grants, settings and data; prod builds dist/Awaaz.app, com.razah.awaaz, which only script/release.sh asks for and then installs in /Applications; e2e builds Awaaz E2E.app, com.razah.awaaz.e2e.dev, a Dev build under its own id that only runs with --e2e \<folder>, for script/e2e.sh. AWAAZ_DIST_DIR puts the app in another folder than dist/, and AWAAZ_SCRATCH_PATH gives swift build its own scratch path.

### D45. Relaunch helper lives in Contents/Helpers

Where: `script/build.sh` (script/build.sh HELPER)

The crash relaunch helper, in Contents/Helpers; the app starts it at launch.

### D46. English model bundled by default

Where: `script/build.sh` (script/build.sh models section)

Parakeet Unified, the engine for English in both apps, put once into the model folder on this Mac and copied into the bundle below: the published decoder, joint and vocabulary, and the shared encoder (script/unified-shared.sh). Every other language is Apple's. AWAAZ_BUNDLE_MODELS=0 leaves the model out for an app of about 30 MB that downloads it once, during onboarding, from the release archive script/package-model.sh pinned; 1, the default, bundles it and the app never downloads. AWAAZ_NO_MODELS=1 skips it for a quick build that neither bundles nor downloads: Apple's recognizer hears every take.

### D47. Sanitizer builds for memory bugs

Where: `script/build.sh` (script/build.sh AWAAZ_SANITIZE)

AWAAZ_SANITIZE=address (or thread) builds Dev with that sanitizer, to catch a memory bug where it happens rather than where it crashes; script/run.sh sends the sanitizer's report to ~/Library/Logs/awaaz-dev-sanitizer.

### D48. Sanitizer runtime ships in Frameworks

Where: `script/build.sh` (script/build.sh sanitizer runtime copy)

A sanitizer build links the sanitizer's runtime from the toolchain; it ships in Frameworks like the rest, since the absolute paths are dropped below.

### D49. Drop absolute rpaths from binaries

Where: `script/build.sh` (script/build.sh rpath loop)

Drop the absolute rpaths SwiftPM baked in (they point into .build and would let the app load an unsigned copy under library validation) and resolve through the bundle instead. The helper too: a sanitizer build links the runtime into it as well.

### D50. Strip frameworks to what runs

Where: `script/build.sh` (script/build.sh framework thinning)

Only what runs goes in the bundle. A prebuilt framework ships for Intel as well and with what only a compiler reads (headers, module interfaces, docs): GRDB was 24 MB, 4 of them used. The executables lose their debug info but keep their function names, from which a crash report names its cause (CrashNotice, script/crashes.sh); stripping those as well saved 11 MB more.

### D51. Build stamps its commit

Where: `script/build.sh` (script/build.sh AwaazCommit)

The commit the build came from, marked dirty when the tree had changes, so the installed app can always be traced back.

### D52. Download flag only for unbundled builds

Where: `script/build.sh` (script/build.sh AwaazDownloadsModels)

Tells the app its English model comes by download (ModelLocation), so a build made without models at all never starts one.

### D53. Each flavor has its own icon

Where: `script/build.sh` (script/build.sh icon copy)

Each app has its own icon (Awaaz Dev.icns, Awaaz E2E.icns), so neither passes for Awaaz in the Dock or Finder.

### D54. Secure Enclave key custody by default

Where: `script/build.sh` (script/build.sh entitlements)

Key custody defaults to the Secure Enclave, which needs no profile. AWAAZ_KEYCHAIN=1 opts in to keychain custody; its access group entitlement only signs when a provisioning profile grants it.

### D55. Only E2E app allows task_for_pid

Where: `script/build.sh` (script/build.sh E2E entitlements)

The E2E app, and only it, lets a debugger or `leaks` attach, for the E2E leak check: the hardened runtime refuses task_for_pid otherwise, even to its own user.

### D56. Session start says where checks run

Where: `script/can-verify.sh` (script/can-verify.sh)

Says where Awaaz's checks run, so a session knows how a change will be proven before it changes anything. The session start hook in .claude/settings.json runs it. Until D123 it named the checks a Mac with macOS 27, Apple Silicon and Xcode 27 could run there (`script/verify.py tests`, `script/e2e.sh`) and told any other machine it could prove nothing. D123 moved every build and test to GitHub CI, so it now says the same on every machine, and names swift-format beside the text lint only where Xcode's toolchain has it.

### D57. Read crash reports with python -I

Where: `script/crashes.sh` (script/crashes.sh python call)

-I: the reports are data, read with no module from the working folder.

### D58. Dev sync is one way

Where: `script/dev-sync.sh` (script/dev-sync.sh)

Copies Awaaz's dictionary, replacements and snippets into Awaaz Dev, adding and updating, and deleting only the rules for pairs Awaaz never learns. Dev's own rules never go to Awaaz, and history is never copied: each app keeps its own takes.

### D59. Restart Dev after sync

Where: `script/dev-sync.sh` (script/dev-sync.sh restart)

A running Dev read its dictionary at launch; restart it to pick up the import.

### D60. Chmod data folder after mkdir

Where: `script/dictionary-replay.py` (script/dictionary-replay.py DATA.chmod)

mkdir leaves the mode of a folder that already exists as it was.

### D61. Replay builds one product in background

Where: `script/dictionary-replay.py` (script/dictionary-replay.py swift build)

Only this product and the two modules it needs, at background priority, so the build stays off the cores the person is using: `swift test` would build the whole package with every dependency, whatever its filter (a fresh worktree took the machine for 6 minutes).

### D62. Models fetched once into Application Support

Where: `script/fetch-models.sh` (script/fetch-models.sh)

Fetches Parakeet Unified's published CoreML files once into the model folder so build.sh can bundle them; a bundled app never downloads them, and a build made with AWAAZ_BUNDLE_MODELS=0 downloads the archive script/package-model.sh pins instead. Idempotent: a complete copy is left alone without touching the network. Copies from a local cache when it holds the same files (the evaluation's), otherwise downloads each file from Hugging Face with curl, and checks every file's size and, for the large ones, the SHA-256 Hugging Face lists for it. The model folder is ~/Library/Application Support/awaaz/models (AWAAZ_MODELS_DIR), which macOS never purges, unlike Caches: one copy on the Mac that every build and the evaluation read, so nothing is downloaded twice. A copy left in the old ~/Library/Caches/awaaz/models moves in on the first run.

### D63. Model manifest written only when complete

Where: `script/fetch-models.sh` (script/fetch-models.sh MANIFEST)

One line per file: path, size and, where Hugging Face lists one, SHA-256, separated by tabs; written only once DEST is complete.

### D64. Hashes checked on a copy before settling

Where: `script/fetch-models.sh` (script/fetch-models.sh hashes_match)

Succeeds when every file in the manifest $2 with a SHA-256 has it in directory $1: run on a copy before it settles, so a corrupt download or a changed cache never reaches a build.

### D65. Longer model list refetches the rest

Where: `script/fetch-models.sh` (script/fetch-models.sh lists_all)

Succeeds when the manifest $1 lists every model and file wanted now, so a longer list than the cached copy was made for fetches the rest.

### D66. Old Caches copy moves by rename

Where: `script/fetch-models.sh` (script/fetch-models.sh)

The old Caches folder's copy moves in, on the same volume a rename: no copy, no download.

### D67. Clone with cp -c on APFS

Where: `script/fetch-models.sh` (script/fetch-models.sh staging copy); `script/unified-shared.sh` (script/unified-shared.sh)

A clone on APFS, so the second copy costs no disk; a plain copy elsewhere.

### D69. One model layout for bundle and archive

Where: `script/model-layout.sh` (script/model-layout.sh)

Lays out Parakeet Unified as the app loads it, for script/build.sh (into the bundle) and script/package-model.sh (into the release archive), so both carry the same files. Sourced, not run: defines UNIFIED and stage_unified.

### D70. Clone with cp -Rc on APFS

Where: `script/model-layout.sh` (script/model-layout.sh stage_unified)

A clone on APFS, so the copy costs no extra disk; a plain copy elsewhere.

### D71. Model archive pinned in source

Where: `script/package-model.sh` (script/package-model.sh)

Packs the English model, the same files script/build.sh bundles, into one Apple Archive for a build that downloads it (AWAAZ_BUNDLE_MODELS=0), and pins the archive's SHA-256, size and release URL in Sources/AwaazParakeet/Download/PinnedModel.swift, which the app compiles in. The archive keeps only paths, modes and data, and the script sets every mode itself (folders 0700, files 0600, the top folder 0755, as in the first archive published) rather than keep the models cache's, so the same model packs to the same bytes on any Mac. script/package-model.sh writes dist/models/parakeet-unified-en-0.6b.aar and the pin. AWAAZ_MODEL_OUT puts the archive in another folder, and AWAAZ_MODEL_REPO names the GitHub repo whose release carries it (default: the origin remote's). Commit the pin, then upload the archive with the gh commands printed at the end, as a release that is not marked latest, so an app release takes the latest mark (GitHub shows the only release as latest whatever its mark); the app rejects any other bytes.

### D72. Provisioning profile without Xcode GUI

Where: `script/profile-probe.sh` (script/profile-probe.sh)

Tries to obtain a Mac Development provisioning profile for com.razah.awaaz with the keychain access group entitlement, without the Xcode GUI. Needs the Apple ID for the certificate's team signed in under Xcode, Settings, Accounts. Copies the profile to Resources/embedded.provisionprofile.

### D73. Release is the only way to ship

Where: `script/release.sh` (script/release.sh)

Builds Awaaz (the prod flavor) and installs it as /Applications/Awaaz.app, replacing the running copy. The only way the app you dictate with changes; run it only to ship. History, dictionary, settings and grants carry over: same bundle id, same data folder.

### D74. Nothing ships past tests or sanitizers

Where: `script/release.sh` (script/release.sh check gate)

Nothing ships that fails a test, or that Thread or Address Sanitizer finds a race or a memory error in (2026-10-28: a main actor color resolved off the main thread crashed Awaaz twice). script/verify.py keeps each target's result under a hash of what it reads, so a target whose inputs have not changed since it last passed does not run again here. What GitHub already passed on the same code does not run here either (D139), but the UI tests always do, since GitHub cannot read text in a picture (ADR 0013 D427). AWAAZ_SKIP_SANITIZERS=1 skips the sanitizers GitHub has not passed, for an urgent fix, never the tests.

### D75. Quit Awaaz by exact name

Where: `script/release.sh` (script/release.sh quit step)

Quit Awaaz wherever it runs from and wait for it to go, so the copy below replaces nothing in use. The exact name leaves Awaaz Dev alone.

### D76. One copy of the prod bundle on disk

Where: `script/release.sh` (script/release.sh)

One copy of com.razah.awaaz on disk, so Launch Services and the login item find this one.

### D77. Restored mtimes never repeat

Where: `script/restore-mtimes.py` (script/restore-mtimes.py)

The highest time any run of this cache gave out, kept even for files since deleted, so a clock that repeats or runs behind can never hand out a time a build already saw. Whole seconds, a second apart, in case a tool compares times to the second.

### D78. Only regular files get mtimes

Where: `script/restore-mtimes.py` (script/restore-mtimes.py)

Only regular files: a submodule or link has no content of its own to stamp.

### D79. run.sh never touches installed Awaaz

Where: `script/run.sh` (script/run.sh)

Replaces the running Awaaz Dev with the one in dist/. Never touches Awaaz, the installed app.

### D80. Sanitizer log path has no spaces

Where: `script/run.sh` (script/run.sh LOGS)

A sanitizer build (script/build.sh with AWAAZ_SANITIZE) writes its report here. The sanitizers split their options at spaces, so the path has none.

### D81. Sheet tool built on demand for review scripts

Where: `script/sheet/build.sh` (script/sheet/build.sh)

Compiles the review sheet tool (Sheet.swift from the UI test harness, with main.swift here) into .build/sheet-tool/sheet when either source is newer than it, and prints its path. script/snapshot-review.sh and script/motion-strip.sh call it.

### D82. Team id is the certificate OU

Where: `script/signing.sh` (script/signing.sh)

Sourced by the other scripts. Resolves the Apple Development identity and the team it belongs to. The team id is the certificate's OU; the bracketed id in the certificate name is not it. Override with AWAAZ_SIGN_IDENTITY when more than one identity is installed.

### D83. Verify uses its own build folder

Where: `script/verify.py` (script/verify.py tests scratch)

AWAAZ_SCRATCH_PATH, as script/build.sh reads it, for a worktree's own build folder. Its own build folder by default, so a verify run never holds the lock on .build that script/run.sh builds in.

### D84. Sanitizers skip UI and E2E suites

Where: `script/verify.py` (script/verify.py SKIPPED)

The sanitizers see only code that runs on several threads; the UI suite renders on the main thread alone, and E2E drives the real app and runs only from script/e2e.sh.

### D85. AwaazTests hashes every file its scans read

Where: `script/verify.py` (script/verify.py EXTRA_TREES, EXTRA_FILES)

Inputs a target reads beyond its own tests and the sources it depends on: AwaazTests holds the guards that scan every file under Sources, and `CommentRuleTests`, which also reads Tests, script, .github, .claude, Extensions, docs/adr and Package.swift.

### D86. Per bundle time limits

Where: `script/verify.py` (script/verify.py TIME_LIMITS)

How long one bundle may run, in seconds, before it is taken for hung and stopped. The slowest bundle takes about 2 minutes plain and under 2 sanitized; a sanitizer runs 5 to 15 times slower, so its limit is wider. Without one, a test awaiting a sleep its clock never reached held a run for 30 minutes with no line saying which test it was (2026-11-06).

### D87. Sanitizer markers fail the check

Where: `script/verify.py` (script/verify.py MARKERS)

A sanitizer's reports, which fail its check whatever the tests say.

### D88. Print stderr on a failed command

Where: `script/verify.py` (script/verify.py run)

The error itself, which a CalledProcessError leaves out.

### D89. One git ls-tree for all hashes

Where: `script/verify.py` (script/verify.py tree)

One listing of every folder and file, rather than a git call per path.

### D90. Runner itself is in the cache key

Where: `script/verify.py` (script/verify.py digest)

This runner too: what it skips and counts decides what a pass means.

### D91. Name the SDK for xcrun

Where: `script/verify.py` (script/verify.py platform lookup)

The SDK named: the xcode-27 runner image of 2026-11-19 fails the lookup without one.

### D92. Skip the Test run started line

Where: `script/verify.py` (script/verify.py open tests)

"Test run started." opens the whole run, not a test.

### D93. Test filters anchored at start only

Where: `script/verify.py` (script/verify.py shard filters)

Anchored at the start only: the ID a filter is matched against runs on past the name, and no ID is a prefix of another, as each ends in its closing parenthesis.

### D94. A signal ending a run is a crash

Where: `script/verify.py` (script/verify.py result check)

A process a signal ended crashed, which no slow machine excuses, even once its tests have all passed (2026-10-28: under TSan, which waits a second at exit, a store a test left open closed after SQLCipher's exit teardown and crashed every run, taken for a pass).

### D95. A run counts only if tests ran

Where: `script/verify.py` (script/verify.py result check, tests_ran), `script/flake-gate.py` (suite_filter, suites_in, requested, unrun, round_verdict, gate, self_test), `.github/workflows/lint.yml` (Flake gate self-test)

A run counts only once its tests ran: a bundle that could not start reports no race and must never pass for it (2026-10-28: TSan bundles started without their runtime ran nothing and were taken for clean). Ran means a "Test run with N tests" line with N above zero, since a filter that matches nothing still prints one with 0, and `swift test` exits 0 then. The flake gate ran its changed suites with a filter that matched no test, so every round of every pull request passed without running one, until a round that should have failed passed on 2026-12-08 (`warning: No matching test cases were run`). A gate round now fails unless each suite it asked for reports passed, failed or skipped; a suite skipped by its own condition (`.enabled(if:)`, as the soak and live audio suites on CI) counts and is named in the log, and a suite whose tests were each skipped still reports passed, so neither reads as a run of nothing. One exception: when every suite the gate asks for skips itself here, as on CI for a pull request that changes only `MeetingSoakTests` or `LiveStreamsTests`, nothing can run there, so the gate does not fail; it stops after the first round and ends with `flake gate: ran nothing, every changed suite skips itself here (...)`, so its green check says it proved nothing. The gate asks only for names that `swift test list` shows as a suite, any part of an id between its module and its test, since a changed file can name a type inside a string (the code samples in `MainActorTimeLimitsTests`), and it fails if no name is left. Its filter puts each name between the id's separators, `(?:^|[./])(?:A|B)(?:/|$)`, which on this Mac ran a top level suite and a nested one (`SocketTests/CommandTests`) and not `MeetingsCommandTests` (2026-12-08). A suite with a display name reports under that name and so reads as unrun; no suite the gate runs has one, and the self-test writes the limit down. The self-test, run in the lint workflow, feeds the gate a run that matched nothing, a skipped suite, a listing and names found in a string, and runs the gate's rounds on canned listings and output, so the line that fails a round that ran nothing, the exit when no name is left and the stop when every suite skips itself each turn it red when taken out; its filter cases check the pattern's shape with Python's `re`, not Swift's matcher, which is why the old `\b` filter is caught by a check for the `\b` itself. The other filtered runs have their own guard: `script/e2e.sh` exits 3 when its filter matches nothing (`script/e2e-verdict.py`), the UI suite's shards here count only when each ran a test, and the speaker job in `models.yml` passes only once `SpeakerPassTests` reports passed (ADR 0016 D20).

### D97. Toolchain read from version.plist

Where: `script/verify.py` (script/verify.py toolchain)

The toolchain is the Xcode in use and its build, read from a file rather than by running the compiler, which costs seconds.

### D98. Model archive pinned by package-model.sh

Where: `Sources/AwaazParakeet/Download/ModelArchive.swift` (ModelArchive)

pinned by script/package-model.sh so the app knows exactly what to expect.

### D99. Model source overrides for test runs

Where: `Sources/AwaazParakeet/Download/ModelSource.swift` (ModelSource)

the pinned release URL, unless the environment (`AWAAZ_MODEL_URL`, for a test run) or the defaults (`modelSourceURL`) name another, such as a file:// archive made by script/package-model.sh.

### D100. No models with AWAAZ_NO_MODELS

Where: `Sources/AwaazParakeet/UnifiedRecognizer.swift` (UnifiedRecognizer.bundled)

(a build made with AWAAZ_NO_MODELS=1).

### D101. A failed test is read from its whole event

Where: `script/verify.py` (failures)

Swift Testing prints a test's display name as written, so a name holding a newline puts its event across lines: `Test "two` on one and `lines" failed after` on the next. The log is cut into events at each line that starts a test or suite event, and a quoted name may run over the event's lines; it is named with its newline written as `\n`, so the FAIL line stays one line.

### D102. The awaaz command ships in Contents/Helpers

Where: `script/build.sh` (script/build.sh COMMAND)

The `AwaazCommand` product is copied to `Contents/Helpers/awaaz`, stripped and signed with the hardened runtime as the relaunch helper is, under its own identifier (`<bundle id>.command`). It works out the socket from the bundle it sits in, so the copy inside Awaaz Dev.app talks only to Awaaz Dev. Contents/Helpers holds only `AwaazRelaunch` and `awaaz`, so the case-insensitive disk sees no clash; the app's own `Awaaz` binary is in Contents/MacOS.

### D103. Checksums guide staging and retries

Where: `script/fetch-models.sh` (holds, the cache copy, settle)

Before settlement, a file that has the right size but not the SHA-256 the manifest gives is fetched again. The unified model keeps its size-only check on an already settled copy. The pinned speaker model also checks hashes on an already settled copy (ADR 0016 D12). A copy from a local cache that fails its sums falls through to the download instead of stopping the build, and the download fetches again any file in the staging folder whose sum is wrong, not only one whose size is. Unified starts with clean staging only when the seed cache passes those checks, so a corrupt seed preserves verified staged files and the partial downloads needed to resume after an interruption. Before, a single flipped bit in the cache, or a damaged file left in the staging folder by an earlier run, failed every later run until someone deleted the folder by hand (found by the verifier of ADR 0016, 2026-12-02). Files with no sum in the manifest are judged by size, as before.

Once all staged files pass validation, settlement discards `.part` files absent from the current manifest before moving the model into place. Unified packaging copies the model directories recursively, so a partial download can otherwise ship after its file is copied from a verified seed cache or disappears from the upstream listing.

A partial that has reached the expected size is reused only if it passes validation. Otherwise the download starts at byte zero, since a resume at the end cannot recover bad bytes. If a shorter partial resumes but the completed file fails its checksum, the download retries from byte zero once.

### D104. Fingerprint paths come from the enumerator

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.fingerprint(of:)), `Tests/AwaazParakeetTests/ModelHomeTests.swift` (theFingerprintIsTheSameHoweverTheFolderIsSpelled)

Each file's path in the fingerprint is the one the directory enumerator gives, relative to the folder, never the folder's path cut off the front of the file's. `standardizedFileURL` keeps a trailing slash on a folder URL built from `Bundle.main.resourceURL` and none on one built from `URL.cachesDirectory`, so the bundle's lines read `vocab.json` and the settled copy's `/vocab.json`: they never matched, and every load cloned the models afresh. A fresh clone is a new file to CoreML, which compiles it again: every launch and every prewarm compiled both engines, 14 to 40 s for the live one and 17 to 71 s for the whole-take one, and each launch left about 35 MB more in the app's compile cache (2026-12-04). With the settled copy kept, only the first load of a new copy compiles; after it, a new process loaded the live engine in 0.4 to 1.1 s and the whole-take one in 0.4 to 0.9 s, both ready 1.9 s after launch.

### D105. A record of file identities decides when to hash

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.settle(_:into:whileWaiting:locking:), ModelHome.Record, removeLeftovers), `Tests/AwaazParakeetTests/ModelHomeTests.swift` (aCopyAnEarlierBuildSettledIsKeptAndItsMarkerRemoved, anOrdinaryLaunchReadsNoModelBytes, aSameSizeWriteInPlaceIsCaught, aFileReplacedWithTheSameSizeAndTimeIsCaught)

Beside the settled copy, `<model>.record` keeps the identities of the bundle's files and of the settled copy's (relative path, size, file number, modification time) and the full fingerprint (D34) they share. A write in place keeps a file's number and changes its modification time, and a file replaced by another of the same size can carry the old modification time but never the old number, so the identity holds both. When both sets of identities still match, the copy is kept without reading a model byte. When a bundled file's identity changed, as on the first launch after an update, the bundle is fingerprinted and compared with the recorded one. With no record, as after updating from a build that kept only a marker, the bundle and the settled copy are both fingerprinted once. On the real models (16 files, 590 MB), one settle per new process, three rounds each (2026-12-04): an ordinary launch took 10 to 12 ms; the first launch after an update, with the bundle a new clone of the same bytes, 144 to 158 ms; the first launch after a marker-only build 275 to 302 ms, and the launch after it 12 ms; a first settle, which also clones the models, 141 to 152 ms. Earlier builds kept a `<model>.fingerprint` marker instead, in several formats, and a marker that did not match made the first launch after an update clone the models again and compile them for 60 to 77 s; settling deletes those markers. A record that cannot be written costs one more fingerprint at the next launch, never the settled copy.

### D106. The settled folder takes the shipped folder's name on disk

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.home(for:in:), suffix(of:for:)), `Tests/AwaazParakeetTests/ModelHomeTests.swift` (aBundleURLInAnotherCaseSettlesUnderTheShippedName, aCopyAnEarlierBuildSettledInAnotherCaseIsKept)

The settled copy is named after the bundled folder's name as the volume stores it, never as the URL spells it. On a case-insensitive volume a URL in another case still finds the bundled folder, and a home named after that URL was a second spelling. The retired-model sweep (D31) and the cleanup of leftovers (D33) count an entry as a model's when the model's own spelling of the entry's name resolves to that same item on the volume, never by comparing spellings: a copy an earlier build stored as `MODEL` stays the shipped `model`'s on a case-insensitive volume instead of being removed, cloned and compiled again, and on a case-sensitive volume it is another model.

### D107. Each piece is hashed in 1 MB reads, each drained

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.digest(of:piece:))

A piece is read into its digest 1 MB at a time, each read in its own autorelease pool. `FileHandle` returns its reads autoreleased, and the threads `concurrentPerform` hashes pieces on did not drain them until the whole fingerprint was done, so the first launch after an update held all of the models' bytes at once: a peak footprint of 551 to 584 MB, and 589 to 680 MB when the settled copy was hashed too, against 3 MB for an ordinary launch. Draining each whole 16 MB piece still peaked at 183 MB, a piece per core. With 1 MB reads the peak is 25 to 28 MB at the same speed (2026-12-04; D105 has the times).

### D108. A volume that cannot lock settles without the lock

Where: `Sources/AwaazParakeet/ModelHome.swift` (ModelHome.lock(beside:whileWaiting:locking:)), `Tests/AwaazParakeetTests/ModelHomeTests.swift` (aVolumeThatCannotLockStillSettles, anotherLockErrorLoadsInPlace)

When `flock` answers ENOTSUP or EOPNOTSUPP, as a network volume holding the home folder can, the settle goes on without taking turns (D28), and the log says so once per process. Giving up instead loaded the bundled models in place on every launch, and CoreML compiled them again each time, about 60 s. Any other error, ENOLCK from a network volume whose lock service is down among them, still loads the bundled models in place for that launch. Without the lock, two processes settling the same models at once can still remove each other's staging folder, as before D28, and the later one can replace the copy the earlier one just published while it loads it; neither ever reads a half-written copy, since publishing is a rename, and the dictation models' load retry settles again. Two different builds settling into one cache at the same moment can also leave a record that names one build's bundle beside the other's copy, so the next launch keeps the wrong models until an update changes a bundled file; that needs a volume without locks, two builds at once and a gap of microseconds, and is accepted.

### D109. A hung test process is sampled before it is stopped

Where: `script/verify.py` (Bundles.run, stacks)

When a test bundle runs past its time limit, `verify.py` samples every thread of it and of the processes it started for 3 s, into `<bundle>.stacks.txt` beside its log, and only then stops it. CI uploads the logs folder on a failure, so a hang there names the waits it was stuck in, not only the tests that had not ended. On 2026-12-07 the first CI run of the public repo hung in AwaazTests with over a thousand tests open at once, and the log alone could not say what they waited on. The test helper `swift test` uses is signed to allow being sampled, so this needs no extra rights.

### D110. A pinned action keeps its version as a trailing comment

Where: `Tests/AwaazTests/CommentRule.swift` (CommentRule.allowed), `.github/workflows/`

A workflow step that pins an action to a commit names its release in a trailing comment, as `uses: actions/checkout@<sha> # v4.4.0`. Dependabot reads that comment to know which release the commit is and rewrites it when it bumps the pin, so it is a tool directive, and the comment rule admits a trailing `# v` and a version on a workflow line. Without it, pinning the actions on 2026-12-07 failed the comment rule on every CI run.

### D111. The quick check compiles the app, not the tests

Where: `script/check.sh`

Measured on 2026-12-07 on a 10-core Mac under `nice -n 10`: a cold `swift build --build-tests` took 253 to 350 s and 690 to 740 s of CPU, a cold build of the non-test targets took 36 s and 163 s of CPU, and once built an edit costs 2 to 10 s (a string in one view 4.5 s, a new member on `Brand` 9.7 s, on `Settings` in AwaazCore 10.5 s, against 31 s with the tests). The tests are most of the work: they compile a second, testable copy of the app module and the snapshot and inspection packages. So the check builds the app and its helpers, and `--tests` adds the test targets; a compile error in a test is left to `script/verify.py` and CI. It builds in the worktree's own folder, `AWAAZ_SCRATCH_PATH` resolved and checked as for E2E (0013 D337, D338), `.build` when unset, because a build folder does not carry to another checkout: the build records name every source and output by absolute path, so a clone of another worktree's folder recompiles everything (stopped at step 1092 of 1267), and restoring file times (D77) cannot help since the compile commands themselves differ. Swift Build's compilation cache (`EnableSwiftCachingByDefault`, `CompilationCachingCASPath`) did not help either: without prefix mapping, which `swift build` cannot turn on yet, a second checkout at another path rebuilt at full cost and still added 0.5 GB to the shared cache. `--experimental-prepare-for-indexing` produced the same object files as a normal build. The default is `.build`, not verify's `.build-verify` (D83): the check compiles without testable imports, so sharing verify's folder would not reuse its work, and a worktree that runs both builds twice, as it already does for `script/build.sh` and verify. Each check takes /private/tmp/awaaz-heavy.lock and says when it waits on it, so checks take turns with each other and with any other build wrapped in the same lock, instead of sharing the cores; `script/verify.py` and `script/e2e.sh` do not take it. It refuses to start under 6 GB free on the checkout's volume, and when the free space cannot be read.

Since D123 agents do not run it: it is the maintainer's quick check at a terminal, and CI compiles every pull request that changes what a test reads (D115).

### D112. A failure prints every issue, up to 400 lines

Where: `script/verify.py` (script/verify.py failure report)

A failed run prints each compiler error with its source and caret lines, and every issue each failed test recorded with its detail lines, so the CI log alone says what broke (2026-12-07: run 47857572655 printed the last 4000 characters of the build, which a single 4000 character compile command filled, and never showed its one compiler error; run 47871761019 failed 4 tests and printed only the first line of the first). It shows at most 40 lines a failure and 400 in all, and names the cut and the full log: past that a log is too long to read in the console, and CI uploads the verify-logs folder, which now holds the build log too. The folder is emptied before each run that builds, so it never carries the logs of an earlier run.

### D113. Ad hoc signing for builds without an identity

Where: `script/build.sh` (signing), `.github/workflows/e2e.yml` (AWAAZ_SIGN_IDENTITY)

`AWAAZ_SIGN_IDENTITY=-` signs ad hoc instead of looking up an Apple Development identity, so the GitHub runner, which has no certificate and gets no secrets, can build the E2E app. Only the e2e flavor accepts it: a dev or prod build, and so `script/release.sh`, refuses ad hoc signing before building anything, since a dev or prod app signed ad hoc would lose its privacy grants with each build and could not be notarized. The keychain build refuses it too, as its profile needs the team.

### D114. Work under the heavy lock stops itself, and lets the lock go last

Where: `script/bounded.py` (run, stop, Processes, listing, drain, main), `script/check.sh`, `script/verify.py` (verify)

The build `script/check.sh` runs under /private/tmp/awaaz-heavy.lock, and each `swift build --build-tests` of `script/verify.py`, runs through `script/bounded.py`, which stops the command and every process it started once it runs past `AWAAZ_HEAVY_TIMEOUT` seconds, 900 when unset, and exits 124. The lock is shared by every worktree: on 2026-12-07 one hung test held it for 11 minutes with five agents queued behind it, and a bound kept only by each caller's own `timeout` holds only while every caller remembers it. bounded.py takes the lock itself (`--lock`) and lets it go only by exiting, once nothing of the command runs on: lockf(1) let the lock go on a TERM while the build it started ran on. The command runs in a session of its own so it can be stopped whole, a hung compiler included, and an interrupt to the script is passed on to it. The handlers for INT, TERM, HUP and QUIT are set up before the command starts; without one, a QUIT (Control-backslash) ended bounded.py at once and let the lock go while the command ran. A signal that comes before that keeps the command from starting, one that comes while it starts is held until it exists and then stops it the usual way, and one that comes during a stop is held until that stop has finished, which then exits as the first signal asked. With the handlers set up after the start, a TERM in between killed bounded.py at once, so the lock went and the command ran on, never stopped; and a second Control-C, or a TERM during the stop after a timeout, ran a second stop that listed the processes from a root already gone, found nothing and exited, so the lock went with a descendant that ignores TERM still running. Stopping rests on one assumption, written down because two rounds of fixes before it failed on a weaker one, that the command's processes can be found by parent and by group: a process stays in its parent's session unless it calls setsid, which starts a session only its own descendants can join, and a group lies in one session. The command starts in a session and group of its own, so every process in a session or group of the command's processes is the command's, whatever group it moved to and whether or not its parent still runs. `Processes` is the one owner of which processes are the command's: at every look it lists every process with `ps`, asks each for its session with `os.getsid` (macOS `pgrep` has no `-s`, and the kernel's list by session, KERN_PROC_SESSION, is declared but answers ENOENT), and takes every process in one of the command's sessions or groups, every process those started, found by parent, for one that called setsid, and every process found before that still runs, so one found once is never dropped. A list by parent and group missed a leftover in a group of its own, which is how `swift build` starts its compilers (swift-tools-support-core and llbuild spawn each with POSIX_SPAWN_SETPGROUP), a process named when the command ended whose starter ended before the stop looked, and a process started just as the one look after the command ended was made. Listing again at every look, during the grace too, is also what finds a process started during the 5 s, a helper whose starter then ended, and an orphan a double fork left in the group, which a list made once, before the TERM, missed. Each process gets a TERM when it is first found, and after 5 s each one still running gets a KILL the same way. A process in one of the command's sessions or groups gets it with its whole group, so a chain of processes that each start the next and end cannot slip between a look and its signal; one found only by parent, after it called setsid, gets it alone, and its group gets one with the next new process a look finds in it. A process counts as running when the listing shows it, and `alive` is asked only about one found before that the listing no longer shows, so a look costs one `ps` however many processes the command has (24 ms with 100, where asking each took 212 ms). All have ended only once two looks in a row find none: the second finds a process started just before the last one found ended. A session or group is asked for until two looks in a row find nothing in it, so the second of those looks still lists, and an id the system later gives to another process is never signalled. A look that fails, a `ps` that cannot start, does not answer within 10 s, or a process that cannot be asked, counts every process it knows as running and keeps looking, so a failure can hold the lock but never let it go early. A program name that is not UTF-8, as when macOS cuts a name short in the middle of a character, is read with stand-ins: read strictly, one such process anywhere failed every look, so every run waited 65 s and exited 125. After the KILL, stopping waits for every process to end. A KILL cannot be caught, but a loaded machine can take a while to end a process: a stop that gave up 5 s after the KILL could return as if the command had ended while it still ran, and let the lock go early. That, and the TERM before the handlers, are the two ways the lock test can fail as it did in the flake gate on 2026-12-08, and that failure's log, which says only that the command was still running, cannot tell them apart. The wait after a KILL still ends after 60 s: only a process the kernel holds, as in a wait on a stuck disk, outlives a KILL that long, it uses no processor, and holding the lock for it would hold every worktree's build until a restart. bounded.py then names each process still running, or the error that kept it from looking, on stderr, says the command could not be stopped, on a signal as after the bound, exits 125, never 124, the command's status or 128 and the signal, and lets the lock go. When the command ends on its own, bounded.py runs the same stop, with the same TERM, grace, KILL and wait, and names on stderr each process it found and the program it runs, so a build that leaves something behind shows in the log; it keeps the command's status unless something outlives the KILL. On a run that leaves nothing, the stop lists the processes twice, about 40 ms with 650 running. Reading what is left of the output after a stop waits 2 s at most and then closes the pipes: a review on 2026-12-07 saw a 1 s bound return after 4 s, held by a descendant in a new session that kept the pipe open. bounded.py looks for the command's processes only when the command ends, runs past its bound or is signalled, never while it runs. So a daemon that detaches at any point during the run (it forks, calls setsid, forks again, and the middle process exits) has neither a parent nor a session among the command's processes by the first look, is never found, and runs on after the lock goes. Nothing run under the lock does that today, as far as was checked: bounded.py runs only `swift build`, from check.sh and from verify.py (which runs the test bundles itself, outside it, and never runs `swift test`), and in the Xcode toolchain's binaries (Swift 6.4), swift-build, swift-package, swift-driver, swift-plugin-server, ld and llbuild import neither setsid nor daemon, while swift-frontend and clang import setsid for LLVM's call that starts a detached process on request, whose message, "Could not detach process, ::setsid failed", both carry. That was read with nm and strings, not seen in a traced build. Out of reach: a KILL to bounded.py itself, which lets the lock go at once; a process that calls setsid and whose parent ends before any look finds it, as the daemon above; a process that ends before a look can ask for its session, about 20 ms after `ps` lists it, in a group no look has seen, so a chain that starts its next process and ends faster than that, in a group of its own, slips by (one of 1 ms steps did, run by hand); and a process that ended and whose pid went to a new one between two looks 0.1 s apart, which macOS does only after giving out every other pid up to 99999. verify.py's test bundles keep their own bounds (D86), and verify.py says a process of the build could not be stopped when bounded.py exits 125. `VerifyScriptTests` fails when a script takes the lock without `bounded.py --lock`, or with lockf, comments not counting, and when the lock goes while any process of the command still runs, in each way above. The tests force the order of events through `listing` and `alive`, the two places bounded.py asks the system about processes, and through files the processes write: a test replaces `listing` to hold a look until a process has started or ended, or to hand a look a list made before one started (with `os.getsid` reading a process that ended as in no session, so nothing else keeps the session asked for), or to leave the command out of every list, so that every look asks `alive` about it, replaces `alive` to show a killed process for longer, to send a second signal from inside a stop, or to fail, puts a `ps` that hangs, or none, on PATH, and shortens the grace and the wait after the KILL; the tests on the timeout path still wait out a 1 s bound, and one waits out the real 5 s grace. A test that gives the wait after the KILL only 0.3 s and needs `alive` asked leaves the command out of every list: the first look after the KILL lists from before it, so it never asks `alive`, a look took up to 0.18 s on CI, and under the flake gate's load the wait sometimes ended before a second look (2026-12-09). A test that needs a leftover's child named starts that child in a group of its own: in the command's group, the TERM to that group ended it before any look listed it, so it was stopped but never named.

Since D123 agents run no build, so on the maintainer's Mac the lock is taken only by runs the maintainer starts.

### D115. CI skips changes no Swift test reads

Where: `.github/workflows/ci.yml` (paths-ignore)

CI runs on every change except Markdown, `docs/`, `LICENSE`, `assets/`, `.greptile/` and `.gitignore`. The ignore list stays that short because `AwaazTests` reads far more than Swift: the comment rule scans `Sources`, `Tests` (the Meet emulator's JavaScript included), `script`, `.github` and `.claude`, so a change to a workflow, a script or the emulator can fail CI and must run it. Images, the review bot's settings and the ignore file are read by no test (2026-12-07: of the 38 pull requests opened since 2026-12-05, one, #43, changed only such paths; on that day 64 `xcode-27` jobs were cancelled unstarted after a median 15 minutes queued, as GitHub's hosted Mac pool ran short).

### D116. The strict lint skips the copied FluidAudio code

Where: `.github/workflows/ci.yml` (Lint)

CI runs `swift-format lint --strict` on every Swift file in `Sources` and `Tests` except those under a `FluidAudio` folder, in the Mac job right after the format check, with the same Xcode, so CI and a Mac agree on the swift-format version (the Linux lint job has no `xcrun`). The copied FluidAudio code keeps upstream's style so that moving to a newer FluidAudio stays a diff against upstream (ADR 0016 D1): on 2026-12-08 75 of the 103 strict errors on main were in those 16 files, among them upstream's math names (`Fa`, `Fb`, `G`, `INF`) and 55 `baseAddress!`.

### D117. Force unwraps stay allowed

Where: `.swift-format` (NeverForceUnwrap), `.github/workflows/ci.yml` (Lint)

`NeverForceUnwrap` is off. On 2026-12-08 the 25 force unwraps and casts outside the copied code could not fail: UUID and URL literals, an index of a case in its own `allCases`, keys read from the same dictionary, a first element of a list known to be non-empty, and casts to Core Foundation types, which Swift cannot check with `as?`. A `guard` with `fatalError` is the same crash in more code.

### D118. A tripwire stops an agent quitting the person's Awaaz

Where: `script/agent-guard.py` (trips), `.claude/settings.json` (PreToolUse hook)

Before every Bash call a Claude agent makes, the hook denies the command when its raw text holds a kill word (pkill, killall, kill, an osascript quit, launchctl stop, kill or bootout) and the word Awaaz, in any case, anywhere. It stops an agent quitting the app the person is dictating with by accident. It is a tripwire, not a security boundary: a command the agent writes into a script file and then runs is out of its reach, and other agents (Codex) get no hook. Nothing is parsed: a shell parser that let harmless text through kept opening ways to hide a command (here-documents, substitutions inside quotes, review 2026-12-08), and plain text catches every form the same. The price is a false positive when text only mentions killing Awaaz, such as a commit message, and the denial says to pass such text from a file (`git commit -F`). Running `script/release.sh`, `script/run.sh` or `script/dev-sync.sh` is not the hook's job; those scripts refuse without a terminal themselves (D119). `--self-test` runs in the lint workflow.

### D119. Scripts that touch the person's apps run only at a terminal

Where: `script/person-only.sh` (person_only), `script/release.sh` (confirm step), `script/run.sh`, `script/dev-sync.sh`

`script/release.sh` quits Awaaz and replaces /Applications/Awaaz.app. `script/run.sh` quits Awaaz Dev and opens the new build. `script/dev-sync.sh` copies the dictionary into Awaaz Dev and restarts it. Each checks first, before any action, that stdin is a terminal, and otherwise stops with a line naming what it would have done and that it is for a person at a terminal. An agent, Claude or Codex, has no terminal, so it is stopped with nothing done: an agent running dev-sync copies nothing. The person runs run.sh and dev-sync.sh as before. Release also asks the person to type yes, because replacing the installed app is rare and hard to undo. `script/agent-guard.py --self-test` runs copies of the three with every command they call faked and their paths in a temp folder. Without a terminal each must refuse with nothing run. With one (through `script`), run.sh and dev-sync.sh must run every step.

### D121. Address Sanitizer runs in CI too, and an install reads its result

Where: `.github/workflows/sanitizers.yml` (sanitizers.yml address job, sanitizers.yml concurrency), `script/github-checks.py` (verdict), `script/verify.py` (first_report, crash_frames, crash_report, sanitizer_report, annotation), `script/tests/fixtures/asan-main-actor.log`, `script/tests/fixtures/asan-pool-thread.log`, `script/tests/fixtures/asan-pool-thread.ips`

The nightly workflow ran Thread Sanitizer only, so Address Sanitizer first saw main in script/release.sh on the owner's Mac. On 2026-12-08 that local run was the first to fail on a test merged that morning (ADR 0013 D397), stopping a release mid-way. The address job is the thread job with its own build folder, cache key and logs, on GitHub-hosted `xcode-27` runners (runner group "GitHub Actions"), which cost nothing while the repo is public. It runs each night and by hand (`gh workflow run sanitizers.yml --ref main`), not on PRs (D5). One run per branch at a time: a newer run on the same branch cancels the older one, so a hand run before a release never waits behind a nightly. A dispatch names a branch, not a commit, so a run is matched by its `headSha`. How an install uses the result is in D139.

A sanitizer failure printed only the report's first line, so a job log said a memory error happened but not where or in which test. Address Sanitizer stops the process at its first error, which leaves the test it was in started and never ended. So under the FAIL line verify.py now prints what the sanitizer found, the line saying what was accessed, the first 10 frames of that access's stack with file and line, and the tests that were running at the report; and on GitHub it prints an `::error title=AddressSanitizer::` line (ThreadSanitizer for the thread job), so the run's summary tells a memory error apart from a failed test. On macOS the sanitizer can only walk a stack whose bounds it knows, and it never learns them for Swift concurrency's pool threads, where most of the app's async code runs: their reports say `thread T-1` and `<empty stack>`, and `ASAN_OPTIONS` cannot change that, since the slow unwinder that needs no bounds is not built for macOS. The process's crash report, which macOS writes when the sanitizer aborts (the hosted runner wrote one for each abort in run 48216803577), has the faulting thread's frames with file and line, so verify.py waits up to 30 s for the one with the test process's id, copies it beside the log as `<target>.crash.ips` (the job uploads that folder on failure), and prints its frames past the sanitizer's runtime. The self-test checks the report against real output captured on the hosted runner in run 48216803577 from a 6-line Swift use-after-free built with `--sanitize=address`, read once on the main actor, where the sanitizer prints the stack itself, and once on a pool thread, where only the crash report has it; taking out the crash report's frames or the annotation's frame turns it red.

### D122. CI checks the pinned model is published

Where: `script/check-model-pin.sh` (script/check-model-pin.sh), `.github/workflows/model-pin.yml` (model-pin.yml check job)

The release named in PinnedModel.swift must serve an asset of the pinned size and SHA-256, read from the GitHub API's asset digest, and its URL must download without signing in, as the app downloads it. On 2026-10-29 a pin was committed whose archive was never uploaded, and every build that downloads its model got a 404 until 2026-12-07, with every test passing. CI runs the check on every push to main, on a pull request that changes the pin or the check, and weekly in case the release is deleted; the push keeps it running after GitHub turns off the weekly run in a repo with 60 days of no activity.

### D123. Builds and tests run on GitHub CI, not the maintainer's Mac

Where: `script/can-verify.sh` (script/can-verify.sh), `AGENTS.md`

An agent never runs anything that invokes `swift`, `swiftc` or `xcodebuild` on the maintainer's Mac, directly or through a script, and AGENTS.md and the session start line (D56) say so on every machine. AGENTS.md said to build with `swift build` and test with `swift test`, and on a Mac that could build, the session start line named `script/verify.py tests` and `script/e2e.sh` as checks that ran there, so agents built and tested on the maintainer's Mac, the one the person dictates on, taking its cores, its disk and the heavy lock every worktree shares (D114: on 2026-12-07 five agents queued 11 minutes behind one hung test). The rule names what a command does rather than listing commands, so it also covers the scripts that build on the way, such as `script/check.sh`, `script/dictionary-replay.py` and `script/sheet/build.sh`.

The repo is public, so the hosted `xcode-27` runners cost nothing (D1). A pull request runs Lint on every change; CI's format check, strict lint, `script/verify.py tests` (AwaazUITests included since ADR 0013 D8) and flake gate unless the change is only Markdown, `docs/`, `LICENSE`, `assets/`, `.greptile/` or `.gitignore` (D115); and E2E when the app or its tests change (ADR 0013 D346). A push to a branch with no pull request starts nothing. `gh workflow run CI --ref <branch>` and `gh workflow run E2E --ref <branch>` run them on a pushed branch, and a CI run started that way skips the flake gate unless it is given `-f gate_base=<sha>` (ADR 0013 D393).

A pull request's CI does not run every check. These run only when the maintainer runs them at a terminal, or asks an agent at that moment to run one for him. `script/release.sh` is the one local build of the app: it refuses without a terminal (D119), and runs every test suite and both sanitizers before a release (D5, D74); it draws AwaazUITests' screenshots there without comparing them (ADR 0013 D426). `script/e2e.sh` is the only run of the six E2E tests that skip on the runner (ADR 0013 D345, D347) and of the comparison of E2E screenshots with their references (ADR 0013 D344), since release.sh runs no E2E. `script/dictionary-replay.py` (D61), `script/motion-strip.sh` (it builds `script/sheet`), `script/probe-system-audio.sh` (ADR 0013 D403) and `script/profile-probe.sh` need the maintainer's own data, grants or display. So do the opt-in `swift test` runs of ADR 0013 D252, D298 and D300 and ADR 0016 D13, whose records still say how to run them. `script/check.sh` (D111) and the heavy lock (D114) are no longer agent tools.

The UI snapshot references are recorded on the runner, never on a Mac: an agent records them for its own pull request with CI's record-snapshots job, looks at the review sheets it writes, and commits them, and CI compares them (ADR 0013 D8, D425, D426). `script/snapshot-review.sh` runs in that workflow.

Until D128 nothing in the repo stopped an agent running a build: AGENTS.md and the session start line were text, and the repo's Bash hook (D118) looked only for kill words. D128 enforces the rule in code.

### D124. A failed flake gate round says how the test process ended

Where: `script/flake-gate.py` (gate, failed_round, Rounds, keep_round_logs, targets_of, NOTICED, LOGS, whole, crash_self_test, write_report, whole_logs_self_test, runner_self_test), `script/verify.py` (ended, ending, crash_signal, NO_TESTS, CRASH_SIGNALS, SUMMARY, what_failed, crash_lines, verify), `.github/workflows/ci.yml` (flake-gate Logs step)

On #113 (run 48247223354, 2026-12-09) round 2 of 10 printed `round 2: FAILED` and then the last 40 lines of its output: all 69 tests passed, `Test run with 69 tests in 5 suites passed`, and SwiftPM's `Note: Some test targets reported failures: - AwaazTests (Swift Testing)`. It showed no issue, no exit status and no signal, and the gate's last line called the round flaky. The rounds ran `swift test`, which exits 1 when the test process it starts exits with anything but 0 or 69, Swift Testing's code for a filter that matched no test, which it does not count as a failure; it names a signal only in a line of its own stderr, `exited with unexpected signal code N`, and names SIGINT, SIGKILL and SIGTERM not at all (SwiftPM's `SwiftTestCommand`, read by a reviewer). The gate merged that stderr into the output, where SwiftPM's buffered printing of the test output could put the line far above the 40 lines it showed, and it never printed the exit code. The test process most likely died at teardown, after the summary; that is not confirmed, and it did not happen again.

Each round now runs the test bundle of every target that holds a suite asked for (the module part of the suite's id in `swift test list`) straight from the build, through verify.py's `Bundles`, as verify.py runs every bundle (in its environment, so at its width, ADR 0013 D395), so the gate gets the test process's own exit status, negative for a signal, and its pid. The filter goes to the testing helper as `swift test` handed it on, as the UI shards' filters do. A bundle that exits 69 counts as 0, as it did under `swift test`, so D95 says what is missing, `no test ran: the filter matched none` or `no result for X`: a filter the helper matched differently fails its round that way, and never passes it.

A failed round prints, before its issues or the end of its output as before: how each bundle ended when that is not how a failed run ends (`ending`), as `every test passed but the test process exited with status 3` or `with signal 6 (SIGABRT)`, `the test process exited with signal 11 (SIGSEGV) before its run ended, running aTest()`, or `the test process exited with signal 6 (SIGABRT) after its tests failed`, and after a SIGKILL, which the system sends when memory runs short, `; something killed it, possibly the system under memory pressure`; every line anywhere in the output that names an error, a fatal error, a signal or a crash, up to 20; and for a bundle a crash signal ended (SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE or SIGSYS, the ones macOS writes a crash report for), the report of that process, found by its pid and waited for up to 30 s, with the first 10 frames of its crashed thread (`crash_frames`, D121). A report is never taken by its time alone: on a Mac another app's crash in the same round, or a report written after its round ended, would be named under the wrong round. After any other signal, SIGKILL, SIGTERM, SIGPIPE, SIGHUP or SIGALRM among them, nothing is waited for, since none writes a report. Every round's log and report stay in `.build-verify/flake-gate-logs`, which the job uploads as `flake-gate-logs` when it fails.

verify.py's FAIL line says the same through `what_failed`: the failed tests first, `tests failed: a()`, then how any run ended that did not end as a failed run does, named by its log when the target ran in shards, so a shard that passed and exited badly never hides another shard's failed test; with no failed test, how each run ended, as `no test matched the filter (status 69)`. `tests failed: none named` is left only for a run whose summary says a test failed and that names none. For each run a crash signal ended, verify.py copies that process's crash report beside its log as `<log>.crash.ips` and prints its frames, as it already did for a sanitizer report with no stack (D121). A round of every target, which a change to a shared test file asks for (ADR 0013 D393), runs through verify.py, which clears its log folder at each run, so the gate copies that folder into `flake-gate-logs/round-N` after each round.

Such a round still fails the gate, as D94 has it for verify.py: a test process that a signal ended, or that exited non-zero after every test passed, has a bug in it, at teardown or in code a test ran, which no slow machine excuses, and the gate cannot tell a harmless one from one that leaves state half written. It fails as what it is. A round in which a test failed ends under `a test that fails under load is flaky`, with how its process ended in the round's lines; a round whose process exited badly ends under `the test process did not exit cleanly, which is a bug to fix, not a flaky test`, and a round with both under both lines; a round a SIGKILL ended ends under `something killed the test process (SIGKILL), possibly the system under memory pressure, not a test`, since the gate cannot tell the system's kill from one sent on purpose. The last line of a round of every target says that each FAIL line tells a failed test from a process that did not exit cleanly. The gate's own output is line buffered, so each round's lines reach the log when the round ends, not all at the end of the job as on #113.

The self-test feeds the gate canned rounds. These cases failed on the code before them and pass now: every test passed and the process exited 1; a signal line 60 lines above the end of the output; a bundle that exited 69 with no output, which must read as D95's `no test ran: the filter matched none` and not as status 69; a failed test with SIGABRT after it, which must end under both last lines; a SIGKILL after every test passed, which must end under the killed line and never under the bug or flaky lines; SIGPIPE and SIGKILL rounds, which must not look for a crash report, against a SIGABRT round, which must, once per round; three SIGABRT rounds run through `Rounds` on a stand-in for `Bundles`, each writing its own process's report, the real one D121's self-test reads, the first only after its round has returned, and another process's report in the same round, which must each be named under their own round and never the other process's; and a round of every target, whose verify.py logs must be copied into its own folder. Two targets, one exiting 69, must each run as itself and leave D95's `no result for` the other's suite; that case passed on the code before it, which already ran each target as itself, and fails when every target runs as the first. An ordinary failing test must print exactly what it did before, and passed before and after. The runner itself runs with a Python child in place of the testing helper, which must be started as the target's bundle with the filter, see the width, come back as status 3 when it exits 3 after printing and as signal 15 when it sends itself SIGTERM, and leave its pid with the runner. verify.py's self-test checks `ending`, `crash_signal` and `what_failed`, sharded runs among them. Taking out any of those pieces turns one red, except two lines that need a real build to run: `whole`'s call to `keep_round_logs` and `verify`'s call to `what_failed`.

### D125. The lint checks the source-scan registries before CI

Where: `script/registries.py` (REGISTRIES, registries_declared, check, compare, Lexer, statements, loop_keyword, Literal, read_constant, self_test), `script/lint-repo.py` (check_registries, Repo.from_commit), `.github/workflows/lint.yml` (Registries self-test step), `AGENTS.md`

Twenty-three tests in Tests/AwaazTests are registries: a Swift dictionary literal in the test file lists, by file, the calls a rule allows (sleeps in loops, `MainActor.assumeIsolated`, unchecked `Sendable`, values logged as public, real-time waits, blocking calls and the rest), and the test scans Sources and Tests and fails when what it finds differs from what is listed. They read only source files, yet on 2026-12-09 three pushes went red on CI's Mac job, about 10 minutes after the push, on a registry that was not updated (two of those runs also had other failures): a second sleep in a loop in MeetingCoordinator.swift (run 48402437746), a false positive in the same scan on `func startHold(for bundleID:)` in CallWatcher.swift (runs 48403362262 and 48405001682), and a second `MainActor.assumeIsolated` in PanelProbe.swift (run 48436038527). Builds and tests never run on the maintainer's Mac (D123), so nobody could run those tests before pushing, while `script/lint-repo.py`, which builds nothing, runs in seconds on any machine and in the Lint job, which ends about 20 s after a push to a pull request.

The lint now runs the registries too, as its `registry` rule, with one source of truth: `script/registries.py` reads each registry from its Swift test file, never a copy, so a reviewer edits one dictionary and both checks follow it. It parses the literal's string keys, `(count, why)` and `.init([texts], why)` values, string concatenation and `Array(repeating:count:)`, and says so when it cannot read one. The scans are ported line for line from the Swift tests and the helpers they share: CommentLexer's code view (comments, strings, regex literals and backticks blanked, interpolations kept), SourceScan's statement split and brace headers, and each test's own scan. Swift's `SourceScan.regex` uses simple word bounds, which Python's `\b` matches; a `Regex(...)` or regex literal without that option uses Unicode default word bounds, which find no bound inside `a.b`, `a:b` or `1,2`, and the port emulates them with a lookaround. A new registry fails the lint until the script scans it: a `static let` in a Tests/AwaazTests file whose declared type is `[String: SourceScan.Review]` or `[String: (count: Int, why: String)]`, spelled with brackets or as `Dictionary<String, ...>`, or a typealias of one declared in any of those files, bare or qualified (`IdleFreeTests.Reviewed`), or a `Set<String>` or `[String]` whose literal lists a `.swift` path under a directory (`Awaaz/A.swift`); a bare file name such as CommentRule's `"Package.swift"` is not a registry entry. The problem points at the line that declares it. A constant whose type is inferred or spelled any other way is not caught. The six word and name sets in those files list no `.swift` path, so they pass. Where Swift would not compile or would trap, the lint names the line instead: a key listed twice in one registry (a dictionary literal with a duplicate key traps at run time), a registry declared twice in one file, a value in the other registry form, and a registry the script scans that its file no longer declares.

A problem reads as `path:line: registry: ...` and points at the source file for a call nobody reviewed and at the registry entry for one that is gone, and names the registry and how to fix it. `script/lint-repo.py --commit REV` checks the files of a commit's tree and nothing else: a file the commit lacks is absent, never read from the working tree. A pre-push hook can lint the commit it pushes even when the working tree holds changes that are not in it, but only when that commit is the worktree's HEAD, since the lint code that runs is the working tree's. On a pull request the Lint job checks GitHub's merge of the pull request into main, not its head. Measured on the maintainer's Mac on 2026-12-09, the whole lint took 5 to 9 s and the registry rule 1.3 to 3.6 s of it, varying with the machine's load.

Until 2026-12-24 the Swift tests ran the same scans on CI's Mac job, and a third test ran both and compared them. That checked each registry three times for one answer: one pass of the Swift scans took 66 s of regex matching on a runner (run 48488775648), against 5.3 s for the script, and it held the thread pool that other tests wait on (ADR 0013 D421). In the 30 days before, the comparison failed only in the run made to prove it could. The lint is now the only check of the registries, and the literals stay in their Swift files, where the pointers and the reasons already are. A test file that holds nothing but these literals has no test in it, so the flake gate (ADR 0013 D393) would take it for a shared helper and run every target; `lint_list` in `script/flake-gate.py` leaves it out, since no test reads it. The self-test (`script/registries.py --self-test`, run by the lint job) holds every sample the Swift tests had, and the registry read and the good, bad, stale and unscanned cases.

It covers only the registries, the rules whose expected findings are listed in source. The zero-tolerance rules in the same suites (a rule whose only allowed count is none, such as CommentRuleTests' comments or ChildProcessTests' `Process()`) are not ported, and stay Swift tests.

### D127. A test a doc names is the id a filter matches

Where: `script/lint-repo.py` (TestIds, TEST_ID, check_doc_refs, span_problems)

doc-refs used to accept a test citation when each part was any word in Tests/ or a test file's name, so `MeetingLiveSnapshots/` passed although no `--filter` matches a file name, and a test moved to another suite still passed. A test a doc names is now checked as the id a filter matches: each suite part must be a type declared in a file under Tests/, a named test must be a function in a file that declares that suite, and a lone test target name such as `AwaazUITests` is allowed. The check came from the verification skill of #89, which cited suites by file name in five places that lint did not catch; the skill was closed, the check kept.

### D128. The repo refuses builds and tests off CI in code

Where: `script/ci_only.py` (gate, denied, heavy, small_test, package_root, self_test), `.claude/settings.json` (PreToolUse hook), `script/verify.py` (main, --from-release), `script/flake-gate.py` (main), `script/e2e.sh` (gate step), `script/snapshot-record.sh` (gate step), `script/release.sh` (verify steps), `script/e2e-selftest.sh` (off CI checks), `script/can-verify.sh`, `.github/workflows/lint.yml` (CI only self-test step), `AGENTS.md`

D123's rule lived as text in AGENTS.md and the session start line, and as a hook in one personal agent profile, so a session in any other profile or agent could build and test on the maintainer's Mac. The maintainer asked on 2026-12-10 for the repo itself to know that tests run on GitHub, with lint and small tests allowed on the Mac, and for the rule not to be written out as prose to keep in step. The rule is now code with one owner, `script/ci_only.py`, reached two ways.

Claude Code runs it before every Bash call, beside D118's guard. It splits the command into its parts (here-document bodies dropped unless a shell reads them, `cd` followed, wrappers such as `env`, `xcrun` and `timeout` skipped) and denies a part that runs inside an Awaaz package (the nearest Package.swift above the folder or any path the part names is named Awaaz, so every worktree and old branch counts; `--package-path` names it when given, and a variable the command sets is written out first) and builds or tests: `swift build` or `swift run`, `swiftc`, `xcodebuild`, a `swift test` that is not small, or a heavy script (verify.py, flake-gate.py, e2e.sh, build.sh, check.sh, run.sh, fetch-models.sh, profile-probe.sh, motion-strip.sh, snapshot-review.sh, snapshot-record.sh, probe-system-audio.sh, dictionary-replay.py) without `--self-test` or `--dry-run`. A small test is `swift test` with exactly one `--filter`, whose value names a type declared in a unit test target (any under Tests but AwaazE2ETests, AwaazUITests and the support targets), optionally with its module and a test after `/`, that is no part of any type name in AwaazE2ETests or AwaazUITests, since swift test reads the filter as a regex over every target's test ids (`LayoutTests` also runs the E2E suite of that name). It runs through `script/when_away.py` (D137). Only `--package-path`, `--scratch-path`, `--skip-build`, `--parallel`, the verbosity flags and a redirect may go with it; `--sanitize`, `-c release`, `--skip` and `swift test list` are not small. A part whose program only reads or talks to git or GitHub (git, gh, grep, cat and the like) is let through, so a commit message or a pull request body that mentions `swift test` is not denied, and `script/release.sh` is let through, the install, which runs the whole gate by design (D5, D74). The deny reason says to push and read CI, and what may run on the Mac.

The heavy entry scripts check for themselves, so a person or an agent without the hook gets the same answer: verify.py, flake-gate.py, e2e.sh and snapshot-record.sh call `gate` before they do anything, which returns when `GITHUB_ACTIONS` is `true`, as GitHub sets it in every step, and otherwise prints the reason and exits 2. `--self-test` and `--dry-run` come before the gate. release.sh passes verify.py an explicit `--from-release` on each call rather than a variable its children would inherit. flake-gate.py's rounds of every target call verify.py only on CI, where the variable is set. Since the gate refuses verify.py off CI, the post-commit hook that `script/install-hooks.sh` installed, which ran `verify.py tests --background` after each commit to main in the main checkout, could only refuse and write that to its log, so the script, its record and verify.py's `--background` mode, which only the hook used, were removed (2026-12-11); a hook already installed stays in the checkout's `.git/hooks/post-commit` until it is deleted by hand, and until then fails at each commit on the unknown argument, which it writes to the same log. Likewise, e2e.sh no longer runs on the maintainer's Mac, so the six E2E tests that skip on the runner (ADR 0013 D345, D347) and the comparison of E2E screenshots with their references (ADR 0013 D344) run nowhere until they move to CI. `script/build.sh` and the other maintainer tools refuse only through the hook, since release.sh and e2e.sh on CI call build.sh.

It is a guard against honest mistakes, not a security boundary: a typed `--from-release` gets through. A build the hook cannot see, in a script file or at a path worked out as the command runs, is stopped by Package.swift (D137). `python3 -I script/ci_only.py --self-test`, run by the lint job, checks its sample commands in a temporary package tree (a unit suite, an E2E suite with the same name as a unit one, a UI suite, a worktree, a package not named Awaaz) and two in the repo itself, and runs verify.py, flake-gate.py, e2e.sh and snapshot-record.sh without `GITHUB_ACTIONS`, where each must exit 2 with the reason and run nothing, and with it or with `--from-release`, where each must get past the gate: to a fake `xcode-select` that fails for verify.py, to the missing base for flake-gate.py, and to the away warning for e2e.sh, so nothing builds. It also fails when release.sh calls verify.py without `--from-release`. `script/e2e-selftest.sh` checks that e2e.sh off CI refuses before running anything, and runs its other checks as CI.

### D129. The lint stops a mutating call that is the whole condition of #expect or #require

Where: `script/lint-repo.py` (check_expect_mutating, literal_view, mutable_in_scope, expect_mutating_cases, expect_mutating_count)

Swift Testing expands `#expect(x.f(a))`, and `#expect(!x.f(a))` or a condition in parentheses the same way, into `__checkFunctionCall(x.self, calling: { $0.f($1) }, a)`, so when `f` is a `mutating func` the call is made on the closure's immutable `$0` and does not compile ("cannot use mutating member on immutable value: '$0' is immutable"). It does this only when the whole condition is a call on a receiver: a condition that is a binary operation passes its operands through as they are, so `#expect(follow.liveEnded(at: bottom) == .stay && follow.isFollowing)` compiles, and it expands nothing when the condition holds `try`, `await` or `unsafe`, or the macro sits under `await` or `unsafe`, or is an `#expect` under `try` (swift-testing's `ConditionArgumentParsing.swift`, `parseCondition` and the function call case). Builds run only on CI (D123), so the error showed about 10 minutes after a push; in the week before 2026-12-11 it reached CI four times, and three commits hoisted such calls out of `LiveSpeakersTests` and `MeetingLiveNamesTests` (272560c8, 39896574, 30882f54).

The lint now finds it in Tests in under a second, before the push and in the Lint job. Its data: every `mutating func` declared in a Swift file under Sources or Tests, by base name, each with its parameter list as argument labels and whether each has a default. A macro is flagged when its first argument, unlabeled and with no effect keyword, after any `!` and parentheses, is one call `receiver.f(...)` with no trailing closure, `f` is one of those names, the call's labels fit one of its parameter lists, and the receiver's first name is declared `var`, or is an `inout` parameter, between the last `func` before the macro and the macro, since a mutating call on anything else does not compile anywhere and so is some other type's method of the same name. String, regex and backtick literals count as arguments (`literal_view`), so `invite("A name")` fits `invite(_:)`. On those three commits' parents it flags all eight calls the fixes hoisted, and on main it flags none. By name alone it flagged 704 calls on main, with labels 409, and as the whole condition 9 (`world.take(4)` on a `let` in the UI tests, another type's `take(_:)`); the `var` check leaves none.

It reads text, not types, so it misses a mutating call reached through `self` or a stored property, a receiver bound by a tuple pattern or a closure parameter, a mutating func declared outside Sources and Tests (the standard library's `next()`, `removeFirst()`, `insert(_:)` and the rest), and any change a later Swift Testing makes to which conditions it expands. A `var` of the same name in an earlier statement of the same func makes a call on another type's non-mutating method of the same name and labels a false finding; hoisting the call fixes that as well. The self-test feeds it the eight real forms, with made-up names, plus `#require` under `try` and a doubly wrapped `(!x.f())`, each on its own and all together among good forms that must pass: the hoisted call, a binary operation, the same name on a `let`, a stored `let`, `try #expect`, `await`, a trailing closure, other labels, a free function around the call, `#expect(throws:)`, and the macro in a comment and in a string.

### D130. The lint stops library code that only tests use

Where: `script/lint-repo.py` (check_test_only, test_only_declarations, TEST_ONLY_ALLOWED, DECLARED_NAME, ASSIGNED_NAME, test_only_self_test)

Live speaker labelling (#108, ADR 0016) was built in AwaazSpeakers and tested there, while the app never called it: `SpeakerPass.voicesSoFar()`, the way in, was called only from Tests, so the meeting panel kept showing "Them" until the maintainer noticed on a real call. Every test passed, since the tests exercised the library and nothing checked the app reached it.

The lint now fails a declaration in Sources that Tests use and no code in Sources does. A declaration is a `func`, `var`, `let`, `struct`, `class`, `enum`, `actor`, `protocol` or `typealias` at the top level or in a type or extension body, neither `private` nor `fileprivate` (a `private(set)` property counts, its getter is not private), not `override`, `@objc`, `@IBAction` or `@main`, and not a protocol requirement. A use is the name in Sources code, comments and string literals blanked, anywhere but straight after a declaring keyword, and not as the target of a plain assignment that starts a statement (`x = ...`, `self.x = ...`), since a property the app only writes is not read by it. The data is two tallies by name, uses in Sources and identifiers in Tests, so it runs in about half a second over the whole tree. Excluding declaration sites is what catches #108: in b8dea6e1, the commit before #141 wired it in, `func voicesSoFar()` was declared both in SpeakerPass and as a requirement of `VoiceSorting` in another file, which a scan counting any mention in another file read as a use. `python3 -I script/lint-repo.py --commit b8dea6e1` flags `voicesSoFar` there.

Measured on 2026-12-11. Asking only that no other Sources file names a declaration flagged 302 on main: mostly constants and nested types the app uses in their own file that tests also check. Asking for no use anywhere in Sources flagged 33. Of those, the dead ones were deleted and the ones only tests need moved into the tests (#147). `TEST_ONLY_ALLOWED` lists the rest, each keyed by file and name with a reason: test seams that let a test observe or await internal work (and the E2E fixture's data, which the E2E app loads and the tests derive expectations from); `PromptBuilder`, the only reader of a profile's edit level, tone, lists and instruction, which the maintainer decided on 2026-12-11 to keep unwired until a writer exists, and which no screen sets since the Apps page was removed (ADR 0006 D48); and two unwired features whose fate is the maintainer's call, marked "unwired, owner decision pending": `HistoryDayDirection.sign` and `HistoryModel.dayDirection`, the slide ADR 0011 D126 describes, which no view draws; and `TakeStore.updateLine`, a fix to a meeting line that no screen offers. An entry for a declaration that is no longer test-only fails the lint too, so the list cannot outlive its reasons.

It finds only the way in, with no reachability: code that only a test-only declaration calls (`WriteRequest`, which only `PromptBuilder` reads; `LiveVoices` in #108, which only `voicesSoFar` returned) counts as used. It matches names, not symbols, so a test-only member whose name the app uses for anything else, on any type, counts as used (`progress`, `count`, `name`). It does not see enum cases, initializers or subscripts, a write that does not start a statement (`x += 1`, `(a, x) = ...`) counts as a use, and a declaration reached only through a string (a selector name, a key) reads as unused. The self-test runs the #108 shape (an implementation and a protocol requirement, a string naming it, a `private(set)` property the app only writes) with and without an app call, with an allowlist that covers it and one that has gone stale, and checks that a private func, an override and an unused local are never flagged.

### D131. The macOS build is in verify.py's cache key

Where: `script/verify.py` (SYSTEM_VERSION, main)

A target's pass was kept under its inputs and the Xcode in use (D97), not the system it ran on, and CI restores that cache on every run (D3). A new macOS on the runner can change what a test sees, the UI snapshots above all, which the runner now compares (ADR 0013 D425): with the old key, a pull request that touched no UI code reused the last pass and never drew the screens on the new image. The key now holds the text of `/System/Library/CoreServices/SystemVersion.plist`, read from the file as D97 reads the Xcode's, so every target runs again once on a new system.

### D132. The lint stops an exclude entry in Package.swift that names no file

Where: `script/lint-repo.py` (check_package_excludes, self_test), `Package.swift` (AwaazSpeech)

Package.swift excluded `README.md` from the AwaazSpeech target after #75 deleted `Sources/AwaazSpeech/README.md`, so every build printed `warning: 'awaaz': Invalid Exclude ... AwaazSpeech/README.md: File not found`. A warning on every build is one more line to read past, and it hides a new one. The entry is gone, and the lint's `package-exclude` rule now reads each target in Package.swift, takes its folder (its `path:`, else `Sources/<name>` or `Tests/<name>` for a test target), and fails when an `exclude:` entry is neither a tracked file there nor a folder holding one. It runs with the rest of the lint, on every change and before each push, so a file deleted without its exclude fails the lint in seconds instead of warning on every build. `--self-test` checks samples that pass (a file, a folder holding files, a test target's file, a file in a `path:` folder, beside a nested `dependencies` list) and two that fail (a missing file, and a test target's entry looked for under Sources).

### D133. A job no hosted Mac took is rerun on its own, and only that

Where: `.github/workflows/runner-retry.yml`, `script/runner-retry.py` (superseded, was_dropped, to_rerun, self_test)

GitHub sometimes never starts a Mac for a queued job and cancels it after about 15 minutes, with the annotation "The job was not acquired by Runner of type hosted even after multiple attempts". In the week to 2026-12-14, 122 `xcode-27` jobs ended that way (median wait 21 minutes), most while Mac slots were free and other jobs started around them; the rate went from 0 to 19 percent a day with no link to how many jobs the repo ran. Other projects report the same on every macOS label (actions/runner#4833), and support called it a capacity incident. It is not the repo's concurrency groups, which cancel with a different annotation, and not `timeout-minutes`, which does not count the queue. Each one left a pull request red until someone reran it by hand.

After every CI, E2E and Models run that did not succeed and was not started by hand (and every daily one, by a rule of its own, D148), a short Ubuntu job reruns its failed jobs, but only when every failed or cancelled job in it never got a runner, ran no step and carries that annotation, and only when the run's commit is still the newest on its pull request or branch, since a rerun of an older commit joins its concurrency group again and cancels the newer run. A run with any job that ran and failed is left alone: a red test is a bug to find, never a rerun. It retries at most five times. It was twice, set when a retry failed the same way about a quarter of the time. From 2026-12-22 to 24 hosted Macs were shorter: 101 of 246 settled `xcode-27` jobs were never taken, and two runs used up all three attempts, one of them CI on main's newest commit (run 51466210169), which left main untested until someone reran it by hand. At that rate three attempts all fail about 7 times in 100 and six about 1 in 200, if attempts are independent. The cost of a retry is a queued job and a short Ubuntu job, and a newer commit still ends the retries.

A run started by hand (`workflow_dispatch`), such as a benchmark, is not retried. Each retry waits for the same few Macs as the checks on pull requests and on main: of the 68 runs created from 2026-12-27 to 28 that were on a second or later attempt, 50 were started by hand. Whoever starts one is there to rerun it with `gh run rerun <run-id> --failed`.


### D134. The lint matches every snapshot reference to the call that draws it

Where: `script/lint-repo.py` (check_snapshots, snapshot_sites, swift_scan, name_alternatives, SNAPSHOT_HELPERS, snapshot_samples), `script/snapshot-record.sh`, `script/snapshot-pull.sh`, `AGENTS.md`

A reference whose test is renamed or deleted stays in `Tests/AwaazUITests/__Snapshots__`: no test compares it, and a reviewer reading the folder takes it for a screen the app still has. A call whose reference is missing fails only on CI's Mac job, about 10 minutes after a push. On 2026-12-14 main held 262 references and none was left behind (#160 deleted the Apps page's 14 with its tests), but nothing stopped the next one.

The lint's `snapshot` rule reads each file under Tests/ that calls `Snapshots.assertImage`, `assertScreens` or `assertWindow`, or a helper of its own that takes `testName: String = #function` and passes it and `named:` on (SheetSnapshots' `assertSheet`), and works out each reference's file name the way swift-snapshot-testing does: the folder `__Snapshots__/<file name>` beside the test file, the test name (the enclosing func's `#function`, such as `pill(name:phase:)`, or the `testName:` string a call passes), a dot, the `named:` string, then the helper's suffixes, `-<size>` from `Snapshots.WindowSize` and `-<appearance>` from `Offscreen.Appearance`, read from those enums; each run of other characters becomes one hyphen. A string literal is read exactly, and a ternary of literals as both names, inside an interpolation too; any other part (a loop variable, a test argument, `tab.rawValue`) matches any name. The lint fails on a PNG no call names, on a call with no reference for some size or appearance, on a compare outside the three helpers (`assertSnapshot` or `verifySnapshot` called directly, which also skips D426's runner-only gate; MeetingLiveSnapshots had one until #160), and on a call it cannot read. When `Snapshots.swift` no longer names references the way the rule assumes, the lint names the helper to update. It is not a registry (D125): no Swift test scans the same thing, so there is nothing to compare across two languages.

A parameterised part matches any name, so a reference left behind when an argument or an enum case goes (a settings tab, say) still matches its call. Of the 62 calls on main, 52 are read exactly and 10 are parameterised. The record run closes that gap: `script/snapshot-record.sh` deletes every reference before it records, so the run's `snapshots` artifact holds exactly what the tests draw, and `script/snapshot-pull.sh` replaces the folder with it instead of copying over it, so pulling a run deletes what no test draws. A test that fails before it draws leaves its references out of the run; the lint names each one it reads exactly as missing, and CI's comparison fails on any, so a pull never loses a reference quietly. The pull already refuses a folder with uncommitted changes, so what it deletes is in git.

The rule takes about 0.1 s of the lint (the maintainer's Mac, 2026-12-14). `--self-test` checks a sample with a wrapper, a `testName:` string, a ternary inside an interpolation and a loop variable, and six that fail: an orphan, a missing reference, a folder whose test file is gone, a parameterised call with no reference at all, a direct `assertSnapshot`, and a renamed test.

### D135. The lint stops a closure whose only try is inside #expect or #require

Where: `script/lint-repo.py` (check_try_in_expect, brace_kind, brace_statement, closure_throws, catches_all, try_in_expect_cases, try_in_expect_count), `AGENTS.md`

Swift decides whether a closure throws from its body: a `try` (not `try?` or `try!`) or a `throw` it can see, outside any nested closure or function. It does not look inside a macro's arguments, so `try await World.run { world in #expect(try await world.ask(...) == [...]) }` gives a closure inferred non-throwing, and the build fails inside the expansion with `macro expansion #expect: error: errors thrown from here are not handled`. Builds run only on CI (D123), so it showed about 10 minutes after the push, three times on 2026-12-14: MeetingReadTests in 338b4dbb (fixed by 7b8129c3), QuitTests in 7b8129c3, and OtherAppsTests in efaebc86 (fixed by ecbf339f). Each fix hoisted the call: `let x = try await ...`, then `#expect(x == ...)`.

The lint's `try-in-expect` rule reads each Swift file under Tests and finds every `#expect(` or `#require(` whose arguments hold a plain `try`, outside any closure in them. It walks out from the macro through the braces around it: a declaration's body (`func`, `init`, an accessor, a type) ends the walk, since a function's `throws` is declared, not inferred; so does a `do` block followed by `catch`; any other statement's block (`if`, `for`, `switch`, `guard ... else` and the rest) is passed through, since it belongs to the closure around it. The first closure reached is checked: it passes when its parameter list says `throws`, or its body holds a plain `try` or a `throw` outside macro arguments, nested closures, nested declarations and `do` blocks whose catch clauses end in a bare `catch`, which handles every error. A brace is a closure unless the statement it opens starts with a control keyword or a declaring one after attributes and modifiers, or is a `var` or `let` with no `=` (a computed property), or is an `if`, `switch` or `do` expression after `=` or `return`; a brace inside an argument list, or after a label (`} set: {`), is always a closure. The problem names the line of the `try`, the line the closure opens on, and the hoisting fix. `try #expect(...)` and `try #require(...)` pass, since that `try` is outside the macro and the closure sees it.

On 338b4dbb, 7b8129c3 and efaebc86 it names the 10 lines the three fixes hoisted or that fail there (MeetingReadTests 183, 189 and 190; QuitTests 178 and 195; OtherAppsTests 90, 101, 102, 105 and 106), and nothing else. On the 150 first-parent commits of main up to 8ab607e3, all of which built on CI, it finds nothing, while main holds 751 macros with a `try` inside. It reads text, not types: around the macro it treats any `catch` after a `do` as catching everything, so a `#expect(try ...)` in a `do` whose catch clauses are all typed (`catch E.x`) passes when it may not compile. It takes about half a second of the lint (the maintainer's Mac, 2026-12-14). It is not a registry (D125): no Swift test scans the same thing, so there is no Swift twin to compare. The self-test feeds it the three real shapes with made-up names, a `try` inside an `if` block, a closure whose only other trys are `try?` and inside a nested closure or an `#expect(throws:)` trailing closure, a second trailing closure after a label, a `Task`, and a closure whose only other `try` is in a `do` that ends in a bare `catch`, each on its own and all together among good forms that must pass: the hoisted call, `try #require` and `try #expect` beside it, the macro straight in a `func` body and in a `for` loop there, a closure declared `throws`, one with a `throw`, a `do` with `catch`, `try?` inside the macro, a `try` in an `if` block, in a `switch` expression's branch and in a `do` with only a typed catch, and the macro in a comment and in a string.

### D136. Each change says itself in a file of its own, folded into CHANGELOG.md later

Where: `script/changelog.py` (fold, parse, unreleased_items), `script/lint-repo.py` (check_change_files, check_changelog, check_pull_request, check_markdown_placement, script_module), `.github/workflows/lint.yml` (Changelog self-test), `AGENTS.md`, `CHANGELOG.md`

Every `feat`, `fix` and `perf` pull request that touched Sources/ or Resources/ had to add a line under Unreleased in CHANGELOG.md, and each added it at the top of its section. Two such pull requests change the same spot, so each merge to main left the others in conflict: on 2026-12-14, 8 of 14 open pull requests changed CHANGELOG.md and 5 of those 8 were CONFLICTING. GitHub runs no `pull_request` CI on a pull request in conflict and will not merge it, so each needed a merge of main by hand and a full run again, about an hour on the repo's queue of two Macs. A merge driver set in a clone's own `.git/info/attributes` resolves it locally, but GitHub runs none.

The first fix tried was the one line `CHANGELOG.md merge=union` in a committed `.gitattributes`, which keeps both sides of a conflict. It does not work on GitHub, so it was dropped. On 2026-12-14 two throwaway pull requests compared a branch adding one line at the top of Added with a branch adding another: #191 without the attribute and #192 with it committed on both sides and their base. GitHub reported both `mergeable: CONFLICTING`. Stock git 2.54 agrees in a bare repository: `git merge-tree` conflicts on the same pair unless given `-c attr.tree=<branch>`, which GitHub does not set.

So each pull request now adds `changes/<name>.md` instead, holding a Keep a Changelog section heading, a blank line and one `- ` line per change. Two pull requests that each add a different file never conflict (merge-tree in a bare repository joins them cleanly). `script/changelog.py fold`, run before a release or whenever CHANGELOG.md should be current, puts each file's lines at the top of their section under Unreleased, in the order the files landed on main (the commit that added each), so the newest is on top as before, and deletes the files; release.sh does not touch CHANGELOG.md, so nothing runs it on its own. A fold of the lines the 7 open pull requests add under Unreleased put each in its section, newest on top, with CHANGELOG.md still passing `changelog-list` and `heading-blank`.

The lint's `pr-changelog` rule now asks a `feat`, `fix` or `perf` pull request that touches Sources/ or Resources/ for a new change file instead of a CHANGELOG.md line, and fails any pull request that leaves more items under Unreleased than it found unless it also deletes change files, which only a fold does. It counts items, not changed lines, so fixing the words of a line already there still passes; two pull requests that rewrite the same line can still conflict, which happens far less often than two that each add one. The `change-file` rule checks each file in `changes/`: its name, known section headings each followed by a blank line and at least one item, and nothing but one-line items under them. `md-placement` lets Markdown live in `changes/`, so a change of only change files still skips CI's Mac jobs (`**.md` in ci.yml's paths-ignore). The fold and the form share one parser, in `script/changelog.py`, which the lint loads. `--self-test` checks both scripts: the fold's placement, order and new sections, each malformed form, and pull requests with a change file, with a hand-added line, with neither, a fold, and a reworded line.

### D137. Package.swift refuses to load for a build on a Mac that was not let in, and a build let in runs only while nobody uses the Mac

Where: `Package.swift`, `script/when_away.py` (run, Mac, send, self_test), `script/person-only.sh` (may_build), `script/build.sh`, `script/check.sh`, `script/verify.py` (main), `script/dictionary-replay.py` (replay), `script/ci_only.py` (denied, expanded, package, heavy, without_redirects), `.github/workflows/lint.yml` (When away self-test step), `AGENTS.md`

On 2026-12-21 and 22 an agent compiled the package on the maintainer's Mac several times while the maintainer was using it, once with the load average at 42, in spite of D128. Two things let it. The hook reads a command's text, and the command held the package's path in a shell variable (`W=<path>; swift test --package-path $W`), so it found no Awaaz package and allowed it. And the hook allowed one unit suite on the Mac as small, but `swift test` compiles every target before it runs one suite, which in a new worktree is the whole package. A hook that reads text will always miss some way of writing a command, and an agent without the hook has none.

Every build, however it starts, loads Package.swift first, so the refusal is there. On macOS it writes the ways in to stderr and exits 1 unless `GITHUB_ACTIONS` is `true` or `AWAAZ_BUILD_BY` names who builds, and SwiftPM prints that text and stops before it resolves or compiles anything. SwiftPM keeps a manifest's result under its environment as well as its text, so a load that was let in does not let in the next one (checked with `swift package dump-package`, refused, let in and refused again, Xcode 27). `AWAAZ_BUILD_BY` is set by the scripts that may build: when_away.py, verify.py once past D128's gate, dictionary-replay.py, and build.sh and check.sh, which first ask for a terminal (D119) unless CI or one of the others runs them, so the README's install works as before and an agent, which has no terminal, is refused. The hook denies a command that sets it by hand; someone who types it in a place no hook reads gets through, since this guards against mistakes and is not a security boundary. `exit` and not `fatalError`, since a trap would leave a crash report for every refusal. An editor that loads the package for code completion is refused too, and it would otherwise build the package in the background.

`script/when_away.py <command>` is how an agent runs the one unit suite D128 allows. It starts the command once there has been no hardware input for 3 minutes and no app plays sound or listens to a microphone, since a person on a call or watching a film touches nothing, and the load average is under the number of cores, since agents in other projects may be testing on the same Mac. It runs the command under `taskpolicy -b`, which its children inherit and which keeps them on the efficiency cores. It says what it waits for each time that changes: someone at the Mac, sound or a microphone, busy cores, or another command before it. It looks every 2 seconds, and on input, or when sound or a microphone starts, it stops every process the command started with SIGSTOP, found with bounded.py's `Processes` (D114) since a signal to one process group would miss a child in a group of its own, and lets them go on after the next 3 minutes. The stopped processes keep their memory. It runs one command at a time, and gives up after 8 hours with status 75. A test with a time limit that is paused in the middle can fail for that; run it again.

An app keeping the display awake was the first sign tried for a call or a film. It was dropped the same day: the maintainer's Mac runs a utility that holds the display awake all day, so nothing would ever have started. A policy that only told agents to wait was not enough, since D123's was text and was broken, and the agent that broke this one had said it would stop.

`python3 -I script/when_away.py --self-test`, run by the lint job, runs a command that starts a second process in a session of its own, and checks that neither starts while the Mac is in use, that both stop writing when it is used again or a call starts and go on after, that it names what it waits for, a first command included, that the status comes back, and that a TERM while paused leaves nothing running. D128's self-test covers the hook. Branches made before this have the old Package.swift until they merge main; the hook covers them, with the variables read.

### D138. The lint names a missing import, and a constant @Test may not read

Where: `script/lint-repo.py` (check_member_imports, check_test_arguments, case_names, type_around, SYSTEM_MEMBERS), `AGENTS.md`

With `MemberImportVisibility` on, a file must import the module that declares each member it names, also when the type comes from another module it does import. A Mac catches that in seconds, but builds run only on CI (D123), so on 2026-12-22 four pushes in one night waited in the queue for up to an hour to fail on it: `.thanked` and `.introduced` without `import AwaazMeetings`, a case type without `import Testing`, a hotkey type without `import AwaazHotkey`. In the same night two pushes failed because `@Test(arguments:)` read a `static let` of a suite in a target whose code belongs to the main actor by default.

The `member-import` rule reads every Swift file once and notes, for each module, the enum cases and the public static members it declares. A leading-dot name (`.thanked`) that some module declares, and that no module this file imports or belongs to declares, is a problem, which names the module to import. A name the system's modules also declare says nothing, so those are listed in SYSTEM_MEMBERS. A file that uses `@Test`, `@Suite`, `#expect`, `#require`, `Issue.record` or `CustomTestStringConvertible` needs `import Testing`. The rule reads text, not types, so a member called on a value (`pace.next()`) and a type named without its module are beyond it: the hotkey one would still reach CI.

The `test-arguments` rule reads Package.swift for the test targets built with `swiftSettings: app`, and in their files finds each `static let` that is not `nonisolated`, in a type that is not `nonisolated` either, named inside a `@Test(` of the same type in the same file.

On the three commits that failed (d86cd23f, 02fd99e0 and the parent of d74ea92a) the rules name what the fixes added, but for the hotkey import. On main and on the heads of the seven branches open that night they find nothing. Together they add about 2 seconds to the lint's 17 (the maintainer's Mac, 2026-12-22). `--self-test` holds a sample of each that passes and one that fails.

### D139. An install runs only the checks GitHub has not passed on the same app code

Where: `script/github-checks.py` (READS, same_code, verdict, self_test), `script/release.sh` (checks step), `script/verify.py` (--only), `script/agent-guard.py` (RUNS), `Tests/AwaazTests/VerifyScriptTests.swift` (onlyAndSkipChooseTheTargets), `.github/workflows/lint.yml` (GitHub checks self-test)

`script/release.sh` ran every test and both sanitizers on the maintainer's Mac, though GitHub had run the same ones on the same commit. The sanitized builds alone took up to 20 minutes, so they were being skipped by hand, and on 2026-12-23 an install stopped because one timing test failed on the busy Mac after passing on GitHub. The Mac was in use each time, and hot.

So the script now asks GitHub first. `github-checks.py --missing` prints which of `tests` (the CI workflow's test job), `thread` and `address` (the Sanitizers workflow) have not passed on this code, and release.sh runs those here as it did before. A check that failed on GitHub counts as missing, so it gets its second opinion here. When GitHub cannot be reached, everything is missing.

GitHub skips a commit that changes only docs, and it runs the sanitizers once a night and not on each commit, so asking for the exact commit would often find nothing. The script therefore also takes a result from an earlier commit on the same branch while the files the check reads are the same in both, and stops at the first commit where they differ. Those files are `Package.swift`, `Package.resolved`, `Sources`, `Tests`, `Resources` and `Extensions`, and for the tests also `script`, `.github` and `.claude`, since suites such as ModelScriptTests run the scripts that build.sh then runs. When one of them is changed and not committed, GitHub never saw that code, so the check does not count.

The UI tests still run here, through `verify.py tests --only AwaazUITests`: six of them read the text of a rendered screen to find a label cut short, which GitHub's runner cannot do (ADR 0013 D427).

What this gives up: the other tests no longer run on the maintainer's own macOS and Xcode before an install, only on GitHub's. The app itself is still compiled here.

`agent-guard.py --self-test` runs release.sh at a pretend terminal, with every command it calls faked, for four answers from GitHub: all passed, none passed, one sanitizer missing, and no answer with the sanitizers skipped by hand. It checks which checks ran and which did not.

### D140. An install leaves no build folders behind

Where: `script/release.sh` (last step)

A build folder is kept so the next build is quicker, but `.build`, `.build-verify`, `.build-tsan` and `.build-asan` had grown to 7.7 GB in the main checkout on a Mac with 10 GB free, and nothing deleted them. The script now deletes all four once the new app is running. An install that fails keeps them, since the logs are inside, and the next one that works clears them. The price is that each install compiles the app and the UI tests from nothing, and that review sheets left in the main checkout's `.build` (snapshot-review, motion-strip) go too; pull requests make theirs in a worktree, which this does not touch.

### D141. The lint jumps between literals and runs its rules side by side

Where: `script/lint-repo.py` (SWIFT_OPENING, SWIFT_BLOCK_EDGE, swift_string_edge, swift_strings, tree_problems, scanner_self_test, rule_order_self_test)

The lint runs before every push, and took 7.0 s on the maintainer's Mac (2026-12-24). About half of that was `swift_strings`, which looked at every character of every Swift file and, at each one, copied the rest of the file to match a `#`. It now searches for the next opening of a comment or a string and, inside one, for the next thing that can end it. On all 1,082 Swift files it finds the same strings and block comments as before, in 0.06 s and not 2.2 s.

The rules only read the files and share nothing they write, so each runs in a process of its own, at most four at once. The files are read before the processes start, so they share that memory. The problems print in the order of `TREE_RULES`, whichever rule ends first, and a rule that raises stops the lint as before. Where the system cannot fork, or has one core, the rules run one after another.

### D142. Main takes the test results of the pull request it merged

Where: `script/pull-request-record.py` (record_runs, keep, self_test), `.github/workflows/ci.yml` (test job: permissions, Results from the pull request, Build what the tests did not, and Results for main steps), `.github/workflows/lint.yml` (Pull request record self-test)

A push to main ran every test target the merge changed, though the pull request had just passed them. Of 11 CI runs on main from 2026-12-22 to 23, 8 had the same tested files as an earlier run that passed. The build is worth having, since pull requests restore it (D3), but the tests are not: they were 3 to 5 minutes of a 5 to 7 minute step in the logs read.

A pull request's test job now uploads verify.py's record of what passed, small files named by a hash of everything the target reads, the Xcode and the macOS build (D97, D131). Main's test job finds the merged pull request, puts that record beside its own, and runs verify.py as before. verify.py works each hash out again from main's files, so a target runs on main unless it passed on exactly that content, that Xcode and that system. Nothing new decides what counts as passed. When main had moved under the pull request, the hashes differ and the tests run.

The build is a step of its own because verify.py builds nothing when every target has passed, and main would then save an old build for the next pull request. It comes after the tests, so a build that fails is still reported by verify.py, and it finds nothing to do when verify.py has built.

The record is taken only from a run of a branch of this repository, never a fork's, whose code could have written the record itself. A missing record, or an error from GitHub, leaves the tests to run. It covers the CI tests only: the E2E suite keeps no such record, and still runs on each push to main.

### D143. AwaazTests runs in three processes, and the long bundles start first

Where: `script/verify.py` (SHARDS, FEWEST_AT_ONCE, shards, at_once, in_order, self_test)

AwaazTests holds about 1,400 tests, nearly all on the main actor, so in one process they wait for each other on one thread while the runner's other cores have little to do. Over the 73 CI runs in the 30 days before 2026-12-24 that ran every bundle, it took a median 180 s of a 281 s test phase. The bundles also started in the order of their names, so AwaazTests began only after the twelve whose names sort before it.

verify.py now deals AwaazTests into three filters by suite, as it already dealt AwaazUITests into four, and starts the bundles it splits first. A suite that lands whole in a shard is one filter, not one per test, since the bundle tries every filter on every test. The self-test deals a made-up list and checks that every test is run by exactly one shard. A target still passes only when every shard ran and passed, so the results cache and the FAIL line work as before.

The tests check also ran three bundles at once on the 3-core runner, where it had run two; it now runs four (below). Sweep run 51698629357 (2026-12-25) took turns between the two on one runner, three rounds each, every round passing: the test phase took 237, 225 and 204 s with two at once, and 170, 167 and 170 s with three. The sanitizer checks stay at two, since nobody measured them with three, and a machine with enough cores runs half as many bundles as it has cores, as before.

Four at once is faster again, most likely because many tests wait rather than work. Sweep run 52464287713 (2026-12-29) took turns between the two on one runner, three rounds each: 290, 266 and 261 s with three at once, and 244, 199 and 218 s with four. Each test takes longer with four, so flakes were the worry: sweep run 52482583423 then ran the whole suite eleven times with four at once, and every round passed.

### D144. The kinds of mistake that reached main are lint rules, replayed on their own bugs

Where: `script/past-bugs.py` (RULES, problems, replay, self_test_no_workflow_runs), `script/lint-repo.py` (check_past_bugs, past_bug_cases), `script/verify.py` (verdict_self_test, hang_self_test), `.github/workflows/lint.yml` (Past bugs replay), `.github/workflows/e2e.yml` (E2E script self-test)

On 2026-12-28 every fix on main was read, 298 bugs in all, to ask which of them some check in the repo would stop today. 45 had none. Most of those were one line of a shape a scan can see: a read of the wall clock beside the app's own clock, a store call for each item of a list, a question shown by a Bool. Each such shape is now a rule in `past-bugs.py`, and the lint runs them all.

A rule states the kind of mistake, not the place it was made, and names the commits that fixed it. `--replay` runs each rule on the files those commits changed: it must find something in the code before the fix and less after it. So a rule that never caught its own bug, or stops catching it after an edit, fails Lint. `soft-wait` is the exception: the fix it comes from changed no test, so it is only held to finding the mistake before.

Where a hit is right, the rule lists the file, how many hits it holds and why, as the registries of D125 do. A new hit in a listed file fails, and so does a count that has gone down. Two of the reasons say "an open gap": a listener macOS refuses is still only logged in `AudioDevices.swift` and `CallTap.swift`.

Three things a scan of the app cannot see are checked by running them. `verify.py --self-test` now gives `verify` a stand-in for the build and the bundle, so a run whose tests failed, hung or never ran must fail and must drop an earlier pass, and it runs a bundle that never ends, which must be stopped with the process it started. `e2e-selftest.sh` (ADR 0013 D336) had guarded three past bugs with no workflow running it, so the E2E workflow runs it before it builds, and a rule fails on any self-test in `script/` that no workflow runs.

What this gives up: a scan reads one file at a time and knows no types, so it finds the spellings it was written for. The same mistake in a new spelling, or spread over two functions, passes, and one `await` in a detached task's body clears it whatever else the body does. Three rules (`fixed-delay`, `wall-clock` and `commit-per-item`) list more right uses than their bugs had wrong ones; they stay because each new use is worth a sentence of why. A rule was left out when most of what it found on main was right and no such list would settle it, such as a clock advanced with nobody yet waiting on it.

### D145. The screenshot suite is split by how long its tests took

Where: `script/verify.py` (ONE_AT_A_TIME, report_of, times_in, remember, last_times, shards, self_test)

AwaazUITests runs in four processes, and each got the same number of tests. The tests draw on the main thread one at a time, so a process takes as long as its tests added together, and those differ a lot: on 2026-12-29 the four took 36, 112, 180 and 62 s, since two suites that film long takes had landed in one process, and the check waited for that one.

The test library now writes a report of each test's seconds, and the result verify.py keeps for a passed target (D142) holds them. The next run deals the suites out by those seconds, the longest first onto the emptiest process. A test with no time yet counts as an average one, and with no times at all every test counts the same, as before. Main's cache and the record a pull request hands to main both carry the results, so a new branch starts with main's times.

Only a target whose tests run one at a time has times that add up. AwaazTests' tests wait beside each other, so a test's seconds there are mostly other tests', and it is still split by count (D143).

Sweep run 52464287713 (2026-12-29) took turns on one runner: the longest of the four processes took 229 and 209 s split by count, and 136 and 127 s split by time.

### D146. Benchmarks and red runs wait until no other run needs a Mac

Where: `script/bench-turn.py` (in_the_way, wait, self_test), `.github/workflows/bench-turn.yml`, `.github/workflows/ci.yml` (turn), `.github/workflows/e2e.yml` (turn)

From 2026-12-20 to 29 the repo's `xcode-27` jobs ran for 278 hours. Runs started by hand on `bench/` branches took 139 of them, and on `red/` branches, which show that a test fails without its fix, 21. From 2026-12-22 GitHub dropped about 28 percent of pull request jobs whether or not the repo was busy, which is its own shortage (D133). How long the others waited followed the runs started by hand: a median of 0 minutes when none was waiting or running, 9 with one to four, and 36 with five or more. This is the part the repo controls.

So a run started by hand on a `bench/` or `red/` branch first holds a job on Ubuntu, which lets the Mac job start only when no other run has a job waiting for a Mac and no earlier one of these is still running, twice in a row three minutes apart. The second look covers the minute in which the runner retry (D133) puts a dropped job back. The waiting jobs share one concurrency group with `queue: max`, so only one of them asks GitHub and holds an Ubuntu slot, and a newer one does not cancel an older one, as the default would. An answer that fails counts as not clear.

What this gives up: a day like 2026-12-27, with 50 Mac hours started by hand, takes more than two days one at a time. When the Macs are busy for 5 hours 40 minutes on end the run fails and is started again by hand, since a hosted job may last 6 hours. A pull request that arrives after a benchmark got its Mac waits beside it as before. The rule reaches only branches cut from a main that has it, only the jobs that say `needs: turn`, and not a matrix without `max-parallel: 1`; AGENTS.md asks for both, and nothing checks them.

### D147. E2E runs on main, on a pull request that asks, and before an install

Where: `.github/workflows/e2e.yml` (on, e2e), `script/github-checks.py` (CHECKS, READS, filter_problems), `script/release.sh` (e2e step), `script/agent-guard.py` (RUNS)

E2E ran on every push to a pull request that touched the app: 155 Mac jobs and 30 hours from 2026-12-20 to 29, each waiting in the same queue as CI. 15 of them failed. 12 were build errors, which CI's build of the same targets finds too, 2 were failed tests, and one left no log. So it now runs on a pull request only while it has the label `e2e`, and on every push to main as before (ADR 0013 D346).

A merge without it must not reach the installed app, so `script/release.sh` stops before it changes anything unless GitHub has passed E2E on the same code, by D139's rule for what is the same. It cannot run the suite itself as it does the others, since that drives the Mac the maintainer is sitting at. When GitHub cannot be reached it stops too; `AWAAZ_SKIP_E2E=1` installs anyway, with a warning. The files that count are the ones that start E2E on main, and the self-test fails when the two lists differ.

Any label added to a pull request that already has `e2e` starts E2E again. A run that skipped its job for that label would show as the newest check and hide the real result.

What this gives up: a mistake only E2E sees is found on main and not on its pull request, and since main runs only the newest of the merges that wait (ADR 0013 D350), it may take a look through several of them to find which one. A pull request without the label shows E2E as skipped, which GitHub counts as passed.

### D148. A daily run's dropped job is rerun beside a red one, and after main moves on

Where: `.github/workflows/runner-retry.yml` (on), `script/runner-retry.py` (superseded, to_rerun)

The two sanitizers run once a day, on main. On 2026-12-28, 29 and 30 GitHub found no Mac for one of them, both, and one again, and nothing reran them, since the retry (D133) left the Sanitizers workflow out. Its rule would not have helped on the first and the last day either: the other sanitizer had run and failed, and a run with a job that failed is left alone. On a pull request that is right, as someone looks at the red test and pushes again. A daily run has no next push, so the check that never started was lost for the day.

So for a run on a schedule the retry reruns the job no Mac took, by itself, and the red one stays red. It asks for that one job even when it sees no red one, since a rerun of every failed job would also rerun one that failed in an earlier attempt, and GitHub's list of an attempt's jobs has not been seen with one in it. It also goes on when main has a newer commit, since a daily check of this morning's code is still worth having, and stops only when a newer Sanitizers run has started, which a rerun would cancel. The five retries of D133 are the limit here too.

The rule moved from shell in the workflow to a script, so its self-test covers each case. Given the three runs above as they stood on their day, it reruns address, both, and thread. Given 47 CI and E2E runs that had failed or been cancelled, it decides what the shell did.

### D149. A screenshot test that takes over 30 seconds alone fails the check

Where: `script/verify.py` (SLOW_BESIDE, SLOW_ALONE, SLOW_ALLOWED, too_slow, slow_self_test)

On 2026-12-28 two new screenshot tests took 48 and 44 s, and with the split of that time the whole check waited for them (D145). The change that made AwaazTests and the screenshots faster was used up within hours and nobody was told. A limit says so on the pull request that adds the test.

A test's seconds in a normal run cannot be that limit. Four bundles share the runner's three cores, and over 14 runs from 2026-12-29 to 31 one unchanged test took between 20 and 69 s. Alone it is steady: in run 53060147611 each of seven long tests ran three times with nothing beside it, and no time was more than 23 percent above the same test's lowest. So a test that took over 35 s is run once more by itself after the others have ended, and only that second run can fail the check, by its time or by not passing. In 20 runs that second look would have been asked for about once every three runs, for about 14 s each.

Alone, the old version of the voice trace test took 41 to 45 s, and every test on main 19 s or less but one. That one, `everyFrameIsTheWholeTextsLastLines`, took 27 to 33 s: it compares every frame of a long take in twelve kinds of writing. It may take 60 s, by name.

What this gives up: only the screenshot suite is held to it, since it alone runs its tests one at a time, so that a test's seconds are its own (D145). A test that is long because it waits on something outside its process can be slow alone too, and is then named like any other. The sanitizers and a run off GitHub do not look.
