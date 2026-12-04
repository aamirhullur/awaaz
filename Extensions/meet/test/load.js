import { readFileSync, readdirSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import vm from "node:vm";
import { parseHTML } from "linkedom";

export const extensionDir = process.env.MEET_EXTENSION_DIR
  ? pathToFileURL(`${resolve(process.env.MEET_EXTENSION_DIR)}/`)
  : new URL("../extension/", import.meta.url);

export function source(file) {
  return readFileSync(new URL(file, extensionDir), "utf8");
}

export function extensionFiles() {
  return readdirSync(extensionDir);
}

export function fixture(name) {
  return parseHTML(readFileSync(new URL(`fixtures/${name}`, import.meta.url), "utf8")).document;
}

export function run(files, globals = {}) {
  const context = vm.createContext(globals);
  for (const file of files) vm.runInContext(source(file), context, { filename: file });
  return context;
}

export function callScript() {
  return vm.runInContext("({ SELECTORS, HOLD_MS, readCall, admitted, pagePhase, micToggle, meetingCode, Call })", run(["call.js"]));
}

export function silentConsole() {
  const calls = [];
  const record = (level) => (...args) => calls.push([level, ...args]);
  return { calls, console: { log: record("log"), info: record("info"), warn: record("warn"), error: record("error"), debug: record("debug") } };
}

export function fakePort(name) {
  const port = {
    name,
    messages: [],
    connected: true,
    listeners: { message: [], disconnect: [] },
    onMessage: { addListener: (listener) => port.listeners.message.push(listener) },
    onDisconnect: { addListener: (listener) => port.listeners.disconnect.push(listener) },
    postMessage(message) {
      if (!port.connected) throw new Error("Attempting to use a disconnected port object");
      port.messages.push(JSON.parse(JSON.stringify(message)));
    },
    disconnect() {
      port.connected = false;
    },
    deliver(message) {
      for (const listener of port.listeners.message) listener(JSON.parse(JSON.stringify(message)), port);
    },
    hangUp() {
      port.connected = false;
      for (const listener of port.listeners.disconnect) listener(port);
    },
  };
  return port;
}

export const ALLOWED_KEYS = {
  roster: ["type", "code", "names"],
  speaking: ["type", "name", "start"],
  stopped: ["type", "name", "end"],
  muted: ["type", "value"],
  left: ["type"],
};

export function onlyAllowedKeys(message) {
  const allowed = ALLOWED_KEYS[message.type];
  return allowed !== undefined && Object.keys(message).every((key) => allowed.includes(key));
}

export function meetPage(documentName, { path = "/abc-defg-hij", edit = () => {} } = {}) {
  const ports = [];
  const observers = [];
  const timers = new Map();
  const routeListeners = [];
  const reads = [];
  const doorChecks = [];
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
      this.options = JSON.parse(JSON.stringify(options));
    }
    disconnect() {
      this.options = null;
    }
  }

  const location = { pathname: path };
  const document = fixture(documentName);
  edit(document);
  const context = run(["call.js"], {
    document,
    location,
    navigation: {
      addEventListener: (type, listener) => routeListeners.push({ type, listener }),
      removeEventListener: (type, listener) => {
        const index = routeListeners.findIndex((entry) => entry.type === type && entry.listener === listener);
        if (index >= 0) routeListeners.splice(index, 1);
      },
    },
    MutationObserver: FakeObserver,
    Date: { now: () => now },
    setTimeout: (callback, delay) => {
      const id = nextTimer++;
      timers.set(id, { at: now + Math.max(0, delay), callback });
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
  const readCall = context.readCall;
  context.readCall = (...args) => {
    reads.push(now);
    return readCall(...args);
  };
  if (typeof context.admitted === "function") {
    const admitted = context.admitted;
    context.admitted = (...args) => {
      doorChecks.push(now);
      return admitted(...args);
    };
  }
  vm.runInContext(source("content.js"), context, { filename: "content.js" });

  const harness = {
    ports,
    reads,
    doorChecks,
    console: quiet.calls,
    get observer() {
      return observers[0];
    },
    get watching() {
      return observers[0]?.options ?? null;
    },
    get messages() {
      return ports.flatMap((port) => port.messages);
    },
    pendingTimers: () => timers.size,
    show(name, edit = () => {}) {
      context.document = fixture(name);
      edit(context.document);
      harness.mutate();
    },
    mutate(attribute) {
      const options = observers[0]?.options;
      if (!options) return;
      const seen =
        attribute === undefined
          ? options.childList
          : options.attributes && (!options.attributeFilter || options.attributeFilter.includes(attribute));
      if (seen) observers[0].callback([]);
    },
    navigate(pathname, documentName) {
      location.pathname = pathname;
      if (documentName) context.document = fixture(documentName);
      for (const { type, listener } of [...routeListeners]) {
        if (type === "currententrychange") listener({});
      }
      harness.mutate();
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
