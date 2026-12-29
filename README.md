<div align="center">

<img src="assets/icon.png" width="112" alt="The Awaaz icon: a voice wave beside a text cursor">

# Awaaz

**Tap a key. Speak. It's typed.**

<img src="https://img.shields.io/badge/macOS-27-1C1B18?style=flat-square" alt="macOS 27">
<img src="https://img.shields.io/badge/Apple%20Silicon-only-1C1B18?style=flat-square" alt="Apple Silicon only">
<img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square" alt="Swift 6">
<img src="https://img.shields.io/badge/speech-on%20device-AC4E1A?style=flat-square" alt="Speech on device">
<img src="https://img.shields.io/badge/license-MIT-1C1B18?style=flat-square" alt="MIT license">

Dictation for the Mac that never leaves the Mac. Tap a key in any app, say what you mean, and tap it again: Awaaz hears you on device, cleans it up, and pastes it where you were typing.

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/today-dark.png">
  <img src="assets/today-light.png" alt="The Today page: how much you said today, each take with the app it went to, and the words Awaaz learned from your fixes" width="820">
</picture>

</div>

## How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/pill-dark.png">
  <img src="assets/pill-light.png" alt="The pill at the bottom of the screen, showing a take's words and that they were pasted where you pointed" width="420" align="right">
</picture>

1. **Tap** Fn in any app.
2. **Speak.** Your words appear live in a small pill at the bottom of the screen.
3. **Tap again.** Awaaz hears the whole take once more, cleans it up, and pastes it where your cursor was.
4. **Fix a word** after it lands, and Awaaz can learn it for next time.

<br clear="right">

> Everything happens on your Mac: the speech model, the cleanup, and the encrypted history of what you said.

## Install

Awaaz is built from source for now. You need a Mac with macOS 27 on Apple Silicon, Xcode 27, and an Apple Development signing identity in your keychain.

```sh
git clone https://github.com/aamirhullur/awaaz.git && cd awaaz
AWAAZ_FLAVOR=prod AWAAZ_BUNDLE_MODELS=0 script/build.sh
mv dist/Awaaz.app /Applications/
open /Applications/Awaaz.app
```

The build makes `dist/Awaaz.app`, about 23 MB. `mv` will not replace an Awaaz already in `/Applications`: quit it and move the old copy to the Trash first. On a standard (not administrator) account, `mv` into `/Applications` fails with "Permission denied"; drag `dist/Awaaz.app` into Applications in Finder instead, which asks for an administrator's name and password.

This app leaves out its English speech model. The first time it opens, it downloads the model once, 553 MB, from this repo's GitHub releases and checks it against the SHA-256 the app pins; until the model has loaded, English takes use the speech recognizer built into macOS. It also leaves out the speaker models, so a call recorded on the Meetings page keeps everyone on the other side as one voice, Them, instead of sorting them into Speaker 1, Speaker 2 and so on.

`script/release.sh` is the maintainer's install, not this one. It stops unless GitHub has passed the end-to-end tests on the same code. It runs the UI tests, and any of the other tests and the two sanitizers that GitHub has not passed on the same code; it bundles the English model, which needs a merged encoder that `script/unified-shared.sh` installs; and once you type yes at its prompt, it quits Awaaz, replaces `/Applications/Awaaz.app` and deletes its build folders.

## Quick start

1. Open Awaaz. The first launch asks for the Microphone and Accessibility, shows you the key, and starts the English model download.
2. Click into any text field, tap Fn, and say a sentence.
3. Tap Fn again. The sentence is pasted where you clicked, and kept on the Takes page.

## Keys

| Key | Does |
|---|---|
| Tap Fn | starts a take; tap again to paste |
| Escape | cancels the take |
| Control Option Z | undoes the last take |
| Control Option C | copies the last take |

These are the defaults. Turn off Tap to start and stop in Settings, Keys, to hold Fn while you speak and paste when you let go. The dictation key, Undo, Copy and the raw-mode shortcut, which has no default, can all be changed in Settings, Keys.

## Features

- **On device.** English runs on NVIDIA's Parakeet model with CoreML on the Neural Engine; other languages use the speech models built into macOS. No account, no cloud.
- **Works in any app.** It pastes into the focused field, follows a click into another field mid-take, and copies to the clipboard when nothing can take the text.
- **Your words.** A dictionary of words to know, replacements, snippets you say to expand, and spoken commands such as "new line".
- **Learns from fixes.** Correct a misheard word after a paste and Awaaz offers to remember it.
- **Other apps can ask.** Turn it on in Settings and any script or agent on your Mac can have Awaaz transcribe an audio file with the `awaaz` command, over a socket only you can open. Run `awaaz` with no arguments for its usage.
- **A history you own.** Every take is kept in an encrypted database on your Mac and searchable by anything you said.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/takes-dark.png">
  <img src="assets/takes-light.png" alt="The Takes page: the day's takes as a journal, with the ones that did not land ready to paste again" width="820">
</picture>

## Permissions

| Permission | Why |
|---|---|
| Microphone | to hear you during a take, and while you record a meeting. If you turn on "Keep the microphone ready after a take", it also stays open for 5 minutes after each take |
| Accessibility | to paste into the field you were typing in and see where the cursor is |
| System audio | to mute other apps while you dictate, and to hear the other side of a call while you record a meeting |
| Calendar | to name a call after its event. Asked for only if you use it, and Awaaz never changes your calendar |

## Privacy

- Audio and text are processed on your Mac and never leave it. Awaaz uploads nothing.
- Takes are stored in a SQLCipher database under `~/Library/Application Support/Awaaz`, encrypted with a key held by the Mac's Secure Enclave. Saving the audio of takes can be turned off.
- The only downloads are speech models. The app built as in Install downloads its English model once, from a GitHub release of this repo whose SHA-256 the app pins; the app `script/release.sh` installs carries it inside. A model for a language other than English comes from macOS, which fetches it itself.

## Requirements

- macOS 27 on Apple Silicon.
- About 630 MB of disk for the app and its English model, and 553 MB more free while the model downloads.

## Development

Checks run on GitHub CI. A pull request runs the repo lint, the build and tests (`.github/workflows/ci.yml`), and, when it is labeled `e2e`, the end-to-end suites (`.github/workflows/e2e.yml`), which also run on main when the app changes; `gh workflow run CI --ref <branch>` runs CI on any pushed branch. Agents working in this repo build and test only there, as [AGENTS.md](AGENTS.md) says. The table below is for the maintainer at a terminal; agents do not run these.

| Command | Does |
|---|---|
| `script/build.sh && script/run.sh` | builds and opens Awaaz Dev, which runs beside Awaaz with its own data |
| `script/verify.py` | tests, plus Thread and Address Sanitizer, skipping what already passed |
| `script/e2e.sh --i-am-away` | drives the real app end to end, while you are away from the Mac |
| `script/release.sh` | the maintainer's install: verifies, builds with the English model inside, and replaces `/Applications/Awaaz.app` |

`script/build.sh` bundles the English model by default, which needs the merged encoder `script/unified-shared.sh` installs. Without it, add `AWAAZ_BUNDLE_MODELS=0`, as Install does.

The reasons behind the code are in [docs/adr](docs/adr/).

## License

MIT; see [LICENSE](LICENSE). The speech model and copied code keep their own licenses; see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
