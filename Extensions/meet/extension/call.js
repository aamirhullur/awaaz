// ADR 0018 D1
const SELECTORS = {
  call: {
    checked: "2026-12-04",
    css: ["[data-participant-id]", 'button[aria-label*="Share screen" i]', 'button[aria-label*="Present now" i]'],
  },
  tile: { checked: "2026-12-04", css: ["[data-participant-id]"] },
  selfName: { checked: "2026-12-04", attribute: "data-self-name" },
  name: { checked: "2026-12-04", css: ["span.notranslate", ".zWGUib"] },
  speaking: {
    checked: "2026-12-04",
    css: ['[data-audio-level]:not([data-audio-level="0"])', ".Oaajhc", ".HX2H7", ".wEsLMd", ".OgVli"],
  },
  mic: { checked: "2026-12-04", css: ['[data-is-muted][aria-label*="microphone" i]', "[data-is-muted]"] },
};

// ADR 0018 D3
const HOLD_MS = 1000;

const MEETING_CODE = /^\/([a-z]{3}-[a-z]{4}-[a-z]{3})(?:\/|$)/;

function firstMatch(root, list) {
  for (const css of list) {
    const found = root.querySelector(css);
    if (found) return found;
  }
  return null;
}

function allOfFirst(root, list) {
  for (const css of list) {
    const found = root.querySelectorAll(css);
    if (found.length > 0) return [...found];
  }
  return [];
}

function cleanName(text) {
  const name = (text ?? "").replace(/\s+/g, " ").trim();
  if (name.length === 0 || name.length > 100 || /[\u0000-\u001f\u007f]/.test(name)) return null;
  return name;
}

function selfMarker(tile) {
  const attribute = SELECTORS.selfName.attribute;
  return tile.hasAttribute(attribute) ? tile : tile.querySelector(`[${attribute}]`);
}

function tileName(tile) {
  const self = selfMarker(tile);
  const fromSelf = self ? cleanName(self.getAttribute(SELECTORS.selfName.attribute)) : null;
  if (fromSelf) return fromSelf;
  for (const css of SELECTORS.name.css) {
    const name = cleanName(tile.querySelector(css)?.textContent);
    if (name) return name;
  }
  return null;
}

function tileSpeaks(tile) {
  return SELECTORS.speaking.css.some((css) => tile.matches(css) || tile.querySelector(css) !== null);
}

function micMuted(doc) {
  const mic = firstMatch(doc, SELECTORS.mic.css);
  return mic ? mic.getAttribute("data-is-muted") === "true" : null;
}

/** Reads what Meet draws now: whether a call is on, its code, the names, who speaks, and the mic. */
function readCall(doc, pathname) {
  // ADR 0018 D2
  const inCall = firstMatch(doc, SELECTORS.call.css) !== null;
  const code = MEETING_CODE.exec(pathname)?.[1] ?? null;
  if (!inCall) return { inCall, code, names: [], speaking: [], muted: null };

  const people = new Map();
  for (const tile of allOfFirst(doc, SELECTORS.tile.css)) {
    const name = tileName(tile);
    if (!name) continue;
    const id = tile.getAttribute("data-participant-id") || name;
    const person = people.get(id) ?? { name, self: false, speaks: false };
    person.self ||= selfMarker(tile) !== null;
    person.speaks ||= tileSpeaks(tile);
    people.set(id, person);
  }
  const names = new Set();
  const speaking = new Set();
  for (const person of people.values()) {
    names.add(person.name);
    // ADR 0018 D4
    if (person.speaks && !person.self) speaking.add(person.name);
  }
  return { inCall, code, names: [...names].sort(), speaking: [...speaking].sort(), muted: micMuted(doc) };
}

/** Turns successive reads of a call into the messages for Awaaz: roster, muted, speaking and stopped edges, left. */
class Call {
  constructor(hold = HOLD_MS) {
    this.hold = hold;
    this.joined = false;
    this.roster = null;
    this.muted = null;
    this.talking = new Map();
  }

  /** The time a pending stop is due, so the caller reads the call again then; null when none is pending. */
  get wakeAt() {
    let soonest = null;
    for (const turn of this.talking.values()) {
      if (turn.quietSince === null) continue;
      const due = turn.quietSince + this.hold;
      if (soonest === null || due < soonest) soonest = due;
    }
    return soonest;
  }

  next(read, now) {
    const out = [];
    if (!read.inCall) {
      if (!this.joined) return out;
      for (const [name, turn] of this.talking) out.push({ type: "stopped", name, end: turn.quietSince ?? now });
      this.joined = false;
      this.roster = null;
      this.muted = null;
      this.talking.clear();
      out.push({ type: "left" });
      return out;
    }
    this.joined = true;

    const roster = read.names.join("\n");
    if (roster !== this.roster) {
      this.roster = roster;
      out.push(read.code ? { type: "roster", code: read.code, names: read.names } : { type: "roster", names: read.names });
    }
    if (read.muted !== null && read.muted !== this.muted) {
      this.muted = read.muted;
      out.push({ type: "muted", value: read.muted });
    }

    const speaking = new Set(read.speaking);
    for (const [name, turn] of this.talking) {
      if (speaking.has(name)) {
        turn.quietSince = null;
        continue;
      }
      turn.quietSince ??= now;
      if (now - turn.quietSince >= this.hold) {
        out.push({ type: "stopped", name, end: turn.quietSince });
        this.talking.delete(name);
      }
    }
    for (const name of speaking) {
      if (this.talking.has(name)) continue;
      this.talking.set(name, { start: now, quietSince: null });
      out.push({ type: "speaking", name, start: now });
    }
    return out;
  }
}
