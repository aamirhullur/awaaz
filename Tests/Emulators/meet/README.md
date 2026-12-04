# Meet emulator

A fake Google Meet call on this machine, for testing Meetings without a real call. One scenario file says who is on the call, who speaks when, who mutes, and when the person leaves; the emulator serves a call page whose markup carries the names, labels and attributes that browser extensions read on Meet's call page, and plays the timeline in real time or under a clock a test moves. It follows the pattern of [vercel-labs/emulate](https://github.com/vercel-labs/emulate): a local, deterministic stand-in for a real service, seeded from a file, with a CLI, a node API and an HTTP control surface. It uses only node's built-in modules, listens on 127.0.0.1, and never contacts meet.google.com or any other host. Its decisions are ADR 0013 D328 to D332 and D339.

## Run it

```bash
script/emulate-meet.sh --scenario Tests/Emulators/meet/scenarios/standup.json
```

It prints the call's address (`http://127.0.0.1:4100/qrs-tuvw-xyz`) and plays the call as written. Open the address in a browser to watch it. It always listens on 127.0.0.1. Options: `--port <n>` (default 4100, 0 picks a free one), `--clock real|manual` (default real), and `--tls-key <file> --tls-cert <file>` to serve HTTPS (see Using it from the extension tests). Ctrl-C stops it.

## Scenarios

A scenario is one JSON file. Two examples sit in `scenarios/`: `standup.json`, three people for 42 s, and `big-call.json`, ten people with overlapping speech, a late joiner and someone leaving early. Every name in them is made up.

```json
{
  "meeting": { "code": "qrs-tuvw-xyz", "title": "Team standup" },
  "self": { "name": "Jordan Ellis" },
  "participants": [
    { "id": "mira", "name": "Mira Castellanos" },
    { "id": "kofi", "name": "Kofi Mensah", "muted": true }
  ],
  "timeline": [
    { "at": "0s", "join": ["mira", "kofi"] },
    { "at": "2s", "join": "self" },
    { "from": "4s", "to": "14s", "speak": "mira", "say": "Yesterday I finished the export screen." },
    { "at": "14s", "unmute": "kofi" },
    { "at": "34s", "mute": "self" },
    { "at": "42s", "leave": "self" }
  ],
  "page": { "peoplePanel": false, "selfNameOnEveryTile": false }
}
```

| Key | Meaning |
|---|---|
| `meeting.code` | The meeting code, `xxx-xxxx-xxx`; the call page is served at `/<code>`. |
| `meeting.title` | Optional; carried in `data-meeting-title`. |
| `self` | The person using the browser: `name`, and `muted` for the microphone at the start (default false). Timeline entries call them `self`. |
| `self.prejoin` | Start on Meet's pre-join screen, "Ready to join?", instead of the waiting screen (default false). Only a click on its button leaves it: "Ask to join" when the timeline's next `join` or `leave` of `self` is a join, which moves to the waiting screen until that join lets them in, and "Join now" otherwise (a leave of `self` comes first, so the scenario meant them in the call, or there is no more of either), which joins at once. A `join` or `leave` of `self` in the timeline while the page is still on the pre-join screen is skipped, since no one is let in who has not asked; a `mute` or `unmute` applies, as the mic button is there (ADR 0013 D339). |
| `participants` | Everyone else: `id` (lowercase, used in the timeline), `name` (shown on Meet), `muted` at the start. |
| `{ "at": t, "join": who }` | `who` (an id, `self`, or a list) joins. Before `self` joins, the page is Meet's waiting screen; each join is a new participant id, as a rejoin is on Meet. |
| `{ "at": t, "leave": who }` | `who` leaves. When `self` leaves, the page turns into Meet's "You left the meeting" screen. |
| `{ "at": t, "mute": who }`, `unmute` | `who`'s microphone turns off or on. For `self` it is the mic button in the toolbar; for others, a muted mark on their tile and people row. |
| `{ "from": t1, "to": t2, "speak": who, "say": text }` | `who` is shown speaking from `t1` up to, not including, `t2`. `say` is optional (see Audio hook). |
| `page.peoplePanel` | Start with the People list open (default false; its button opens and closes it). |
| `page.selfNameOnEveryTile` | Put `data-self-name` inside every tile, as some Meet builds are reported to (ADR 0013 D330). |

Each move of `self` is allowed only from the screens Meet offers it on, from the timeline, the page or both; any other is skipped when the timeline has it and refused with 409 when the page sends it (ADR 0013 D339):

| Screen | Mute, unmute | Ask to join | Join | Leave |
|---|---|---|---|---|
| Pre-join (`prejoin`) | both | page, to the waiting screen | page, into the call | none |
| Waiting (`lobby`) | both | none | timeline (being let in), into the call | page (Leave call), to the left screen of someone never let in |
| Call | both | none | none | both, to the left screen |
| Left (`left`) | none | none | both (Rejoin), into the call | none |
| Left, never let in (`phase` reads `left`) | none | none | page (Rejoin), to the waiting screen, asking again | none |

Both left screens draw the same "You left the meeting". The host cannot let in someone who has left, so after leaving the waiting screen a scripted `join` of `self` is skipped, and Rejoin asks again; the next scripted join lets them in. A scripted `leave` of `self` applies only from the call, and a scenario with one anywhere else fails to load, naming the entry.

Times are milliseconds as numbers, or strings such as `"250ms"`, `"1.5s"`, `"1m30s"` or `"1:30"`, up to 2^53 - 1 ms; a larger one fails, naming its field. Entries at the same time apply in file order. A scenario that could not happen on Meet fails when it loads, naming the entry: an unknown key or id, joining twice, leaving when absent, speaking while muted or absent, muting or leaving mid-sentence, or one person in two spans at once (ADR 0013 D332).

## The clock and the HTTP controls

With `--clock real` the timeline plays from the moment the emulator starts, and if the process stalls past several changes, each is still sent to the page once, in order, with its own time, also when a pause, a play or a click on the page comes before the late timer. Each control reads the clock once, so the state it sends is stamped with the moment it acted on, and a page that opens mid-call never sees time go back. A change any distance ahead, weeks included, waits on timers of at most Node's longest delay (about 24.8 days). With `--clock manual` (the default from node) time stays where it is until something moves it, so a test can step through a call in milliseconds and get the same page every run. Jumping backwards replays the call to that moment.

| Request | Does |
|---|---|
| `GET /<code>` | The call page. |
| `GET /__emulator/state` | The last state sent, after sending every change the clock has passed: `time`, `revision`, `resets`, `phase` (`prejoin`, `lobby`, `call`, `left`), `joinButton` (`Ask to join` or `Join now`, only while `phase` is `prejoin`), `self.muted`, and everyone in the call in join order with `participantId`, `muted`, `speaking` and `say`. |
| `GET /__emulator/scenario` | The scenario as loaded, every time in milliseconds. |
| `POST /__emulator/clock?to=<t>` | Jumps to `t`. |
| `POST /__emulator/clock?advance=<t>` | Moves forward by `t`. |
| `POST /__emulator/clock?play`, `?pause` | Starts or stops the clock running in real time. |
| `POST /__emulator/reset` | Back to 0, and forgets anything done on the page. |
| `POST /__emulator/act?do=mute` | What the page's buttons send: `mute`, `unmute`, `leave`, `join` for `self`, at the current time. Refused with 409 when it cannot happen now. On the pre-join screen `join` is its button: to the waiting screen or into the call, as `self.prejoin` says. On the waiting screen it is refused: only the timeline lets the person in. |
| `GET /__emulator/events` | Server-sent events: the state after every change. The page follows these. |

Each clock request answers with the new state. The timeline keeps playing after a click on the page: a later scripted `join`, `leave`, `mute` or `unmute` of `self` still happens, unless the click has made it impossible (a scripted mute after a click on mute), when it is skipped. Over HTTPS the certificate names meet.google.com, not 127.0.0.1, so call the controls with `curl --cacert cert.pem --resolve meet.google.com:<port>:127.0.0.1 https://meet.google.com:<port>/__emulator/state`, or use the node controls. Every state the server sends carries a `revision`, one higher than the last, and every control returns the state it sent, except a refused `act`, which answers 409 with `{ error }` and no revision, so a test checks the status before waiting on a revision. The page sets `self.__meetEmulator = { time, phase, revision }` in its own window once it has drawn a state, so a test waits for `self.__meetEmulator.revision >= <the revision the control returned>` before reading the page. Waiting on `time` is not enough: a mute at 0 ms and a reset to 0 ms share a time. `GET /__emulator/state`, `state()`, a page as it opens and every control first send every change the clock has passed, then use the last state sent, so one revision always shows one state; on a real clock a state's `time` is the moment of that change, and `now()` is the clock itself (ADR 0013 D328). A reset also counts up `resets` in the state, and every open page then draws a fresh call, with the People panel and the camera as a fresh load has them. Extensions' content scripts run in an isolated world and never see it.

## From node

```js
import { start } from "./Tests/Emulators/meet/server.mjs";

const meet = await start({ scenario: "Tests/Emulators/meet/scenarios/standup.json", port: 0 });
meet.callUrl; // http://127.0.0.1:<port>/qrs-tuvw-xyz
meet.jump(5000); // returns the state at 5 s
meet.advance(1000);
meet.state();
meet.act("mute");
await meet.stop();
```

`start` takes `scenario` (a path, a scenario object as in the file, or what `loadScenario` returned), `port` (default 0), `clock` (`manual` by default, or `real`) `tls` (`{ key, cert }`, file paths or PEM text) and `timeSource` (a function returning a steady count of milliseconds, `performance.now` by default, so a test can decide what a real clock reads), and refuses any other option; it always listens on 127.0.0.1. Any scenario object `loadScenario` did not return, a copy of one included, is checked as a file's contents would be. It must be the data a JSON file could hold (plain objects, arrays with no holes, strings, numbers, booleans and null); a getter, a hidden property, a class instance such as a Date, Map or Array subclass, a proxy, a function, `undefined`, a loop back to itself or nesting deeper than 32 levels fails, naming its field. The emulator copies it without running anything in it and keeps nothing the caller holds. `jump` and `advance` take milliseconds or a time string. The result also has `url` (read from the listening socket), `port`, `now()`, `play()`, `pause()`, `reset()` and `scenario`. The scenario and every state the controls and `state()` return are frozen, so copy `people` before sorting it. `scenario.mjs` exports `loadScenario` and `stateAt(scenario, time)` for checking a timeline without a server.

## The page

Meet has no public API for a call's people, so extensions read its page. The emulator draws the parts they read, with the labels and attributes that open-source Meet readers used as of 2026-12-04, the date these were checked. Where readers disagree it draws every variant at once, so a reader keyed on any one of them works (ADR 0013 D329, D330). None of this was checked on a live call: the sources are other projects' code, read on 2026-12-04, and the dates beside them are when that code last changed.

| Role | What the emulator draws | Read by |
|---|---|---|
| In a call | `div[jsname="BOHaEe"][role="main"]` holding the tiles, and `button[aria-label="Share screen"]`; the waiting screen has neither, but has the mic, camera and Leave call buttons | Vexa (2026-11-03): tiles, `[data-self-name]` and Share screen mean admitted; Leave call and the toggles are on the waiting screen too |
| Meeting title | `data-meeting-title` on the main element | AWS live meeting assistant (2026-11-10) |
| A person's tile | `div[data-participant-id="spaces/<code without dashes>/devices/<n>"]`, the same value in `data-requested-participant-id`; a rejoin is a new device | Vexa, anarlog (2026-11-19), DNA (2026-11-18), all-ears (2026-08-12) |
| A name | `span.notranslate.zWGUib` inside `div[data-tooltip-id][data-tooltip-anchor-boundary-type]` | Vexa (`span.notranslate`, `.zWGUib`), AWS live meeting assistant (the tooltip wrapper), DNA |
| The person's own tile | `data-self-name="<self name>"` on the tile and on the `div` that holds its name's tooltip `div` (not on the tooltip `div` itself); the label reads `You`. With `page.selfNameOnEveryTile`, that `div` in every tile carries it | meeting-copilot (2026-10-03, on the tile), anarlog and DNA (inside it), google-meet-pip (2023, inside every tile) |
| Speaking | in each tile, `div[jscontroller="ES310d"]` with classes `Oaajhc HX2H7 wEsLMd OgVli`, `data-audio-level="3"` and a 4 px outline while speaking; class `gjg47c` and `data-audio-level="0"` while quiet | Vexa (the attribute and classes), AWS live meeting assistant (the `ES310d` element's class), anarlog (a visible ring of 2 px or more) |
| A muted microphone | `i.google-material-icons` holding the text `mic_off` in the person's tile and People row, the person's own included | the emulator's own; Vexa notes Meet's icons carry their glyph name as text. Not from a reader |
| The person's microphone | the first `button[data-is-muted]`, with `data-mute-button`; `data-is-muted="false"`, `aria-label` and `data-tooltip` `Turn off microphone (ctrl + d)` when on; `"true"` and `Turn on microphone (ctrl + d)` when off | Vexa (the labels), AWS live meeting assistant (`data-mute-button`, `data-is-muted`), meru (2026-08-02, the first toggle is the mic) |
| Camera | the second `button[data-is-muted]`, `Turn on camera (ctrl + e)`; it toggles on the page only | meru, google-meet-pip |
| People list | `button[aria-label="People"]` opens `[role="list"][aria-label="Participants"]` of `[role="listitem"][aria-label="<name>"][data-participant-id]` rows, the name in `span.zWGUib.notranslate`, the person's own row with `(You)` after it. The list sits inside the main element, so while it is open each person matches `[data-participant-id]` twice: count tiles with `[data-participant-id]:not([role="listitem"])`, or by distinct id | Vexa (the button), meeting-copilot (the list and its rows); `data-participant-id` on rows is assumed, as the Meet extension's fixtures assume |
| Chat | `button[aria-label="Chat with everyone"]`, which does nothing | AWS live meeting assistant |
| Leaving | `button[aria-label="Leave call"]`; after it, no tiles or toolbar, an `h1` "You left the meeting", Rejoin and Return to home screen buttons, and the title `Meet` instead of `Meet - <code>` | Vexa (leave buttons, the left text, Return to home screen) |
| Before joining | with `self.prejoin`, before the click on its button: an `h1` "Ready to join?", one text button "Ask to join" (or "Join now" once the timeline has no `join` of `self` ahead), the mic and camera buttons as in the call, and no Leave call, tiles or Share screen | Vexa (2026-11-03: "Ask to join" and "Join now" are the join buttons; "Ready to join?" is an English landmark of the pre-join screen in its `ui-locale.test.ts`), AWS live meeting assistant's virtual participant (2026-11-30: the pre-join text "Ready to join?", "No one else is here", "Join now", "Present") |
| Waiting | before `self` joins: an `h1` "Asking to be let in...", the mic, camera and Leave call buttons, and no tiles | Vexa (waiting room text) |

The sources: Vexa's `core/meetings/modules/join/src/googlemeet/selectors.ts` (Vexa-ai/vexa), anarlog's `browser-meeting-extension/extension/meeting-speakers.js` (fastrepl/anarlog), the AWS live meeting assistant's `lma-browser-extension-stack/public/content_scripts/providers/meet.js` (aws-samples/amazon-transcribe-live-meeting-assistant), DNA's `dna-browser-extension/content/meetSpeaker.js` (AcademySoftwareFoundation/dna), meeting-copilot's `extension/roster.js` (danieltyukov/meeting-copilot), all-ears' `browser/dev/probes/meet-identity-probe.js` (tomelliot/all-ears), meru's `packages/preload-workspace-app/apps/meet.ts` (zoidsh/meru) and google-meet-pip's `src/lib/google-meet.js` (arnellebalane/google-meet-pip). For the pre-join screen, also Vexa's `core/meetings/modules/join/src/shared/ui-locale.test.ts` and the AWS live meeting assistant's `lma-virtual-participant-stack/backend/src/google-meet-page.test.ts`.

Meet's own copy has a typographic apostrophe in "You'll join the call when someone lets you in", and on a Mac its shortcuts show the command key; the emulator writes ASCII, so match attributes and labels by their start, not whole copy. When Meet changes its page, change `page/page.js`, this table and its date together.

## Audio hook

Each speaking span may carry `say`, the words that person says then, and each person may carry `voice`, a name for the voice to say them in. The emulator plays no sound: it keeps both and hands them on, `say` in `GET /__emulator/state` for whoever is speaking and both in `GET /__emulator/scenario`, for a later fake call app that plays the call's audio in step with the page.

## Using it from the extension tests

The Meet extension (`Extensions/meet`, once it lands) tests against hand-written fixtures. To run it against the emulator instead:

1. Make a throwaway certificate for meet.google.com: `openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=meet.google.com" -addext "subjectAltName=DNS:meet.google.com" -keyout key.pem -out cert.pem`.
2. Start the emulator over HTTPS: `script/emulate-meet.sh --scenario <file> --port 18443 --clock manual --tls-key key.pem --tls-cert cert.pem`, or `start({ scenario, tls: { key, cert } })` from node.
3. Start the throwaway headless Chromium with the extension, `--ignore-https-errors`, `--no-proxy-server`, and `--host-resolver-rules=MAP meet.google.com:443 127.0.0.1:<port>, MAP * ~NOTFOUND, EXCLUDE 127.0.0.1`, and open `https://meet.google.com/<code>`. The extension sees Meet's address, and nothing else resolves.
4. Drive the call with the clock instead of swapping fixture pages: with `self.prejoin` the call opens on the pre-join screen, and a click on its button is asking to join or joining; before `self` joins is the waiting screen; jumping to the `join` of `self` is joining; the `to` of a span is the speaker going quiet; a `mute` of `self`, or a click on the mic button, is muting; a `leave` of `self`, or a click on Leave call, is leaving; a click on Rejoin is rejoining; opening `https://meet.google.com/` is leaving the call page. After a move made with the clock or the controls, wait for `self.__meetEmulator.revision` to reach the revision the move returned. A click on the page (the mic, Leave call, Rejoin) sends its request and drops the answer, so the test gets no revision: wait for the change the click makes (the mic's `data-is-muted`, the `h1` "You left the meeting", the tiles back); a later revision alone can be a clock change that lands before the click does. Opening `https://meet.google.com/` loads the emulator's home page, which has no `self.__meetEmulator`: wait for that navigation to finish, with its `h1` "Meet emulator".
5. Read what the host should receive from the scenario: the roster when `self` joins and when anyone joins or leaves, a `speaking` at each span's `from`, a `stopped` one hold after its `to`, `muted` at each mute of `self`, and `left` at the leave.

The extension's 1 s hold before `stopped` runs on the page's own clock, not the emulator's, so after moving past a span's end wait a second of real time, or play the clock. The Meet extension skips the person's own speech, so spans of `self` light their tile but send nothing.

## Tests

From the repo root, with node 22 or later:

```bash
node --test "Tests/Emulators/meet/test/*.test.mjs"
```

- `scenario.test.mjs`: the timeline at each moment of both examples, times, rejoins, actions on the page, the pre-join screen, and every scenario that must fail to load.
- `server.test.mjs`: the page and control routes, the clock moved by HTTP and from node, server-sent events, the real clock, HTTPS and the CLI.
- `page.test.mjs`: opens the call page in a throwaway headless Chromium from [agent-browser](https://agent-browser.dev) (Chrome for Testing has no Linux ARM64 build; there, point agent-browser at another Chromium with `--executable-path`), steps the clock, and reads the page through the selectors above: the roster, who speaks, the mic, the People list, leaving and rejoining with the page's own buttons, the pre-join screen and its button, the self name on every tile, and the call served as `https://meet.google.com/` while every other host fails to resolve. Each browser has its own temporary profile, deleted with its session at the end, uses no proxy, and resolves no host but this machine; every agent-browser command repeats the profile and launch flags (ADR 0013 D331). Without agent-browser these tests skip and say why; in CI they fail instead.
- `browser.test.mjs`: every agent-browser command of a test browser, the cleanup included, carries its profile and launch flags, checked with a stand-in agent-browser that records its arguments.
- `workflow.test.mjs`: the emulator's CI stays in `.github/workflows/emulators.yml` and the main CI workflow names none of its paths.

## Known gaps

- Not checked against a live Meet call. Every selector comes from other projects' code, as dated above.
- While someone speaks, Meet's audio level changes all the time; the emulator sets one level per span, so a reader that counts level changes sees one.
- A large call on Meet draws only some tiles and moves recent speakers forward; the emulator draws every tile in join order.
- The pre-join screen has no name field, Present button, "Other ways to join" or "No one else is here"; it draws the heading, the join button and the mic and camera only.
- The waiting screen never times out: with no scripted join of `self` ahead, the person waits there for good, where Meet is believed to give up with "No one responded to your request to join the call" (not checked on Meet).
- No presenting, pinning, captions, chat messages, reactions, hand raising, host controls, breakout rooms or an end-for-everyone dialog. The camera button changes only the page.
- No audio (see Audio hook). English copy only.
