# Awaaz for Meet

A Manifest V3 extension for Emdia and Chrome. On a Google Meet call it tells Awaaz, on the same Mac, who is on the call, who is speaking, whether the person is muted, and when they leave, so a meeting's transcript gets people's names. It sends nothing else, and nothing leaves the Mac: the only place it sends to is the `awaaz` helper, through the browser's native messaging. Until that helper is installed it does nothing and logs nothing. Its decisions are in [ADR 0018](../../docs/adr/0018-meet-extension.md).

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
| A person's tile, and in a call | `[data-participant-id]` that holds an audio indicator: `[data-audio-level]`, `.gjg47c`, `.Oaajhc`, `.HX2H7`, `.wEsLMd` or `.OgVli`. Chat, caption and People list rows carry the id too, but no indicator (ADR 0018 D9) | Vexa, anarlog |
| A screen outside the call | a button or heading whose text starts with Ready to join, Join now, Ask to join, Switch here, Asking to be let in, Waiting for the host to let you in, You left the meeting, Rejoin, Return to home screen, Call ended or Meeting ended, or an `aria-label` with waiting room; English only, and a drawn tile wins (ADR 0018 D2) | Vexa (join buttons, waiting and removal text), the Meet emulator in #110 (its waiting and left screens) |
| The person's own tile and name | `data-self-name` on the tile element itself, on one participant only; never inside a tile. Kept for the rest of the call once found (ADR 0018 D4) | meeting-copilot as the emulator's README cites it (on the tile); anarlog and DNA read it inside the tile, which is not trusted because a copy can sit inside every tile |
| A name | the tile's `span.notranslate`, then `.zWGUib` | Vexa, anarlog |
| Speaking | any of `[data-audio-level]` not `0`, `.Oaajhc`, `.HX2H7`, `.wEsLMd`, `.OgVli`, on the tile or inside it | Vexa (the attribute and the classes), anarlog (the classes) |
| Microphone | `[data-is-muted]` whose `aria-label` or `data-tooltip` says microphone, read only as `true` or `false` (ADR 0018 D10) | mutesync, Vexa |

When Meet changes its page, fix the table and the fixtures in `test/fixtures` together, and change the date.

## Known gaps

- Not yet run on a real call. The first live check is the host PR's, on a real Meet call in Emdia.
- The call's start and end rest on an assumption not checked against Meet: Meet never goes from in a call on one meeting code to in a call on another without one of its screens outside a call (ready to join, waiting, left). Whether breakout rooms change the code without such a screen is not known; if they do, the room the person moves to is not read until its next such screen (ADR 0018 D2).
- Those screens are known by their English words. With Meet in another language no call opens, so nothing is sent at all.
- A page already in a call when the extension starts (installed or reloaded mid-call) is not read until the person next joins from a screen outside the call.
- The person is confirmed only by the self name on their tile element itself. If Meet carries it only inside the tile, no `speaking` or `stopped` is ever sent and the roster keeps Meet's label for the person's tile (`You`); while the person's tile is not drawn (self view hidden, or a replaced tile without the self name on itself), no speaking edges are sent.
- The roster is the tiles Meet draws. A large call draws only some tiles, so a person off screen can be missing until Meet draws them. The People panel is not read.
- Meet may stop updating its speaking indicator while its tab is hidden, which would leave no speaking marks for that time.
- The microphone is read only when its label says microphone in English; with Meet in another language no `muted` is sent.
- Two people with the same display name are one name.

## Tests

Node 22 or later. From `Extensions/meet`:

- `npm ci && npm test` runs the unit tests with node's test runner on hand-written fixtures of Meet's page (made-up names, not captures): the roster with chat and captions kept out, speaking edges with no repeats, the person's own tile, mute, the page's phases and the meeting's address, leaving and rejoining, the no-host case, and the manifest's permissions. Plain `node --test` finds the same files.
- `npm run browser` loads the extension in a throwaway headless Chromium with [agent-browser](https://agent-browser.dev), serves the fixtures as `meet.google.com` from this machine, plays a call (join from the waiting screen, a speaker goes quiet, mute, leave, rejoin, a move to another meeting code with the old grid kept and drawn again, the new code's waiting screen and call, navigate away), and prints what a stand-in host received. `npm run browser -- --no-host` checks that with no host nothing is received and nothing is logged. It needs `agent-browser`, `openssl` and Playwright's Chrome for Testing (`npx playwright install chromium`, or `CHROMIUM=<binary>`), never an installed Chrome. It runs headless with its own temporary profile, sends meet.google.com to a server on this machine and makes every other host name fail to resolve, so no window opens and no request leaves the Mac, and it closes its browser and removes its files when done.
