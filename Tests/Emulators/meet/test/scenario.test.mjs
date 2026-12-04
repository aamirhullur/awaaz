import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadScenario, nextChange, parseTime, refusal, stateAt, ScenarioError } from "../scenario.mjs";

const standup = loadScenario(new URL("../scenarios/standup.json", import.meta.url).pathname);
const bigCall = loadScenario(new URL("../scenarios/big-call.json", import.meta.url).pathname);

function minimal(timeline, extra = {}) {
  return {
    meeting: { code: "abc-defg-hij" },
    self: { name: "Sam Example" },
    participants: [
      { id: "ana", name: "Ana Example" },
      { id: "ben", name: "Ben Example" },
    ],
    timeline,
    ...extra,
  };
}

function view(state) {
  return state.people.map((person) => `${person.name}${person.speaking ? " speaking" : ""}${person.muted ? " muted" : ""}`);
}

test("times read as milliseconds, seconds, minutes and clock form", () => {
  assert.equal(parseTime(1500, "t"), 1500);
  assert.equal(parseTime("250ms", "t"), 250);
  assert.equal(parseTime("1.5s", "t"), 1500);
  assert.equal(parseTime("1m30s", "t"), 90_000);
  assert.equal(parseTime("1:30", "t"), 90_000);
  assert.equal(parseTime("1:00:05", "t"), 3_605_000);
  for (const bad of ["soon", "1.5", "-1s", "1s2", -5, null]) assert.throws(() => parseTime(bad, "t"), ScenarioError);
});

test("the standup plays its roster, speakers, mutes and leave in order", () => {
  assert.equal(standup.code, "qrs-tuvw-xyz");
  assert.equal(stateAt(standup, 0).phase, "lobby");
  assert.deepEqual(view(stateAt(standup, 1999)), ["Mira Castellanos", "Kofi Mensah muted"]);
  assert.equal(stateAt(standup, 2000).phase, "call");
  assert.deepEqual(view(stateAt(standup, 2000)), ["Mira Castellanos", "Kofi Mensah muted", "Jordan Ellis"]);
  assert.deepEqual(view(stateAt(standup, 4000)), ["Mira Castellanos speaking", "Kofi Mensah muted", "Jordan Ellis"]);
  assert.deepEqual(view(stateAt(standup, 14_000)), ["Mira Castellanos", "Kofi Mensah", "Jordan Ellis"]);
  assert.deepEqual(view(stateAt(standup, 15_000)), ["Mira Castellanos", "Kofi Mensah speaking", "Jordan Ellis"]);
  assert.deepEqual(view(stateAt(standup, 26_000)), ["Mira Castellanos", "Kofi Mensah", "Jordan Ellis speaking"]);
  assert.equal(stateAt(standup, 34_000).self.muted, true);
  assert.deepEqual(view(stateAt(standup, 34_000)), ["Mira Castellanos", "Kofi Mensah", "Jordan Ellis muted"]);
  const gone = stateAt(standup, 42_000);
  assert.equal(gone.phase, "left");
  assert.deepEqual(view(gone), ["Mira Castellanos", "Kofi Mensah"]);
});

test("a speaking span carries its words for the audio piece", () => {
  const mira = stateAt(standup, 5000).people.find((person) => person.id === "mira");
  assert.equal(mira.say, "Yesterday I finished the export screen. Today I start on import.");
  assert.equal(stateAt(standup, 2000).people.find((person) => person.id === "mira").say, null);
  assert.equal(standup.speech.filter((span) => span.say).length, standup.speech.length);
});

test("the big call has overlapping speech and a late joiner", () => {
  assert.equal(bigCall.participants.length + 1, 10);
  const speaking = (time) => stateAt(bigCall, time).people.filter((person) => person.speaking).map((person) => person.id);
  assert.deepEqual(speaking(9000), ["alex", "bea"]);
  assert.deepEqual(speaking(15_500), ["chidi", "dana"]);
  assert.deepEqual(speaking(26_500), ["emil", "farah", "ivo"]);
  assert.equal(stateAt(bigCall, 19_999).people.some((person) => person.id === "ivo"), false);
  const late = stateAt(bigCall, 20_000).people;
  assert.equal(late.length, 10);
  assert.equal(late.at(-1).id, "ivo");
  assert.equal(stateAt(bigCall, 40_000).people.some((person) => person.id === "gus"), false);
});

test("each join gets its own participant id in Meet's form", () => {
  const ids = stateAt(standup, 2000).people.map((person) => person.participantId);
  assert.deepEqual(ids, ["spaces/qrstuvwxyz/devices/101", "spaces/qrstuvwxyz/devices/102", "spaces/qrstuvwxyz/devices/103"]);
  const rejoin = loadScenario(
    minimal([
      { at: 0, join: ["self", "ana"] },
      { at: 1000, leave: "ana" },
      { at: 2000, join: "ana" },
    ]),
  );
  assert.notEqual(stateAt(rejoin, 0).people[1].participantId, stateAt(rejoin, 2000).people[1].participantId);
});

test("the next change is the next event or span edge", () => {
  assert.equal(nextChange(standup, 0), 2000);
  assert.equal(nextChange(standup, 4000), 14_000);
  assert.equal(nextChange(standup, 40_000), 42_000);
  assert.equal(nextChange(standup, 42_000), null);
});

test("an action on the page applies from its moment and replays the same on a rewind", () => {
  const actions = [{ at: 5000, kind: "mute", who: "self" }];
  assert.equal(refusal(standup, 5000, [], "mute"), null);
  assert.equal(refusal(standup, 5000, actions, "mute"), "self is already muted");
  assert.equal(refusal(standup, 0, [], "unmute"), "self is already unmuted");
  assert.equal(stateAt(standup, 4999, actions).self.muted, false);
  assert.equal(stateAt(standup, 5000, actions).self.muted, true);
  assert.equal(stateAt(standup, 26_000, actions).people.find((person) => person.self).speaking, false);
  assert.equal(nextChange(standup, 4000, actions), 5000);
  const left = [{ at: 6000, kind: "leave", who: "self" }];
  assert.equal(stateAt(standup, 6000, left).phase, "left");
  assert.equal(refusal(standup, 7000, left, "join"), null);
});

test("a scenario that cannot happen on Meet fails when it loads, naming the entry", () => {
  const cases = [
    [minimal([], { extra: 1 }), /unknown key "extra"/],
    [{ ...minimal([]), meeting: { code: "abc-defg" } }, /not a Meet code/],
    [{ ...minimal([]), participants: [{ id: "ana", name: "A" }, { id: "ana", name: "B" }] }, /"ana" is used twice/],
    [{ ...minimal([]), participants: [{ id: "self", name: "A" }] }, /not "self"/],
    [minimal([{ at: 0, join: "zed" }]), /timeline\[0\]\.join: no participant has the id "zed"/],
    [minimal([{ at: 0, join: "ana", mute: "ana" }]), /exactly one of/],
    [minimal([{ at: 0, join: "ana", untill: 5 }]), /unknown key "untill"/],
    [minimal([{ at: 0, join: "ana" }, { at: 1, join: "ana" }]), /timeline\[1\]: at 1 ms "ana" is already in the call/],
    [minimal([{ at: 0, leave: "ana" }]), /"ana" is not in the call/],
    [minimal([{ from: "1s", to: "1s", speak: "ana" }]), /"to" must be after "from"/],
    [minimal([{ from: 0, to: 500, speak: "ana" }]), /"ana" is not in the call at 0 ms/],
    [minimal([{ at: 0, join: "ana" }, { at: 0, mute: "ana" }, { from: 0, to: 500, speak: "ana" }]), /"ana" is muted at 0 ms/],
    [minimal([{ at: 0, join: "ana" }, { at: 200, leave: "ana" }, { from: 0, to: 500, speak: "ana" }]), /"ana" leaves at 200 ms, while speaking/],
    [minimal([{ at: 0, join: "ana" }, { from: 0, to: 500, speak: "ana" }, { from: 400, to: 900, speak: "ana" }]), /"ana" is already speaking at 400 ms/],
  ];
  for (const [raw, message] of cases) assert.throws(() => loadScenario(raw), (error) => error instanceof ScenarioError && message.test(error.message), String(message));
});

test("a time too large to count in milliseconds fails, naming its field", () => {
  for (const at of [1e300, 2 ** 53, "9999999999999999999s", "99999999999999999:00"]) {
    assert.throws(() => loadScenario(minimal([{ at, join: "ana" }])), (error) => error instanceof ScenarioError && /timeline\[0\]\.at: .*too large/.test(error.message), String(at));
  }
  assert.throws(() => loadScenario(minimal([{ at: 0, join: "ana" }, { from: 0, to: 1e20, speak: "ana" }])), /timeline\[1\]\.to: .*too large/);
  assert.equal(parseTime(Number.MAX_SAFE_INTEGER, "t"), Number.MAX_SAFE_INTEGER);
});

test("a scenario object that is not plain JSON data fails naming where, and nothing in it runs", () => {
  let ran = 0;
  const cases = [];
  const add = (change, message) => {
    const raw = minimal([{ at: 0, join: "ana" }]);
    change(raw);
    cases.push([raw, message]);
  };
  add((raw) => Object.defineProperty(raw.meeting, "title", { enumerable: true, get: () => (ran++, "getter title") }), /meeting\.title: .*getter/);
  add((raw) => Object.defineProperty(raw.meeting, "title", { enumerable: true, get: () => { ran++; throw null; } }), /meeting\.title: .*getter/);
  add((raw) => Object.defineProperty(raw.meeting, "title", { enumerable: false, value: "Hidden title" }), /meeting\.title: .*hidden/);
  add((raw) => (raw.page = Object.assign(new Date(0), { peoplePanel: true })), /page: .*plain object/);
  add((raw) => (raw.page = Object.assign(new Map(), { peoplePanel: true })), /page: .*plain object/);
  add((raw) => (raw.page = new Proxy({ peoplePanel: true }, { get: () => (ran++, true), ownKeys: () => (ran++, []), getOwnPropertyDescriptor: () => void ran++ })), /page: .*proxy/);
  add((raw) => {
    class Listed extends Array {
      map(callback) {
        ran++;
        return Object.freeze(super.map(callback));
      }
    }
    raw.participants = Listed.from(raw.participants);
  }, /participants: .*plain array/);
  add((raw) => (raw.participants = Array(1)), /participants\[0\]: .*hole/);
  add((raw) => (raw.self.name = () => "Sam Example"), /self\.name: .*not JSON data/);
  add((raw) => (raw.self.name = undefined), /self\.name: .*not JSON data/);
  add((raw) => (raw.meeting.again = raw.meeting), /meeting\.again: .*refers back/);
  add((raw) => (raw.page = { [Symbol("hidden")]: true }), /page: .*symbol/);
  for (const [raw, message] of cases) assert.throws(() => loadScenario(raw), (error) => error instanceof ScenarioError && message.test(error.message), String(message));
  assert.equal(ran, 0, "nothing in the input ran");
});

test("data nested deeper than any scenario needs fails naming its field, from an object or a file", () => {
  const deep = '{"x":'.repeat(10_000) + "null" + "}".repeat(10_000);
  const text = JSON.stringify({ ...minimal([]), page: { peoplePanel: "DEEP" } }).replace('"DEEP"', deep);
  const raw = JSON.parse(text);
  const folder = mkdtempSync(join(tmpdir(), "meet-deep-"));
  try {
    const file = join(folder, "deep.json");
    writeFileSync(file, text);
    for (const source of [raw, file]) {
      assert.throws(() => loadScenario(source), (error) => error instanceof ScenarioError && /page\.peoplePanel(\.x)*: .*nested deeper/.test(error.message), typeof source);
    }
  } finally {
    rmSync(folder, { recursive: true });
  }
});

test("a file that is not JSON names the file", () => {
  assert.throws(() => loadScenario(new URL("../scenario.mjs", import.meta.url).pathname), (error) => error instanceof ScenarioError && /scenario\.mjs: /.test(error.message));
});
