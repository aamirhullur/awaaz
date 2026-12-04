import { test } from "node:test";
import assert from "node:assert/strict";
import { fakePort, fixture, onlyAllowedKeys, run, silentConsole } from "./load.js";

function page(documentName) {
  const ports = [];
  const observers = [];
  const timers = new Map();
  let nextTimer = 1;
  let now = 1_000_000;
  const quiet = silentConsole();

  class FakeObserver {
    constructor(callback) {
      this.callback = callback;
      this.options = null;
      observers.push(this);
    }
    observe(_target, options) {
      this.options = { ...options };
    }
    disconnect() {
      this.options = null;
    }
  }

  const context = run(["call.js", "content.js"], {
    document: fixture(documentName),
    location: { pathname: "/abc-defg-hij" },
    MutationObserver: FakeObserver,
    Date: { now: () => now },
    setTimeout: (callback, delay) => {
      const id = nextTimer++;
      timers.set(id, { at: now + delay, callback });
      return id;
    },
    clearTimeout: (id) => timers.delete(id),
    console: quiet.console,
    chrome: {
      runtime: {
        id: "blcliebjnpmobfcgbkaaoobiebhcjmoa",
        connect: ({ name }) => {
          const port = fakePort(name);
          ports.push(port);
          return port;
        },
      },
    },
  });

  const harness = {
    ports,
    console: quiet.calls,
    get observer() {
      return observers[0];
    },
    get messages() {
      return ports.flatMap((port) => port.messages);
    },
    pendingTimers: () => timers.size,
    show(name) {
      context.document = fixture(name);
      harness.mutate();
    },
    mutate() {
      if (observers[0].options) observers[0].callback([]);
    },
    advance(ms) {
      const until = now + ms;
      for (;;) {
        const due = [...timers.entries()].filter(([, timer]) => timer.at <= until).sort((a, b) => a[1].at - b[1].at)[0];
        if (!due) break;
        timers.delete(due[0]);
        now = Math.max(now, due[1].at);
        due[1].callback();
      }
      now = until;
    },
    get now() {
      return now;
    },
    get document() {
      return context.document;
    },
  };
  return harness;
}

test("before a call it watches only for new elements and opens nothing", () => {
  const meet = page("lobby.html");
  meet.mutate();
  meet.advance(5000);
  assert.equal(meet.ports.length, 0);
  assert.deepEqual(meet.observer.options, { childList: true, subtree: true });
});

test("joining opens one connection named meet and sends the roster, mute and who speaks", () => {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 1);
  assert.equal(meet.ports[0].name, "meet");
  const joinedAt = meet.now;
  assert.deepEqual(meet.messages, [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor", "Noor Haddad", "Priya Raman", "Sam Rivera", "Tomas Lindqvist"] },
    { type: "muted", value: false },
    { type: "speaking", name: "Ada Okafor", start: joinedAt },
    { type: "speaking", name: "Priya Raman", start: joinedAt },
  ]);
  assert.equal(meet.observer.options.attributes, true);
});

test("a burst of changes is read once, and a speaker who goes quiet is stopped by one wake after the hold", () => {
  const meet = page("call.html");
  meet.advance(0);
  const before = meet.messages.length;
  meet.document.querySelector(".Oaajhc").className = "gjg47c";
  meet.mutate();
  meet.mutate();
  meet.mutate();
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(250);
  const quietAt = meet.now;
  assert.equal(meet.messages.length, before);
  assert.equal(meet.pendingTimers(), 1);
  meet.advance(999);
  assert.equal(meet.messages.length, before);
  meet.advance(1);
  assert.deepEqual(meet.messages.slice(before), [{ type: "stopped", name: "Ada Okafor", end: quietAt }]);
  assert.equal(meet.pendingTimers(), 0);
});

test("muting is sent as it happens", () => {
  const meet = page("call.html");
  meet.advance(0);
  meet.document.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", "true");
  meet.mutate();
  meet.advance(250);
  assert.deepEqual(meet.messages.at(-1), { type: "muted", value: true });
});

test("leaving closes open turns, says left, hangs up, and a rejoin opens a fresh connection", () => {
  const meet = page("call.html");
  meet.advance(0);
  meet.show("left.html");
  meet.advance(250);
  const leftAt = meet.now;
  assert.deepEqual(meet.ports[0].messages.slice(-3), [
    { type: "stopped", name: "Ada Okafor", end: leftAt },
    { type: "stopped", name: "Priya Raman", end: leftAt },
    { type: "left" },
  ]);
  assert.equal(meet.ports[0].connected, false);
  assert.deepEqual(meet.observer.options, { childList: true, subtree: true });
  meet.show("call.html");
  meet.advance(250);
  assert.equal(meet.ports.length, 2);
  assert.equal(meet.ports[1].messages[0].type, "roster");
});

test("with no host the connection drops, and the page stops watching and says nothing more", () => {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  meet.ports[0].hangUp();
  assert.equal(meet.observer.options, null);
  assert.equal(meet.pendingTimers(), 0);
  const sent = meet.messages.length;
  meet.document.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", "true");
  meet.mutate();
  meet.show("left.html");
  meet.show("call.html");
  meet.advance(60_000);
  assert.equal(meet.ports.length, 1);
  assert.equal(meet.messages.length, sent);
  assert.deepEqual(meet.console, []);
});

test("every message the page sends has only its own keys", () => {
  const meet = page("lobby.html");
  meet.show("call.html");
  meet.advance(250);
  meet.document.querySelector('[aria-label^="Turn off microphone"]').setAttribute("data-is-muted", "true");
  meet.mutate();
  meet.advance(2000);
  meet.show("left.html");
  meet.advance(250);
  assert.ok(meet.messages.length >= 6);
  for (const message of meet.messages) assert.ok(onlyAllowedKeys(message), JSON.stringify(message));
  const text = JSON.stringify(meet.messages);
  for (const secret of ["secret", "Chat Only Person", "Caption Speaker", "spaces/", "http", "meet.google.com"]) {
    assert.equal(text.includes(secret), false, `${secret} leaked`);
  }
});
