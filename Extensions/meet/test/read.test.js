import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, fixture } from "./load.js";

const script = callScript();
const plain = (value) => JSON.parse(JSON.stringify(value));
const readCall = (doc) => plain(script.readCall(doc));
const marked = (doc) => readCall(doc).people.filter((person) => person.ownName !== null).map((person) => person.id);

function rosterOf(read) {
  const call = new script.Call();
  call.enter("abc-defg-hij", "outside", 0);
  call.enter("abc-defg-hij", "in", 0);
  return plain(call.next(read, 0)).find((message) => message.type === "roster").names;
}

test("each participant is read once from its tiles: its label, the self name on the tile itself, and whether it speaks", () => {
  assert.deepEqual(readCall(fixture("call.html")).people, [
    { id: "spaces/fixture/devices/1", label: "You", ownName: "Sam Rivera", speaks: true },
    { id: "spaces/fixture/devices/2", label: "Priya Raman", ownName: null, speaks: true },
    { id: "spaces/fixture/devices/3", label: "Tomas Lindqvist", ownName: null, speaks: false },
    { id: "spaces/fixture/devices/4", label: "Ada Okafor", ownName: null, speaks: true },
    { id: "spaces/fixture/devices/9", label: null, ownName: null, speaks: true },
  ]);
});

test("the roster is every named participant once, sorted, with the person's own name from the self name on their tile", () => {
  assert.deepEqual(rosterOf(readCall(fixture("call.html"))), ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
});

test("a speaking indicator is read only when its tile speaks", () => {
  const doc = fixture("call.html");
  for (const level of doc.querySelectorAll("[data-audio-level]")) level.setAttribute("data-audio-level", "0");
  doc.querySelector(".Oaajhc").className = "gjg47c";
  assert.deepEqual(readCall(doc).people.filter((person) => person.speaks), []);
});

test("only a self name on a tile itself is the sign; one inside a tile, copied or not, is not", () => {
  assert.deepEqual(marked(fixture("call.html")), ["spaces/fixture/devices/1"]);
  assert.deepEqual(marked(fixture("call-self-everywhere.html")), ["spaces/fixture/devices/1"]);
  assert.deepEqual(marked(fixture("call-self-inside-every-tile.html")), []);
  assert.deepEqual(marked(fixture("call-no-self.html")), []);
  assert.deepEqual(rosterOf(readCall(fixture("call-self-inside-every-tile.html"))), ["Ada Okafor", "Priya Raman", "Tomas Lindqvist", "You"]);
});

test("a self name that is empty or only spaces is no self name", () => {
  for (const value of ["", "   "]) {
    const doc = fixture("call.html");
    doc.querySelector('[data-participant-id="spaces/fixture/devices/1"]').setAttribute("data-self-name", value);
    assert.deepEqual(marked(doc), [], JSON.stringify(value));
  }
});

test("a tile counts only while it is drawn: hidden, not displayed, invisible or of no size, it is neither read nor a sign of the call", () => {
  const hides = {
    hidden: (element) => element.setAttribute("hidden", ""),
    "display none": (element) => element.setAttribute("style", "display: none"),
    "visibility hidden": (element) => element.setAttribute("style", "visibility: hidden"),
    "no width": (element) => element.setAttribute("style", "width: 0"),
  };
  for (const [how, hide] of Object.entries(hides)) {
    const doc = fixture("call.html");
    hide(doc.querySelector('[data-participant-id="spaces/fixture/devices/3"]'));
    assert.equal(readCall(doc).people.some((person) => person.id === "spaces/fixture/devices/3"), false, how);
    assert.equal(script.participantTiles(doc).length, 6, how);
    const grid = fixture("call.html");
    hide(grid.querySelector(".grid"));
    assert.equal(script.admitted(grid), how === "no width", how);
  }
});

test("a screen outside the call is a drawn heading or button whose whole text or label is one of Meet's words, closing punctuation and a typographic apostrophe aside", () => {
  const screen = (html) => {
    const doc = fixture("landing.html");
    doc.querySelector('[role="main"]').innerHTML = html;
    return plain(script.outsideScreen(doc)?.words ?? null);
  };
  assert.equal(screen("<h1>Ready to join?</h1>"), "Ready to join");
  assert.equal(screen("<h1>Asking to be let in\u2026</h1>"), "Asking to be let in");
  assert.equal(screen("<div role=\"heading\">You\u2019ll join the call when someone lets you in</div>"), "You'll join the call when someone lets you in");
  assert.equal(screen("<button>  Join   now </button>"), "Join now");
  assert.equal(screen('<div role="button" aria-label="Rejoin"><i>refresh</i></div>'), "Rejoin");
  assert.equal(screen("<h2>You left the meeting</h2>"), "You left the meeting");
  for (const html of [
    "<h1>You left the meeting early</h1>",
    "<button>Join now to discuss</button>",
    "<button>Rejoin later?</button>",
    "<p>You left the meeting</p>",
    "<h1 hidden>You left the meeting</h1>",
    '<h1 style="display: none">You left the meeting</h1>',
    '<aside><h2>You left the meeting</h2></aside>',
    '<div role="complementary"><button>Join now</button></div>',
    '<div role="log"><h2>Call ended</h2></div>',
    '<div data-message-id="m1"><h2>Call ended</h2></div>',
    '<div data-participant-id="p"><button>Rejoin</button></div>',
  ]) {
    assert.equal(screen(html), null, html);
  }
});

test("the page's phase: away from a meeting, outside its call on the waiting and left screens, in it while a tile is drawn, between otherwise", () => {
  assert.equal(script.pagePhase(fixture("landing.html"), null), "away");
  assert.equal(script.pagePhase(fixture("lobby.html"), "abc-defg-hij"), "outside");
  assert.equal(script.pagePhase(fixture("left.html"), "abc-defg-hij"), "outside");
  assert.equal(script.pagePhase(fixture("call.html"), "abc-defg-hij"), "in");
  const empty = fixture("call.html");
  for (const tile of empty.querySelectorAll(".tile")) tile.remove();
  assert.equal(script.pagePhase(empty, "abc-defg-hij"), "between");
  const both = fixture("call.html");
  const heading = both.createElement("h1");
  heading.textContent = "You left the meeting";
  both.body.appendChild(heading);
  assert.equal(script.pagePhase(both, "abc-defg-hij"), "outside");
  both.querySelector(".grid").setAttribute("hidden", "");
  assert.equal(script.pagePhase(both, "abc-defg-hij"), "outside");
});

test("mute is read only from a toggle labelled as the microphone, and only as true or false", () => {
  const doc = fixture("call.html");
  const mic = doc.querySelector('[aria-label^="Turn off microphone"]');
  assert.equal(script.micToggle(doc), mic);
  assert.equal(readCall(doc).muted, false);
  mic.setAttribute("data-is-muted", "true");
  assert.equal(readCall(doc).muted, true);
  mic.setAttribute("data-is-muted", "maybe");
  assert.equal(readCall(doc).muted, null);
  mic.setAttribute("data-is-muted", "true");
  mic.setAttribute("aria-label", "Mikrofon einschalten (ctrl + d)");
  assert.equal(readCall(doc).muted, null);
  mic.setAttribute("data-tooltip", "Turn on microphone (ctrl + d)");
  assert.equal(readCall(doc).muted, true);
});

test("a participant tile is drawn only when one with its audio indicator is", () => {
  assert.equal(script.admitted(fixture("call.html")), true);
  assert.equal(script.admitted(fixture("lobby.html")), false);
  assert.equal(script.admitted(fixture("left.html")), false);
  assert.equal(script.admitted(fixture("landing.html")), false);
  const chatOnly = fixture("call.html");
  for (const tile of chatOnly.querySelectorAll(".tile")) tile.remove();
  assert.equal(script.admitted(chatOnly), false);
});

test("the meeting code comes from the path and nothing else of the address", () => {
  assert.equal(script.meetingCode("/abc-defg-hij"), "abc-defg-hij");
  assert.equal(script.meetingCode("/abc-defg-hij/"), "abc-defg-hij");
  assert.equal(script.meetingCode("/"), null);
  assert.equal(script.meetingCode("/landing"), null);
  assert.equal(script.meetingCode("/lookup/someteam"), null);
});

test("chat, captions and unnamed tiles are never read as names", () => {
  const read = readCall(fixture("call.html"));
  const text = JSON.stringify({ people: read.people.map((person) => [person.label, person.ownName]), roster: rosterOf(read) });
  for (const secret of ["secret", "Lunch at noon?", "Chat Only Person", "Caption Speaker", "spaces/"]) {
    assert.equal(text.includes(secret), false, `${secret} leaked into ${text}`);
  }
});

test("a lobby that draws the person's own preview as a tile is outside the call, not in it", () => {
  const lobby = fixture("lobby-preview.html");
  assert.equal(script.admitted(lobby), true);
  assert.equal(script.pagePhase(lobby, "abc-defg-hij"), "outside");
  const waiting = fixture("lobby-preview.html");
  waiting.querySelector("h1").textContent = "Asking to be let in...";
  waiting.querySelector("button:not([aria-label])").remove();
  assert.equal(script.pagePhase(waiting, "abc-defg-hij"), "outside");
});

// Sources/AwaazRemote/MeetSignal.swift isName, which drops a roster whole when one name fails it.
function helperTakes(name) {
  return name.length > 0 && [...name].length <= 200 && name.trim() === name && !/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(name);
}

test("a name is kept only in a form the helper takes: format characters are stripped, a name with a control is dropped", () => {
  const clean = (text) => script.cleanName(text);
  assert.equal(clean("Noor \u{1F469}\u200D\u{1F4BB}"), "Noor \u{1F469}\u{1F4BB}");
  assert.equal(clean("\u200FYara Haddad\u200E"), "Yara Haddad");
  assert.equal(clean("\u202BLina\u202C \uFEFFSalem"), "Lina Salem");
  assert.equal(clean("Ana\u2028Silva"), "Ana Silva");
  for (const bad of ["Omar\u0085Said", "Omar\u009FSaid", "Bell\u0007", "\u200D", "Half\uD800"]) assert.equal(clean(bad), null, JSON.stringify(bad));
  for (const text of ["Noor \u{1F469}\u200D\u{1F4BB}", "\u200FYara Haddad\u200E", " Ada\tOkafor ", "\u00A0Priya\u00A0"]) {
    assert.ok(helperTakes(clean(text)), JSON.stringify(text));
  }
});
