# Development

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

- `script/build.sh` builds `dist/Awaaz Dev.app` in release mode, bundles the English model and signs it. `AWAAZ_FLAVOR=prod` builds Awaaz instead, and `AWAAZ_NO_MODELS=1` skips the model for a quick build, where Apple's recognizer hears every take.
- `script/run.sh` quits the running Awaaz Dev, compiles the English model once, and opens the new build. It never touches Awaaz.
- Every build stamps the commit it came from (`AwaazCommit` in Info.plist, with `-dirty` for uncommitted changes).
- Each SwiftPM scratch folder holds a full build of every dependency, 2 to 4 GB. Keep to `.build` unless a separate one is needed, and delete extra `.build-*` folders when done with them.

## Models

The English engine is Parakeet Unified 0.6B on CoreML. `script/fetch-models.sh` puts it once into `~/Library/Application Support/awaaz/models`, which every build reads, and `script/unified-shared.sh` checks the merged encoder there against the sizes and SHA-256 sums pinned in `script/unified-shared.manifest`. The app carries the model inside its bundle and never downloads it; at first launch it clones it next to its caches, so CoreML compiles it once per model rather than once per build.

## Signing

`script/build.sh` signs with the Apple Development identity in the keychain and the team id read from that certificate, with the hardened runtime and `Resources/Awaaz.entitlements`. The identity stays the same across builds, so the Microphone and Accessibility grants survive a rebuild. There is no notarization. The history's key lives in the Secure Enclave by default; `AWAAZ_KEYCHAIN=1` builds the keychain variant, which needs a provisioning profile (`script/profile-probe.sh`).
