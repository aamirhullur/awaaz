# Meet emulator

Use this local fake call to exercise Meetings or the browser extension without a real call. Keep the emulator on Node built-ins.

## Run it

```sh
script/emulate-meet.sh --scenario Tests/Emulators/meet/scenarios/standup.json
```

Open the printed address. Use the [standup scenario](scenarios/standup.json) as a starting point and [big call](scenarios/big-call.json) for overlapping speech. See [scenario validation](scenario.mjs) and [the server](server.mjs) for supported fields and controls.

```js
import { start } from "./Tests/Emulators/meet/server.mjs";

const meet = await start({ scenario: "Tests/Emulators/meet/scenarios/standup.json" });
try {
  meet.jump(5000);
  console.log(meet.callUrl, meet.state().revision);
} finally {
  await meet.stop();
}
```

## Browser extension tests

Use [the HTTPS browser test](test/page.test.mjs) as the setup recipe. Give the throwaway headless browser its own profile and a throwaway certificate for meet.google.com. Map Meet to the loopback emulator and block the other hosts with [the test launch flags](test/browser.mjs).

After a clock or HTTP control succeeds, wait for the page's `self.__meetEmulator.revision` to reach the returned revision. Two states can have the same time. After a page click, wait for the visible effect of that click. After navigating to the home page, wait for the navigation.

Wait on the extension's own page clock for its stop-speaking hold. Use another participant to test speech events because the extension skips the user's own speech.

## Selector provenance and gaps

The selectors in [the fake page](page/page.js) were collected from open-source Meet readers on 2026-12-04. They have yet to be checked on a live call. Match labels by their start because Meet's punctuation and shortcut glyphs vary.

| Area | Sources consulted |
| --- | --- |
| Admission, leaving and the lobby | Vexa and the AWS live meeting assistant |
| Tiles, names and speaking | Vexa, anarlog, DNA, all-ears and the AWS live meeting assistant |
| Self identification | meeting-copilot, anarlog, DNA and google-meet-pip |
| Microphone, camera and people list | Vexa, meru, google-meet-pip and meeting-copilot |

The mute icon and participant IDs on People rows are emulator assumptions. When updating selectors, update the provenance and date with the fake page.

Use the emulator for roster, speaking and microphone journeys. It draws every tile, holds one audio level per speaking span and plays no audio. Coverage is limited to English, with simplified pre-join and lobby screens and no lobby timeout, presenting, chat, reactions or host controls.

## Tests

```sh
node --test "Tests/Emulators/meet/test/*.test.mjs"
```
