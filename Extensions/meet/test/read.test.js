import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, fixture } from "./load.js";

const script = callScript();
const plain = (value) => JSON.parse(JSON.stringify(value));
const readCall = (doc) => plain(script.readCall(doc, "abc-defg-hij"));

test("the roster is every named participant tile once, sorted, with the person's own name from its marker", () => {
  const read = readCall(fixture("call.html"));
  assert.equal(read.code, "abc-defg-hij");
  assert.deepEqual(read.names, ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
  assert.equal(read.self, "spaces/fixture/devices/1");
});

test("speakers are read from the audio level, then the class fallback, the person's own tile included for the call to drop", () => {
  assert.deepEqual(readCall(fixture("call.html")).speakers, [
    { id: "spaces/fixture/devices/4", name: "Ada Okafor" },
    { id: "spaces/fixture/devices/2", name: "Priya Raman" },
    { id: "spaces/fixture/devices/1", name: "Sam Rivera" },
  ]);
});

test("a speaking indicator is read only when its tile speaks", () => {
  const doc = fixture("call.html");
  for (const level of doc.querySelectorAll("[data-audio-level]")) level.setAttribute("data-audio-level", "0");
  doc.querySelector(".Oaajhc").className = "gjg47c";
  assert.deepEqual(readCall(doc).speakers, []);
});

test("without the self marker no tile is the person's", () => {
  assert.equal(readCall(fixture("call-no-self.html")).self, null);
});

test("a self name inside every tile marks no one; the one on a tile itself still marks the person", () => {
  const everywhere = readCall(fixture("call-self-everywhere.html"));
  assert.equal(everywhere.self, "spaces/fixture/devices/1");
  assert.deepEqual(everywhere.names, ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
  const inside = readCall(fixture("call-self-inside-every-tile.html"));
  assert.equal(inside.self, null);
  assert.deepEqual(inside.names, ["Ada Okafor", "Priya Raman", "Tomas Lindqvist", "You"]);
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

test("the meeting code comes from the path and nothing else of the address", () => {
  assert.equal(script.meetingCode("/abc-defg-hij"), "abc-defg-hij");
  assert.equal(script.meetingCode("/abc-defg-hij/"), "abc-defg-hij");
  assert.equal(script.meetingCode("/"), null);
  assert.equal(script.meetingCode("/landing"), null);
  assert.equal(script.meetingCode("/lookup/someteam"), null);
});

test("chat, captions, participant ids and unnamed tiles are never read as names", () => {
  const read = readCall(fixture("call.html"));
  const text = JSON.stringify({ names: read.names, speakers: read.speakers.map((s) => s.name) });
  for (const secret of ["secret", "Lunch at noon?", "Chat Only Person", "Caption Speaker", "spaces/", "You\""]) {
    assert.equal(text.includes(secret), false, `${secret} leaked into ${text}`);
  }
});
