# Development

## Modules

| Target | Holds |
|---|---|
| `Awaaz` | the app: menu bar, the window and its pages, the preview pill, the take pipeline (`TakeCoordinator`), recording a call as text (`MeetingCoordinator`) |
| `AwaazCore` | the take state machine, settings, app profiles, landing rules |
| `AwaazAudio` | microphone capture, devices, format conversion, levels, muting other audio, call tracks (the call app's tap and the person's microphone), pause cutting, which apps use a microphone |
| `AwaazSpeech` | the `SpeechRecognizing` and `PieceHearing` protocols and Apple's recognizer |
| `AwaazParakeet` | Parakeet Unified on CoreML, the English engine |
| `AwaazSpeakers` | sorting a call's voices as the call goes on, keeping no audio, and matching a voice to saved voiceprints, on its own copy of FluidAudio's diarizer ([ADR 0016](adr/0016-speakers.md)) |
| `AwaazHotkey` | the global hotkey and its event tap |
| `AwaazInsert` | where text lands, pasting, the focused field |
| `AwaazContext` | the app in front, its window, the selection and field text |
| `AwaazStore` | the encrypted history: SQLCipher, sealed audio, the key, export |
| `AwaazWriting` | the shaper (spoken commands, replacements, snippets), the dictionary matcher, learning from fixes |
| `AwaazMeetings` | a call's pieces waiting to be heard, in start order, the line merger that orders both tracks' lines and drops the call's echo on speakers, and which calendar event a recorded call is, with the names it gives |
| `AwaazRemote` | the outside API: JSON lines over a Unix domain socket in the data folder, with the audio file passed as an open descriptor; its server and client ([remote.md](remote.md)) |
| `AwaazCommand` | the `awaaz` command in `Contents/Helpers`, which opens the file or asks for meetings and speaks to the running app through `AwaazRemote` |
| `AwaazRelaunch` | the helper that reopens the app after a crash and says so |

Tests sit in `Tests/<Target>Tests`, with shared doubles in `Tests/AwaazTestSupport`. Swift 6 language mode, macOS 27 and Apple Silicon only (`Package.swift`). The package needs swift-tools-version 6.2 at least; the build uses the toolchain of Xcode 27.

## Two apps

One source tree builds two apps that run side by side, so working on Awaaz never disturbs the copy you dictate with.

| | Awaaz | Awaaz Dev |
|---|---|---|
| Bundle | `/Applications/Awaaz.app`, `com.razah.awaaz` | `dist/Awaaz Dev.app`, `com.razah.awaaz.dev` |
| Changed by | `script/release.sh` only | `script/build.sh`, then `script/run.sh` |
| Data | `~/Library/Application Support/Awaaz` | `~/Library/Application Support/Awaaz Dev` |
| Default hotkey | Fn | Right Option |
| Default Undo and Copy Last Take | Control Option Z, Control Option C | the same with Shift |
| Look | as designed | DEV beside the menu bar icon |

The hotkey, Undo, Copy and the raw-mode shortcut can all be changed in each app's Settings, Keys. Whatever the keys, Awaaz Dev ignores a press of its hotkey while Awaaz runs on the same key; it checks at every press, so a key change in either app counts at once.

Each app keeps its own settings, grants, keychain items and encrypted history, and takes never cross between them. `script/dev-sync.sh` copies the dictionary, replacements, snippets and never-learn pairs from Awaaz into Awaaz Dev. It adds and updates, and removes only the rules for pairs Awaaz never learns. It restarts Dev only when Dev is running. An unbundled build, such as the test host, keeps its own `Application Support/Awaaz-dev`.

## Build and run

- `script/build.sh` builds `dist/Awaaz Dev.app` in release mode, bundles the English model and signs it. `AWAAZ_FLAVOR=prod` builds Awaaz instead, `AWAAZ_BUNDLE_MODELS=0` leaves the model out for an app of about 30 MB that downloads it during onboarding, and `AWAAZ_NO_MODELS=1` skips the model for a quick build that neither bundles nor downloads it, where Apple's recognizer hears every take.
- `script/run.sh` quits the running Awaaz Dev, prewarms the English model (`--prewarm`) on every run, and opens the new build. It never touches Awaaz. The CoreML compile happens once per model, not once per build, because the app loads the model from its copy in Caches (`ModelHome`), which a new build leaves alone unless the model changed.
- Every build stamps the commit it came from (`AwaazCommit` in Info.plist, with `-dirty` for uncommitted changes).
- Each SwiftPM scratch folder holds a full build of every dependency, 2 to 4 GB. `.build-verify`, `.build-tsan` and `.build-asan` (`script/verify.py`) and `.build-e2e` (`script/e2e.sh`) are standing folders: deleting one forces a full rebuild on the next run. Keep other work to `.build`, and delete any other `.build-*` folder you made once you are done with it.

## Models

The English engine is Parakeet Unified 0.6B on CoreML. Two scripts fill `~/Library/Application Support/awaaz/models`, which every build reads. `script/fetch-models.sh` fetches the decoder, joint and vocabulary from FluidInference's CoreML conversion once. `script/unified-shared.sh` installs the merged encoder, which `script/unified-shared.sh build` rebuilds from NVIDIA's checkpoint, and checks it against the sizes and SHA-256 sums pinned in `script/unified-shared.manifest`. By default the app carries the model inside its bundle and never downloads it; at first launch it clones it next to its caches, so CoreML compiles it once per model rather than once per build.

Sorting voices in meetings runs Fluid Inference's Core ML conversion of pyannote's community-1 diarizer. `script/fetch-models.sh speakers` fetches its four models and `plda-parameters.json`, 22 MB, at a pinned commit into the same folder, checks every file against the sizes and SHA-256 sums in `script/speakers.manifest`, and copies them from FluidAudio's own cache when that has them. The app carries them in `Contents/Resources/Models/speaker-diarization` only when it carries the English model.

A build made with `AWAAZ_BUNDLE_MODELS=0` downloads the model instead. `script/package-model.sh` packs the same files the bundle carries into one Apple Archive, `dist/models/parakeet-unified-en-0.6b.aar`, and pins its SHA-256, size and GitHub Release URL in `Sources/AwaazParakeet/Download/PinnedModel.swift`; commit the pin and upload the archive with the `gh release` commands it prints. The app starts the download at onboarding's welcome step (or at launch once onboarding is done), resumes it across a dropped connection or a quit, checks the SHA-256 and unpacks it into `models/` in its data folder, never Caches. Until it has loaded, English takes use Apple's recognizer. A bundled model always wins over a downloaded one. To point a build at another copy, set `AWAAZ_MODEL_URL` in its environment or the `modelSourceURL` default, for example to a `file://` archive. An E2E run keeps the download in its throwaway folder: `AWAAZ_FLAVOR=e2e AWAAZ_BUNDLE_MODELS=0 script/build.sh`, then `AWAAZ_MODEL_URL=file:///path/to/model.aar "dist/Awaaz E2E.app/Contents/MacOS/Awaaz E2E" --e2e /tmp/awaaz-e2e`, and `--prewarm --e2e /tmp/awaaz-e2e` loads what it downloaded.

## Signing

`script/build.sh` signs with the Apple Development identity in the keychain and the team id read from that certificate, with the hardened runtime and `Resources/Awaaz.entitlements` (the microphone, and reading the calendar for meeting names). The identity stays the same across builds, so the Microphone, Accessibility and Calendar grants survive a rebuild. There is no notarization. The history's key lives in the Secure Enclave by default; `AWAAZ_KEYCHAIN=1` builds the keychain variant, which needs a provisioning profile (`script/profile-probe.sh`).

## Reviews

Greptile reviews a pull request only when asked: run `greptile review` on its branch, or comment `@greptileai` on it. `.greptile/config.json` sets `autoReview` to none, and Greptile reads it from each pull request's own branch, so a branch cut before the file landed is reviewed on its next push until it merges main.
