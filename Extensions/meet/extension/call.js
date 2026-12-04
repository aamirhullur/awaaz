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

function tileLabel(tile) {
  for (const css of SELECTORS.name.css) {
    const name = cleanName(tile.querySelector(css)?.textContent);
    if (name) return name;
  }
  return null;
}

// ADR 0018 D4
function selfId(people) {
  for (const place of ["onTile", "inTile"]) {
    const marked = [...people.keys()].filter((id) => people.get(id)[place] !== null);
    if (marked.length > 0) return marked.length === 1 ? marked[0] : null;
  }
  return null;
}

function micMuted(doc) {
  const value = firstMatch(doc, SELECTORS.mic.css)?.getAttribute("data-is-muted");
  return value === "true" ? true : value === "false" ? false : null;
}

/** Reads a call Meet draws: the names, who speaks, which tile is the person's, and the mic. */
function readCall(doc, code) {
  const marker = SELECTORS.selfName.attribute;
  const people = new Map();
  for (const tile of tiles(doc)) {
    const id = tile.getAttribute("data-participant-id");
    if (!id) continue;
    const person = people.get(id) ?? { label: null, onTile: null, inTile: null, speaks: false };
    person.label ??= tileLabel(tile);
    person.onTile ??= tile.hasAttribute(marker) ? tile : null;
    person.inTile ??= tile.querySelector(`[${marker}]`);
    person.speaks ||= holds(tile, SELECTORS.speaking.css);
    people.set(id, person);
  }
  const self = selfId(people);
  const names = new Set();
  const speakers = [];
  for (const [id, person] of people) {
    const own = id === self ? (person.onTile ?? person.inTile) : null;
    const name = cleanName(own?.getAttribute(marker)) ?? person.label;
    if (name === null) continue;
    names.add(name);
    if (person.speaks) speakers.push({ id, name });
  }
  speakers.sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
  return { inCall: true, code, names: [...names].sort(), speakers, self, muted: micMuted(doc) };
}

/** Turns successive reads of a call into the messages for Awaaz: roster, muted, speaking and stopped edges, left. */
class Call {
  constructor(hold = HOLD_MS) {
    this.hold = hold;
    this.code = null;
    this.self = null;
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
    // ADR 0018 D11
    if (this.code !== null && (!read.inCall || read.code !== this.code)) out.push(...this.end(now));
    if (!read.inCall) return out;
    this.code = read.code;

    const roster = read.names.join("\n");
    if (roster !== this.roster) {
      this.roster = roster;
      out.push({ type: "roster", code: read.code, names: read.names });
    }
    if (read.muted !== null && read.muted !== this.muted) {
      this.muted = read.muted;
      out.push({ type: "muted", value: read.muted });
    }

    // ADR 0018 D4
    this.self = read.self ?? this.self;
    const self = this.self;
    const speaking = new Set(self === null ? [] : read.speakers.filter((s) => s.id !== self).map((s) => s.name));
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

  /** Closes the call: a stop for each open turn, then left. */
  end(now) {
    const out = [];
    for (const [name, turn] of this.talking) out.push({ type: "stopped", name, end: turn.quietSince ?? now });
    out.push({ type: "left" });
    this.code = null;
    this.self = null;
    this.roster = null;
    this.muted = null;
    this.talking.clear();
    return out;
  }
}
