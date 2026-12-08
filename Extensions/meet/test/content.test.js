import { test } from "node:test";
import assert from "node:assert/strict";
import { meetPage, onlyAllowedKeys } from "./load.js";

const page = (name) => meetPage(name);
const SCREENS = { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ["hidden", "aria-label", "data-participant-id"] };
const WATCH = {
  childList: true,
  subtree: true,
  characterData: true,
  attributes: true,
  attributeFilter: ["class", "hidden", "style", "aria-label", "data-audio-level", "data-is-muted", "data-participant-id", "data-self-name", "data-tooltip"],
};

function joined() {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  return meet;
}

test("on a screen before a call it watches only what shows a screen or a tile arriving, and opens nothing", () => {
  const meet = page("lobby.html");
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.ports.length, 0);
  assert.deepEqual(meet.observer.options, SCREENS);
});

test("joining opens one connection named meet and sends the roster, mute and who speaks", () => {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 1);
  assert.equal(meet.ports[0].name, "meet");
  const joinedAt = meet.now;
  assert.deepEqual(meet.messages, [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"] },
    { type: "muted", value: false },
    { type: "speaking", name: "Ada Okafor", start: joinedAt },
    { type: "speaking", name: "Priya Raman", start: joinedAt },
  ]);
  assert.equal(meet.observer.options.attributes, true);
});

test("a burst of changes is read once, and a speaker who goes quiet is stopped by one wake after the hold", () => {
  const meet = joined();
  const before = meet.messages.length;
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.mutate("class");
  meet.mutate("class");
  meet.mutate("class");
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(250);
  const quietAt = meet.now;
  assert.equal(meet.messages.length, before);
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(999);
  assert.equal(meet.messages.length, before);
  meet.advance(1);
  assert.deepEqual(meet.messages.slice(before), [{ type: "stopped", name: "Ada Okafor", end: quietAt }]);
  assert.equal(meet.pendingTimers(), 0);
});

test("muting is sent as it happens", () => {
  const meet = joined();
  meet.document.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", "true");
  meet.mutate("data-is-muted");
  meet.advance(250);
  assert.deepEqual(meet.messages.at(-1), { type: "muted", value: true });
});

test("leaving closes open turns, says left, hangs up, and a rejoin opens a fresh connection", () => {
  const meet = joined();
  const leftAt = meet.now;
  meet.show("left.html");
  meet.advance(250);
  assert.deepEqual(meet.ports[0].messages.slice(-3), [
    { type: "stopped", name: "Ada Okafor", end: leftAt },
    { type: "stopped", name: "Priya Raman", end: leftAt },
    { type: "left" },
  ]);
  assert.equal(meet.ports[0].connected, false);
  assert.deepEqual(meet.observer.options, SCREENS);
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages[0].type, "roster");
});

test("with no host the connection drops, and the page stops watching and says nothing more", () => {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  meet.ports[0].hangUp();
  assert.equal(meet.observer.options, null);
  assert.equal(meet.pendingTimers(), 0);
  const sent = meet.messages.length;
  meet.document.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", "true");
  meet.mutate();
  meet.show("left.html");
  meet.show("call.html");
  meet.advance(60_000);
  assert.equal(meet.ports.length, 1);
  assert.equal(meet.messages.length, sent);
  assert.deepEqual(meet.console, []);
});

test("every message the page sends has only its own keys", () => {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  meet.document.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", "true");
  meet.mutate("data-is-muted");
  meet.advance(2000);
  meet.show("left.html");
  meet.advance(250);
  assert.ok(meet.messages.length >= 6);
  for (const message of meet.messages) assert.ok(onlyAllowedKeys(message), JSON.stringify(message));
  const text = JSON.stringify(meet.messages);
  for (const secret of ["secret", "Chat Only Person", "Caption Speaker", "spaces/", "http", "meet.google.com"]) {
    assert.equal(text.includes(secret), false, `${secret} leaked`);
  }
});
