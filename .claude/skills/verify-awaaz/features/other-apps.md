# Other apps' requests and their switches

Other apps (scripts through the `awaaz` command, and the Meet extension) can ask Awaaz for things, each kind behind its own switch under Settings, General, Other apps: Hear audio files, Read takes and meetings, Change dictionary, Control recording, Names from Meet. Recent requests lists what was asked, newest first, without content.

## Sub-features

- `switches` one switch per kind, all off on a fresh install; with every switch off there is no socket.
- `served-and-refused` a request is served only behind its own switch; the others are refused with a line naming the switch that is off.
- `recent-requests` Recent requests shows the kinds asked, newest first, at most twenty, never their content.
- `hear-file` awaaz transcribe <file> hears an audio file and prints its words.
- `status` awaaz status says whether a request would be answered.
- `meet-names` with Names from Meet on, the Meet extension names who is on a Google Meet call; turning it off ends those calls' names at once.
- `meeting-first` a call's Stop goes ahead of a file being heard: the request is answered cancelled, and Stop ends.

## How to get to it (user POV)

- Settings, General, Other apps: the switches (`settings.general.otherApps.<kind>`) and Recent requests (`settings.general.recentRequests`).
- A terminal: `awaaz status`, `awaaz transcribe <file>`, `awaaz meetings ...`.
- The Meet extension in a browser, with Names from Meet on.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- For the switches: `$H launch apps --open takes` (all switches off), Settings open on General; the person is away. For requests only: `$H launch apps --e2e-answers-other-apps` (Hear audio files and Read takes and meetings on), windowless.

- **Off means no socket.** In the all-off run, `$H doctor <run>` says `socket: none`, and `$H awaaz <run> status` exits non-zero naming the switches.
- **One switch.** Turn on `settings.general.otherApps.readTakes` with `agent-desktop check @<ref>`. Within 5 s the socket exists; `$H awaaz <run> meetings list` exits 0.
- **Refused kind.** With only that switch on, `$H awaaz <run> transcribe <a short audio file>` exits non-zero with `Hear audio files is off in Awaaz Settings, General, Other apps.`
- **Recent requests.** `settings.general.recentRequests` lists the meetings read and the refused file request, newest first, and shows no meeting text or file name.
- **Hear a file.** Turn on Hear audio files and run `$H awaaz <run> transcribe <file>`. Exit 0 and the E2E app's heard words (`--e2e-heard`, or its default).
- **Meeting first.** With `--e2e-meeting`, record, start `$H awaaz <run> transcribe <a long file>` in the background, then End the call. End finishes within 5 s and the transcribe transcript in `awaaz.txt` ends cancelled.
- **Proof.** Screenshots of the switches and Recent requests before and after; `awaaz.txt` with every request and exit code.
- **Cross-feature.** X1: hold the Other apps settings open 10 s during a call while pulse runs; X2: a dictation press while a file is being heard goes first; X3: quit while a file is heard, the client gets an answer, not a hang; X5: requests under load.

## Gotchas

- Use a made-up audio file you generate (for example with `say -o <file>.aiff` to a file only, never to the speakers); never a real recording.
- Names from Meet needs the Meet extension and a browser; drive it with `script/emulate-meet.sh` and its own tests, not with a browser window on the person's screen.
- The E2E recognizer hears fixed words, so a file's content is not checked here; the real engine is covered by the model suites.
- Coverage: `OtherAppsTests` (served behind its own switch, no socket when all off, recent requests), `OffscreenUI/OtherAppsSnapshots/` offscreen, `MeetSwitchTests` and the remote suites, `RemoteMeetings/withTheSwitchOffTheCommandNamesIt`. No E2E test flips a switch in the running app. Not covered: switches during a call with a held window (X1), a press during a file request in the running app (X2), quit during a request (X3), under load (X5).
