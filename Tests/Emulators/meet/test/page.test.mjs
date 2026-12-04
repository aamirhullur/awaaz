import { after, before, test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { connect, createServer } from "node:net";
import { join } from "node:path";
import { start } from "../server.mjs";
import { browser, missing } from "./browser.mjs";

const scenarios = new URL("../scenarios/", import.meta.url);
const why = await missing();
if (why && process.env.CI) throw new Error(why);

const READ = `(() => {
  const text = (node) => (node ? node.textContent.replace(/\\s+/g, " ").trim() : null);
  const mic = document.querySelector('[data-is-muted][aria-label*="microphone" i]');
  return {
    title: document.title,
    heading: text(document.querySelector("h1")),
    inCall: document.querySelector('button[aria-label*="Share screen"]') !== null,
    buttons: [...document.querySelectorAll("button:not(:has(.google-material-icons))")].map(text),
    leave: document.querySelector('button[aria-label="Leave call"]') !== null,
    tiles: [...document.querySelectorAll('[data-participant-id]:not([role="listitem"])')].map((tile) => ({
      id: tile.getAttribute("data-participant-id"),
      label: text(tile.querySelector("span.notranslate")),
      self: tile.getAttribute("data-self-name") ?? tile.querySelector("[data-self-name]")?.getAttribute("data-self-name") ?? null,
      level: tile.querySelector('[data-audio-level]:not([data-audio-level="0"])') !== null,
      lit: tile.querySelector(".Oaajhc") !== null,
      quiet: tile.querySelector(".gjg47c") !== null,
      muted: [...tile.querySelectorAll(".google-material-icons")].some((icon) => icon.textContent === "mic_off"),
    })),
    people: [...document.querySelectorAll('[role="list"][aria-label="Participants"] [role="listitem"]')].map((row) => row.getAttribute("aria-label")),
    mic: mic && { muted: mic.getAttribute("data-is-muted"), label: mic.getAttribute("aria-label") },
    muteButtonIsMic: mic !== null && document.querySelector("button[data-mute-button]") === mic,
  };
})()`;

function names(page) {
  return page.tiles.map((tile) => tile.label);
}

function speaking(page) {
  for (const tile of page.tiles) assert.equal(tile.level, tile.lit, `${tile.label}: the level and the class disagree`);
  for (const tile of page.tiles) assert.equal(tile.quiet, !tile.lit, `${tile.label}: lit and quiet at once`);
  return page.tiles.filter((tile) => tile.lit).map((tile) => tile.label);
}

let chrome;
before(async () => {
  if (why) return;
  chrome = browser("page");
});
after(async () => {
  await chrome?.close();
});

function settle(state, page = chrome) {
  return page.waitFor(`self.__meetEmulator && self.__meetEmulator.revision >= ${state.revision}`);
}

async function show(meet, time) {
  await settle(meet.jump(time));
  return chrome.evaluate(READ);
}

async function relay(port) {
  let held = null;
  const sockets = new Set();
  const later = (step) => (held ? held.push(step) : step());
  const server = createServer((client) => {
    const upstream = connect(port, "127.0.0.1");
    sockets.add(client).add(upstream);
    client.pipe(upstream);
    upstream.on("data", (chunk) => later(() => client.write(chunk)));
    upstream.on("end", () => later(() => client.end()));
    for (const [one, other] of [
      [client, upstream],
      [upstream, client],
    ]) {
      one.on("error", () => other.destroy());
      one.on("close", () => other.destroy());
    }
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  return {
    url: `http://127.0.0.1:${server.address().port}`,
    hold() {
      held = [];
    },
    release() {
      const steps = held;
      held = null;
      for (const step of steps) step();
    },
    async close() {
      for (const socket of sockets) socket.destroy();
      await new Promise((resolve) => server.close(resolve));
    },
  };
}

test("the standup's page shows the roster, who speaks, the mic and the leave at each step", { skip: why ?? false }, async (t) => {
  const meet = await start({ scenario: new URL("standup.json", scenarios).pathname });
  t.after(() => meet.stop());
  await chrome.open(meet.callUrl);
  const shown = await chrome.processes();
  assert.equal(shown.length, 1, "one browser runs on the throwaway profile");
  assert.match(shown[0], /--headless/);
  assert.match(shown[0], /--no-proxy-server/);

  let page = await chrome.evaluate(READ);
  assert.deepEqual([page.heading, page.inCall, page.leave, page.tiles.length], ["Asking to be let in...", false, true, 0]);
  assert.deepEqual(page.mic, { muted: "false", label: "Turn off microphone (ctrl + d)" });
  assert.equal(page.muteButtonIsMic, true, "button[data-mute-button] is the mic on the waiting screen");

  page = await show(meet, 2000);
  assert.equal(page.muteButtonIsMic, true, "button[data-mute-button] is the mic in the call");
  assert.equal(page.title, "Meet - qrs-tuvw-xyz");
  assert.equal(page.inCall, true);
  assert.deepEqual(names(page), ["Mira Castellanos", "Kofi Mensah", "You"]);
  assert.deepEqual(page.tiles.map((tile) => tile.self), [null, null, "Jordan Ellis"]);
  assert.deepEqual(page.tiles.map((tile) => tile.muted), [false, true, false]);
  assert.deepEqual(speaking(page), []);

  assert.deepEqual(speaking(await show(meet, 5000)), ["Mira Castellanos"]);
  page = await show(meet, 14_000);
  assert.deepEqual(speaking(page), []);
  assert.deepEqual(page.tiles.map((tile) => tile.muted), [false, false, false]);
  assert.deepEqual(speaking(await show(meet, 15_000)), ["Kofi Mensah"]);
  assert.deepEqual(speaking(await show(meet, 26_000)), ["You"]);

  page = await show(meet, 34_000);
  assert.deepEqual(page.mic, { muted: "true", label: "Turn on microphone (ctrl + d)" });
  assert.equal(page.muteButtonIsMic, true);
  assert.deepEqual(page.tiles.map((tile) => tile.muted), [false, false, true]);
  assert.deepEqual(speaking(page), []);
  assert.deepEqual(speaking(await show(meet, 36_000)), ["Mira Castellanos"]);

  page = await show(meet, 42_000);
  assert.deepEqual([page.title, page.heading, page.inCall, page.tiles.length, page.mic], ["Meet", "You left the meeting", false, 0, null]);

  page = await show(meet, 5000);
  assert.deepEqual(speaking(page), ["Mira Castellanos"]);
  assert.equal(page.tiles[2].id, "spaces/qrstuvwxyz/devices/103");
});

test("the ten-person call shows overlapping speech, the late joiner and the people list", { skip: why ?? false }, async (t) => {
  const meet = await start({ scenario: new URL("big-call.json", scenarios).pathname });
  t.after(() => meet.stop());
  await chrome.open(meet.callUrl);

  let page = await show(meet, 9000);
  assert.equal(page.tiles.length, 9);
  assert.deepEqual(speaking(page), ["Alex Moreau", "Bea Lindgren"]);
  assert.equal(page.mic.muted, "true");
  assert.deepEqual(speaking(await show(meet, 15_500)), ["Chidi Okoro", "Dana Whitfield"]);
  assert.equal(names(await show(meet, 19_999)).includes("Ivo Petrov"), false);
  page = await show(meet, 20_000);
  assert.equal(page.tiles.length, 10);
  assert.equal(names(page).at(-1), "Ivo Petrov");
  assert.deepEqual(speaking(await show(meet, 26_500)), ["Emil Novak", "Farah Qureshi", "Ivo Petrov"]);

  assert.deepEqual(page.people, []);
  await chrome.click('button[aria-label="People"]');
  await chrome.waitFor(`document.querySelectorAll('[role="listitem"]').length === 10`);
  page = await chrome.evaluate(READ);
  assert.deepEqual(page.people, ["Alex Moreau", "Bea Lindgren", "Chidi Okoro", "Dana Whitfield", "Emil Novak", "Farah Qureshi", "Gus Halvorsen", "Hana Sato", "Lena Ortiz", "Ivo Petrov"]);
  assert.equal(page.tiles.length, 10, "rows in the people list are not counted as tiles");

  page = await show(meet, 34_000);
  assert.equal(page.mic.muted, "false");
  assert.deepEqual(speaking(page), ["You"]);
  page = await show(meet, 41_000);
  assert.equal(names(page).includes("Gus Halvorsen"), false);
  assert.equal(page.people.length, 9);
  assert.equal((await show(meet, 50_000)).heading, "You left the meeting");
});

test("jumping back puts restored tiles and People rows where a direct render puts them", { skip: why ?? false }, async (t) => {
  const meet = await start({ scenario: new URL("big-call.json", scenarios).pathname });
  t.after(() => meet.stop());
  meet.jump(39_000);
  await chrome.open(meet.callUrl);
  await chrome.click('button[aria-label="People"]');
  await chrome.waitFor(`document.querySelectorAll('[role="listitem"]').length === 10`);
  const direct = await chrome.evaluate(READ);
  assert.deepEqual(direct.people, meet.state().people.map((person) => person.name));
  assert.equal(names(await show(meet, 41_000)).includes("Gus Halvorsen"), false);
  const rewound = await show(meet, 39_000);
  assert.deepEqual(names(rewound), names(direct));
  assert.deepEqual(rewound.people, direct.people);
});

test("the page's own buttons mute, leave and rejoin the call", { skip: why ?? false }, async (t) => {
  const meet = await start({ scenario: new URL("standup.json", scenarios).pathname });
  t.after(() => meet.stop());
  meet.jump(5000);
  await chrome.open(meet.callUrl);
  await chrome.click('[data-is-muted][aria-label*="microphone" i]');
  await chrome.waitFor(`document.querySelector('[data-is-muted][aria-label*="microphone" i]').getAttribute("data-is-muted") === "true"`);
  assert.equal(meet.state().self.muted, true);
  await chrome.click('button[aria-label="Leave call"]');
  await chrome.waitFor(`self.__meetEmulator.phase === "left"`);
  assert.equal(meet.state().phase, "left");
  await chrome.press("Rejoin");
  await chrome.waitFor(`self.__meetEmulator.phase === "call"`);
  const page = await chrome.evaluate(READ);
  assert.equal(page.tiles.at(-1).id, "spaces/qrstuvwxyz/devices/104");
  assert.equal(page.mic.muted, "true");
});

test("with prejoin the page opens on Ready to join, and Join now moves it to the waiting screen or the call", { skip: why ?? false }, async (t) => {
  const scenario = { ...JSON.parse(readFileSync(new URL("standup.json", scenarios), "utf8")), self: { name: "Jordan Ellis", prejoin: true } };
  const meet = await start({ scenario });
  t.after(() => meet.stop());
  await chrome.open(meet.callUrl);
  let page = await chrome.evaluate(READ);
  assert.deepEqual([page.title, page.heading, page.inCall, page.leave, page.tiles.length], ["Meet - qrs-tuvw-xyz", "Ready to join?", false, false, 0]);
  assert.deepEqual(page.buttons, ["Ask to join"]);
  assert.deepEqual(page.mic, { muted: "false", label: "Turn off microphone (ctrl + d)" });
  assert.equal(page.muteButtonIsMic, true, "button[data-mute-button] is the mic on the pre-join screen");
  assert.equal(await chrome.evaluate(`document.querySelectorAll("[data-is-muted]")[1].getAttribute("aria-label")`), "Turn on camera (ctrl + e)");

  await chrome.click('[data-is-muted][aria-label*="microphone" i]');
  await chrome.waitFor(`document.querySelector('[data-is-muted][aria-label*="microphone" i]').getAttribute("data-is-muted") === "true"`);
  await chrome.press("Ask to join");
  await chrome.waitFor(`self.__meetEmulator.phase === "lobby"`);
  page = await chrome.evaluate(READ);
  assert.deepEqual([page.heading, page.leave, page.mic.muted], ["Asking to be let in...", true, "true"]);
  page = await show(meet, 2000);
  assert.deepEqual(names(page), ["Mira Castellanos", "Kofi Mensah", "You"]);

  await settle(meet.reset());
  page = await chrome.evaluate(READ);
  assert.deepEqual([page.heading, page.tiles.length, page.mic.muted], ["Ready to join?", 0, "false"], "a reset returns to the pre-join screen");
  page = await show(meet, 3000);
  assert.deepEqual([page.heading, page.buttons], ["Ready to join?", ["Join now"]], "past the timeline's join of self, the button joins at once");
  await chrome.press("Join now");
  await chrome.waitFor(`self.__meetEmulator.phase === "call"`);
  assert.deepEqual(names(await chrome.evaluate(READ)), ["Mira Castellanos", "Kofi Mensah", "You"]);
});

test("a test waits for the revision a control returns, so an update still on its way is never read early", { skip: why ?? false }, async (t) => {
  const meet = await start({ scenario: new URL("standup.json", scenarios).pathname });
  const slow = await relay(meet.port);
  t.after(async () => {
    await slow.close();
    await meet.stop();
  });
  await chrome.open(`${slow.url}/${meet.scenario.code}`);
  const muted = meet.act("mute");
  await chrome.waitFor(`${READ}.mic.muted === "true"`);
  slow.hold();
  const reset = meet.reset();
  const stale = await chrome.evaluate(`[self.__meetEmulator.time, ${READ}.mic.muted]`);
  assert.deepEqual(stale, [0, "true"], "while the reset is on its way the page reads 0 ms with the mic muted, so a wait on time would pass here");
  assert.ok(Number.isInteger(reset.revision) && reset.revision > muted.revision, `the reset to the same moment gets a later revision (${muted.revision}, then ${reset.revision})`);
  assert.equal(await chrome.evaluate(`self.__meetEmulator.revision >= ${reset.revision}`), false, "and the wait on it does not pass yet");
  slow.release();
  await settle(reset);
  assert.equal((await chrome.evaluate(READ)).mic.muted, "false");
});

test("a reset gives every open page a fresh call, with People closed and the camera off", { skip: why ?? false }, async (t) => {
  const meet = await start({ scenario: new URL("standup.json", scenarios).pathname });
  t.after(() => meet.stop());
  meet.jump(5000);
  await chrome.open(meet.callUrl);
  const camera = `document.querySelector('[data-is-muted][aria-label*="camera" i]').getAttribute("data-is-muted")`;
  const fresh = [(await chrome.evaluate(READ)).people, await chrome.evaluate(camera)];
  assert.deepEqual(fresh, [[], "true"]);
  await chrome.click('button[aria-label="People"]');
  await chrome.click('[data-is-muted][aria-label*="camera" i]');
  await chrome.waitFor(`document.querySelectorAll('[role="listitem"]').length === 3`);
  assert.equal(await chrome.evaluate(camera), "false");
  await settle(meet.reset());
  const page = await show(meet, 5000);
  assert.deepEqual([page.people, await chrome.evaluate(camera)], fresh, "after a reset the page shows what a fresh load shows");
});

test("a scenario can put the self name on every tile, as some Meet builds are reported to", { skip: why ?? false }, async (t) => {
  const meet = await start({
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [{ id: "ana", name: "Ana Example" }],
      page: { selfNameOnEveryTile: true, peoplePanel: true },
      timeline: [{ at: 0, join: ["ana", "self"] }],
    },
  });
  t.after(() => meet.stop());
  await chrome.open(meet.callUrl);
  const tiles = await chrome.evaluate(`[...document.querySelectorAll('[data-participant-id]:not([role="listitem"])')].map((tile) => [tile.getAttribute("data-self-name"), tile.querySelector("[data-self-name]").getAttribute("data-self-name")])`);
  assert.deepEqual(tiles, [
    [null, "Sam Example"],
    ["Sam Example", "Sam Example"],
  ]);
  assert.deepEqual((await chrome.evaluate(READ)).people, ["Ana Example", "Sam Example"]);
});

test("served over HTTPS, the call opens at meet.google.com while every other host stays unreachable", { skip: why ?? false }, async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "meet-emulator-tls-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  execFileSync("openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=meet.google.com", "-addext", "subjectAltName=DNS:meet.google.com", "-keyout", join(dir, "key.pem"), "-out", join(dir, "cert.pem")], { stdio: "ignore" });
  const meet = await start({ scenario: new URL("standup.json", scenarios).pathname, tls: { key: join(dir, "key.pem"), cert: join(dir, "cert.pem") } });
  const mapped = browser("tls", { meetPort: meet.port });
  t.after(async () => {
    await mapped.close();
    await meet.stop();
  });
  meet.jump(5000);
  await mapped.open("https://meet.google.com/qrs-tuvw-xyz");
  await mapped.waitFor(`self.__meetEmulator && self.__meetEmulator.phase === "call"`);
  assert.equal(await mapped.evaluate("location.href"), "https://meet.google.com/qrs-tuvw-xyz");
  assert.deepEqual(names(await mapped.evaluate(READ)), ["Mira Castellanos", "Kofi Mensah", "You"]);
  meet.jump(42_000);
  await mapped.waitFor(`self.__meetEmulator.phase === "left"`);
  assert.match((await mapped.processes())[0], /--no-proxy-server/);
  for (const outside of ["https://example.com/", "http://example.com/", "https://accounts.google.com/"]) {
    const failure = await mapped.open(outside).then(
      () => "reached",
      (error) => `${error.stdout ?? ""}${error.stderr ?? ""}`,
    );
    assert.match(failure, /ERR_NAME_NOT_RESOLVED/, `${outside} must fail to resolve, not fail later`);
  }
});
