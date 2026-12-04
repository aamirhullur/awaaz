import { test } from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import { build } from "../recorder/build.mjs";
import { summary } from "../recorder/summary.mjs";
import { extensionFiles, fakePort, meetPage, silentConsole, source } from "./load.js";

const recorderFile = (name) => fileURLToPath(new URL(`../recorder/${name}`, import.meta.url));
const shippedFile = (name) => readFileSync(new URL(`../extension/${name}`, import.meta.url), "utf8");

function callAndLeave(recorder) {
  const meet = meetPage("lobby.html", { recorder });
  meet.show("call.html");
  meet.advance(250);
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.mutate("class");
  meet.advance(2000);
  meet.show("left.html");
  meet.advance(250);
  return meet;
}

function recorderWorker() {
  const natives = [];
  const listeners = [];
  const quiet = silentConsole();
  let lastError;
  const context = vm.createContext({
    Date: { now: () => 7 },
    console: quiet.console,
    chrome: {
      runtime: {
        get lastError() {
          return lastError;
        },
        onConnect: { addListener: (listener) => listeners.push(listener) },
        connectNative: (name) => {
          const port = fakePort(name);
          natives.push(port);
          return port;
        },
      },
    },
  });
  context.importScripts = (file) => vm.runInContext(source(file), context, { filename: file });
  vm.runInContext(readFileSync(recorderFile("worker.js"), "utf8"), context, { filename: "recorder/worker.js" });
  return {
    natives,
    console: quiet.calls,
    connect(name) {
      const page = fakePort(name);
      for (const listener of listeners) listener(page);
      return page;
    },
    missing(port) {
      lastError = { message: "Specified native messaging host not found." };
      port.hangUp();
      lastError = undefined;
    },
  };
}

test("the shipped extension carries no recorder: it loads only call.js and content.js, and none of its files names the recorder", () => {
  const manifest = JSON.parse(source("manifest.json"));
  assert.deepEqual(manifest.content_scripts.map((script) => script.js), [["call.js", "content.js"]]);
  assert.equal(manifest.background.service_worker, "background.js");
  for (const file of extensionFiles()) assert.equal(/recorder/i.test(source(file)), false, file);
});

test("the recorder build is the extension's own files unchanged, plus the recorder's page script and worker, and says it is for development only", () => {
  const dir = mkdtempSync(join(tmpdir(), "meet-recorder-build-"));
  try {
    const out = build(join(dir, "build"));
    const manifest = JSON.parse(readFileSync(join(out, "manifest.json"), "utf8"));
    const shipped = JSON.parse(shippedFile("manifest.json"));
    assert.deepEqual(manifest.content_scripts[0].js, ["call.js", "recorder-page.js", "content.js"]);
    assert.equal(manifest.background.service_worker, "recorder-worker.js");
    assert.equal(manifest.name, `${shipped.name} (recorder, dev only)`);
    assert.deepEqual({ ...manifest, name: shipped.name, background: shipped.background, content_scripts: shipped.content_scripts }, shipped);
    for (const file of readdirSync(new URL("../extension/", import.meta.url))) {
      if (file !== "manifest.json") assert.equal(readFileSync(join(out, file), "utf8"), shippedFile(file), file);
    }
    assert.equal(readFileSync(join(out, "recorder-page.js"), "utf8"), readFileSync(recorderFile("page.js"), "utf8"));
    assert.throws(() => build(out), /not empty/);
  } finally {
    rmSync(dir, { recursive: true });
  }
});

test("with the recorder loaded the extension sends exactly what it sends without it", () => {
  assert.deepEqual(callAndLeave(true).messages, callAndLeave(false).messages);
});

test("the recorder logs each page state: its path, phase, the screen's words and element, each tile's drawn state and self name, and the mic", () => {
  const meet = callAndLeave(true);
  const pages = meet.recorded.filter((entry) => entry.kind === "page");
  assert.deepEqual(
    pages.map((entry) => [entry.path, entry.phase, entry.screen]),
    [
      ["/abc-defg-hij", "outside", { words: "Asking to be let in", tag: "h1", role: null }],
      ["/abc-defg-hij", "in", null],
      ["/abc-defg-hij", "in", null],
      ["/abc-defg-hij", "outside", { words: "You left the meeting", tag: "h1", role: null }],
    ],
  );
  assert.deepEqual(pages[1].tiles, [
    { p: "p1", drawn: "drawn", self: "Sam Rivera", selfInside: 1, speaks: true, label: "self label" },
    { p: "p2", drawn: "drawn", self: null, selfInside: 0, speaks: true, label: "name" },
    { p: "p3", drawn: "drawn", self: null, selfInside: 0, speaks: false, label: "name" },
    { p: "p4", drawn: "drawn", self: null, selfInside: 0, speaks: true, label: "name" },
    { p: "p2", drawn: "drawn", self: null, selfInside: 0, speaks: false, label: "name" },
    { p: "p5", drawn: "drawn", self: null, selfInside: 0, speaks: true, label: null },
  ]);
  assert.deepEqual(pages[1].mic, { muted: "false", drawn: "drawn" });
  assert.equal(pages[2].tiles[3].speaks, false);
  assert.deepEqual(meet.recorded[0], { t: 1_000_000, kind: "start", version: "0.1.0" });
});

test("each observer batch is summed up by what changed and where, with the time the phase check took", () => {
  const meet = meetPage("lobby.html", { recorder: true });
  meet.show("call.html");
  meet.advance(250);
  const doc = meet.document;
  meet.mutate("data-audio-level", [
    { type: "attributes", target: doc.querySelector('[data-audio-level="2"]'), attributeName: "data-audio-level" },
    { type: "attributes", target: doc.querySelector('[aria-label^="Turn off microphone"]'), attributeName: "data-is-muted" },
    { type: "characterData", target: doc.querySelector("aside .message span").firstChild },
    { type: "childList", target: doc.querySelector(".grid"), addedNodes: [doc.querySelector(".tile")], removedNodes: [] },
  ]);
  const batch = meet.recorded.filter((entry) => entry.kind === "batch").at(-1);
  assert.deepEqual(batch.changes, { "data-audio-level tile": 1, "data-is-muted mic": 1, "text other": 1, "added tile": 1 });
  assert.equal(batch.records, 4);
  assert.equal(batch.phaseMs, 0);
});

test("the recorder keeps no chat or caption text and no participant's name or id, only the self name Meet puts on tiles, and a near miss only as the words it nearly matched", () => {
  const meet = callAndLeave(true);
  meet.show("call.html", (doc) => {
    const decoy = doc.createElement("h2");
    decoy.textContent = "You left the meeting early";
    doc.querySelector("aside").appendChild(decoy);
  });
  meet.advance(250);
  const page = meet.recorded.filter((entry) => entry.kind === "page").at(-1);
  assert.deepEqual(page.near, [{ words: "You left the meeting", source: "text", extra: 6, panel: true, drawn: "drawn" }]);
  const text = JSON.stringify(meet.recorded);
  for (const secret of ["Lunch at noon?", "Chat Only Person", "secret caption text", "Caption Speaker", "Priya", "Tomas", "Ada", "You\"", "early", "spaces/"]) {
    assert.equal(text.includes(secret), false, `${secret} recorded`);
  }
  assert.ok(text.includes("Sam Rivera"));
});

test("when its connection drops, as when the tab goes into the back-forward cache, the page recorder reconnects on its next entry and logs nothing", () => {
  const meet = meetPage("lobby.html", { recorder: true });
  meet.recorderPorts[0].hangUp();
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.recorderPorts.length, 2);
  assert.equal(meet.recorderPorts[1].messages[0].kind, "batch");
  assert.equal(meet.ports.length, 1);
  assert.deepEqual(meet.console, []);
});

test("the recorder's worker gives its host every recorder entry and every message on a meet connection, while the Awaaz host still gets the call", () => {
  const sw = recorderWorker();
  sw.connect("meet-recorder").deliver({ t: 1, kind: "start", version: "0.1.0" });
  const page = sw.connect("meet");
  const roster = { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor"] };
  page.deliver(roster);
  page.deliver({ type: "left" });
  page.hangUp();
  const awaaz = sw.natives.find((port) => port.name === "com.razah.awaaz.meet");
  const log = sw.natives.find((port) => port.name === "com.razah.awaaz.meet.recorder");
  assert.deepEqual(awaaz.messages, [roster, { type: "left" }]);
  assert.deepEqual(log.messages, [
    { t: 1, kind: "start", version: "0.1.0" },
    { t: 7, kind: "port", event: "opened" },
    { t: 7, kind: "sent", message: roster },
    { t: 7, kind: "sent", message: { type: "left" } },
    { t: 7, kind: "port", event: "closed" },
  ]);
});

test("with no recorder host the worker stops recording at once, tries no more and logs nothing", () => {
  const sw = recorderWorker();
  const entries = sw.connect("meet-recorder");
  entries.deliver({ t: 1, kind: "start" });
  sw.missing(sw.natives[0]);
  for (let i = 0; i < 5; i += 1) entries.deliver({ t: 2 + i, kind: "batch" });
  sw.connect("meet").deliver({ type: "left" });
  assert.deepEqual(sw.natives.map((port) => port.name), ["com.razah.awaaz.meet.recorder", "com.razah.awaaz.meet"]);
  assert.deepEqual(sw.console, []);
});

test("the recorder's host writes each message as one line of JSON and keeps going after left until its input ends", async () => {
  const dir = mkdtempSync(join(tmpdir(), "meet-recorder-host-"));
  try {
    const out = join(dir, "log.jsonl");
    const host = spawn(process.execPath, [recorderFile("host.mjs"), out, "chrome-extension://blcliebjnpmobfcgbkaaoobiebhcjmoa/"]);
    const frame = (message) => {
      const body = Buffer.from(JSON.stringify(message));
      const head = Buffer.alloc(4);
      head.writeUInt32LE(body.length);
      return Buffer.concat([head, body]);
    };
    const messages = [{ t: 1, kind: "start" }, { t: 2, kind: "sent", message: { type: "left" } }, { t: 3, kind: "page", phase: "outside" }];
    const bytes = Buffer.concat(messages.map(frame));
    host.stdin.write(bytes.subarray(0, 7));
    host.stdin.end(bytes.subarray(7));
    const [code] = await once(host, "exit");
    assert.equal(code, 0);
    assert.deepEqual(readFileSync(out, "utf8").trim().split("\n").map((line) => JSON.parse(line)), messages);
  } finally {
    rmSync(dir, { recursive: true });
  }
});

test("a recorder log reads as a timeline of page states, connections and messages, then the batches in sum", () => {
  const meet = callAndLeave(true);
  const sent = meet.messages.map((message) => ({ t: meet.now, kind: "sent", message }));
  const lines = summary([...meet.recorded, ...sent].map((entry) => JSON.stringify(entry)).join("\n")).split("\n");
  assert.match(lines[0], /^\+\s+0 ms start$/);
  assert.match(lines[2], /\/abc-defg-hij outside on "Asking to be let in" \(h1\), tiles 0\/0 drawn, mic muted=false$/);
  assert.match(lines[3], /\/abc-defg-hij in, tiles 6\/6 drawn, self p1="Sam Rivera", mic muted=false$/);
  assert.ok(lines.some((line) => line.includes('sent {"type":"left"}')));
  assert.match(lines.at(-1), /^\d+ observer batches, slowest phase check 0 ms, changes \{\}$/);
});
