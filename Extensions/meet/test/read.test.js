import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, fixture } from "./load.js";

const script = callScript();
const plain = (value) => JSON.parse(JSON.stringify(value));
const readCall = (doc) => plain(script.readCall(doc));
const marked = (doc) => readCall(doc).people.filter((person) => person.marked).map((person) => person.id);

function rosterOf(read) {
  const call = new script.Call();
  call.enter("abc-defg-hij", "outside", 0);
  call.enter("abc-defg-hij", "in", 0);
  return plain(call.next(read, 0)).find((message) => message.type === "roster").names;
}

test("each participant is read once from its tiles: its label, the self name on the tile itself, and whether it speaks", () => {
  assert.deepEqual(readCall(fixture("call.html")).people, [
    { id: "spaces/fixture/devices/1", label: "You", ownName: "Sam Rivera", marked: true, speaks: true },
    { id: "spaces/fixture/devices/2", label: "Priya Raman", ownName: null, marked: false, speaks: true },
    { id: "spaces/fixture/devices/3", label: "Tomas Lindqvist", ownName: null, marked: false, speaks: false },
    { id: "spaces/fixture/devices/4", label: "Ada Okafor", ownName: null, marked: false, speaks: true },
    { id: "spaces/fixture/devices/9", label: null, ownName: null, marked: false, speaks: true },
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
  assert.equal(script.pagePhase(both, "abc-defg-hij"), "in");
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
