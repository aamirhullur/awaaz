# Awaaz for Meet

A Manifest V3 extension for Emdia and Chrome, version 121 or later. On a Google Meet call it tells Awaaz, on the same Mac, who is on the call, who is speaking, whether the person is muted, and when they leave, so a meeting's transcript gets people's names. It sends nothing else, and nothing leaves the Mac: the only place it sends to is the `awaaz` helper, through the browser's native messaging. Until that helper is installed it does nothing and logs nothing. Its decisions are in [ADR 0018](../../docs/adr/0018-meet-extension.md).

## Load it unpacked

1. Open the browser's extensions page (`chrome://extensions` in Chrome and in Emdia).
2. Turn on Developer mode.
3. Load unpacked, and pick `Extensions/meet/extension` (the folder with `manifest.json`, not `Extensions/meet`).

The id is always `blcliebjnpmobfcgbkaaoobiebhcjmoa`, wherever the folder is, because the manifest carries a fixed public key. It asks for native messaging only. Its script loads on `https://meet.google.com/*`, so it follows Meet from its home page into a call without a reload, and it reads nothing until the address is a meeting's, `meet.google.com/xxx-xxxx-xxx` (ADR 0018 D2). After a change to its files, press its reload button and reload the Meet tab.

## The host

The native messaging host is named `com.razah.awaaz.meet`. Its manifest goes in the browser's `NativeMessagingHosts` folder: for Chrome, `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.razah.awaaz.meet.json`. Emdia keeps its own `NativeMessagingHosts` folder inside its user data folder under `~/Library/Application Support`; the host PR names it.

```json
{
  "name": "com.razah.awaaz.meet",
  "description": "Awaaz: names from Google Meet",
  "path": "/Applications/Awaaz.app/Contents/Helpers/awaaz",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/"]
}
```

What the host can count on:

- The browser starts one host process per call, when the person joins from one of Meet's screens outside the call (ready to join, waiting to be let in, left), and passes `chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/` as its first argument. Two calls in two tabs are two processes, and a tab that moves to another meeting code ends the old call with `left`, then starts a new process for the new one once the person joins it from such a screen (ADR 0018 D2, D11).
- Each message is a 32-bit length in the Mac's byte order (little-endian), then that many bytes of UTF-8 JSON. The first message is always a `roster`.
- The host never needs to answer, and the extension ignores any message it sends. The browser reads the host's standard output as framed messages and drops the connection on anything else (a plain text line arrives as a length of 1953722216 bytes and ends the call's connection at once), so the host writes nothing to standard output and logs to standard error or `os_log`.
- `left` is the last message. The host must exit after it: the extension never closes the connection, because the browser drops messages still queued to a host it closes (ADR 0018 D6), so a host that stays keeps its process for the life of the browser. If input ends without a `left` (the browser quit, the extension was reloaded), treat it as `left` at that moment and close any open turn then.
- If the host exits mid-call, the page stops watching until it is reloaded.

## Messages

Times are milliseconds since 1970 on the browser's clock (`Date.now()`), as JSON numbers. A time is when the extension read the page, which is up to about 250 ms after Meet drew the change (ADR 0018 D3). Use `start` and `end`, not when a message arrives: the browser can run the page's timers late, and a `stopped` was once seen 4.8 s after its `end` instead of 1 s.

| Message | Sent when |
|---|---|
| `{"type":"roster","code":"abc-defg-hij","names":["Ada Okafor","Priya Raman"]}` | On joining, and each time the set of names Meet draws changes. `names` is sorted by character code (capitals before lower case) and has no repeats; it includes the person, by the self name on their own tile, once that confirms them (ADR 0018 D4), and keeps it for the call even while their tile is not drawn; until then it has Meet's label for their tile instead, `You` in English. `code` is the meeting code from the address, always present. |
| `{"type":"muted","value":true}` | On joining, and each time the person's microphone toggles. Never sent when the microphone toggle cannot be read; on a rejoin, held until the toggle is drawn new or changes (ADR 0018 D10). |
| `{"type":"speaking","name":"Ada Okafor","start":1796406303411}` | Meet shows someone other than the person speaking. Sent only while the person's own tile is confirmed and drawn (ADR 0018 D4); `You` is never a speaker. |
| `{"type":"stopped","name":"Ada Okafor","end":1796406304213}` | That person has been quiet for 1 s; `end` is when they went quiet, not when the second ran out. |
| `{"type":"left"}` | Meet showed a screen outside the call, the address moved to another meeting or off a meeting, or the tab closed or went to another page mid-call. Not sent for a call whose roster was never sent. |

For each name, `speaking` and `stopped` alternate, starting with `speaking`, and `end` is never before `start`. Every open turn gets its `stopped` before `left`. A `stopped` can name someone the latest roster no longer has: when a person who is speaking leaves or is renamed, the new roster comes first and their `stopped` about a second later, and on a rename the new name's `speaking` can come before the old name's `stopped`. No other key or message is ever sent: no chat, no captions, no participant ids, no address beyond the meeting code, no pictures.

## Selectors

Meet has no public API for this, so the extension reads the page. Every selector is in one table, `SELECTORS` in `extension/call.js`, tried in order: data attributes and labels before class names, since Meet's class names change. None of these has been checked on a live call yet; each was checked on 2026-12-04 against three open-source projects that read Meet's page: Vexa's Meet selectors (updated 2026-11-03), anarlog's Meet worker, and mutesync's extension.

| Role | Selectors, in order | Where it comes from |
|---|---|---|
| A person's tile, and in a call | `[data-participant-id]` that holds an audio indicator: `[data-audio-level]`, `.gjg47c`, `.Oaajhc`, `.HX2H7`, `.wEsLMd` or `.OgVli`, and that the browser draws (shown, with a box of some size). Chat, caption and People list rows carry the id too, but no indicator (ADR 0018 D9) | Vexa, anarlog |
| A screen outside the call | a drawn `h1`, `h2`, heading, button or `role="button"` whose whole text or whole `aria-label` is one of: Ready to join, Join now, Ask to join, Switch here, Asking to be let in, You'll join the call when someone lets you in, Waiting for the host to let you in, No one responded to your request to join the call, You can't join this video call, You left the meeting, Rejoin, Return to home screen, Call ended, Meeting ended, Meeting has ended, This meeting has ended. Spaces, a typographic apostrophe and closing punctuation aside; never inside a tile, a chat message, `aside`, `complementary` or `log`; English only, and a drawn tile wins (ADR 0018 D2) | Vexa (join buttons, waiting, refusal and removal text), the Meet emulator in #110 (its waiting and left screens) |
| The person's own tile and name | `data-self-name`, not empty, on the tile element itself, on one drawn participant only; never inside a tile. Kept for the rest of the call once found; moves to another tile only on the same name once the first is gone (ADR 0018 D4) | meeting-copilot as the emulator's README cites it (on the tile); anarlog and DNA read it inside the tile, which is not trusted because a copy can sit inside every tile |
| Meet's word for the person's tile | `You`, never a roster name or a speaker once the person is confirmed, with any label their own tile showed (ADR 0018 D4) | Vexa, the Meet emulator in #110 |
| A name | the tile's `span.notranslate`, then `.zWGUib` | Vexa, anarlog |
| Speaking | any of `[data-audio-level]` not `0`, `.Oaajhc`, `.HX2H7`, `.wEsLMd`, `.OgVli`, on the tile or inside it | Vexa (the attribute and the classes), anarlog (the classes) |
| Microphone | `[data-is-muted]` whose `aria-label` or `data-tooltip` says microphone, read only as `true` or `false` (ADR 0018 D10) | mutesync, Vexa |

When Meet changes its page, fix the table and the fixtures in `test/fixtures` together, and change the date.

## Known gaps

- Not yet run on a real call. The first live check, with the recorder build (see Recorder), waits on the owner's approval.
- The call's start and end rest on an assumption not checked against Meet: Meet never goes from in a call on one meeting code to in a call on another without one of its screens outside a call (ready to join, waiting, left). Whether breakout rooms change the code without such a screen is not known; if they do, the room the person moves to is not read until its next such screen (ADR 0018 D2).
- Those screens are known by their English words, as the whole text of a heading or button. With Meet in another language no call opens, so nothing is sent at all. If Meet puts an icon's name in a button's text (as icon fonts do), that button is not matched either; headings are.
- A page already in a call when the extension starts (installed or reloaded mid-call) is not read until the person next joins from a screen outside the call.
- The person is confirmed only by the self name on their tile element itself. If Meet carries it only inside the tile, no `speaking` or `stopped` is ever sent and the roster keeps Meet's label for the person's tile (`You`); while the person's tile is not drawn (self view hidden, or a replaced tile without the self name on itself), no speaking edges are sent.
- The roster is the tiles Meet draws. A large call draws only some tiles, so a person off screen can be missing until Meet draws them. The People panel is not read.
- Meet may stop updating its speaking indicator while its tab is hidden, which would leave no speaking marks for that time.
- The microphone is read only when its label says microphone in English; with Meet in another language no `muted` is sent.
- Two people with the same display name are one name, and a remote with the person's own name never gets a speaking edge.
- In another language Meet's word for the person's tile (`You` in English) is not known; only the labels the person's confirmed tile showed are kept out of the roster.

Needs real Meet evidence. Each of these breaks the extension in a page sequence written by hand (review of PR #109, round 4), and is left until a recording of real Meet (see Recorder) shows whether Meet ever does it:
- After a move to another meeting code and its waiting screen, the old call's grid mounted again with live audio indicators opens a call with the old roster and speakers under the new code.
- A left screen inserted and replaced within one browser task is never seen, because the observer reports only the end state; the next call's messages would go out on the old connection.
- A copy of the old microphone toggle, drawn new with the old value, sends the old mute state on a rejoin.
- A tile is drawn only if its own element has a box; one drawn with `display: contents` would never count, and no call would open.

## Recorder (development only)

`recorder/` builds a separate copy of the extension that also logs what the page did and what the extension decided, for checking these rules against a real call (ADR 0018 D13). It is never part of `extension/`, and a test checks that.

- `node recorder/build.mjs <empty folder>` writes the recorder build: the extension's own files unchanged, plus `recorder-markup.js` and `recorder-page.js` (between `call.js` and `content.js`) and `recorder-worker.js` (loads `background.js`, `call.js` and `recorder-markup.js`, then adds to it). Its name says dev only; its id is the same.
- It sends its log over native messaging to `com.razah.awaaz.meet.recorder`. `recorder/host.mjs <file>` is that host: it appends each entry to the file as a line of JSON. Install it in the throwaway profile's `NativeMessagingHosts` beside the stand-in Awaaz host, as `browser/run.sh` does; with no recorder host the build records nothing and logs nothing.
- Each entry: the meeting code as `c1` and the phase; the screen matched (its words, tag and role); each tile as `p1`, `p2` with whether it is drawn, its self name as an alias (`n1`) with whether it was empty and whether it matches the first self name seen, how many copies sit inside it, whether it speaks, and whether its label is Meet's word for the person; the microphone; the observer batches, summed into at most one entry a second with counts and the max and total time of the phase check, the page read and the change count; every message the extension sent, with each name as `n1`, `n2` (the person's own as `n1 (self)`) and the code as `c1`, and when its connection opened and closed. Aliases follow the order of first sight and hold for one worker's life; an `aliases new` entry marks a restart. No name, no meeting code, no chat or caption text, no other label, no participant id, nothing sent anywhere but that file (ADR 0018 D13). The worker writes only what its table of fields allows (numbers, true or false, fixed words, aliases); anything else is dropped and counted in `dropped`, and an entry of an unknown kind is logged as `unknown`. A `dropped` or `unknown` in a log means the page script sent something the table does not know: fix the table, not the log.
- The recorder build keeps the extension's id, so its recorder host admits the shipped extension too: install that host only in a throwaway profile.
- Markup snapshots (ADR 0018 D14): at each change of the page entry, each tile, the microphone toggle and each known Meet sentence (the lobby's "Please wait until a meeting host brings you into the call" among them) as a tree of tags, class tokens, ARIA and `data-*` attributes, drawn state and `display`, with four ancestors. Every other text and attribute value is a hash, written as a name's alias (`n1`) when it is one, else a text alias (`t1`); an `aliases same n1 = t2` entry says a text seen earlier was that name.
- `RECORD=<file> npm run browser` runs the fixture call with the recorder build, and `node recorder/summary.mjs <file>` prints a log as a timeline; `--markup` adds each snapshot's trees.
- A guest browser for a real Meet check gets a throwaway profile, `--use-mock-keychain --password-store=basic` (without them Chrome for Testing asks macOS for its keychain item), fake media devices, `--mute-audio`, and no remote debugging or automation flags: Meet's bot check turns those away, and a person clicks its buttons.

## Tests

Node 22 or later. From `Extensions/meet`:

- `npm ci && npm test` runs the unit tests with node's test runner on hand-written fixtures of Meet's page (made-up names, not captures): the roster with chat and captions kept out, speaking edges with no repeats, the person's own tile, mute, the page's phases and the meeting's address, leaving and rejoining, the no-host case, the manifest's permissions, and the recorder: its build, what it logs and keeps out, its worker and host. Tests model the browser's layout on the fixtures (`hidden`, `display: none`, `visibility: hidden`, a zero width or height), which linkedom does not have. Plain `node --test` finds the same files.
- `npm run browser` loads the extension in a throwaway headless Chromium with [agent-browser](https://agent-browser.dev), serves the fixtures as `meet.google.com` from this machine, plays a call (join from the waiting screen, a chat heading and a button that start with a screen's words while the grid is redrawn, a speaker goes quiet, mute, leave with the grid hidden under the left screen, rejoin, a move to another meeting code with the old grid kept and drawn again, the new code's waiting screen and call, a heading whose text alone turns into the left screen's, rejoin, navigate away), and prints what a stand-in host received. `npm run browser -- --no-host` checks that with no host nothing is received and nothing is logged. It needs `agent-browser`, `openssl` and Playwright's Chrome for Testing (`npx playwright install chromium`, or `CHROMIUM=<binary>`), never an installed Chrome. It runs headless with its own temporary profile, sends meet.google.com to a server on this machine and makes every other host name fail to resolve, so no window opens and no request leaves the Mac, and it closes its browser and removes its files when done.
