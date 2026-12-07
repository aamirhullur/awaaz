importScripts("background.js", "call.js", "recorder-markup.js");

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

// ADR 0018 D14
const texts = new Map();
const links = [];

function nameOf(key) {
  const known = names.has(key);
  const alias = aliasIn(names, "n", key);
  if (!known && texts.has(key)) links.push({ name: alias, text: texts.get(key) });
  return alias;
}

function nameAlias(name) {
  const alias = nameOf(token(name));
  return selves.has(alias) ? `${alias} (self)` : alias;
}

// ADR 0018 D13
const number = (value) => (Number.isFinite(value) ? value : undefined);
const flag = (value) => (typeof value === "boolean" ? value : undefined);
const oneOf = (values) => (value) => (values.includes(value) ? value : undefined);
const knownOr = (values) => (value) => (value === null || values.includes(value) ? value : "other");
const matching = (pattern) => (value) => (typeof value === "string" && pattern.test(value) ? value : undefined);
const nullable = (check) => (value, drop) => (value === null ? null : check(value, drop));
const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const hash = matching(/^h:[0-9a-f]{16}$/);
const DRAWN = oneOf(["drawn", "hidden", "no box"]);
const PHRASE = oneOf(SELECTORS.screen.texts);
const CHANGE = new RegExp(`^(added|removed|text|${WATCH.attributeFilter.join("|")}) (tile|mic|screen|other)$`);

function shape(fields) {
  return (value, drop) => {
    if (!isObject(value)) return undefined;
    const out = {};
    for (const [key, inner] of Object.entries(value)) {
      const kept = Object.hasOwn(fields, key) ? fields[key](inner, drop) : undefined;
      if (kept === undefined) drop();
      else out[key] = kept;
    }
    return out;
  };
}

function list(check) {
  return (value, drop) => {
    if (!Array.isArray(value)) return undefined;
    const out = [];
    for (const item of value) {
      const kept = check(item, drop);
      if (kept === undefined) drop();
      else out.push(kept);
    }
    return out;
  };
}

function changes(value, drop) {
  if (!isObject(value)) return undefined;
  const out = {};
  for (const [key, count] of Object.entries(value)) {
    if (CHANGE.test(key) && Number.isFinite(count)) out[key] = count;
    else drop();
  }
  return out;
}

const selfFields = shape({ name: hash, empty: flag, first: flag });

function selfTile(value, drop) {
  const kept = selfFields(value, drop);
  if (kept === undefined) return undefined;
  const { name, ...flags } = kept;
  if (name === undefined) return { alias: null, ...flags };
  const alias = nameOf(name);
  selves.add(alias);
  return { alias, ...flags };
}

const timing = shape({ max: number, total: number });
const callName = (value) => (typeof value === "string" ? nameAlias(value) : undefined);

// ADR 0018 D14
function markupText(value) {
  if (MARKUP.texts.includes(value)) return value;
  if (hash(value) === undefined) return undefined;
  return names.get(value) ?? aliasIn(texts, "t", value);
}

function markupValue(key, value) {
  if (typeof value !== "string") return undefined;
  if (key === "role") return MARKUP.roles.includes(value) ? value : "other";
  if (MARKUP.codeAttributes.includes(key) && MARKUP.code.test(value)) return value;
  if (MARKUP.plain.test(value)) return value;
  return markupText(value);
}

function markupAttrs(value, drop) {
  if (!isObject(value)) return undefined;
  const out = {};
  for (const [key, inner] of Object.entries(value)) {
    const kept = MARKUP.attribute.test(key) ? markupValue(key, inner) : undefined;
    if (kept === undefined) drop();
    else out[key] = kept;
  }
  return out;
}

const markupTextNode = shape({ text: markupText });

function markupNode(value, drop) {
  return shape({
    tag: matching(MARKUP.tag),
    cls: list(matching(MARKUP.classToken)),
    attrs: markupAttrs,
    drawn: DRAWN,
    display: knownOr(MARKUP.displays),
    children: number,
    more: number,
    kids: list((kid, inner) => (isObject(kid) && Object.hasOwn(kid, "text") ? markupTextNode(kid, inner) : markupNode(kid, inner))),
  })(value, drop);
}

const PAGE_ENTRIES = {
  start: { version: matching(/^\d+(\.\d+){0,3}$/) },
  navigate: { phaseMs: number, pageMs: number },
  batches: { batches: number, records: number, changes, phaseMs: timing, pageMs: timing, changesMs: timing },
  page: {
    code: nullable((value) => (hash(value) === undefined ? undefined : aliasIn(codes, "c", value))),
    phase: oneOf(["away", "outside", "in", "between"]),
    screen: nullable(shape({ words: PHRASE, tag: knownOr(["h1", "h2", "button", "div", "span"]), role: knownOr(["heading", "button"]) })),
    near: list(shape({ words: PHRASE, source: oneOf(["text", "label"]), extra: number, panel: flag, drawn: DRAWN })),
    tiles: list(shape({ p: matching(/^p\d{1,5}$/), drawn: DRAWN, self: nullable(selfTile), selfInside: number, speaks: flag, label: nullable(oneOf(["self label", "name"])) })),
    mic: nullable(shape({ muted: knownOr(["true", "false"]), drawn: DRAWN })),
  },
  markup: {
    reason: oneOf(["phase", "tiles"]),
    ms: number,
    roots: list(shape({ why: oneOf(["tile", "text", "mic"]), p: matching(/^p\d{1,5}$/), words: oneOf(MARKUP.texts), path: list(markupNode), tree: markupNode })),
  },
};

const PAGE = new Map(Object.entries(PAGE_ENTRIES).map(([kind, fields]) => [kind, shape({ t: number, kind: oneOf([kind]), ...fields })]));

const MESSAGE = shape({
  type: oneOf(["roster", "muted", "speaking", "stopped", "left"]),
  value: flag,
  start: number,
  end: number,
  name: callName,
  names: list(callName),
  code: (value) => (typeof value === "string" ? aliasIn(codes, "c", token(value)) : undefined),
});

function passed(check, value) {
  let dropped = 0;
  const kept = check(value, () => {
    dropped += 1;
  });
  if (kept === undefined) return { dropped: dropped + 1 };
  return dropped === 0 ? kept : { ...kept, dropped };
}

function fromPage(entry) {
  const check = isObject(entry) ? PAGE.get(entry.kind) : undefined;
  return check ? passed(check, entry) : { t: Date.now(), kind: "unknown" };
}

function fromCall(message) {
  return passed(MESSAGE, message);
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
  for (const link of links.splice(0)) log.postMessage({ t: entry.t, kind: "aliases", event: "same", ...link });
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
