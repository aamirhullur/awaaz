# ADR 0018: Meet extension

Status: accepted.

Context: The browser extension in `Extensions/meet` that tells Awaaz who is on a Google Meet call and who is speaking: what it reads from Meet's page, when it sends, and how it talks to the native messaging host. The host (the `awaaz` helper's native messaging mode) and how the app uses the names come with their own changes to ADR 0015 and ADR 0017. The message format is in `Extensions/meet/README.md`. Each decision below carries a pointer, `ADR 0018 Dn`, beside the code it governs.

## Decisions

### D1. Every selector is in one table, data attributes and labels before class names

Where: `Extensions/meet/extension/call.js` (SELECTORS)

Meet has no API for its roster or speaking state, so the extension reads the page, and Meet's generated class names change between releases. Each role has its selectors in order, and each carries the date it was last checked. Data attributes (`data-participant-id`, `data-self-name`, `data-is-muted`, `data-audio-level`) and labels come first; class names (`.Oaajhc` and the rest) are the fallback. Speaking is true when any of its selectors matches, since no match is the normal quiet state and cannot tell a stale selector from silence; every other role takes the first selector that finds something. The table was checked on 2026-12-04 against three open-source projects that read Meet's page (Vexa's selectors, updated 2026-11-03; anarlog's Meet worker; mutesync's extension), not against a live call: the fixtures are written by hand and no real call is captured. The first live check is the host PR's.

### D2. In a call means a participant tile is drawn

Where: `Extensions/meet/extension/call.js` (readCall)

The leave and microphone buttons are on the waiting screen too (Vexa's admission selectors note it), so their presence would start a call while the person is still waiting to be let in. Tiles with `data-participant-id` appear only once admitted. Leaving is the same read turning false: the tiles are gone, as on the page Meet shows after leaving.

### D3. Reads gather 250 ms after a change, and a speaker stops after 1 s quiet

Where: `Extensions/meet/extension/content.js` (SCAN_DELAY_MS), `Extensions/meet/extension/call.js` (HOLD_MS, Call.wakeAt)

A MutationObserver wakes the page on change, with no polling, and one read runs 250 ms after the first change, so a page that redraws its audio levels many times a second is read at most four times a second, and a quiet page not at all. Before a call it watches only for new elements; in a call it also watches the few attributes that carry speaking and mute. Meet's speaking indicator flickers between words, and every flicker as a turn would store thousands of marks an hour. A turn ends only after 1 s with no indicator, and its `end` is the first quiet read, so a turn is not stretched by the wait. The wait needs one timer, set only while a stop is pending and cleared when none is. Times are the read's, so an edge is up to 250 ms late; an indicator that flickers faster than the reads can end a turn up to one read early (blind verifier run, 2026-12-04: `end` 234 to 238 ms before the last flicker). A name is voted over many seconds of a voice's speech, so a quarter second either way does not change it.

### D4. The person's own tile names the roster but never speaks

Where: `Extensions/meet/extension/call.js` (readCall)

The person's own voice is the meeting's You track, from their microphone, never the call track whose voices the Meet marks name (ADR 0017). Their speaking marks would only add votes for a name no call voice should get. Their name still goes in the roster, where it helps the meeting's dictionary.

### D5. One host connection per call, opened on joining; no host means the page stops and logs nothing

Where: `Extensions/meet/extension/content.js` (send, stop), `Extensions/meet/extension/background.js` (onConnect), `Extensions/meet/extension/manifest.json` (minimum_chrome_version)

The page opens its port to the service worker on its first message, the roster sent on joining, and the worker opens the native connection for that port, so the browser starts the helper only for a call, never for a visit to Meet's home page, and each call is its own host process. With no host installed, the native connection closes at once; the worker reads `chrome.runtime.lastError` so the browser logs nothing, and hangs up on the page, which disconnects its observer and clears its timers for the rest of the page's life. Measured in the headless browser run (2026-12-04): without that read the browser logs "Unchecked runtime.lastError: Specified native messaging host not found."; with it, nothing. An open native connection keeps the service worker alive from Chrome 105, hence the manifest's minimum.

### D6. The worker never closes the host; the host ends itself after left

Where: `Extensions/meet/extension/background.js` (page.onDisconnect)

When a tab closed or navigated mid-call, the worker posted the open turns' `stopped`, then `left`, then closed the native connection. In the headless browser run (2026-12-04) the host got the two `stopped` lines and never the `left`: the browser drops messages still queued to a host whose connection is closed. So the worker never closes it. `left` is the last message, the host exits after it, and the browser closes the connection then. A host that sees its input end without `left` (the browser quit, the extension reloaded) treats that as `left`.

### D7. The manifest's key fixes the extension id

Where: `Extensions/meet/extension/manifest.json` (key), `Extensions/meet/test/manifest.test.js`

The host's manifest must name the extension's origin exactly in `allowed_origins`, and an unpacked extension's id otherwise comes from the folder it was loaded from, which differs on every Mac. The `key` field holds a public key whose id is `blcliebjnpmobfcgbkaaoobiebhcjmoa`. Its private key was not kept: it is needed only to pack the extension as a file, and a store listing would bring its own key and id, with this decision changed then.

### D8. The extension's tests run on Linux on each change to it

Where: `.github/workflows/meet-extension.yml`

The unit tests need only Node and finish in seconds on a Linux runner, a tenth of the cost of macOS minutes, so they run on each PR and push that touches the extension, even while the repo is private (ADR 0014 D1 holds the macOS job back for cost). The main CI job skips changes only to `Extensions/meet`, which no Swift target reads. The headless browser run needs agent-browser and a browser and stays a by-hand check (`npm run browser`).
