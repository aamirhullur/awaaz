import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, fixture } from "./load.js";

const script = callScript();
const readCall = (doc, path) => JSON.parse(JSON.stringify(script.readCall(doc, path)));
const CALL_PATH = "/abc-defg-hij";

test("the roster is every named tile once, sorted, with the person's own name from its marker", () => {
  const read = readCall(fixture("call.html"), CALL_PATH);
  assert.equal(read.inCall, true);
  assert.equal(read.code, "abc-defg-hij");
  assert.deepEqual(read.names, ["Ada Okafor", "Noor Haddad", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
});

test("speaking is read from the audio level, then the class fallback, never from the person's own tile", () => {
  const read = readCall(fixture("call.html"), CALL_PATH);
  assert.deepEqual(read.speaking, ["Ada Okafor", "Priya Raman"]);
});

test("a speaking indicator is read only when its tile speaks", () => {
  const doc = fixture("call.html");
  for (const level of doc.querySelectorAll("[data-audio-level]")) level.setAttribute("data-audio-level", "0");
  doc.querySelector(".Oaajhc").className = "gjg47c";
  assert.deepEqual(readCall(doc, CALL_PATH).speaking, []);
});

test("mute is read from the microphone toggle, also when its label is in another language", () => {
  const doc = fixture("call.html");
  const mic = doc.querySelector('[aria-label^="Turn off microphone"]');
  assert.equal(readCall(doc, CALL_PATH).muted, false);
  mic.setAttribute("data-is-muted", "true");
  assert.equal(readCall(doc, CALL_PATH).muted, true);
  mic.setAttribute("aria-label", "Mikrofon einschalten (ctrl + d)");
  assert.equal(readCall(doc, CALL_PATH).muted, true);
  mic.setAttribute("data-is-muted", "false");
  assert.equal(readCall(doc, CALL_PATH).muted, false);
});

test("the waiting screen is not a call, though it has the leave and microphone buttons", () => {
  const read = readCall(fixture("lobby.html"), CALL_PATH);
  assert.deepEqual(read, { inCall: false, code: "abc-defg-hij", names: [], speaking: [], muted: null });
});

test("the page after leaving is not a call", () => {
  assert.equal(readCall(fixture("left.html"), CALL_PATH).inCall, false);
});

test("the meeting code comes from the path and nothing else of the address", () => {
  const doc = fixture("call.html");
  assert.equal(readCall(doc, "/abc-defg-hij/").code, "abc-defg-hij");
  assert.equal(readCall(doc, "/").code, null);
  assert.equal(readCall(doc, "/landing").code, null);
  assert.equal(readCall(doc, "/lookup/someteam").code, null);
});

test("chat, captions, participant ids and unnamed tiles are never read", () => {
  const text = JSON.stringify(readCall(fixture("call.html"), CALL_PATH));
  for (const secret of ["secret", "Chat Only Person", "Caption Speaker", "spaces/", "You\""]) {
    assert.equal(text.includes(secret), false, `${secret} leaked into ${text}`);
  }
});
