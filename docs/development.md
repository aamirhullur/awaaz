# Development

## Modules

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

Tests sit in `Tests/<Target>Tests`, with shared doubles in `Tests/AwaazTestSupport`. Swift 6 language mode on the Swift 6.2 toolchain, macOS 27 and Apple Silicon only (`Package.swift`).

## Two apps

One source tree builds two apps that run side by side, so working on Awaaz never disturbs the copy you dictate with.

| | Awaaz | Awaaz Dev |
|---|---|---|
| Bundle | `/Applications/Awaaz.app`, `com.razah.awaaz` | `dist/Awaaz Dev.app`, `com.razah.awaaz.dev` |
| Changed by | `script/release.sh` only | `script/build.sh`, then `script/run.sh` |
| Data | `~/Library/Application Support/Awaaz` | `~/Library/Application Support/Awaaz Dev` |
| Hotkey | Fn | Right Option; a press is ignored while Awaaz runs on the same key |
| Undo and Copy Last Take | Control Option Z, Control Option C | the same with Shift |
| Look | as designed | DEV beside the menu bar icon |

Each app keeps its own settings, grants, keychain items and encrypted history, and takes never cross between them. `script/dev-sync.sh` copies the dictionary from Awaaz into Awaaz Dev (adds and updates, never removes) and restarts Dev. An unbundled build, such as the test host, keeps its own `Application Support/Awaaz-dev`.

## Build and run

- `script/build.sh` builds `dist/Awaaz Dev.app` in release mode, bundles the English model and signs it. `AWAAZ_FLAVOR=prod` builds Awaaz instead, `AWAAZ_BUNDLE_MODELS=0` leaves the model out for an app of about 30 MB that downloads it during onboarding, and `AWAAZ_NO_MODELS=1` skips the model for a quick build that neither bundles nor downloads it, where Apple's recognizer hears every take.
- `script/run.sh` quits the running Awaaz Dev, compiles the English model once, and opens the new build. It never touches Awaaz.
- Every build stamps the commit it came from (`AwaazCommit` in Info.plist, with `-dirty` for uncommitted changes).
- Each SwiftPM scratch folder holds a full build of every dependency, 2 to 4 GB. Keep to `.build` unless a separate one is needed, and delete extra `.build-*` folders when done with them.

## Models

The English engine is Parakeet Unified 0.6B on CoreML. `script/fetch-models.sh` puts it once into `~/Library/Application Support/awaaz/models`, which every build reads, and `script/unified-shared.sh` checks the merged encoder there against the sizes and SHA-256 sums pinned in `script/unified-shared.manifest`. By default the app carries the model inside its bundle and never downloads it; at first launch it clones it next to its caches, so CoreML compiles it once per model rather than once per build.

A build made with `AWAAZ_BUNDLE_MODELS=0` downloads the model instead. `script/package-model.sh` packs the same files the bundle carries into one Apple Archive, `dist/models/parakeet-unified-en-0.6b.aar`, and pins its SHA-256, size and GitHub Release URL in `Sources/AwaazParakeet/Download/PinnedModel.swift`; commit the pin and upload the archive with the `gh release` commands it prints. The app starts the download at onboarding's welcome step (or at launch once onboarding is done), resumes it across a dropped connection or a quit, checks the SHA-256 and unpacks it into `models/` in its data folder, never Caches. Until it has loaded, English takes use Apple's recognizer. A bundled model always wins over a downloaded one. To point a build at another copy, set `AWAAZ_MODEL_URL` in its environment or the `modelSourceURL` default, for example to a `file://` archive. An E2E run keeps the download in its throwaway folder: `AWAAZ_FLAVOR=e2e AWAAZ_BUNDLE_MODELS=0 script/build.sh`, then `AWAAZ_MODEL_URL=file:///path/to/model.aar "dist/Awaaz E2E.app/Contents/MacOS/Awaaz E2E" --e2e /tmp/awaaz-e2e`, and `--prewarm --e2e /tmp/awaaz-e2e` loads what it downloaded.

## Signing

`script/build.sh` signs with the Apple Development identity in the keychain and the team id read from that certificate, with the hardened runtime and `Resources/Awaaz.entitlements`. The identity stays the same across builds, so the Microphone and Accessibility grants survive a rebuild. There is no notarization. The history's key lives in the Secure Enclave by default; `AWAAZ_KEYCHAIN=1` builds the keychain variant, which needs a provisioning profile (`script/profile-probe.sh`).
