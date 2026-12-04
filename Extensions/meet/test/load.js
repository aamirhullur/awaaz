import { readFileSync, readdirSync } from "node:fs";
import vm from "node:vm";
import { parseHTML } from "linkedom";

export const extensionDir = new URL("../extension/", import.meta.url);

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
  return vm.runInContext("({ SELECTORS, HOLD_MS, readCall, Call })", run(["call.js"]));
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
