import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { request as httpsRequest } from "node:https";
import { get } from "node:http";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { performance } from "node:perf_hooks";
import { start } from "../server.mjs";
import { loadScenario, ScenarioError } from "../scenario.mjs";

const standup = new URL("../scenarios/standup.json", import.meta.url).pathname;
const cli = new URL("../../../../script/emulate-meet.sh", import.meta.url).pathname;

async function post(url) {
  const response = await fetch(url, { method: "POST" });
  return { status: response.status, body: await response.json() };
}

function messages(url) {
  const queue = [];
  const waiting = [];
  let request;
  const opened = new Promise((resolve, reject) => {
    request = get(url, (response) => {
      resolve(response);
      let buffer = "";
      response.setEncoding("utf8");
      response.on("data", (chunk) => {
        buffer += chunk;
        let end;
        while ((end = buffer.indexOf("\n\n")) !== -1) {
          const data = JSON.parse(buffer.slice(0, end).replace(/^data: /, ""));
          buffer = buffer.slice(end + 2);
          if (waiting.length) waiting.shift()(data);
          else queue.push(data);
        }
      });
    });
    request.on("error", reject);
  });
  return {
    opened,
    next: (within = 5000) => {
      if (queue.length) return Promise.resolve(queue.shift());
      return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error(`no message within ${within} ms`)), within);
        waiting.push((data) => {
          clearTimeout(timer);
          resolve(data);
        });
      });
    },
    close: () => request.destroy(),
  };
}

test("the call page is served at the meeting code with the state it starts in", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  assert.equal(meet.callUrl, `${meet.url}/qrs-tuvw-xyz`);
  assert.match(meet.url, /^http:\/\/127\.0\.0\.1:\d+$/);
  const page = await fetch(meet.callUrl);
  assert.equal(page.status, 200);
  const html = await page.text();
  assert.match(html, /<title>Meet - qrs-tuvw-xyz<\/title>/);
  assert.match(html, /self\.__meetBoot = \{"page":\{"peoplePanel":false,"selfNameOnEveryTile":false\},"state":\{"time":0,/);
  assert.equal((await fetch(`${meet.url}/zzz-zzzz-zzz`)).status, 404);
  assert.equal((await fetch(`${meet.url}/`)).status, 200);
  assert.equal((await fetch(`${meet.url}/favicon.ico`)).status, 204);
  assert.equal((await fetch(`${meet.url}/__emulator/page.js`)).headers.get("content-type"), "text/javascript; charset=utf-8");
  assert.equal((await fetch(`${meet.url}/__emulator/nothing`)).status, 404);
});

test("the clock moves only when told, by HTTP or by the returned controls", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  const state = await (await fetch(`${meet.url}/__emulator/state`)).json();
  assert.deepEqual([state.time, state.phase, state.clock], [0, "lobby", { mode: "manual", playing: false }]);
  assert.deepEqual((await post(`${meet.url}/__emulator/clock?to=4s`)).body.people.map((p) => p.speaking), [true, false, false]);
  assert.equal((await post(`${meet.url}/__emulator/clock?advance=1500`)).body.time, 5500);
  assert.equal((await post(`${meet.url}/__emulator/clock?advance=1m`)).body.phase, "left");
  assert.equal((await post(`${meet.url}/__emulator/clock?to=bad`)).status, 400);
  assert.equal((await post(`${meet.url}/__emulator/clock`)).status, 400);
  assert.equal((await fetch(`${meet.url}/__emulator/clock?to=1s`)).status, 405);
  assert.equal((await post(`${meet.url}/__emulator/state`)).status, 405);
  assert.equal(meet.jump(14_000).people[1].muted, false);
  assert.equal(meet.advance(1000).people[1].speaking, true);
  assert.equal(meet.now(), 15_000);
  const scenario = await (await fetch(`${meet.url}/__emulator/scenario`)).json();
  assert.equal(scenario.speech[0].say, "Yesterday I finished the export screen. Today I start on import.");
});

test("an open page hears every move of the clock as it happens", async (t) => {
  const meet = await start({ scenario: standup });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  const response = await stream.opened;
  assert.equal(response.headers["content-type"], "text/event-stream");
  assert.equal((await stream.next()).time, 0);
  meet.jump(2000);
  const joined = await stream.next();
  assert.deepEqual([joined.time, joined.phase], [2000, "call"]);
  await post(`${meet.url}/__emulator/clock?advance=2s`);
  assert.equal((await stream.next()).people[0].speaking, true);
});

test("the page's buttons act on the call at the current moment, and reset forgets them", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  meet.jump(5000);
  const muted = await post(`${meet.url}/__emulator/act?do=mute`);
  assert.deepEqual([muted.status, muted.body.self.muted], [200, true]);
  assert.deepEqual(await post(`${meet.url}/__emulator/act?do=mute`), { status: 409, body: { error: "self is already muted" } });
  assert.equal((await post(`${meet.url}/__emulator/act?do=dance`)).status, 400);
  assert.equal((await post(`${meet.url}/__emulator/act?do=leave`)).body.phase, "left");
  const back = await post(`${meet.url}/__emulator/act?do=join`);
  assert.equal(back.body.phase, "call");
  assert.equal(back.body.people.find((person) => person.self).participantId, "spaces/qrstuvwxyz/devices/104");
  assert.equal(meet.jump(4000).self.muted, false);
  assert.equal(meet.jump(5000).self.muted, true);
  const reset = (await post(`${meet.url}/__emulator/reset`)).body;
  assert.deepEqual([reset.time, reset.phase, reset.self.muted], [0, "lobby", false]);
  assert.equal(meet.jump(5000).self.muted, false);
});

test("with prejoin, Join now asks the server, which refuses what cannot happen, and a reset returns to the pre-join screen", async (t) => {
  const scenario = { ...JSON.parse(readFileSync(standup, "utf8")), self: { name: "Jordan Ellis", prejoin: true } };
  const meet = await start({ scenario });
  t.after(() => meet.stop());
  const html = await (await fetch(meet.callUrl)).text();
  assert.match(html, /"phase":"prejoin"/);
  assert.match(html, /"joinButton":"Ask to join"/);
  assert.deepEqual(await post(`${meet.url}/__emulator/act?do=leave`), { status: 409, body: { error: "self is not in the call" } });
  assert.equal((await post(`${meet.url}/__emulator/act?do=mute`)).body.self.muted, true);
  const asked = await post(`${meet.url}/__emulator/act?do=join`);
  assert.deepEqual([asked.status, asked.body.phase, "joinButton" in asked.body], [200, "lobby", false]);
  assert.deepEqual(await post(`${meet.url}/__emulator/act?do=join`), { status: 409, body: { error: "self is waiting to be let in" } });
  assert.equal(meet.state().revision, asked.body.revision, "a refused join sends no state");
  assert.equal(meet.jump(2000).phase, "call");
  assert.deepEqual(await post(`${meet.url}/__emulator/act?do=join`), { status: 409, body: { error: "self is already in the call" } });
  const reset = (await post(`${meet.url}/__emulator/reset`)).body;
  assert.deepEqual([reset.time, reset.phase, reset.joinButton, reset.self.muted], [0, "prejoin", "Ask to join", false]);
  assert.equal(meet.jump(3000).phase, "prejoin", "the timeline lets in no one who has not asked");
  assert.equal(meet.state().joinButton, "Join now");
  const joined = meet.act("join");
  assert.deepEqual([joined.phase, joined.people.at(-1).name], ["call", "Jordan Ellis"]);
});

test("every state sent carries a revision one higher than the last, and the controls return it", async (t) => {
  const meet = await start({ scenario: standup });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  const first = await stream.next();
  const returned = [meet.act("mute").revision, meet.reset().revision, (await post(`${meet.url}/__emulator/clock?to=5s`)).body.revision];
  const sent = [];
  for (let index = 0; index < 3; index++) sent.push((await stream.next()).revision);
  assert.deepEqual(sent, returned);
  assert.deepEqual(returned, [first.revision + 1, first.revision + 2, first.revision + 3]);
  assert.equal(meet.state().revision, returned.at(-1), "reading the state sends nothing and keeps the revision");
});

test("a real clock plays the timeline by itself", async (t) => {
  const meet = await start({
    clock: "real",
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [{ id: "ana", name: "Ana Example" }],
      timeline: [
        { at: "60ms", join: ["self", "ana"] },
        { from: "120ms", to: "180ms", speak: "ana" },
      ],
    },
  });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  assert.equal((await stream.next()).clock.playing, true);
  meet.reset();
  const seen = [];
  while (seen.length < 4) {
    const state = await stream.next();
    seen.push(`${state.phase} ${state.people.filter((person) => person.speaking).length}`);
    assert.ok(state.time >= [0, 60, 120, 180][seen.length - 1], `${state.time} ms is before its change`);
  }
  assert.deepEqual(seen, ["lobby 0", "call 0", "call 1", "call 0"]);
  meet.pause();
  const paused = meet.now();
  assert.equal(meet.state().time, paused);
});

test("a stalled real clock still shows every change, once each and in order", async (t) => {
  const meet = await start({
    clock: "real",
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [{ id: "ana", name: "Ana Example" }],
      timeline: [
        { at: 0, join: ["self", "ana"] },
        { from: "100ms", to: "140ms", speak: "ana" },
      ],
    },
  });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  await stream.next();
  meet.reset();
  const until = performance.now() + 300;
  while (performance.now() < until);
  assert.equal((await stream.next()).time, 0);
  const edges = [];
  for (let index = 0; index < 2; index++) {
    const state = await stream.next();
    edges.push([state.time, state.people.filter((person) => person.speaking).length]);
  }
  assert.deepEqual(edges, [
    [100, 1],
    [140, 0],
  ]);
  meet.pause();
  assert.equal((await stream.next()).clock.playing, false, "no edge arrives twice");
});

test("pausing or acting after a stall first sends the changes the stall passed", async (t) => {
  for (const step of ["pause", "act"]) {
    const meet = await start({
      clock: "real",
      scenario: {
        meeting: { code: "abc-defg-hij" },
        self: { name: "Sam Example" },
        participants: [{ id: "ana", name: "Ana Example" }],
        timeline: [
          { at: 0, join: ["self", "ana"] },
          { from: "100ms", to: "140ms", speak: "ana" },
        ],
      },
    });
    const stream = messages(`${meet.url}/__emulator/events`);
    t.after(async () => {
      stream.close();
      await meet.stop();
    });
    await stream.next();
    meet.reset();
    const until = performance.now() + 250;
    while (performance.now() < until);
    const result = step === "pause" ? meet.pause() : meet.act("mute");
    const seen = [];
    for (let index = 0; index < 4; index++) {
      const state = await stream.next();
      seen.push([state.time, state.people.filter((person) => person.speaking).length]);
    }
    assert.deepEqual(seen.slice(0, 3), [
      [0, 0],
      [100, 1],
      [140, 0],
    ], step);
    assert.ok(seen[3][0] >= 250, `${step} lands at its own moment, after the edges`);
    if (step === "pause") assert.equal(result.clock.playing, false);
    else assert.equal(result.self.muted, true);
  }
});

test("a change weeks away waits in capped timers, with no overflow warning", async (t) => {
  const warnings = [];
  const onWarning = (warning) => warnings.push(warning.name);
  process.on("warning", onWarning);
  const wakes = [];
  const realSetTimeout = globalThis.setTimeout;
  globalThis.setTimeout = (callback, delay, ...rest) => {
    if (callback.name === "catchUp") wakes.push({ callback, delay });
    return realSetTimeout(callback, delay, ...rest);
  };
  t.after(() => {
    globalThis.setTimeout = realSetTimeout;
    process.off("warning", onWarning);
  });
  const month = 720 * 3_600_000;
  const meet = await start({
    clock: "real",
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [{ id: "ana", name: "Ana Example" }],
      timeline: [
        { at: 0, join: "self" },
        { at: "720h", join: "ana" },
      ],
    },
  });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  await stream.next();
  await new Promise((resolve) => realSetTimeout(resolve, 50));
  assert.deepEqual(warnings.filter((name) => name === "TimeoutOverflowWarning"), []);
  assert.equal(wakes.length, 2, "one timer when it starts and one again when the page connects, not one a millisecond");
  for (const wake of wakes) assert.ok(wake.delay <= 2 ** 31 - 1 && wake.delay > 20 * 86_400_000, `${wake.delay} ms`);
  wakes[1].callback();
  assert.equal(wakes.length, 3, "an early wake sets the timer again");
  assert.ok(wakes[2].delay > 20 * 86_400_000, "and sends nothing, since the change is still weeks away");
  assert.equal(meet.jump(month - 50).people.length, 1);
  assert.equal((await stream.next()).time, month - 50);
  const arrived = await stream.next();
  assert.deepEqual([arrived.time, arrived.people.length], [month, 2]);
});

function speaking(from, to) {
  return {
    meeting: { code: "abc-defg-hij" },
    self: { name: "Sam Example" },
    participants: [{ id: "ana", name: "Ana Example" }],
    timeline: [
      { at: 0, join: ["self", "ana"] },
      { from, to, speak: "ana" },
    ],
  };
}

function steppedSource() {
  const source = { at: 0, stride: 0 };
  source.read = () => {
    const value = source.at;
    source.at += source.stride;
    return value;
  };
  return source;
}

test("act and play read the clock once, so a span between two reads still reaches the page", async (t) => {
  for (const step of ["act", "play"]) {
    const source = steppedSource();
    const meet = await start({ clock: "real", scenario: speaking("100ms", "101ms"), timeSource: source.read });
    const stream = messages(`${meet.url}/__emulator/events`);
    t.after(async () => {
      stream.close();
      await meet.stop();
    });
    assert.equal((await stream.next()).time, 0);
    source.at = 99;
    source.stride = 3;
    const result = step === "act" ? meet.act("mute") : meet.play();
    source.stride = 0;
    assert.equal(result.time, 99, `${step} publishes the moment it read`);
    const seen = [];
    for (let index = 0; index < 3; index++) {
      const state = await stream.next();
      seen.push([state.time, state.people.filter((person) => person.speaking).length]);
    }
    assert.deepEqual(seen, [
      [99, 0],
      [100, 1],
      [101, 0],
    ], step);
    if (step === "act") assert.equal(result.self.muted, true);
  }
});

test("jump, advance and reset publish the moment asked for on a running clock", async (t) => {
  const source = steppedSource();
  const meet = await start({ clock: "real", scenario: speaking("100ms", "101ms"), timeSource: source.read });
  t.after(() => meet.stop());
  source.stride = 30;
  assert.equal(meet.jump(500).time, 500);
  assert.equal(meet.reset().time, 0);
  const before = meet.now();
  assert.equal(meet.advance(100).time, before + 30 + 100, "advance adds to the one reading it takes");
});

test("a page that connects during a stall never sees time go back", async (t) => {
  const source = steppedSource();
  const meet = await start({ clock: "real", scenario: speaking("10s", "10.001s"), timeSource: source.read });
  const first = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    first.close();
    await meet.stop();
  });
  assert.equal((await first.next()).time, 0);
  source.at = 10_002;
  const second = messages(`${meet.url}/__emulator/events`);
  t.after(() => second.close());
  assert.equal((await second.next()).time, 10_001, "a new page starts from the last state sent");
  meet.pause();
  assert.equal((await second.next()).time, 10_002, "after its first state, the new page hears nothing older");
  const times = [];
  for (let index = 0; index < 3; index++) times.push((await first.next()).time);
  assert.deepEqual(times, [10_000, 10_001, 10_002], "the page already open hears both edges before the new one connects");
});

test("a page connecting during a catch-up leaves the timer set for the next change", async (t) => {
  const source = steppedSource();
  const meet = await start({
    clock: "real",
    timeSource: source.read,
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [
        { id: "ana", name: "Ana Example" },
        { id: "bo", name: "Bo Example" },
      ],
      timeline: [
        { at: 0, join: ["self", "ana", "bo"] },
        { from: "10s", to: "10.001s", speak: "ana" },
        { from: "10.003s", to: "10.1s", speak: "bo" },
      ],
    },
  });
  const first = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    first.close();
    await meet.stop();
  });
  assert.equal((await first.next()).time, 0);
  source.at = 10_002;
  const second = messages(`${meet.url}/__emulator/events`);
  t.after(() => second.close());
  assert.equal((await second.next()).time, 10_001, "a new page starts from the last state sent");
  assert.deepEqual([(await first.next()).time, (await first.next()).time], [10_000, 10_001]);
  source.at = 10_003;
  for (const stream of [first, second]) {
    const state = await stream.next(1000);
    assert.deepEqual([state.time, state.people.filter((person) => person.speaking).map((person) => person.name)], [10_003, ["Bo Example"]]);
  }
});

function bootState(html) {
  return JSON.parse(/self\.__meetBoot = (.*);<\/script>/.exec(html)[1]).state;
}

function random(seed) {
  let a = seed >>> 0;
  return (below) => {
    a = (a + 0x6d2b79f5) >>> 0;
    let mixed = Math.imul(a ^ (a >>> 15), a | 1);
    mixed ^= mixed + Math.imul(mixed ^ (mixed >>> 7), mixed | 61);
    return Math.floor((((mixed ^ (mixed >>> 14)) >>> 0) / 4_294_967_296) * below);
  };
}

test("a read after the clock passes a change shows that change under its own revision", async (t) => {
  const source = steppedSource();
  const meet = await start({
    clock: "real",
    timeSource: source.read,
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [],
      timeline: [
        { at: 0, join: "self" },
        { at: "10s", mute: "self" },
      ],
    },
  });
  t.after(() => meet.stop());
  const jumped = meet.jump(0);
  assert.equal(jumped.self.muted, false);
  source.at += 10_500;
  const read = (await (await fetch(`${meet.url}/__emulator/state`)).json());
  const page = bootState(await (await fetch(meet.callUrl)).text());
  for (const [where, state] of [
    ["GET /__emulator/state", read],
    ["the page", page],
  ]) {
    assert.deepEqual([state.revision, state.time, state.self.muted], [jumped.revision + 1, 10_000, true], `${where} shows the mute as its own revision, not under the jump's`);
  }
});

test("whatever is read, in any order, a revision always names one state and never goes back", async () => {
  for (let seed = 1; seed <= 50; seed++) {
    const pick = random(seed);
    const source = steppedSource();
    const meet = await start({ clock: "real", timeSource: source.read, scenario: standup });
    const streams = [];
    const seen = new Map();
    let latest = 0;
    const observe = (state, where) => {
      const text = JSON.stringify(state);
      assert.equal(text, seen.get(state.revision) ?? text, `seed ${seed}: ${where} shows another state under revision ${state.revision}`);
      seen.set(state.revision, text);
    };
    const inOrder = (state, where) => {
      observe(state, where);
      assert.ok(state.revision >= latest, `seed ${seed}: ${where} went back from revision ${latest} to ${state.revision}`);
      latest = state.revision;
    };
    try {
      for (let step = 0; step < 40; step++) {
        const roll = pick(10);
        if (roll === 0) source.at += pick(4000);
        else if (roll === 1) inOrder(meet.jump(pick(45_000)), "jump");
        else if (roll === 2) inOrder(meet.advance(pick(3000)), "advance");
        else if (roll === 3) inOrder(pick(2) ? meet.play() : meet.pause(), "play or pause");
        else if (roll === 4) inOrder(meet.reset(), "reset");
        else if (roll === 5) {
          const result = meet.act(["join", "leave", "mute", "unmute"][pick(4)]);
          if (!result.refused) inOrder(result, "act");
        } else if (roll === 6) streams.push(messages(`${meet.url}/__emulator/events`));
        else if (roll === 7) inOrder(await (await fetch(`${meet.url}/__emulator/state`)).json(), "GET /__emulator/state");
        else if (roll === 8) inOrder(bootState(await (await fetch(meet.callUrl)).text()), "the page");
        else inOrder(meet.state(), "state()");
      }
      const last = meet.state();
      inOrder(last, "state()");
      for (const stream of streams) {
        let previous = 0;
        for (;;) {
          const state = await stream.next(1000);
          observe(state, "a stream");
          assert.ok(state.revision > previous, `seed ${seed}: a stream went from revision ${previous} to ${state.revision}`);
          previous = state.revision;
          if (state.revision >= last.revision) break;
        }
      }
    } finally {
      for (const stream of streams) stream.close();
      await meet.stop();
    }
  }
});

test("a caller changing a state it was handed changes nothing anyone else reads", async (t) => {
  const meet = await start({ scenario: standup });
  const page = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    page.close();
    await meet.stop();
  });
  await page.next();
  const handed = meet.jump(4000);
  assert.equal((await page.next()).revision, handed.revision);
  const sent = JSON.stringify(handed);
  const attempts = [
    () => handed.people.reverse(),
    () => (handed.self.muted = !handed.self.muted),
    () => (handed.people[0].speaking = !handed.people[0].speaking),
    () => (handed.time = 0),
    () => meet.state().people.pop(),
    () => (meet.scenario.participants[0].name = "Someone Else"),
  ];
  for (const attempt of attempts) {
    try {
      attempt();
    } catch (error) {
      assert.ok(error instanceof TypeError, `a refused change fails as a TypeError, not ${error}`);
    }
  }
  const later = messages(`${meet.url}/__emulator/events`);
  t.after(() => later.close());
  for (const [where, state] of [
    ["state()", meet.state()],
    ["GET /__emulator/state", await (await fetch(`${meet.url}/__emulator/state`)).json()],
    ["a new page's HTML", bootState(await (await fetch(meet.callUrl)).text())],
    ["a new page's first message", await later.next()],
  ]) {
    assert.equal(JSON.stringify(state), sent, `${where} shows revision ${handed.revision} as it was sent`);
  }
});

test("start refuses a scenario whose arrays are not plain arrays, before it listens", async () => {
  class FrozenMapArray extends Array {
    map(callback) {
      return Object.freeze(super.map(callback));
    }
  }
  const raw = JSON.parse(readFileSync(standup, "utf8"));
  raw.participants = FrozenMapArray.from(raw.participants);
  await assert.rejects(start({ scenario: raw }), (error) => error instanceof ScenarioError && /participants: .*plain array/.test(error.message));
});

for (const order of ["the click", "the new page"]) {
  test(`a click and a page connecting as a change falls due see one history, ${order} first`, async (t) => {
    const source = steppedSource();
    const meet = await start({ clock: "real", timeSource: source.read, scenario: speaking(1000, 2000) });
    const first = messages(`${meet.url}/__emulator/events`);
    const streams = [first];
    t.after(async () => {
      for (const stream of streams) stream.close();
      await meet.stop();
    });
    const seen = new Map();
    const observe = (state, where) => {
      const text = JSON.stringify(state);
      assert.equal(text, seen.get(state.revision) ?? text, `${where} shows another state under revision ${state.revision}`);
      seen.set(state.revision, text);
      return state;
    };
    const opening = observe(await first.next(), "the first page");
    source.at = 1500;
    const connect = () => {
      const stream = messages(`${meet.url}/__emulator/events`);
      streams.push(stream);
      return stream;
    };
    let second;
    let joined;
    let clicked;
    if (order === "the click") {
      clicked = await post(`${meet.url}/__emulator/act?do=mute`);
      second = connect();
      joined = observe(await second.next(1000), "the second page");
    } else {
      second = connect();
      joined = observe(await second.next(1000), "the second page");
      assert.deepEqual([joined.revision - opening.revision, joined.time], [1, 1000], "a page that connects before the click starts from the span start");
      clicked = await post(`${meet.url}/__emulator/act?do=mute`);
      joined = observe(await second.next(1000), "the second page");
    }
    assert.equal(clicked.status, 200);
    observe(clicked.body, "the click");
    assert.equal(joined.revision, clicked.body.revision, "the second page reaches the click's state");
    const heard = [];
    while (heard.at(-1)?.revision !== clicked.body.revision) heard.push(observe(await first.next(1000), "the first page"));
    const ana = (state) => state.people.find((person) => person.id === "ana").speaking;
    assert.deepEqual(
      heard.map((state) => [state.revision - opening.revision, state.time, ana(state), state.self.muted]),
      [
        [1, 1000, true, false],
        [2, 1500, true, true],
      ],
      "the first page hears the span start, then the mute",
    );
    observe(await (await fetch(`${meet.url}/__emulator/state`)).json(), "GET /__emulator/state");
  });
}

for (const order of ["the click", "the new page"]) {
  test(`a click on Join now at the moment of the scripted join of self sees one history, ${order} first`, async (t) => {
    const source = steppedSource();
    const scenario = { meeting: { code: "abc-defg-hij" }, self: { name: "Sam Example", prejoin: true }, participants: [{ id: "ana", name: "Ana Example" }], timeline: [{ at: 0, join: "ana" }, { at: 1000, join: "self" }] };
    const meet = await start({ clock: "real", timeSource: source.read, scenario });
    const first = messages(`${meet.url}/__emulator/events`);
    const streams = [first];
    t.after(async () => {
      for (const stream of streams) stream.close();
      await meet.stop();
    });
    const seen = new Map();
    const observe = (state, where) => {
      const text = JSON.stringify(state);
      assert.equal(text, seen.get(state.revision) ?? text, `${where} shows another state under revision ${state.revision}`);
      seen.set(state.revision, text);
      return state;
    };
    const opening = observe(await first.next(), "the first page");
    assert.deepEqual([opening.phase, opening.joinButton], ["prejoin", "Ask to join"]);
    source.at = 1000;
    const connect = () => {
      const stream = messages(`${meet.url}/__emulator/events`);
      streams.push(stream);
      return stream;
    };
    let second;
    let shown;
    let clicked;
    if (order === "the click") {
      clicked = await post(`${meet.url}/__emulator/act?do=join`);
      second = connect();
      shown = observe(await second.next(1000), "the second page");
    } else {
      second = connect();
      shown = observe(await second.next(1000), "the second page");
      assert.deepEqual([shown.revision - opening.revision, shown.time, shown.phase, shown.joinButton], [1, 1000, "prejoin", "Join now"], "a page that connects before the click sees the join that let no one in");
      clicked = await post(`${meet.url}/__emulator/act?do=join`);
      shown = observe(await second.next(1000), "the second page");
    }
    assert.equal(clicked.status, 200);
    observe(clicked.body, "the click");
    assert.equal(shown.revision, clicked.body.revision, "the second page reaches the click's state");
    const heard = [];
    while (heard.at(-1)?.revision !== clicked.body.revision) heard.push(observe(await first.next(1000), "the first page"));
    assert.deepEqual(
      heard.map((state) => [state.revision - opening.revision, state.time, state.phase, state.joinButton ?? null]),
      [
        [1, 1000, "prejoin", "Join now"],
        [2, 1000, "call", null],
      ],
      "the scripted join at the click's moment is skipped, and Join now joins at once",
    );
    observe(await (await fetch(`${meet.url}/__emulator/state`)).json(), "GET /__emulator/state");
  });
}

test("a stopped server sets no more timers", async (t) => {
  const wakes = [];
  const realSetTimeout = globalThis.setTimeout;
  globalThis.setTimeout = (callback, delay, ...rest) => {
    if (callback.name === "catchUp") wakes.push(delay);
    return realSetTimeout(callback, delay, ...rest);
  };
  t.after(() => {
    globalThis.setTimeout = realSetTimeout;
  });
  const meet = await start({ clock: "real", scenario: speaking("100ms", "140ms") });
  await meet.stop();
  const before = wakes.length;
  meet.jump(0);
  meet.play();
  assert.equal(wakes.length, before, "jump and play on a kept handle arm nothing");
});

test("the server listens on 127.0.0.1 only, and refuses an option to listen elsewhere", async () => {
  const meet = await start({ scenario: standup });
  const url = meet.url;
  await meet.stop();
  assert.equal(new URL(url).hostname, "127.0.0.1");
  const elsewhere = await start({ scenario: standup, host: "0.0.0.0" }).then(
    async (other) => {
      await other.stop();
      return `listened at ${other.url}`;
    },
    (error) => error.message,
  );
  assert.match(elsewhere, /unknown option "host"/);
  const child = spawn(cli, ["--scenario", standup, "--port", "0", "--host", "0.0.0.0"], { stdio: "ignore" });
  const code = await new Promise((resolve) => {
    const timer = setTimeout(() => {
      child.kill();
      resolve("still running");
    }, 3000);
    child.on("exit", (exit) => {
      clearTimeout(timer);
      resolve(exit);
    });
  });
  assert.equal(code, 2);
});

test("start checks every scenario it is given, unless loadScenario made it", async () => {
  const outcome = (scenario) =>
    start({ scenario }).then(
      async (meet) => {
        await meet.stop();
        return "started";
      },
      (error) => error,
    );
  const forged = {
    code: "abc-defg-hij",
    title: "Forged",
    self: { id: "self", name: "Sam Example", muted: false, voice: null },
    participants: [],
    page: { peoplePanel: false, selfNameOnEveryTile: false },
    events: [{ at: 0, kind: "join", who: "ghost" }],
    speech: [],
  };
  assert.ok((await outcome(forged)) instanceof ScenarioError, "a scenario shaped like a loaded one is still checked");
  const loaded = loadScenario(standup);
  assert.equal(await outcome(loaded), "started");
  assert.ok((await outcome({ ...loaded })) instanceof ScenarioError, "a copy of a loaded scenario is checked again");
  assert.throws(() => loaded.events.push({ at: 0, kind: "join", who: "ghost" }), TypeError);
});

test("the clock refuses a time it cannot count", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  assert.equal((await post(`${meet.url}/__emulator/clock?to=99999999999999999999`)).status, 400);
  meet.jump(Number.MAX_SAFE_INTEGER);
  assert.equal((await post(`${meet.url}/__emulator/clock?advance=1`)).status, 400);
  assert.throws(() => meet.jump(-1), ScenarioError);
});

test("with a key and certificate it serves HTTPS, so a browser can reach it as meet.google.com", async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "meet-emulator-tls-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  try {
    execFileSync("openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=meet.google.com", "-addext", "subjectAltName=DNS:meet.google.com", "-keyout", join(dir, "key.pem"), "-out", join(dir, "cert.pem")], { stdio: "ignore" });
  } catch {
    t.skip("openssl is not installed");
    return;
  }
  const meet = await start({ scenario: standup, tls: { key: join(dir, "key.pem"), cert: join(dir, "cert.pem") } });
  t.after(() => meet.stop());
  assert.match(meet.callUrl, /^https:\/\/127\.0\.0\.1:\d+\/qrs-tuvw-xyz$/);
  const status = await new Promise((resolve, reject) => {
    httpsRequest(meet.callUrl, { ca: readFileSync(join(dir, "cert.pem")), servername: "meet.google.com" }, (response) => {
      response.resume();
      resolve(response.statusCode);
    })
      .on("error", reject)
      .end();
  });
  assert.equal(status, 200);
});

test("the CLI serves a scenario until it is stopped, and names a bad file", async () => {
  const child = spawn(cli, ["--scenario", standup, "--port", "0", "--clock", "manual"], { stdio: ["ignore", "pipe", "pipe"] });
  let output = "";
  const url = await new Promise((resolve, reject) => {
    child.stdout.on("data", (chunk) => {
      output += chunk;
      const found = /state +(http:\/\/127\.0\.0\.1:\d+)\/__emulator\/state/.exec(output);
      if (found) resolve(found[1]);
    });
    child.on("exit", (code) => reject(new Error(`exited ${code}: ${output}`)));
  });
  assert.match(output, /Meet emulator: Team standup, 3 people, clock manual/);
  assert.equal((await post(`${url}/__emulator/clock?to=2s`)).body.phase, "call");
  const exited = new Promise((resolve) => child.on("exit", (code, signal) => resolve(code ?? signal)));
  child.kill("SIGTERM");
  assert.equal(await exited, 0);

  const bad = spawn(cli, ["--scenario", new URL("../scenario.mjs", import.meta.url).pathname, "--port", "0"], { stdio: ["ignore", "pipe", "pipe"] });
  let errors = "";
  bad.stderr.on("data", (chunk) => (errors += chunk));
  assert.equal(await new Promise((resolve) => bad.on("exit", resolve)), 1);
  assert.match(errors, /scenario\.mjs: /);
  const usage = spawn(cli, [], { stdio: "ignore" });
  assert.equal(await new Promise((resolve) => usage.on("exit", resolve)), 2);
});
