import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { meetPage } from "./load.js";

const WATCH = {
  childList: true,
  subtree: true,
  characterData: true,
  attributes: true,
  attributeFilter: ["class", "hidden", "style", "aria-label", "data-audio-level", "data-is-muted", "data-participant-id", "data-self-name", "data-tooltip"],
};
const SCREENS = { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ["hidden", "aria-label", "data-participant-id"] };
const SELF = "spaces/fixture/devices/1";
const PRIYA = "spaces/fixture/devices/2";
const ADA = "spaces/fixture/devices/4";
const ALL = ["Ada Okafor", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"];

function joined(name = "call.html", edit) {
  const meet = meetPage("lobby.html");
  meet.show(name, edit);
  meet.advance(250);
  return meet;
}

function only(doc, ids) {
  for (const tile of [...doc.querySelectorAll(".tile")]) {
    if (!ids.includes(tile.getAttribute("data-participant-id"))) tile.remove();
  }
}

function newTile(doc, id, label, html = '<div data-audio-level="3"></div>') {
  const tile = doc.createElement("div");
  tile.className = "tile";
  tile.setAttribute("data-participant-id", id);
  tile.innerHTML = `<span class="notranslate">${label}</span>${html}`;
  return tile;
}

function showLeft(doc) {
  const heading = doc.createElement("h1");
  heading.textContent = "You left the meeting";
  doc.body.appendChild(heading);
  return heading;
}

const rosters = (messages) => messages.filter((message) => message.type === "roster").map((message) => message.names);
const edges = (messages) =>
  messages.filter((message) => message.type === "speaking" || message.type === "stopped").map((message) => [message.type, message.name]);

test("chat and caption rows that carry a participant id never put their text in the roster", () => {
  const meet = joined();
  assert.deepEqual(rosters(meet.messages), [ALL]);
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
  meet.navigate("/abc-defg-hij", "lobby.html");
  meet.advance(250);
  assert.deepEqual(meet.watching, SCREENS);
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.messages[0].code, "abc-defg-hij");
});

test("a waiting screen with a Present now button and no tiles opens nothing and reads no call data", () => {
  const meet = meetPage("lobby.html");
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.ports.length, 0);
  assert.equal(meet.reads.length, 0);
  assert.deepEqual(meet.watching, SCREENS);
});

test("a page that is already in a call when the extension starts reads nothing until the person joins from a screen outside it", () => {
  const meet = meetPage("call.html");
  meet.mutate();
  meet.advance(5000);
  assert.deepEqual([meet.ports.length, meet.reads.length], [0, 0]);
  meet.show("left.html");
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 1);
});

test("with the person's own tile unmarked, no one gets a speaking edge, and the tile labelled You least of all", () => {
  const meet = joined("call-no-self.html");
  assert.equal(rosters(meet.messages).length, 1);
  meet.advance(5000);
  assert.deepEqual(edges(meet.messages), []);
});

test("with the self name inside every tile and on the person's own tile, the others keep their names and speak", () => {
  const meet = joined("call-self-everywhere.html");
  assert.deepEqual(rosters(meet.messages), [ALL]);
  assert.deepEqual(edges(meet.messages), [["speaking", "Ada Okafor"], ["speaking", "Priya Raman"]]);
});

test("with the self name inside every tile and on no tile itself, no one gets a speaking edge and no one takes the person's name", () => {
  const meet = joined("call-self-inside-every-tile.html");
  assert.deepEqual(rosters(meet.messages), [["Ada Okafor", "Priya Raman", "Tomas Lindqvist", "You"]]);
  meet.advance(5000);
  assert.deepEqual(edges(meet.messages), []);
});

test("a move to another meeting code ends the call, and the old grid drawn again as new elements opens nothing until a screen outside the new call", () => {
  const meet = joined();
  const at = meet.now;
  meet.navigate("/xyz-wxyz-xyz");
  meet.advance(250);
  assert.deepEqual(meet.ports[0].messages.slice(-3), [
    { type: "stopped", name: "Ada Okafor", end: at },
    { type: "stopped", name: "Priya Raman", end: at },
    { type: "left" },
  ]);
  assert.equal(meet.ports[0].connected, false);
  meet.show("call.html");
  meet.advance(5000);
  assert.equal(meet.ports.length, 1, "the old grid under the new code opened a connection");
  meet.show("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.deepEqual(meet.ports[1].messages[0], { type: "roster", code: "xyz-wxyz-xyz", names: ALL });
});

test("a move to another meeting code that draws a new grid at once ends the call and waits for a screen outside the new call", () => {
  const meet = joined();
  meet.navigate("/xyz-wxyz-xyz", "call.html");
  meet.advance(5000);
  assert.equal(meet.ports.length, 1);
  assert.equal(meet.ports[0].messages.at(-1).type, "left");
  meet.show("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages[0].code, "xyz-wxyz-xyz");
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

test("a rejoin on the same code whose tiles lose and regain their audio attributes on the same elements is a new call", () => {
  const meet = joined();
  const doc = meet.document;
  const indicators = [...doc.querySelectorAll(".tile [data-audio-level], .tile .gjg47c, .tile .Oaajhc")].map((element) => ({
    element,
    level: element.getAttribute("data-audio-level"),
    className: element.className,
  }));
  for (const { element } of indicators) {
    element.removeAttribute("data-audio-level");
    element.className = "";
  }
  meet.mutate("data-audio-level");
  meet.mutate("class");
  const heading = showLeft(doc);
  meet.mutate();
  meet.advance(250);
  assert.equal(meet.ports[0].messages.at(-1).type, "left");
  heading.remove();
  meet.mutate();
  meet.advance(250);
  for (const { element, level, className } of indicators) {
    if (level !== null) element.setAttribute("data-audio-level", level);
    element.className = className;
  }
  meet.mutate("data-audio-level");
  meet.mutate("class");
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages[0].type, "roster");
});

test("a left screen and the call drawn again within one read's wait is a left and a new call", () => {
  const meet = joined();
  meet.show("left.html");
  meet.advance(100);
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports[0].messages.at(-1).type, "left");
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages[0].type, "roster");
});

test("a grid taken away and drawn again with no screen between is the same call", () => {
  const meet = joined();
  const grid = meet.document.querySelector(".grid");
  const parent = grid.parentNode;
  grid.remove();
  meet.mutate();
  meet.advance(100);
  parent.prepend(grid);
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.ports.length, 1);
  assert.equal(meet.messages.some((message) => message.type === "left"), false);
});

test("the person's tile replaced under a new participant id never makes You a name or a speaker, and speaking waits for the self name on that tile", () => {
  const meet = joined();
  const doc = meet.document;
  const stand = newTile(doc, "spaces/fixture/devices/5", "You");
  doc.querySelector(`[data-participant-id="${SELF}"]`).replaceWith(stand);
  meet.mutate();
  meet.advance(3000);
  stand.setAttribute("data-self-name", "Sam Rivera");
  meet.mutate("data-self-name");
  meet.advance(250);
  assert.deepEqual(rosters(meet.messages), [ALL]);
  assert.deepEqual(edges(meet.messages), [
    ["speaking", "Ada Okafor"],
    ["speaking", "Priya Raman"],
    ["stopped", "Ada Okafor"],
    ["stopped", "Priya Raman"],
    ["speaking", "Ada Okafor"],
    ["speaking", "Priya Raman"],
  ]);
  assert.equal(JSON.stringify(meet.messages).includes("You"), false);
});

test("a first drawing with only Ada and Priya, a copy of the self name inside Priya's tile, leaves Priya her name and no one speaking", () => {
  const meet = joined("call.html", (doc) => {
    only(doc, [ADA, PRIYA]);
    const copy = doc.createElement("div");
    copy.setAttribute("data-self-name", "Sam Rivera");
    doc.querySelector(`[data-participant-id="${PRIYA}"]`).prepend(copy);
  });
  assert.deepEqual(rosters(meet.messages), [["Ada Okafor", "Priya Raman"]]);
  meet.advance(3000);
  assert.deepEqual(edges(meet.messages), []);
});

test("joining alone with no clear self name sends You, still sends it once someone joins, and a late clear self name corrects it", () => {
  let ada = null;
  const meet = joined("call-self-inside-every-tile.html", (doc) => {
    ada = doc.querySelector(`[data-participant-id="${ADA}"]`);
    only(doc, [SELF]);
  });
  const grid = meet.document.querySelector(".grid");
  grid.appendChild(ada);
  meet.mutate();
  meet.advance(250);
  meet.document.querySelector(`[data-participant-id="${SELF}"]`).setAttribute("data-self-name", "Sam Rivera");
  meet.mutate("data-self-name");
  meet.advance(250);
  assert.deepEqual(rosters(meet.messages), [["You"], ["Ada Okafor", "You"], ["Ada Okafor", "Sam Rivera"]]);
  assert.deepEqual(edges(meet.messages), [["speaking", "Ada Okafor"]]);
});

test("the person's tile drawn again as a new element with the same participant id keeps the person's name and silence", () => {
  const meet = joined();
  const doc = meet.document;
  doc.querySelector(`[data-participant-id="${SELF}"]`).replaceWith(newTile(doc, SELF, "You"));
  meet.mutate();
  meet.advance(3000);
  assert.deepEqual(rosters(meet.messages), [ALL]);
  assert.deepEqual(edges(meet.messages), [["speaking", "Ada Okafor"], ["speaking", "Priya Raman"]]);
});

test("after a rejoin the microphone state from a toggle left over from before is held until the toggle changes", () => {
  const meet = joined();
  const doc = meet.document;
  const grid = doc.querySelector(".grid");
  const parent = grid.parentNode;
  grid.remove();
  const heading = showLeft(doc);
  meet.mutate();
  meet.advance(250);
  heading.remove();
  parent.prepend(grid);
  meet.mutate();
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages.some((message) => message.type === "muted"), false);
  const mic = doc.querySelector('[aria-label^="Turn off microphone"]');
  mic.setAttribute("data-is-muted", "true");
  meet.mutate("data-is-muted");
  meet.advance(250);
  mic.setAttribute("data-is-muted", "false");
  meet.mutate("data-is-muted");
  meet.advance(250);
  assert.deepEqual(meet.ports[1].messages.filter((message) => message.type === "muted"), [
    { type: "muted", value: true },
    { type: "muted", value: false },
  ]);
});

test("a microphone toggle drawn new for the call sends its state on joining", () => {
  const meet = joined();
  assert.deepEqual(meet.messages.slice(0, 2).map((message) => message.type), ["roster", "muted"]);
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
  meet.mutate("class");
  meet.advance(250);
  const quiet = meet.now;
  const before = meet.reads.length;
  meet.advance(900);
  meet.document.querySelector('[data-audio-level="2"]').setAttribute("data-audio-level", "3");
  meet.mutate("data-audio-level");
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(200);
  meet.document.querySelector('[data-audio-level="3"]').setAttribute("data-audio-level", "2");
  meet.mutate("data-audio-level");
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(1000);
  assert.deepEqual(meet.reads.slice(before), [quiet + 1000, quiet + 1350]);
});

test("an empty self name, on a remote's tile or on the person's own, confirms no one: no one speaks and the remote keeps their name", () => {
  for (const id of [PRIYA, SELF]) {
    const meet = joined("call.html", (doc) => {
      const own = doc.querySelector(`[data-participant-id="${SELF}"]`);
      own.removeAttribute("data-self-name");
      for (const inner of own.querySelectorAll("[data-self-name]")) inner.remove();
      doc.querySelector(`[data-participant-id="${id}"]`).setAttribute("data-self-name", "");
    });
    meet.advance(3000);
    assert.deepEqual(rosters(meet.messages), [["Ada Okafor", "Priya Raman", "Tomas Lindqvist", "You"]], id);
    assert.deepEqual(edges(meet.messages), [], id);
  }
});

test("once the person is confirmed, a remote's tile marked with another name never takes their place, and their name never speaks", () => {
  const meet = joined();
  const doc = meet.document;
  doc.querySelector(`[data-participant-id="${SELF}"]`).replaceWith(newTile(doc, "spaces/fixture/devices/5", "Sam Rivera"));
  doc.querySelector(`[data-participant-id="${ADA}"]`).setAttribute("data-self-name", "Different Name");
  meet.mutate();
  meet.advance(3000);
  for (const names of rosters(meet.messages)) assert.ok(names.includes("Ada Okafor"), JSON.stringify(names));
  const speakers = edges(meet.messages).map(([, name]) => name);
  assert.equal(speakers.includes("Sam Rivera") || speakers.includes("You"), false, JSON.stringify(speakers));
});

test("a confirmed tile labelled with the person's name and a speaking replacement labelled You, drawn at once, never put You in a message", () => {
  const meet = joined("call.html", (doc) => {
    doc.querySelector(`[data-participant-id="${SELF}"] .notranslate`).textContent = "Sam Rivera";
  });
  meet.document.querySelector(".grid").appendChild(newTile(meet.document, "spaces/fixture/devices/5", "You"));
  meet.mutate();
  meet.advance(3000);
  assert.deepEqual(rosters(meet.messages), [ALL]);
  assert.equal(JSON.stringify(meet.messages).includes("You"), false);
});

test("a chat heading that starts with the left screen's words, or has them exactly inside a side panel, ends nothing while the grid is redrawn", () => {
  for (const words of ["You left the meeting early", "You left the meeting"]) {
    const meet = joined();
    const doc = meet.document;
    const grid = doc.querySelector(".grid");
    const parent = grid.parentNode;
    grid.remove();
    const heading = doc.createElement("h2");
    heading.textContent = words;
    doc.querySelector("aside").appendChild(heading);
    meet.mutate();
    meet.advance(100);
    parent.prepend(grid);
    meet.mutate();
    meet.advance(5000);
    assert.equal(meet.ports.length, 1, words);
    assert.equal(meet.messages.some((message) => message.type === "left"), false, words);
  }
});

test("a lobby in another language with an unrelated button that starts with Join now opens no call", () => {
  const meet = meetPage("lobby.html", {
    edit: (doc) => {
      doc.querySelector("h1").textContent = "Bitte um Teilnahme...";
      for (const button of doc.querySelectorAll("button")) {
        if (button.textContent === "Join now") button.textContent = "Jetzt teilnehmen";
      }
      const decoy = doc.createElement("button");
      decoy.textContent = "Join now to discuss";
      doc.body.appendChild(decoy);
    },
  });
  meet.show("call.html");
  meet.advance(5000);
  assert.equal(meet.ports.length, 0);
});

test("a grid that is hidden, not displayed, invisible or of no size under the left screen is no call: the call says left and the next grid opens a new one", () => {
  const hides = {
    hidden: (grid) => grid.setAttribute("hidden", ""),
    "display none": (grid) => grid.setAttribute("style", "display: none"),
    "visibility hidden": (grid) => grid.setAttribute("style", "visibility: hidden"),
    "no size": (grid) => {
      for (const tile of grid.querySelectorAll(".tile")) tile.setAttribute("style", "width: 0; height: 0");
    },
  };
  for (const [how, hide] of Object.entries(hides)) {
    const meet = joined();
    const doc = meet.document;
    hide(doc.querySelector(".grid"));
    showLeft(doc);
    meet.mutate();
    meet.advance(250);
    assert.equal(meet.ports[0].messages.at(-1).type, "left", how);
    meet.show("call.html");
    meet.advance(250);
    assert.equal(meet.ports.length, 2, how);
    assert.equal(meet.ports[1].messages[0].type, "roster", how);
  }
});

test("a grid and a left screen that swap by a hidden or style attribute alone are seen", () => {
  for (const [attribute, hide, show] of [
    ["hidden", (element) => element.setAttribute("hidden", ""), (element) => element.removeAttribute("hidden")],
    ["style", (element) => element.setAttribute("style", "display: none"), (element) => element.setAttribute("style", "")],
  ]) {
    const meet = joined("call.html", (doc) => hide(showLeft(doc)));
    assert.equal(meet.ports.length, 1, attribute);
    const doc = meet.document;
    hide(doc.querySelector(".grid"));
    show(doc.querySelector("h1"));
    meet.mutate(attribute);
    meet.advance(250);
    assert.equal(meet.ports[0].messages.at(-1).type, "left", attribute);
  }
});

test("a heading whose text alone turns into the left screen's words is seen", () => {
  const meet = joined();
  const doc = meet.document;
  const heading = doc.createElement("h1");
  heading.textContent = "Loading";
  doc.querySelector(".grid").replaceWith(heading);
  meet.mutate();
  meet.advance(250);
  heading.firstChild.textContent = "You left the meeting";
  meet.mutate("text");
  meet.advance(250);
  assert.equal(meet.ports[0].messages.at(-1).type, "left");
});

test("a read due from the last call never reads the next one early: the new call's first read comes 250 ms after it opens", () => {
  const meet = joined();
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.mutate("class");
  meet.advance(250);
  meet.advance(950);
  meet.show("left.html");
  meet.advance(10);
  const openedAt = meet.now;
  meet.show("call.html");
  meet.advance(300);
  const starts = meet.ports[1].messages.filter((message) => message.type === "speaking").map((message) => message.start);
  assert.deepEqual(starts, [openedAt + 250, openedAt + 250]);
});

test("node's test runner finds only tests and the shared loader under test", () => {
  const scripts = readdirSync(new URL("./", import.meta.url), { recursive: true }).filter((file) => /\.[cm]?js$/.test(file));
  assert.deepEqual(scripts.filter((file) => !file.endsWith(".test.js") && file !== "load.js"), []);
});

test("the main CI workflow has no rule about the extension", () => {
  const ci = readFileSync(new URL("../../../.github/workflows/ci.yml", import.meta.url), "utf8");
  assert.equal(ci.includes("Extensions"), false);
});

// Sources/AwaazRemote/MeetSignal.swift isName, which drops a roster whole when one name fails it.
function helperTakes(name) {
  return name.length > 0 && [...name].length <= 200 && name.trim() === name && !/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(name);
}

test("a call with an emoji name and a bidi-marked name still sends a roster the helper takes", () => {
  const meet = meetPage("lobby.html");
  meet.show("call-names.html");
  meet.advance(250);
  const roster = meet.messages.find((message) => message.type === "roster");
  assert.deepEqual(roster.names, ["Noor \u{1F469}\u{1F4BB}", "Sam Rivera", "Yara Haddad"]);
  for (const name of roster.names) assert.ok(helperTakes(name), JSON.stringify(name));
  for (const message of meet.messages) if (message.name !== undefined) assert.ok(helperTakes(message.name), JSON.stringify(message));
});

test("the lobby's own preview tile opens no call, before or after asking to join, and the call opens once admitted", () => {
  const meet = meetPage("lobby-preview.html");
  meet.mutate();
  meet.advance(5000);
  meet.show("lobby-preview.html", (doc) => {
    doc.querySelector("h1").textContent = "Asking to be let in...";
    doc.querySelector("button:not([aria-label])").remove();
  });
  meet.advance(5000);
  assert.deepEqual([meet.ports.length, meet.reads.length], [0, 0]);
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 1);
  assert.deepEqual(meet.messages[0].names, ALL);
});

test("outside a call it watches only what shows a screen or a tile arriving, not classes, styles or audio levels", () => {
  const meet = joined();
  assert.deepEqual(meet.watching, WATCH);
  showLeft(meet.document);
  meet.mutate();
  meet.advance(250);
  assert.equal(meet.messages.at(-1).type, "left");
  assert.deepEqual(meet.watching, SCREENS);
  const checks = meet.phaseChecks.length;
  meet.document.querySelector("[data-audio-level]")?.setAttribute("data-audio-level", "4");
  meet.mutate("data-audio-level");
  meet.mutate("class");
  meet.mutate("style");
  meet.advance(5000);
  assert.equal(meet.phaseChecks.length, checks);
  meet.mutate();
  assert.equal(meet.phaseChecks.length, checks + 1);
});

test("after Ask to join, a moment with the preview tile drawn and no screen sends nothing when the waiting screen follows within a read", () => {
  const meet = meetPage("lobby-preview.html");
  const doc = meet.document;
  doc.querySelector("h1").remove();
  doc.querySelector("button:not([aria-label])").remove();
  meet.mutate();
  meet.advance(200);
  const heading = doc.createElement("h1");
  heading.textContent = "Asking to be let in...";
  doc.body.appendChild(heading);
  meet.mutate();
  meet.advance(5000);
  assert.deepEqual([meet.ports.length, meet.messages.length, meet.reads.length], [0, 0, 0]);
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 1);
  assert.deepEqual(meet.messages[0].names, ALL);
});
