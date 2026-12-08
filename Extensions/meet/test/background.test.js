import { test } from "node:test";
import assert from "node:assert/strict";
import vm from "node:vm";
import { fakePort, run, silentConsole } from "./load.js";

function worker({ now = 5000 } = {}) {
  const hosts = [];
  const pages = [];
  const connectListeners = [];
  let lastError;
  let lastErrorReads = 0;
  const quiet = silentConsole();
  const context = run(["background.js"], {
    Date: { now: () => now },
    console: quiet.console,
    chrome: {
      runtime: {
        get lastError() {
          lastErrorReads += 1;
          return lastError;
        },
        onConnect: { addListener: (listener) => connectListeners.push(listener) },
        connectNative: (name) => {
          const host = fakePort(name);
          hosts.push(host);
          return host;
        },
      },
    },
  });
  return {
    hosts,
    pages,
    console: quiet.calls,
    host: vm.runInContext("HOST", context),
    lastErrorReads: () => lastErrorReads,
    connect(name = "meet") {
      const page = fakePort(name);
      pages.push(page);
      for (const listener of connectListeners) listener(page);
      return page;
    },
    hostMissing(host) {
      lastError = { message: "Specified native messaging host not found." };
      host.hangUp();
      lastError = undefined;
    },
  };
}

test("each call connects once to the Awaaz host and its messages go through in order", () => {
  const sw = worker();
  assert.equal(sw.host, "com.razah.awaaz.meet");
  const page = sw.connect();
  assert.deepEqual(sw.hosts.map((host) => host.name), ["com.razah.awaaz.meet"]);
  const messages = [
    { type: "roster", code: "abc-defg-hij", names: ["Ada Okafor"] },
    { type: "speaking", name: "Ada Okafor", start: 1000 },
    { type: "stopped", name: "Ada Okafor", end: 2000 },
    { type: "muted", value: true },
  ];
  for (const message of messages) page.deliver(message);
  assert.deepEqual(sw.hosts[0].messages, messages);
});

test("another connection name starts no host", () => {
  const sw = worker();
  sw.connect("other");
  assert.equal(sw.hosts.length, 0);
});

test("with no host installed it hangs up on the page, reads the error so nothing is logged, and drops what follows", () => {
  const sw = worker();
  const page = sw.connect();
  sw.hostMissing(sw.hosts[0]);
  assert.equal(page.connected, false);
  assert.ok(sw.lastErrorReads() >= 1);
  page.deliver({ type: "muted", value: true });
  assert.deepEqual(sw.hosts[0].messages, []);
  assert.deepEqual(sw.console, []);
});

test("a tab that goes away mid-call closes its open turns and says left", () => {
  const sw = worker({ now: 7000 });
  const page = sw.connect();
  page.deliver({ type: "roster", names: ["Ada Okafor", "Priya Raman"] });
  page.deliver({ type: "speaking", name: "Ada Okafor", start: 1000 });
  page.deliver({ type: "speaking", name: "Priya Raman", start: 2000 });
  page.deliver({ type: "stopped", name: "Ada Okafor", end: 3000 });
  page.hangUp();
  assert.deepEqual(sw.hosts[0].messages.slice(-2), [{ type: "stopped", name: "Priya Raman", end: 7000 }, { type: "left" }]);
});

test("the worker never closes the host itself, so nothing queued to it is lost, and the host ending is quiet", () => {
  const sw = worker();
  const page = sw.connect();
  page.deliver({ type: "roster", names: ["Ada Okafor"] });
  page.deliver({ type: "speaking", name: "Ada Okafor", start: 1000 });
  page.hangUp();
  assert.equal(sw.hosts[0].connected, true);
  sw.hosts[0].hangUp();
  assert.equal(sw.hosts[0].messages.at(-1).type, "left");
  assert.deepEqual(sw.console, []);
});

test("after left nothing more goes to the host, and hanging up adds no second left", () => {
  const sw = worker();
  const page = sw.connect();
  page.deliver({ type: "roster", names: ["Ada Okafor"] });
  page.deliver({ type: "left" });
  page.deliver({ type: "muted", value: true });
  page.hangUp();
  assert.deepEqual(sw.hosts[0].messages, [{ type: "roster", names: ["Ada Okafor"] }, { type: "left" }]);
  assert.deepEqual(sw.console, []);
});
