import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, onlyAllowedKeys } from "./load.js";

const { Call, HOLD_MS } = callScript();

const plain = (value) => JSON.parse(JSON.stringify(value));
const CODE = "abc-defg-hij";
const ME = { id: "me", label: "You", ownName: "Sam Rivera", speaks: false };
const BETWEEN = { people: null, muted: null };

function read({ names = ["Ada Okafor", "Priya Raman"], speaking = [], muted = false, self = ME } = {}) {
  const people = names.map((name) => ({ id: name, label: name, ownName: null, speaks: speaking.includes(name) }));
  return { people: self ? [...people, self] : people, muted };
}

function opened(code = CODE) {
  const call = new Call();
  call.enter(code, "outside", 0);
  call.enter(code, "in", 0);
  return call;
}

test("a call opens only on a step into it from a screen outside it on the same meeting code", () => {
  const call = new Call();
  call.enter(CODE, "in", 0);
  assert.equal(call.inCall, false, "in a call with no screen outside it seen");
  call.enter("xyz-wxyz-xyz", "outside", 0);
  call.enter(CODE, "in", 0);
  assert.equal(call.inCall, false, "a screen outside another code's call");
  call.enter(CODE, "outside", 0);
  call.enter(null, "away", 0);
  call.enter(CODE, "in", 0);
  assert.equal(call.inCall, false, "Meet's home page in between");
  call.enter(CODE, "outside", 0);
  call.enter(CODE, "between", 0);
  call.enter(CODE, "in", 0);
  assert.equal(call.inCall, true);
});

test("joining sends the roster with the meeting code and the person's own name, then the mute state, once", () => {
  const call = opened();
  assert.deepEqual(plain(call.next(read(), 1000)), [
    { type: "roster", code: CODE, names: ["Ada Okafor", "Priya Raman", "Sam Rivera"] },
    { type: "muted", value: false },
  ]);
  assert.deepEqual(plain(call.next(read(), 1250)), []);
});

test("the roster is sent again only when it changes", () => {
  const call = opened();
  call.next(read(), 0);
  assert.deepEqual(plain(call.next(read({ names: ["Ada Okafor"] }), 250)), [{ type: "roster", code: CODE, names: ["Ada Okafor", "Sam Rivera"] }]);
  assert.deepEqual(plain(call.next(read({ names: ["Ada Okafor"] }), 500)), []);
});

test("a call that was never read ends without a word, and a call that was read ends with left once", () => {
  const unread = opened();
  assert.deepEqual(plain(unread.enter(CODE, "outside", 100)), []);
  const call = opened();
  call.next(read(), 0);
  assert.deepEqual(plain(call.enter(CODE, "outside", 100)), [{ type: "left" }]);
  assert.deepEqual(plain(call.enter(CODE, "outside", 200)), []);
});

test("a new meeting code ends the call, and the next opens only from a screen outside it on the new code", () => {
  const call = opened();
  call.next(read({ speaking: ["Ada Okafor"] }), 0);
  assert.deepEqual(plain(call.enter("xyz-wxyz-xyz", "in", 250)), [
    { type: "stopped", name: "Ada Okafor", end: 250 },
    { type: "left" },
  ]);
  assert.equal(call.inCall, false);
  call.enter("xyz-wxyz-xyz", "in", 500);
  assert.equal(call.inCall, false);
  call.enter("xyz-wxyz-xyz", "outside", 750);
  call.enter("xyz-wxyz-xyz", "in", 750);
  assert.deepEqual(plain(call.next(read({ speaking: ["Ada Okafor"] }), 1000)), [
    { type: "roster", code: "xyz-wxyz-xyz", names: ["Ada Okafor", "Priya Raman", "Sam Rivera"] },
    { type: "muted", value: false },
    { type: "speaking", name: "Ada Okafor", start: 1000 },
  ]);
});

test("no speaking edges and no own name until the self name on a tile itself confirms the person, then both are kept for the call", () => {
  const call = opened();
  const you = { id: "me", label: "You", ownName: null, speaks: true };
  assert.deepEqual(plain(call.next(read({ self: you, speaking: ["Ada Okafor"] }), 0)), [
    { type: "roster", code: CODE, names: ["Ada Okafor", "Priya Raman", "You"] },
    { type: "muted", value: false },
  ]);
  assert.deepEqual(plain(call.next(read({ self: { ...you, ownName: "Sam Rivera" }, speaking: ["Ada Okafor"] }), 250)), [
    { type: "roster", code: CODE, names: ["Ada Okafor", "Priya Raman", "Sam Rivera"] },
    { type: "speaking", name: "Ada Okafor", start: 250 },
  ]);
  assert.deepEqual(plain(call.next(read({ self: you, speaking: ["Ada Okafor"] }), 500)), []);
});

test("two tiles that each carry the self name on themselves confirm no one", () => {
  const call = opened();
  const twin = { id: "twin", label: "Twin", ownName: "Sam Rivera", speaks: true };
  const people = [...read({ speaking: ["Ada Okafor"] }).people, twin];
  assert.deepEqual(plain(call.next({ people, muted: false }, 0)), [
    { type: "roster", code: CODE, names: ["Ada Okafor", "Priya Raman", "Twin", "You"] },
    { type: "muted", value: false },
  ]);
});

test("while the person's tile is drawn, a self name on another tile itself does not move the person there", () => {
  const call = opened();
  call.next(read({ speaking: ["Ada Okafor", "Priya Raman"] }), 0);
  const people = read({ speaking: ["Ada Okafor", "Priya Raman"], self: { ...ME, ownName: null } }).people.map((person) =>
    person.id === "Priya Raman" ? { ...person, ownName: "Sam Rivera" } : person,
  );
  assert.deepEqual(plain(call.next({ people, muted: false }, 250)), []);
});

test("once the person's tile is gone, speaking waits, You is never a name, and only the same self name on a new tile itself rebinds it", () => {
  const call = opened();
  call.next(read({ speaking: ["Ada Okafor"] }), 0);
  const stand = { id: "me-again", label: "You", ownName: null, speaks: true };
  assert.deepEqual(plain(call.next(read({ self: stand, speaking: ["Ada Okafor"] }), 250)), []);
  assert.deepEqual(plain(call.next(read({ self: stand, speaking: ["Ada Okafor"] }), 250 + HOLD_MS)), [{ type: "stopped", name: "Ada Okafor", end: 250 }]);
  assert.deepEqual(plain(call.next(read({ self: { ...stand, ownName: "Someone Else" }, speaking: ["Ada Okafor"] }), 2000)), []);
  assert.deepEqual(plain(call.next(read({ self: { ...stand, ownName: "Sam Rivera" }, speaking: ["Ada Okafor"] }), 2250)), [
    { type: "speaking", name: "Ada Okafor", start: 2250 },
  ]);
});

test("once the person is confirmed, their name, any label their own tile carried and Meet's You are never a roster name or a speaker", () => {
  const call = opened();
  const own = { ...ME, label: "Sam" };
  call.next(read({ self: own }), 0);
  const others = [
    { id: "a", label: "You", ownName: null, speaks: true },
    { id: "b", label: "Sam", ownName: null, speaks: true },
    { id: "c", label: "Sam Rivera", ownName: null, speaks: true },
  ];
  const people = [...read({ self: { ...own, label: "You" }, speaking: ["Ada Okafor"] }).people, ...others];
  assert.deepEqual(plain(call.next({ people, muted: false }, 250)), [
    { type: "speaking", name: "Ada Okafor", start: 250 },
  ]);
});

test("between screens nothing is read, and a turn ends after the hold", () => {
  const call = opened();
  call.next(read({ speaking: ["Ada Okafor"] }), 0);
  assert.deepEqual(plain(call.next(BETWEEN, 250)), []);
  assert.deepEqual(plain(call.next(BETWEEN, 250 + HOLD_MS)), [{ type: "stopped", name: "Ada Okafor", end: 250 }]);
});

test("mute is sent on each change and an unread microphone changes nothing", () => {
  const call = opened();
  call.next(read(), 0);
  assert.deepEqual(plain(call.next(read({ muted: true }), 250)), [{ type: "muted", value: true }]);
  assert.deepEqual(plain(call.next(read({ muted: null }), 500)), []);
  assert.deepEqual(plain(call.next(read({ muted: false }), 750)), [{ type: "muted", value: false }]);
});

test("a speaker starts once, a short pause is not a stop, and the stop carries the moment they went quiet", () => {
  const call = opened();
  call.next(read(), 0);
  assert.deepEqual(plain(call.next(read({ speaking: ["Priya Raman"] }), 1000)), [{ type: "speaking", name: "Priya Raman", start: 1000 }]);
  assert.deepEqual(plain(call.next(read({ speaking: ["Priya Raman"] }), 1250)), []);
  assert.equal(call.wakeAt, null);
  assert.deepEqual(plain(call.next(read(), 1500)), []);
  assert.equal(call.wakeAt, 1500 + HOLD_MS);
  assert.deepEqual(plain(call.next(read({ speaking: ["Priya Raman"] }), 2000)), []);
  assert.equal(call.wakeAt, null);
  assert.deepEqual(plain(call.next(read(), 3000)), []);
  assert.deepEqual(plain(call.next(read(), 3000 + HOLD_MS - 1)), []);
  assert.deepEqual(plain(call.next(read(), 3000 + HOLD_MS)), [{ type: "stopped", name: "Priya Raman", end: 3000 }]);
  assert.equal(call.wakeAt, null);
  assert.deepEqual(plain(call.next(read(), 9000)), []);
});

test("leaving closes every open turn before it says left, and only once", () => {
  const call = opened();
  call.next(read({ speaking: ["Ada Okafor", "Priya Raman"] }), 0);
  call.next(read({ speaking: ["Ada Okafor"] }), 500);
  assert.deepEqual(plain(call.enter(CODE, "outside", 800)), [
    { type: "stopped", name: "Ada Okafor", end: 800 },
    { type: "stopped", name: "Priya Raman", end: 500 },
    { type: "left" },
  ]);
  assert.deepEqual(plain(call.enter(CODE, "outside", 1000)), []);
  assert.equal(call.wakeAt, null);
});

test("rejoining starts fresh", () => {
  const call = opened();
  call.next(read({ muted: true }), 100);
  call.enter(CODE, "outside", 200);
  call.enter(CODE, "in", 300);
  assert.deepEqual(plain(call.next(read({ muted: true }), 300)), [
    { type: "roster", code: CODE, names: ["Ada Okafor", "Priya Raman", "Sam Rivera"] },
    { type: "muted", value: true },
  ]);
});

test("over any run of phases and reads, each name's edges alternate, end after start, You never speaks, and every message has only its own keys", () => {
  const names = ["Ada Okafor", "Noor Haddad", "Priya Raman"];
  const phases = ["outside", "in", "in", "in", "between", "away"];
  let seed = 7;
  const random = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  for (let run = 0; run < 200; run += 1) {
    const call = new Call();
    const open = new Map();
    let now = 0;
    let rostered = false;
    for (let step = 0; step < 120; step += 1) {
      now += 50 + Math.floor(random() * 900);
      const phase = phases[Math.floor(random() * phases.length)];
      const code = phase === "away" ? null : random() > 0.1 ? CODE : "xyz-wxyz-xyz";
      const self = random() > 0.3 ? { ...ME, speaks: true, ownName: random() > 0.2 ? ME.ownName : null } : { ...ME, speaks: true, ownName: null };
      const stand = random() > 0.7 ? [{ id: `stand-${Math.floor(random() * 3)}`, label: "You", ownName: random() > 0.8 ? "" : null, speaks: true }] : [];
      const messages = [...call.enter(code, phase, now)];
      if (call.inCall) {
        const speaking = names.filter(() => random() > 0.6);
        const drawn = read({ names, speaking, muted: random() > 0.5, self });
        messages.push(...call.next(phase === "in" ? { ...drawn, people: [...drawn.people, ...stand] } : BETWEEN, now));
      }
      for (const message of plain(messages)) {
        assert.ok(onlyAllowedKeys(message), JSON.stringify(message));
        if (message.type === "roster") rostered = true;
        if (message.type === "speaking") {
          assert.notEqual(message.name, "You");
          assert.equal(open.has(message.name), false, `second start for ${message.name}`);
          open.set(message.name, message.start);
        }
        if (message.type === "stopped") {
          assert.ok(open.has(message.name), `stop without a start for ${message.name}`);
          assert.ok(message.end >= open.get(message.name));
          open.delete(message.name);
        }
        if (message.type === "left") {
          assert.equal(rostered, true);
          assert.equal(open.size, 0);
          rostered = false;
        }
      }
    }
  }
});
