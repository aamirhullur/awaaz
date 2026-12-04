// ADR 0018 D1
const SELECTORS = {
  tile: { checked: "2026-12-04", css: ["[data-participant-id]"] },
  audio: {
    checked: "2026-12-04",
    css: ["[data-audio-level]", ".gjg47c", ".Oaajhc", ".HX2H7", ".wEsLMd", ".OgVli"],
  },
  selfName: { checked: "2026-12-04", attribute: "data-self-name" },
  name: { checked: "2026-12-04", css: ["span.notranslate", ".zWGUib"] },
  speaking: {
    checked: "2026-12-04",
    css: ['[data-audio-level]:not([data-audio-level="0"])', ".Oaajhc", ".HX2H7", ".wEsLMd", ".OgVli"],
  },
  // ADR 0018 D10
  mic: {
    checked: "2026-12-04",
    css: ['[data-is-muted][aria-label*="microphone" i]', '[data-is-muted][data-tooltip*="microphone" i]'],
  },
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

function holds(element, list) {
  return list.some((css) => element.matches(css) || element.querySelector(css) !== null);
}

function cleanName(text) {
  const name = (text ?? "").replace(/\s+/g, " ").trim();
  if (name.length === 0 || name.length > 100 || /[\u0000-\u001f\u007f]/.test(name)) return null;
  return name;
}

/** The meeting code when the address is a meeting's, else null. */
function meetingCode(pathname) {
  return MEETING_CODE.exec(pathname)?.[1] ?? null;
}

// ADR 0018 D9
function tiles(doc) {
  const found = [];
  for (const css of SELECTORS.tile.css) {
    for (const element of doc.querySelectorAll(css)) {
      if (holds(element, SELECTORS.audio.css)) found.push(element);
    }
  }
  return found;
}

// ADR 0018 D2
/** Whether Meet draws a participant's tile, the sign the person has been let in. */
function admitted(doc) {
  return tiles(doc).length > 0;
}

/** Each participant tile drawn now, with its participant id. */
function drawnTiles(doc) {
  return new Map(tiles(doc).map((tile) => [tile, tile.getAttribute("data-participant-id")]));
}

// ADR 0018 D11
/** Whether a tile recorded earlier is still drawn as the same element with the same participant id. */
function stillDrawn(doc, recorded) {
  return tiles(doc).some((tile) => recorded.get(tile) === tile.getAttribute("data-participant-id"));
}

function tileLabel(tile) {
  for (const css of SELECTORS.name.css) {
    const name = cleanName(tile.querySelector(css)?.textContent);
    if (name) return name;
  }
  return null;
}

// ADR 0018 D4
function selfId(found) {
  const onTile = [...found.keys()].filter((id) => found.get(id).onTile !== null);
  if (onTile.length > 0) return onTile.length === 1 ? onTile[0] : null;
  const inTile = [...found.keys()].filter((id) => found.get(id).inTile !== null);
  return inTile.length === 1 && found.size > 1 ? inTile[0] : null;
}

function micMuted(doc) {
  const value = firstMatch(doc, SELECTORS.mic.css)?.getAttribute("data-is-muted");
  return value === "true" ? true : value === "false" ? false : null;
}

/** Reads a call Meet draws: each participant's label, the self name it carries and whether it speaks; which one is the person's; and the mic. */
function readCall(doc, code) {
  const marker = SELECTORS.selfName.attribute;
  const found = new Map();
  for (const tile of tiles(doc)) {
    const id = tile.getAttribute("data-participant-id");
    if (!id) continue;
    const seen = found.get(id) ?? { label: null, onTile: null, inTile: null, speaks: false };
    seen.label ??= tileLabel(tile);
    seen.onTile ??= tile.hasAttribute(marker) ? tile : null;
    seen.inTile ??= tile.querySelector(`[${marker}]`);
    seen.speaks ||= holds(tile, SELECTORS.speaking.css);
    found.set(id, seen);
  }
  const people = [...found].map(([id, seen]) => ({
    id,
    label: seen.label,
    ownName: cleanName((seen.onTile ?? seen.inTile)?.getAttribute(marker)),
    speaks: seen.speaks,
  }));
  return { inCall: true, code, people, self: selfId(found), muted: micMuted(doc) };
}

/** Turns successive reads of a call into the messages for Awaaz: roster, muted, speaking and stopped edges, left. */
class Call {
  constructor(hold = HOLD_MS) {
    this.hold = hold;
    this.code = null;
    this.self = null;
    this.selfName = null;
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
    // ADR 0018 D11
    if (this.code !== null && (!read.inCall || read.code !== this.code)) return this.end(now);
    if (!read.inCall) return [];
    const out = [];
    this.code = read.code;

    // ADR 0018 D4
    this.self ??= read.self;
    this.selfName ??= read.people.find((person) => person.id === this.self)?.ownName ?? null;
    const names = new Set();
    const speaking = new Set();
    for (const person of read.people) {
      const own = person.id === this.self;
      const name = own ? (this.selfName ?? person.label) : person.label;
      if (name === null) continue;
      names.add(name);
      if (person.speaks && this.self !== null && !own) speaking.add(name);
    }

    const sorted = [...names].sort();
    const roster = sorted.join("\n");
    if (roster !== this.roster) {
      this.roster = roster;
      out.push({ type: "roster", code: read.code, names: sorted });
    }
    if (read.muted !== null && read.muted !== this.muted) {
      this.muted = read.muted;
      out.push({ type: "muted", value: read.muted });
    }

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
    for (const name of [...speaking].sort()) {
      if (this.talking.has(name)) continue;
      this.talking.set(name, { start: now, quietSince: null });
      out.push({ type: "speaking", name, start: now });
    }
    return out;
  }

  /** Closes the call: a stop for each open turn, then left. */
  end(now) {
    const out = [];
    for (const [name, turn] of this.talking) out.push({ type: "stopped", name, end: turn.quietSince ?? now });
    out.push({ type: "left" });
    this.code = null;
    this.self = null;
    this.selfName = null;
    this.roster = null;
    this.muted = null;
    this.talking.clear();
    return out;
  }
}
