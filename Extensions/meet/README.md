# Awaaz for Meet

A Manifest V3 extension for Emdia and Chrome. On a Google Meet call it tells Awaaz, on the same Mac, who is on the call, who is speaking, whether the person is muted, and when they leave, so a meeting's transcript gets people's names. It sends nothing else, and nothing leaves the Mac: the only place it sends to is the `awaaz` helper, through the browser's native messaging. Until that helper is installed it does nothing and logs nothing. Its decisions are in [ADR 0018](../../docs/adr/0018-meet-extension.md).

## Load it unpacked

1. Open the browser's extensions page (`chrome://extensions` in Chrome and in Emdia).
2. Turn on Developer mode.
3. Load unpacked, and pick `Extensions/meet/extension` (the folder with `manifest.json`, not `Extensions/meet`).

The id is always `blcliebjnpmobfcgbkaaoobiebhcjmoa`, wherever the folder is, because the manifest carries a fixed public key. It asks for native messaging only, and runs only on `https://meet.google.com/*`. After a change to its files, press its reload button and reload the Meet tab.

## The host

The native messaging host is named `com.razah.awaaz.meet`. Its manifest goes in the browser's `NativeMessagingHosts` folder (for Chrome, `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.razah.awaaz.meet.json`; Emdia has its own folder beside its profile):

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

- The browser starts one host process per call, when the person joins, and passes `chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/` as its first argument. Two calls in two tabs are two processes.
- Each message is a 32-bit length in the Mac's byte order (little-endian), then that many bytes of UTF-8 JSON. The first message is always a `roster`.
- The host never needs to answer; anything it writes is ignored.
- `left` is the last message. The host ends itself after it. The extension never closes the connection, because the browser drops messages still queued to a host it closes (ADR 0018 D6). If input ends without a `left` (the browser quit, the extension was reloaded), treat it as `left` at that moment and close any open turn then.
- If the host exits mid-call, the page stops watching until it is reloaded.

## Messages

Times are milliseconds since 1970 on the browser's clock (`Date.now()`), as JSON numbers.

| Message | Sent when |
|---|---|
| `{"type":"roster","code":"abc-defg-hij","names":["Ada Okafor","Priya Raman"]}` | On joining, and each time the set of names Meet draws changes. `names` is sorted and has no repeats; it includes the person. `code` is the meeting code from the address, left out when the address has none. |
| `{"type":"muted","value":true}` | On joining, and each time the person's microphone toggles. |
| `{"type":"speaking","name":"Ada Okafor","start":1796406303411}` | Meet shows someone other than the person speaking. |
| `{"type":"stopped","name":"Ada Okafor","end":1796406304213}` | That person has been quiet for 1 s; `end` is when they went quiet, not when the second ran out. |
| `{"type":"left"}` | The person left the call, or the tab closed or went to another page mid-call. |

For each name, `speaking` and `stopped` alternate, starting with `speaking`, and `end` is never before `start`. Every open turn gets its `stopped` before `left`. No other key or message is ever sent: no chat, no captions, no participant ids, no address beyond the meeting code, no pictures.

## Selectors

Meet has no public API for this, so the extension reads the page. Every selector is in one table, `SELECTORS` in `extension/call.js`, tried in order: data attributes and labels before class names, since Meet's class names change. None of these has been checked on a live call yet; each was checked on 2026-12-04 against three open-source projects that read Meet's page: Vexa's Meet selectors (updated 2026-11-03), anarlog's Meet worker, and mutesync's extension.

| Role | Selectors, in order | Where it comes from |
|---|---|---|
| In a call | `[data-participant-id]`, then a Share screen or Present now button | Vexa: tiles appear only once admitted; the leave and microphone buttons are on the waiting screen too |
| A person's tile | `[data-participant-id]` | Vexa, anarlog |
| The person's own name | the `data-self-name` attribute on their tile | anarlog |
| A name | `span.notranslate`, then `.zWGUib` | Vexa, anarlog |
| Speaking | any of `[data-audio-level]` not `0`, `.Oaajhc`, `.HX2H7`, `.wEsLMd`, `.OgVli`, on the tile or inside it | Vexa (the attribute and the classes), anarlog (the classes) |
| Microphone | `[data-is-muted]` labelled microphone, then the first `[data-is-muted]` | mutesync, Vexa |

When Meet changes its page, fix the table and the fixtures in `test/fixtures` together, and change the date.

## Known gaps

- Not yet run on a real call. The first live check is the host PR's, on a real Meet call in Emdia.
- The roster is the tiles Meet draws, plus the People panel's rows when it is open if they carry the same `data-participant-id` (assumed, not checked). A large call draws only some tiles, so a person off screen can be missing until Meet draws them.
- Meet may stop updating its speaking indicator while its tab is hidden, which would leave no speaking marks for that time.
- The Share screen and Present now fallbacks match English labels only. The microphone falls back to the first toggle, which is the microphone in the order Meet draws them.
- Two people with the same display name are one name.

## Tests

Node 22 or later. From `Extensions/meet`:

- `npm ci && npm test` runs the unit tests with node's test runner on hand-written fixtures of Meet's page (made-up names, not captures): the roster, speaking edges with no repeats, mute, leaving, the no-host case, and the manifest's permissions.
- `npm run browser` loads the extension in a throwaway headless Chromium with [agent-browser](https://agent-browser.dev), serves the fixtures as `meet.google.com` from this machine, plays a call (join, a speaker goes quiet, mute, leave, rejoin, navigate away), and prints what a stand-in host received. `npm run browser -- --no-host` checks that with no host nothing is received and nothing is logged. It needs `agent-browser`, `openssl` and Playwright's Chrome for Testing (`npx playwright install chromium`, or `CHROMIUM=<binary>`), never an installed Chrome. It runs headless with its own temporary profile, sends meet.google.com to a server on this machine and makes every other host name fail to resolve, so no window opens and no request leaves the Mac, and it closes its browser and removes its files when done.
