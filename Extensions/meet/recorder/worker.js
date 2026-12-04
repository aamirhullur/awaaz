importScripts("background.js");

// ADR 0018 D13
const RECORDER = "com.razah.awaaz.meet.recorder";
let log = null;
let gone = false;

const names = new Map();
const codes = new Map();
const selves = new Set();

function token(text) {
  let a = 0xdeadbeef;
  let b = 0x41c6ce57;
  for (let i = 0; i < text.length; i += 1) {
    const c = text.charCodeAt(i);
    a = Math.imul(a ^ c, 2654435761);
    b = Math.imul(b ^ c, 1597334677);
  }
  a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
  b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
  return `h:${(b >>> 0).toString(16).padStart(8, "0")}${(a >>> 0).toString(16).padStart(8, "0")}`;
}

function aliasIn(map, prefix, key) {
  if (!map.has(key)) map.set(key, `${prefix}${map.size + 1}`);
  return map.get(key);
}

function nameAlias(name) {
  const alias = aliasIn(names, "n", token(name));
  return selves.has(alias) ? `${alias} (self)` : alias;
}


function fromPage(entry) {
  const out = { ...entry };
  if (typeof out.code === "string") out.code = aliasIn(codes, "c", out.code);
  if (Array.isArray(out.tiles)) {
    out.tiles = out.tiles.map((tile) => {
      if (!tile.self) return tile;
      const { name, ...flags } = tile.self;
      if (typeof name !== "string") return { ...tile, self: { alias: null, ...flags } };
      const alias = aliasIn(names, "n", name);
      selves.add(alias);
      return { ...tile, self: { alias, ...flags } };
    });
  }
  return out;
}

const PLAIN = ["type", "value", "start", "end"];

function fromCall(message) {
  const out = {};
  for (const [key, value] of Object.entries(message)) {
    if (PLAIN.includes(key)) out[key] = value;
    else if (key === "name" && typeof value === "string") out.name = nameAlias(value);
    else if (key === "names" && Array.isArray(value)) out.names = value.map((name) => nameAlias(String(name)));
    else if (key === "code" && typeof value === "string") out.code = aliasIn(codes, "c", token(value));
    else (out.dropped ??= []).push(key);
  }
  return out;
}

function record(entry) {
  if (gone) return;
  if (log === null) {
    log = chrome.runtime.connectNative(RECORDER);
    log.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      gone = true;
      log = null;
    });
    log.postMessage({ t: Date.now(), kind: "aliases", event: "new" });
  }
  log.postMessage(entry);
}

chrome.runtime.onConnect.addListener((page) => {
  if (page.name === "meet-recorder") {
    page.onMessage.addListener((entry) => record(fromPage(entry)));
    page.onDisconnect.addListener(() => void chrome.runtime.lastError);
  } else if (page.name === "meet") {
    record({ t: Date.now(), kind: "port", event: "opened" });
    page.onMessage.addListener((message) => record({ t: Date.now(), kind: "sent", message: fromCall(message) }));
    page.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      record({ t: Date.now(), kind: "port", event: "closed" });
    });
  }
});
