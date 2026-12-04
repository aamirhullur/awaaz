import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, fixture } from "./load.js";

const script = callScript();
const plain = (value) => JSON.parse(JSON.stringify(value));
const readCall = (doc) => plain(script.readCall(doc, "abc-defg-hij"));
const rosterOf = (read) => plain(new script.Call().next(read, 0)).find((message) => message.type === "roster").names;
const only = (doc, ids) => {
  for (const tile of [...doc.querySelectorAll(".tile")]) {
    if (!ids.includes(tile.getAttribute("data-participant-id"))) tile.remove();
  }
  return doc;
};

test("each participant is read once from its tiles: its label, the self name it carries, and whether it speaks", () => {
  const read = readCall(fixture("call.html"));
  assert.equal(read.code, "abc-defg-hij");
  assert.deepEqual(read.people, [
    { id: "spaces/fixture/devices/1", label: "You", ownName: "Sam Rivera", speaks: true },
    { id: "spaces/fixture/devices/2", label: "Priya Raman", ownName: null, speaks: true },
    { id: "spaces/fixture/devices/3", label: "Tomas Lindqvist", ownName: null, speaks: false },
    { id: "spaces/fixture/devices/4", label: "Ada Okafor", ownName: null, speaks: true },
    { id: "spaces/fixture/devices/9", label: null, ownName: null, speaks: true },
  ]);
  assert.equal(read.self, "spaces/fixture/devices/1");
});

test("the roster is every named participant once, sorted, with the person's own name from its marker", () => {
  assert.deepEqual(rosterOf(readCall(fixture("call.html"))), ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
});

test("a speaking indicator is read only when its tile speaks", () => {
  const doc = fixture("call.html");
  for (const level of doc.querySelectorAll("[data-audio-level]")) level.setAttribute("data-audio-level", "0");
  doc.querySelector(".Oaajhc").className = "gjg47c";
  assert.deepEqual(readCall(doc).people.filter((person) => person.speaks), []);
});

test("without the self marker no tile is the person's", () => {
  assert.equal(readCall(fixture("call-no-self.html")).self, null);
});

test("a self name inside every tile marks no one; the one on a tile itself still marks the person", () => {
  const everywhere = readCall(fixture("call-self-everywhere.html"));
  assert.equal(everywhere.self, "spaces/fixture/devices/1");
  assert.deepEqual(rosterOf(everywhere), ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
  const inside = readCall(fixture("call-self-inside-every-tile.html"));
  assert.equal(inside.self, null);
  assert.deepEqual(rosterOf(inside), ["Ada Okafor", "Priya Raman", "Tomas Lindqvist", "You"]);
});

test("a self name inside a tile marks the person only when it is on one of two or more participants", () => {
  const self = "spaces/fixture/devices/1";
  const ada = "spaces/fixture/devices/4";
  assert.equal(readCall(only(fixture("call.html"), [self, ada])).self, self);
  assert.equal(readCall(only(fixture("call.html"), [self])).self, null);
  assert.equal(readCall(only(fixture("call-self-inside-every-tile.html"), [ada])).self, null);
  assert.equal(readCall(only(fixture("call-self-everywhere.html"), [self])).self, self);
});

test("mute is read only from a toggle labelled as the microphone, and only as true or false", () => {
  const doc = fixture("call.html");
  const mic = doc.querySelector('[aria-label^="Turn off microphone"]');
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

test("a call is let in only when a participant tile with its audio indicator is drawn", () => {
  assert.equal(script.admitted(fixture("call.html")), true);
  assert.equal(script.admitted(fixture("lobby.html")), false);
  assert.equal(script.admitted(fixture("left.html")), false);
  assert.equal(script.admitted(fixture("landing.html")), false);
  const chatOnly = fixture("call.html");
  for (const tile of chatOnly.querySelectorAll(".tile")) tile.remove();
  assert.equal(script.admitted(chatOnly), false);
});

test("a recorded tile is still drawn only while the same element keeps the same participant id", () => {
  const doc = fixture("call.html");
  const recorded = script.drawnTiles(doc);
  assert.equal(script.stillDrawn(doc, recorded), true);
  assert.equal(script.stillDrawn(fixture("call.html"), recorded), false);
  for (const tile of doc.querySelectorAll(".tile")) tile.setAttribute("data-participant-id", "spaces/other/devices/1");
  assert.equal(script.stillDrawn(doc, recorded), false);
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
