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

const LOG = "com.razah.awaaz.meet.recorder";
const SECRETS = ["Ada", "Okafor", "Priya", "Raman", "Sam", "Rivera", "Tomas", "Lindqvist", "Lunch at noon?", "Chat Only Person", "secret caption text", "Caption Speaker", "You\"", "early", "spaces/", "fixture/devices", "abc-defg-hij", "abc", "defg", "hij"];

function callAndLeave(recorder, onConnect) {
  const meet = meetPage("lobby.html", { recorder, onConnect });
  meet.show("call.html");
  meet.advance(250);
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.mutate("class");
  meet.advance(2000);
  meet.show("left.html");
  meet.advance(250);
  return meet;
}

function wired(sw) {
  return (name, port) => {
    const far = sw.connect(name);
    const post = port.postMessage;
    port.postMessage = (message) => {
      post(message);
      far.deliver(message);
    };
    const disconnect = port.disconnect;
    port.disconnect = () => {
      disconnect();
      far.hangUp();
    };
  };
}

function assertNoSecrets(text, where) {
  for (const secret of SECRETS) assert.equal(text.includes(secret), false, `${secret} in ${where}`);
}

function withoutMarkupWords(entries) {
  return JSON.stringify(entries).replaceAll('{"text":"You"}', "{}");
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
  context.self = context;
  context.importScripts = (...files) => {
    for (const file of files) {
      const text = file === "recorder-markup.js" ? readFileSync(recorderFile("markup.js"), "utf8") : source(file);
      vm.runInContext(text, context, { filename: file });
    }
  };
  vm.runInContext(readFileSync(recorderFile("worker.js"), "utf8"), context, { filename: "recorder/worker.js" });
  return {
    natives,
    global: context,
    get log() {
      return natives.find((port) => port.name === LOG)?.messages ?? [];
    },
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
    assert.deepEqual(manifest.content_scripts[0].js, ["call.js", "recorder-markup.js", "recorder-page.js", "content.js"]);
    assert.equal(manifest.background.service_worker, "recorder-worker.js");
    assert.equal(manifest.name, `${shipped.name} (recorder, dev only)`);
    assert.deepEqual({ ...manifest, name: shipped.name, background: shipped.background, content_scripts: shipped.content_scripts }, shipped);
    for (const file of readdirSync(new URL("../extension/", import.meta.url))) {
      if (file !== "manifest.json") assert.equal(readFileSync(join(out, file), "utf8"), shippedFile(file), file);
    }
    assert.equal(readFileSync(join(out, "recorder-page.js"), "utf8"), readFileSync(recorderFile("page.js"), "utf8"));
    assert.equal(readFileSync(join(out, "recorder-markup.js"), "utf8"), readFileSync(recorderFile("markup.js"), "utf8"));
    assert.throws(() => build(out), /not empty/);
  } finally {
    rmSync(dir, { recursive: true });
  }
});

test("with the recorder loaded the extension sends exactly what it sends without it", () => {
  assert.deepEqual(callAndLeave(true).messages, callAndLeave(false).messages);
});

test("the recorder logs each page state: its meeting code as a token, phase, the screen's words and element, each tile's drawn state and self name as a token with two flags, and the mic", () => {
  const meet = callAndLeave(true);
  const pages = meet.recorded.filter((entry) => entry.kind === "page");
  const code = pages[0].code;
  assert.match(code, /^h:[0-9a-f]{16}$/);
  assert.deepEqual(
    pages.map((entry) => [entry.code, entry.phase, entry.screen]),
    [
      [code, "outside", { words: "Asking to be let in", tag: "h1", role: null }],
      [code, "in", null],
      [code, "in", null],
      [code, "outside", { words: "You left the meeting", tag: "h1", role: null }],
    ],
  );
  const self = pages[1].tiles[0].self;
  assert.match(self.name, /^h:[0-9a-f]{16}$/);
  assert.deepEqual(pages[1].tiles, [
    { p: "p1", drawn: "drawn", self: { name: self.name, empty: false, first: true }, selfInside: 1, speaks: true, label: "self label" },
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

test("observer batches are summed up by what changed and where, with the max and total time of the phase check, the page read and the change count", () => {
  const meet = meetPage("lobby.html", { recorder: true, perfStep: 1 });
  meet.show("call.html");
  meet.advance(1000);
  const doc = meet.document;
  meet.mutate("data-audio-level", [
    { type: "attributes", target: doc.querySelector('[data-audio-level="2"]'), attributeName: "data-audio-level" },
    { type: "attributes", target: doc.querySelector('[aria-label^="Turn off microphone"]'), attributeName: "data-is-muted" },
    { type: "characterData", target: doc.querySelector("aside .message span").firstChild },
    { type: "childList", target: doc.querySelector(".grid"), addedNodes: [doc.querySelector(".tile")], removedNodes: [] },
  ]);
  meet.advance(1000);
  const batch = meet.recorded.filter((entry) => entry.kind === "batches").at(-1);
  assert.deepEqual(batch.changes, { "data-audio-level tile": 1, "data-is-muted mic": 1, "text other": 1, "added tile": 1 });
  assert.equal(batch.batches, 1);
  assert.equal(batch.records, 4);
  assert.deepEqual([batch.phaseMs, batch.pageMs, batch.changesMs], [{ max: 1, total: 1 }, { max: 1, total: 1 }, { max: 1, total: 1 }]);
});

test("however fast Meet changes the page, the recorder logs at most one batch entry a second", () => {
  const meet = meetPage("call.html", { recorder: true, perfStep: 1 });
  const tile = meet.document.querySelector('[data-audio-level="2"]');
  const start = meet.recorded.length;
  for (let i = 0; i < 300; i += 1) {
    tile.setAttribute("style", `opacity: ${i % 2}`);
    meet.mutate("style", [{ type: "attributes", target: tile, attributeName: "style" }]);
    meet.advance(10);
  }
  meet.advance(1000);
  const batches = meet.recorded.slice(start).filter((entry) => entry.kind === "batch" || entry.kind === "batches");
  assert.ok(batches.length <= 4, `${batches.length} batch entries in 4 s`);
  assert.equal(batches.reduce((sum, entry) => sum + entry.batches, 0), 300);
  assert.deepEqual(batches.at(-1).pageMs.max, 1);
  assert.equal(batches.reduce((sum, entry) => sum + entry.changesMs.total, 0), 300);
});

test("the recorder keeps no chat or caption text, no name, no participant id and no meeting code, in the page's entries, the log and its summary, and a near miss only as the words it nearly matched", () => {
  const sw = recorderWorker();
  const meet = callAndLeave(true, wired(sw));
  meet.show("call.html", (doc) => {
    const decoy = doc.createElement("h2");
    decoy.textContent = "You left the meeting early";
    doc.querySelector("aside").appendChild(decoy);
  });
  meet.advance(1500);
  const page = meet.recorded.filter((entry) => entry.kind === "page").at(-1);
  assert.deepEqual(page.near, [{ words: "You left the meeting", source: "text", extra: 6, panel: true, drawn: "drawn" }]);
  assertNoSecrets(withoutMarkupWords(meet.recorded), "the page's entries");
  const log = withoutMarkupWords(sw.log);
  assert.ok(sw.log.some((entry) => entry.kind === "sent" && entry.message.type === "roster"));
  assert.ok(sw.log.some((entry) => entry.kind === "sent" && entry.message.type === "speaking"));
  assert.ok(sw.log.some((entry) => entry.kind === "page" && entry.tiles?.some((tile) => tile.self)));
  assertNoSecrets(log, "the log");
  assertNoSecrets(summary(sw.log.map((entry) => JSON.stringify(entry)).join("\n")), "the summary");
  assert.deepEqual(sw.log.filter((entry) => "dropped" in entry || "dropped" in (entry.message ?? {}) || entry.kind === "unknown"), []);
});

test("in the log every name is an alias in order of first sight, the same in tiles and messages, with the person's own marked self, and the meeting code is c1", () => {
  const sw = recorderWorker();
  callAndLeave(true, wired(sw));
  const tile = sw.log.find((entry) => entry.kind === "page" && entry.tiles?.length).tiles[0];
  assert.deepEqual(tile.self, { alias: "n1", empty: false, first: true });
  const sent = sw.log.filter((entry) => entry.kind === "sent").map((entry) => entry.message);
  assert.deepEqual(sent[0], { type: "roster", code: "c1", names: ["n2", "n3", "n1 (self)", "n4"] });
  assert.deepEqual(sent.filter((message) => message.type === "speaking").map((message) => message.name), ["n2", "n3"]);
  assert.deepEqual([...new Set(sw.log.filter((entry) => entry.kind === "page").map((entry) => entry.code))], ["c1"]);
});

test("a self name is logged as empty when blank, and as not the first when it differs from the first one seen", () => {
  const sw = recorderWorker();
  const meet = meetPage("call.html", { recorder: true, onConnect: wired(sw) });
  meet.show("call.html", (doc) => doc.querySelector(".tile").setAttribute("data-self-name", "  "));
  meet.show("call.html", (doc) => doc.querySelector(".tile").setAttribute("data-self-name", "Someone Else"));
  meet.show("call.html");
  const selves = sw.log.filter((entry) => entry.kind === "page").map((entry) => entry.tiles[0].self);
  assert.deepEqual(selves, [
    { alias: "n1", empty: false, first: true },
    { alias: null, empty: true, first: false },
    { alias: "n2", empty: false, first: false },
    { alias: "n1", empty: false, first: true },
  ]);
  assert.equal(JSON.stringify(sw.log).includes("Someone"), false);
});

test("when its connection drops, as when the tab goes into the back-forward cache, the page recorder reconnects on its next entry and logs nothing", () => {
  const meet = meetPage("lobby.html", { recorder: true });
  meet.recorderPorts[0].hangUp();
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.recorderPorts.length, 2);
  assert.equal(meet.recorderPorts[1].messages[0].kind, "page");
  assert.equal(meet.ports.length, 1);
  assert.deepEqual(meet.console, []);
});

test("the recorder's worker gives its host every recorder entry and every message on a meet connection with names and code as aliases, while the Awaaz host still gets the call", () => {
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
    { t: 7, kind: "aliases", event: "new" },
    { t: 1, kind: "start", version: "0.1.0" },
    { t: 7, kind: "port", event: "opened" },
    { t: 7, kind: "sent", message: { type: "roster", code: "c1", names: ["n1"] } },
    { t: 7, kind: "sent", message: { type: "left" } },
    { t: 7, kind: "port", event: "closed" },
  ]);
});

test("the worker writes a page entry only as its table allows: a field it does not know, or text where a fixed word, number, alias or hash belongs, is dropped and counted, never written", () => {
  const sw = recorderWorker();
  const recorder = sw.connect("meet-recorder");
  recorder.deliver({
    t: 1,
    kind: "page",
    code: "abc-defg-hij",
    phase: "in",
    url: "https://meet.google.com/abc-defg-hij?authuser=sam@x",
    screen: { words: "Sam Rivera", tag: "Ada", role: "Okafor" },
    near: [{ words: "You left the meeting", source: "text", extra: "Lunch at noon?", panel: true, drawn: "drawn" }, "secret caption text"],
    tiles: [
      { p: "spaces/fixture/devices/1", drawn: "drawn", self: { name: "h:0123456789abcdef", raw: "Sam Rivera", empty: false, first: true }, selfInside: 1, speaks: true, label: "Priya Raman" },
      { p: "p1234567890123456789", drawn: "drawn", self: null, selfInside: 0, speaks: false, label: "name" },
    ],
    mic: { muted: "Tomas", drawn: "drawn" },
  });
  recorder.deliver({ t: 2, kind: "batches", batches: 1, records: 3, changes: { "added tile": 2, "Caption Speaker tile": 1 }, phaseMs: { max: 0.1, total: "Lindqvist" }, pageMs: { max: 0.2, total: 0.2 }, changesMs: { max: 0, total: 0 } });
  recorder.deliver({ t: 3, kind: "Chat Only Person", text: "secret caption text" });
  assert.deepEqual(sw.log, [
    { t: 7, kind: "aliases", event: "new" },
    {
      t: 1,
      kind: "page",
      phase: "in",
      screen: { tag: "other", role: "other" },
      near: [{ words: "You left the meeting", source: "text", panel: true, drawn: "drawn" }],
      tiles: [
        { drawn: "drawn", self: { alias: "n1", empty: false, first: true }, selfInside: 1, speaks: true },
        { drawn: "drawn", self: null, selfInside: 0, speaks: false, label: "name" },
      ],
      mic: { muted: "other", drawn: "drawn" },
      dropped: 9,
    },
    { t: 2, kind: "batches", batches: 1, records: 3, changes: { "added tile": 2 }, phaseMs: { max: 0.1 }, pageMs: { max: 0.2, total: 0.2 }, changesMs: { max: 0, total: 0 }, dropped: 2 },
    { t: 7, kind: "unknown" },
  ]);
  assertNoSecrets(JSON.stringify(sw.log), "the log");
});

test("the worker writes a message on the call's connection only as its table allows: a known type, a true or false value, numeric times, and names and code as aliases", () => {
  const sw = recorderWorker();
  const page = sw.connect("meet");
  page.deliver({ type: "Sam Rivera", value: "secret caption text", start: "abc-defg-hij", end: 5, name: { first: "Ada" }, names: ["Priya Raman", 7], code: "xyz-wxyz-xyz", note: "Lunch at noon?" });
  page.deliver({ type: "muted", value: true });
  page.deliver("Tomas Lindqvist");
  assert.deepEqual(
    sw.log.filter((entry) => entry.kind === "sent").map((entry) => entry.message),
    [{ end: 5, names: ["n1"], code: "c1", dropped: 6 }, { type: "muted", value: true }, { dropped: 1 }],
  );
  assertNoSecrets(JSON.stringify(sw.log), "the log");
});

test("the recorder's worker leaves the service worker's own self in place", () => {
  const sw = recorderWorker();
  assert.equal(sw.global.self, sw.global);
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
  const sw = recorderWorker();
  const meet = callAndLeave(true, wired(sw));
  meet.advance(1000);
  const lines = summary(sw.log.map((entry) => JSON.stringify(entry)).join("\n")).split("\n");
  assert.match(lines[0], /^\+\s+0 ms   aliases new$/);
  assert.match(lines[1], /^\+\s*\d+ ms start$/);
  assert.match(lines[3], /c1 outside on "Asking to be let in" \(h1\), tiles 0\/0 drawn, mic muted=false$/);
  assert.match(lines[4], /c1 in, tiles 6\/6 drawn, self p1=n1, mic muted=false$/);
  assert.ok(lines.some((line) => line.includes('sent {"type":"roster","code":"c1","names":["n2","n3","n1 (self)","n4"]}')));
  assert.ok(lines.some((line) => line.includes('sent {"type":"left"}')));
  assert.match(lines.at(-1), /^\d+ observer batches in \d+ entries; phase max 0 ms, total 0 ms; page max 0 ms, total 0 ms; changes max 0 ms, total 0 ms; changes \{\}$/);
});

function markupTexts(node, out = []) {
  if (node.text !== undefined) out.push(node.text);
  for (const kid of node.kids ?? []) markupTexts(kid, out);
  return out;
}

function markupNodes(node) {
  return node.text !== undefined ? 0 : 1 + (node.kids ?? []).reduce((sum, kid) => sum + markupNodes(kid), 0);
}

test("at each phase change and each new tile reading the recorder logs a markup snapshot of every tile and the microphone, with its ancestors, tags, roles, classes and attributes, and every text and value it does not know as a hash", () => {
  const meet = callAndLeave(true);
  const markups = meet.recorded.filter((entry) => entry.kind === "markup");
  assert.ok(markups.length >= 3, `${markups.length} snapshots`);
  const inCall = markups.find((entry) => entry.roots.some((root) => root.why === "tile"));
  const tiles = inCall.roots.filter((root) => root.why === "tile");
  assert.deepEqual(tiles.map((root) => root.p), ["p1", "p2", "p3", "p4", "p2", "p5"]);
  const self = meet.recorded.find((entry) => entry.kind === "page" && entry.tiles?.length).tiles[0].self.name;
  const first = tiles[0].tree;
  assert.equal(first.tag, "div");
  assert.deepEqual(first.cls, ["tile"]);
  assert.equal(first.attrs["data-self-name"], self);
  assert.match(first.attrs["data-participant-id"], /^h:[0-9a-f]{16}$/);
  assert.equal(first.drawn, "drawn");
  assert.deepEqual(markupTexts(first), ["You"]);
  assert.equal(first.kids[0].attrs["data-self-name"], self);
  assert.deepEqual(tiles[0].path.map((node) => [node.tag, node.cls ?? [], node.children]), [["div", ["grid"], 6], ["div", [], 4], ["body", [], 1], ["html", [], 2]]);
  assert.equal(tiles[0].path[1].attrs.jsname, "BOHaEe");
  assert.equal(tiles[0].path[1].attrs.role, "main");
  assert.ok(markupTexts(tiles[1].tree)[0].startsWith("h:"));
  assert.ok(inCall.roots.some((root) => root.why === "mic" && root.tree.attrs["data-is-muted"] === "false"));
  assert.equal(typeof inCall.ms, "number");
  assert.equal(inCall.reason, "phase");
});

test("a known Meet sentence, such as the lobby's wait for the host, is captured word for word with the tree around it", () => {
  const meet = meetPage("lobby.html", {
    recorder: true,
    edit: (doc) => {
      doc.querySelector("h1").textContent = "Please wait until a meeting host brings you into the call";
    },
  });
  const markup = meet.recorded.find((entry) => entry.kind === "markup");
  const root = markup.roots.find((entry) => entry.why === "text");
  assert.equal(root.words, "Please wait until a meeting host brings you into the call");
  assert.ok(markupTexts(root.tree).includes("Please wait until a meeting host brings you into the call"));
  assert.ok(markupTexts(root.tree).some((text) => text.startsWith("h:")), "the name beside it is a hash");
});

test("a snapshot stops at its size limit and says how many children it left out, and the same page is not captured twice", () => {
  const meet = meetPage("call.html", {
    recorder: true,
    edit: (doc) => {
      const tile = doc.querySelector(".tile");
      for (let i = 0; i < 3000; i += 1) tile.appendChild(doc.createElement("i"));
    },
  });
  const markups = meet.recorded.filter((entry) => entry.kind === "markup");
  const all = markups[0].roots.reduce((sum, root) => sum + markupNodes(root.tree), 0);
  assert.ok(all <= 1500 + markups[0].roots.length * 5, `${all} nodes`);
  assert.ok(markups[0].roots[0].tree.more > 0);
  meet.mutate("class");
  meet.advance(1000);
  assert.equal(meet.recorded.filter((entry) => entry.kind === "markup").length, markups.length);
});

test("in the log a snapshot's names are aliases matching the roster's, and its classes, tags, roles and values pass the worker's table, and nothing else does", () => {
  const sw = recorderWorker();
  callAndLeave(true, wired(sw));
  const markup = sw.log.find((entry) => entry.kind === "markup" && entry.roots.some((root) => root.why === "tile"));
  assert.equal(markup.roots[0].tree.attrs["data-self-name"], "n1");
  const roster = sw.log.find((entry) => entry.kind === "sent" && entry.message.type === "roster").message.names;
  const same = new Map(sw.log.filter((entry) => entry.kind === "aliases" && entry.event === "same").map((entry) => [entry.text, entry.name]));
  const named = markup.roots.filter((root) => root.why === "tile").flatMap((root) => markupTexts(root.tree)).map((text) => same.get(text) ?? text);
  assert.ok(roster.filter((name) => !name.endsWith("(self)")).every((name) => named.includes(name)), `${roster} in ${named}`);
  assertNoSecrets(withoutMarkupWords(sw.log), "the log");
  const recorder = sw.connect("meet-recorder");
  recorder.deliver({
    t: 1,
    kind: "markup",
    reason: "phase",
    ms: 1,
    roots: [
      {
        why: "tile",
        p: "p1",
        path: [{ tag: "Ada Okafor", cls: ["Sam Rivera", "ok"], attrs: { role: "Priya", "data-x": "Lunch at noon?", onclick: "x" }, drawn: "drawn", children: 2 }],
        tree: { tag: "div", attrs: { "data-self-name": "h:0123456789abcdef", jsname: "Tomas Lindqvist" }, display: "contents", kids: [{ text: "Chat Only Person" }, { text: "You" }, { text: "h:0123456789abcdef" }] },
      },
      "secret caption text",
    ],
  });
  const last = sw.log.at(-1);
  assert.deepEqual(last, {
    t: 1,
    kind: "markup",
    reason: "phase",
    ms: 1,
    roots: [
      {
        why: "tile",
        p: "p1",
        path: [{ cls: ["ok"], attrs: { role: "other" }, drawn: "drawn", children: 2 }],
        tree: { tag: "div", attrs: { "data-self-name": last.roots[0].tree.attrs["data-self-name"] }, display: "contents", kids: [{}, { text: "You" }, { text: last.roots[0].tree.attrs["data-self-name"] }] },
      },
    ],
    dropped: 7,
  });
  assert.match(last.roots[0].tree.attrs["data-self-name"], /^t\d+$/);
  assertNoSecrets(withoutMarkupWords(sw.log), "the log");
});

test("the summary counts the snapshots, and with --markup prints each one's line, roots and trees", () => {
  const sw = recorderWorker();
  callAndLeave(true, wired(sw));
  const text = sw.log.map((entry) => JSON.stringify(entry)).join("\n");
  assert.match(summary(text).split("\n").at(-2), /^\d+ markup snapshots, \d+ elements, max [\d.]+ ms; --markup prints them$/);
  assert.equal(summary(text).includes("markup phase"), false);
  const trees = summary(text, { markup: true });
  assert.ok(trees.split("\n").some((line) => /markup phase: tile p1, .*mic; \d+ nodes, [\d.]+ ms$/.test(line)));
  assert.match(trees, /^  tile p1 in div\.grid drawn < div \[jsname=BOHaEe role=main\] drawn < body drawn < html drawn$/m);
  assert.match(trees, /^ {4}div\.tile \[data-participant-id=t\d+ data-self-name=n1\] drawn$/m);
  assert.match(trees, /^ {8}"You"$/m);
  assert.match(trees, /aliases same n1 = t\d+$/m);
});
