import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { meetPage } from "./load.js";

function joined(name = "call.html", edit) {
  const meet = meetPage(name, { edit });
  meet.advance(250);
  return meet;
}

const rosterOf = (meet) => meet.messages.find((message) => message.type === "roster");

test("chat and caption rows that carry a participant id never put their text in the roster", () => {
  const meet = joined();
  const rosters = meet.messages.filter((message) => message.type === "roster");
  assert.deepEqual(rosters.at(-1).names, ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
  const text = JSON.stringify(meet.messages);
  for (const secret of ["Lunch at noon?", "Chat Only Person", "secret caption text", "Caption Speaker"]) {
    assert.equal(text.includes(secret), false, `${secret} leaked`);
  }
});

test("Meet's home page is neither watched nor read, and a call reached from it is", () => {
  const meet = meetPage("landing.html", { path: "/" });
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.watching, null);
  assert.equal(meet.pendingTimers(), 0);
  assert.deepEqual([meet.reads.length, meet.doorChecks.length, meet.ports.length], [0, 0, 0]);
  meet.show("lobby.html");
  meet.navigate("/abc-defg-hij");
  meet.advance(250);
  assert.deepEqual(meet.watching, { childList: true, subtree: true });
  meet.show("call.html");
  meet.advance(250);
  assert.equal(rosterOf(meet).code, "abc-defg-hij");
});

test("a waiting screen with a Present now button and no tiles opens nothing and reads no call data", () => {
  const meet = meetPage("lobby.html");
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.ports.length, 0);
  assert.equal(meet.reads.length, 0);
  assert.deepEqual(meet.watching, { childList: true, subtree: true });
});

test("with the person's own tile unmarked, no one gets a speaking edge, and the tile labelled You least of all", () => {
  const meet = joined("call-no-self.html");
  assert.ok(rosterOf(meet));
  meet.advance(5000);
  assert.deepEqual(
    meet.messages.filter((message) => message.type === "speaking" || message.type === "stopped"),
    [],
  );
});

test("with the self name inside every tile and on the person's own tile, the others keep their names and speak", () => {
  const meet = joined("call-self-everywhere.html");
  assert.deepEqual(rosterOf(meet).names, ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"]);
  assert.deepEqual(
    meet.messages.filter((message) => message.type === "speaking").map((message) => message.name),
    ["Ada Okafor", "Priya Raman"],
  );
});

test("with the self name inside every tile and on no tile itself, no one gets a speaking edge and no one takes the person's name", () => {
  const meet = joined("call-self-inside-every-tile.html");
  assert.deepEqual(rosterOf(meet).names, ["Ada Okafor", "Priya Raman", "Tomas Lindqvist", "You"]);
  meet.advance(5000);
  assert.deepEqual(
    meet.messages.filter((message) => message.type === "speaking" || message.type === "stopped"),
    [],
  );
});

test("a move to another meeting code with the old tiles still drawn ends the old call and starts a new one", () => {
  const meet = joined();
  meet.navigate("/xyz-wxyz-xyz");
  meet.advance(250);
  const at = meet.now - 250;
  assert.deepEqual(meet.ports[0].messages.slice(-3), [
    { type: "stopped", name: "Ada Okafor", end: at },
    { type: "stopped", name: "Priya Raman", end: at },
    { type: "left" },
  ]);
  assert.equal(meet.ports[0].connected, false);
  assert.equal(meet.ports.length, 2);
  assert.deepEqual(meet.ports[1].messages[0], {
    type: "roster",
    code: "xyz-wxyz-xyz",
    names: ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"],
  });
});

test("leaving the meeting's address with the old tiles still drawn says left and stops reading", () => {
  const meet = joined();
  meet.navigate("/");
  meet.advance(250);
  assert.equal(meet.ports[0].messages.at(-1).type, "left");
  assert.equal(meet.ports[0].connected, false);
  const reads = meet.reads.length;
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.reads.length, reads);
  assert.equal(meet.watching, null);
});

test("with the camera first and the microphone labelled in another language, no mute state is sent", () => {
  const meet = joined("call.html", (doc) => {
    const mic = doc.querySelector('[aria-label^="Turn off microphone"]');
    mic.setAttribute("aria-label", "Mikrofon ausschalten (ctrl + d)");
    mic.parentNode.appendChild(mic);
  });
  assert.equal(meet.messages.some((message) => message.type === "muted"), false);
});

test("a microphone toggle whose state is neither true nor false sends no mute state", () => {
  for (const value of ["", "mixed", "1"]) {
    const meet = joined("call.html", (doc) => {
      doc.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", value);
    });
    assert.equal(meet.messages.some((message) => message.type === "muted"), false, `data-is-muted="${value}"`);
  }
});

test("a stop's wake and a change share one timer: reads land at the wake and 250 ms after the next change", () => {
  const meet = joined();
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.mutate();
  meet.advance(250);
  const quiet = meet.now;
  const before = meet.reads.length;
  meet.advance(900);
  meet.document.querySelector('[data-audio-level="2"]').setAttribute("data-audio-level", "3");
  meet.mutate();
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(200);
  meet.document.querySelector('[data-audio-level="3"]').setAttribute("data-audio-level", "2");
  meet.mutate();
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(1000);
  assert.deepEqual(meet.reads.slice(before), [quiet + 1000, quiet + 1350]);
});

test("the main CI workflow has no rule about the extension", () => {
  const ci = readFileSync(new URL("../../../.github/workflows/ci.yml", import.meta.url), "utf8");
  assert.equal(ci.includes("Extensions"), false);
});
