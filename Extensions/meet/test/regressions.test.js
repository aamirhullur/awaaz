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
const AT_THE_DOOR = { childList: true, subtree: true, attributes: true, attributeFilter: ["data-participant-id"] };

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
  assert.deepEqual(meet.watching, AT_THE_DOOR);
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
  assert.deepEqual(meet.watching, AT_THE_DOOR);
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

const edgesOf = (meet) =>
  meet.messages.filter((message) => message.type === "speaking" || message.type === "stopped").map((message) => [message.type, message.name]);

function movedWithOldTilesDrawn() {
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
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.document.querySelector('[data-is-muted="false"]').setAttribute("data-is-muted", "true");
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.ports.length, 1, "nothing is sent for the new code while the old tiles are drawn");
  assert.deepEqual(meet.watching, AT_THE_DOOR);
  return meet;
}

test("a move to another meeting code ends the old call and sends nothing for the new one until Meet draws new tiles", () => {
  const meet = movedWithOldTilesDrawn();
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.deepEqual(meet.ports[1].messages[0], {
    type: "roster",
    code: "xyz-wxyz-xyz",
    names: ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"],
  });
});

test("after a move to another meeting code, the old tiles taking new participant ids is a new call", () => {
  const meet = movedWithOldTilesDrawn();
  for (const tile of meet.document.querySelectorAll("[data-participant-id]")) {
    tile.setAttribute("data-participant-id", tile.getAttribute("data-participant-id").replace("fixture", "other"));
  }
  meet.mutate();
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages[0].code, "xyz-wxyz-xyz");
});

test("once the person's own tile is known it stays theirs: a copied self name on the last remote tile neither renames nor silences it, and You never speaks", () => {
  const meet = joined("call-self-everywhere.html");
  for (const tile of [...meet.document.querySelectorAll(".tile")]) {
    if (tile.getAttribute("data-participant-id") !== "spaces/fixture/devices/4") tile.remove();
  }
  meet.mutate();
  meet.advance(3000);
  meet.show("call-self-inside-every-tile.html");
  meet.advance(3000);
  const all = ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"];
  assert.deepEqual(
    meet.messages.filter((message) => message.type === "roster").map((message) => message.names),
    [all, ["Ada Okafor"], all],
  );
  assert.deepEqual(edgesOf(meet), [
    ["speaking", "Ada Okafor"],
    ["speaking", "Priya Raman"],
    ["stopped", "Priya Raman"],
    ["speaking", "Priya Raman"],
  ]);
});

test("a lone tile with a copied self name is not taken for the person's own: it keeps its name, and no one speaks until the person's tile is known", () => {
  const meet = joined("call-self-inside-every-tile.html", (doc) => {
    for (const tile of [...doc.querySelectorAll(".tile")]) {
      if (tile.getAttribute("data-participant-id") !== "spaces/fixture/devices/4") tile.remove();
    }
  });
  assert.deepEqual(rosterOf(meet).names, ["Ada Okafor"]);
  meet.advance(3000);
  assert.deepEqual(edgesOf(meet), []);
  meet.show("call-self-everywhere.html");
  meet.advance(250);
  assert.deepEqual(edgesOf(meet), [
    ["speaking", "Ada Okafor"],
    ["speaking", "Priya Raman"],
  ]);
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
