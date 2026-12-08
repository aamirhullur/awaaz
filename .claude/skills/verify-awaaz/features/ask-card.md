# Ask card

When a new call starts (a call app, or a browser tab on a call service), a small card hangs under the menu bar item asking whether to keep the call as text. It never takes the focus, and it goes away by itself.

## Sub-features

- `ask-show` the card appears for a new call, titled Keep this Google Meet call as text? for a Meet tab.
- `ask-keep` Keep starts recording and lifts the card.
- `ask-not-now` Not now lifts the card and records nothing.
- `ask-always` Always for Google Meet keeps this call and every later one without asking.
- `ask-timeout` with no answer the card goes after about 15 s, recording nothing.
- `ask-focus` the app in front keeps the focus and its focused field the whole time.

## How to get to it (user POV)

- Join a call; the card appears on its own under the Awaaz item.
- Opening the Awaaz menu while the card waits counts as Not now.
- Settings, Meetings shows and changes the rule Always writes.

## Driving it with e2e-app.sh and agent-desktop

Preconditions:

- `$H launch ask --e2e-meeting --e2e-ask-call --e2e-answers-other-apps --e2e-hold-to-talk`; the person is away.

- **Show.** Wait up to 20 s. Run `agent-desktop find --app "Awaaz E2E" --native-id meeting.ask.title`. Its text is `Keep this Google Meet call as text?`, and a `meeting.ask.always` control reads `Always for Google Meet`.
- **Focus.** Before and after the card shows, run `agent-desktop list-apps` and note the frontmost app. It does not change to Awaaz E2E.
- **Keep.** Run `agent-desktop find --app "Awaaz E2E" --role button --name Keep` and click it. The item says `recording a call, 0 minutes` and `meeting.ask` is gone.
- **Not now.** In a new run, click `Not now`. The card lifts; after 5 s the item does not mention a call and `$H awaaz <run> meetings list` lists only the three fixture meetings.
- **Timeout.** In a new run, touch nothing. The card is gone within 20 s and nothing records.
- **Always.** In a new run, click `meeting.ask.always`. Recording starts; Settings, Meetings shows Google Meet set to always.
- **Proof.** Screenshot of the card, the item after each answer, and the `awaaz.txt` listing.
- **Cross-feature.** X1: leave the card up and open the item's menu, hold it 10 s (the card must lift as Not now, and pulse must stay under 5 s); X2: press dictation while the card waits; X5 with the card waiting.

## Gotchas

- Each answer needs a fresh run: after Keep or Always the call is recording and the card will not come again.
- The card lifts itself after 15 s, so a slow driver sees the timeout, not the button it meant to test. Act within 10 s of it showing.
- Coverage: `MeetingLive/theAskCardKeepsTheCallAndNeverTakesTheKeys`, `MeetingLive/notNowLiftsTheAskAndRecordsNothing`, `MeetingLive/theAskGoesAwayAfterFifteenSeconds`; `AskCardTests` covers the menu opening while it waits and Always rules. Not covered live: a menu held open while the card waits (X1), dictation while it waits (X2), the card under load (X5).
