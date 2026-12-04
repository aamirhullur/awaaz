import { test } from "node:test";
import assert from "node:assert/strict";
import { callScript, onlyAllowedKeys } from "./load.js";

const { Call, HOLD_MS } = callScript();

const plain = (value) => JSON.parse(JSON.stringify(value));

function read({ inCall = true, code = "abc-defg-hij", names = ["Ada Okafor", "Priya Raman"], speaking = [], muted = false, self = "me", people } = {}) {
  people ??= names.map((name) => ({ id: name, label: name, ownName: null, speaks: speaking.includes(name) }));
  return { inCall, code, people, self, muted };
}

test("joining sends the roster with the meeting code, then the mute state, once", () => {
  const call = new Call();
  assert.deepEqual(plain(call.next(read(), 1000)), [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor", "Priya Raman"] },
    { type: "muted", value: false },
  ]);
  assert.deepEqual(plain(call.next(read(), 1250)), []);
});

test("the roster is sent again only when it changes", () => {
  const call = new Call();
  call.next(read(), 0);
  assert.deepEqual(plain(call.next(read({ names: ["Ada Okafor"] }), 250)), [{ type: "roster", code: "abc-defg-hij", names: ["Ada Okafor"] }]);
  assert.deepEqual(plain(call.next(read({ names: ["Ada Okafor"] }), 500)), []);
});

test("no speaking edges until the person's own tile is known; then it is theirs for the rest of the call, by id and by name", () => {
  const call = new Call();
  const people = (ownName) => [
    { id: "ada", label: "Ada Okafor", ownName, speaks: true },
    { id: "me", label: "You", ownName, speaks: true },
  ];
  assert.deepEqual(plain(call.next(read({ self: null, people: people("Sam Rivera") }), 0)), [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor", "You"] },
    { type: "muted", value: false },
  ]);
  assert.deepEqual(plain(call.next(read({ self: "me", people: people("Sam Rivera") }), 250)), [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor", "Sam Rivera"] },
    { type: "speaking", name: "Ada Okafor", start: 250 },
  ]);
  assert.deepEqual(plain(call.next(read({ self: "ada", people: people(null) }), 500)), []);
  assert.deepEqual(plain(call.next(read({ self: null, people: people("Sam Rivera").slice(0, 1) }), 750)), [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor"] },
  ]);
});

test("a new meeting code ends the old call, and the new one starts fresh only from the next read", () => {
  const call = new Call();
  call.next(read({ speaking: ["Ada Okafor"] }), 0);
  assert.deepEqual(plain(call.next(read({ code: "xyz-wxyz-xyz", speaking: ["Ada Okafor"] }), 250)), [
    { type: "stopped", name: "Ada Okafor", end: 250 },
    { type: "left" },
  ]);
  assert.deepEqual(plain(call.next(read({ code: "xyz-wxyz-xyz", speaking: ["Ada Okafor"] }), 500)), [
    { type: "roster", code: "xyz-wxyz-xyz", names: ["Ada Okafor", "Priya Raman"] },
    { type: "muted", value: false },
    { type: "speaking", name: "Ada Okafor", start: 500 },
  ]);
});

test("mute is sent on each change and an unread microphone changes nothing", () => {
  const call = new Call();
  call.next(read(), 0);
  assert.deepEqual(plain(call.next(read({ muted: true }), 250)), [{ type: "muted", value: true }]);
  assert.deepEqual(plain(call.next(read({ muted: null }), 500)), []);
  assert.deepEqual(plain(call.next(read({ muted: false }), 750)), [{ type: "muted", value: false }]);
});

test("a speaker starts once, a short pause is not a stop, and the stop carries the moment they went quiet", () => {
  const call = new Call();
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
  const call = new Call();
  call.next(read({ speaking: ["Ada Okafor", "Priya Raman"] }), 0);
  call.next(read({ speaking: ["Ada Okafor"] }), 500);
  assert.deepEqual(plain(call.next(read({ inCall: false }), 800)), [
    { type: "stopped", name: "Ada Okafor", end: 800 },
    { type: "stopped", name: "Priya Raman", end: 500 },
    { type: "left" },
  ]);
  assert.deepEqual(plain(call.next(read({ inCall: false }), 1000)), []);
  assert.equal(call.wakeAt, null);
});

test("a page that never joined says nothing, and rejoining starts fresh", () => {
  const call = new Call();
  assert.deepEqual(plain(call.next(read({ inCall: false }), 0)), []);
  call.next(read({ muted: true }), 100);
  call.next(read({ inCall: false }), 200);
  assert.deepEqual(plain(call.next(read({ muted: true }), 300)), [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor", "Priya Raman"] },
    { type: "muted", value: true },
  ]);
});

test("over any run of reads, each name's edges alternate, end after start, and every message has only its own keys", () => {
  const names = ["Ada Okafor", "Noor Haddad", "Priya Raman"];
  let seed = 7;
  const random = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  for (let run = 0; run < 200; run += 1) {
    const call = new Call();
    const open = new Map();
    let now = 0;
    let joined = false;
    for (let step = 0; step < 120; step += 1) {
      now += 50 + Math.floor(random() * 900);
      const inCall = random() > 0.03;
      const speaking = names.filter(() => random() > 0.6);
      for (const message of plain(call.next(read({ inCall, names, speaking, muted: random() > 0.5 }), now))) {
        assert.ok(onlyAllowedKeys(message), JSON.stringify(message));
        if (message.type === "roster") joined = true;
        if (message.type === "speaking") {
          assert.equal(open.has(message.name), false, `second start for ${message.name}`);
          open.set(message.name, message.start);
        }
        if (message.type === "stopped") {
          assert.ok(open.has(message.name), `stop without a start for ${message.name}`);
          assert.ok(message.end >= open.get(message.name));
          open.delete(message.name);
        }
        if (message.type === "left") {
          assert.equal(joined, true);
          assert.equal(open.size, 0);
          joined = false;
        }
      }
    }
  }
});
