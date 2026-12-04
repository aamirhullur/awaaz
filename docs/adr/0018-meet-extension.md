# ADR 0018: Meet extension

Status: accepted.

Context: The browser extension in `Extensions/meet` that tells Awaaz who is on a Google Meet call and who is speaking: what it reads from Meet's page, when it sends, and how it talks to the native messaging host. The host (the `awaaz` helper's native messaging mode) and how the app uses the names come with their own changes to ADR 0015 and ADR 0017. The message format is in `Extensions/meet/README.md`. Each decision below carries a pointer, `ADR 0018 Dn`, beside the code it governs.

## Decisions

### D1. Every selector is in one table, data attributes and labels before class names

Where: `Extensions/meet/extension/call.js` (SELECTORS)

Meet has no API for its roster or speaking state, so the extension reads the page, and Meet's generated class names change between releases. Each role has its selectors in order, and each carries the date it was last checked. Data attributes (`data-participant-id`, `data-self-name`, `data-is-muted`, `data-audio-level`) and labels come first; class names (`.Oaajhc` and the rest) are the fallback. Speaking is true when any of its selectors matches, since no match is the normal quiet state and cannot tell a stale selector from silence; a tile counts only when it holds one of the audio selectors (D9), and the microphone only when it is labelled as one (D10). The table was checked on 2026-12-04 against three open-source projects that read Meet's page (Vexa's selectors, updated 2026-11-03; anarlog's Meet worker; mutesync's extension), not against a live call: the fixtures are written by hand and no real call is captured. The first live check is the host PR's.

### D2. A call opens only on a step into it from a screen outside it, on one meeting code

Where: `Extensions/meet/extension/call.js` (SELECTORS.outside, pagePhase), `Extensions/meet/extension/content.js` (WATCH, step), `Extensions/meet/extension/manifest.json` (matches)

Meet goes from its home page into a call without loading a new page, so a content script that matched only meeting addresses would never run on a call reached that way. The script therefore loads on every `meet.google.com` page, and off a meeting code (`/xxx-xxxx-xxx`) it watches nothing and only listens for the Navigation API's `currententrychange` (in the headless browser run, 2026-12-04, a `history.pushState` to another code reached it). On a meeting's address the page is in one of four phases: away (no meeting code), outside the call (a screen Meet shows around a call: ready to join, waiting to be let in, or left), in the call (a participant tile, D9, is drawn), or between (neither, as while Meet swaps screens). A tile wins over a screen's words, because Meet can leave lobby text behind in the page (Vexa notes it after a refused knock). A call opens only on a step into the call from an outside phase seen on the same meeting code since the last call ended or the code changed; between phases keep that, away and a new code clear it. The leave, microphone and Present now buttons are on the waiting screen too (Vexa's admission selectors note it), so they say nothing about the phase. The outside screens are known by their words, in English only (`SELECTORS.outside`: Ready to join, Join now, Ask to join, Switch here, Asking to be let in, Waiting for the host to let you in, You left the meeting, Rejoin, Return to home screen, Call ended, Meeting ended, or an `aria-label` with waiting room), from Vexa's selectors and the Meet emulator, PR #110; no source gives a sign for them that holds in every language, and Vexa pins its browser to English for that reason. The phase is checked on every batch of changes the observer sees, not only at the 250 ms reads (D3), so a left screen shown and replaced within one read's wait still ends the call; the observer watches the attributes that decide the phase (participant ids, the audio indicator's attribute and classes, the self name) as well as new elements, since a tile can lose and regain its indicator on the same element. The assumption this rests on: Meet cannot go from in a call on one code to in a call on another without one of those screens. It has not been checked against Meet; breakout rooms move people between rooms, and whether that changes the code without a screen between is not known (Google's help says only that a participant confirms the move). If it does, the room the person moves to is read only after its next screen outside the call. A page that is already in a call when the extension starts, as after the extension is installed or reloaded mid-call, reads nothing until the person next joins from a screen outside the call.

### D3. Reads gather 250 ms after a change, a speaker stops after 1 s quiet, and both share one timer

Where: `Extensions/meet/extension/content.js` (SCAN_DELAY_MS, readAt), `Extensions/meet/extension/call.js` (HOLD_MS, Call.wakeAt)

A MutationObserver wakes the page on change, with no polling, and one read runs 250 ms after the first change, so a page that redraws its audio levels many times a second is read at most four times a second, and a quiet page not at all. On a meeting's address it watches new elements and the few attributes that decide the phase (D2) or carry speaking and mute, whether in a call or not; the phase is checked at each change, and the call read at most four times a second. Meet's speaking indicator flickers between words, and every flicker as a turn would store thousands of marks an hour. A turn ends only after 1 s with no indicator, and its `end` is the first quiet read, so a turn is not stretched by the wait. A change's read and a pending stop's wake go through one scheduler, `readAt`, which keeps one timer for the sooner of the two; a later request never pushes an earlier one back, and the timer is gone when neither is pending. Two timers let a stream of changes and a wake each schedule a read, so one change could be read twice. Times are the read's, so an edge is up to 250 ms late; an indicator that flickers faster than the reads can end a turn up to one read early (blind verifier run, 2026-12-04: `end` 234 to 238 ms before the last flicker). A name is voted over many seconds of a voice's speech, so a quarter second either way does not change it.

### D4. The person's own tile names the roster but never speaks, and is never guessed

Where: `Extensions/meet/extension/call.js` (SELECTORS.selfName, readCall, Call.identify, Call.next)

The person's own voice is the meeting's You track, from their microphone, never the call track whose voices the Meet marks name (ADR 0017). Their speaking marks would only add votes for a name no call voice should get. Their name still goes in the roster, where it helps the meeting's dictionary. Their tile is confirmed only by `data-self-name` on the tile element itself, carried by one participant alone; a self name inside a tile never counts, since a copy of it can sit inside every tile (one open-source reader reports it, and the Meet emulator draws it with `page.selfNameOnEveryTile`) or inside a remote's tile on a first, partial drawing (D12). Once confirmed, the call keeps the person's name from that marker and Meet's label for their tile ("You" in English) for the rest of the call. The id is rebound to another tile only on the same sign, and only once the confirmed tile is no longer drawn. Until the person is confirmed, the call sends no speaking edges and the roster has Meet's labels as drawn, so "You" can be in it. After that, speaking edges are sent only while the confirmed tile is drawn: a replaced tile with no self name on itself could be the person's. Meet's label for the person's tile never names anyone in the roster or a speaking edge. The cost: if Meet carries the self name only inside the person's tile, as anarlog's and DNA's code read it, the call never sends speaking edges, and a person who hides their own tile gets none while it is hidden. A wrong speaking mark puts the person's own speech under a call voice's name, so silence is the better failure.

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

The unit tests need only Node and finish in seconds on a Linux runner, a tenth of the cost of macOS minutes, so they run on each PR and push that touches the extension, even while the repo is private (ADR 0014 D1 holds the macOS job back for cost). The headless browser run needs agent-browser and a browser and stays a by-hand check (`npm run browser`).

### D9. A participant tile is a `data-participant-id` element that holds an audio indicator

Where: `Extensions/meet/extension/call.js` (tiles, SELECTORS.tile, SELECTORS.audio)

Chat messages, captions and the People list can carry `data-participant-id` too, on rows whose text is a message, a caption or a name with "(You)" after it (review of PR #109, 2026-12-04; the Meet emulator's People list). Reading names from any element with the attribute put chat text in the roster. A tile on Meet holds its speaking indicator, `data-audio-level` or one of its classes with the quiet class `gjg47c` among them, and those rows do not, so an element counts as a tile only when it holds one, and a name is read only from the tile's own name element. The People list is not read: it carries no speaking state, and its rows would need their own name rules.

### D10. The microphone's state is read only from a toggle labelled as the microphone, and only as true or false

Where: `Extensions/meet/extension/call.js` (SELECTORS.mic, micMuted), `Extensions/meet/extension/content.js` (currentMute)

The camera's toggle carries `data-is-muted` too, so taking the first toggle reports the camera as the microphone whenever Meet draws them in another order. A toggle counts only when its `aria-label` or `data-tooltip` says microphone, and its value only when it is `true` or `false`; anything else sends no `muted`. A missing mute state leaves Awaaz knowing less; a wrong one tells it the person is silent or speaking when they are not. Meet in a language other than English sends no `muted` (README, Known gaps). A toggle can also lag the call: on a rejoin, a toolbar left over from before still showed the old state when the tiles came back, and the new call's first `muted` was that old state (review of PR #109, round 3, 2026-12-04). So the page remembers the last microphone toggle it saw, as a weak reference so a removed one is not kept alive, and a call's first `muted` waits until its toggle is a different element from that one or shows a different value. A toggle Meet draws new for the call, as when it replaces the waiting screen, is read at once.

### D11. A screen outside the call, a new meeting code or leaving the meeting's address ends the call

Where: `Extensions/meet/extension/call.js` (Call.enter, Call.end)

A call ends at the first phase (D2) that says it is over: a screen outside the call, the address's meeting code changing, or the address leaving a meeting. It ends with a `stopped` for each open turn and then `left`, and its port closes; a call that never sent its roster ends without a word, so the host's first message is always a roster. A grid that disappears with no screen in its place is a between phase and ends nothing, so a redraw does not split a call. After a new code, nothing opens until Meet shows a screen outside the call on that code, whatever tiles are drawn: the old grid kept, drawn again as new elements, or a new grid drawn at once. The next call opens its own port, so the browser starts a new host for it, and starts from an empty roster, mute state and own tile.

### D12. Rejected: telling calls and the person apart by their tiles

Where: none; D2, D4 and D11 replaced it

Two review rounds on PR #109 (2026-12-04) built call boundaries and the person's identity from tiles. Round 2 ended a call on a new meeting code and opened the next once no tile from the old call was drawn as the same element with the same participant id, and took a self name inside a tile as the person's when it was on one of at least two participants. Round 3 broke each with a page sequence: the old grid drawn again under the new code as new elements with the old ids opened a call with the old roster and speakers; a new grid drawn in the same moment as the address change was recorded as the old one and never read; a copy of the self name inside Priya's tile on a first drawing of two tiles named Priya as the person; tiles that lost and regained their audio attributes on the same elements, and a left screen replaced within 250 ms, both slipped between reads. Each fix closed one sequence and left the next, because a tile's element, id and inner markers say nothing about which call it belongs to or whose it is. So the boundaries come from the screens around a call (D2, D11) and the person only from the self name on their tile itself (D4).
