// ADR 0018 D1
const SELECTORS = {
  tile: { checked: "2026-12-04", css: ["[data-participant-id]"] },
  audio: {
    checked: "2026-12-04",
    css: ["[data-audio-level]", ".gjg47c", ".Oaajhc", ".HX2H7", ".wEsLMd", ".OgVli"],
  },
  // ADR 0018 D4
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
  // ADR 0018 D2
  outside: {
    checked: "2026-12-04",
    css: ['[aria-label*="waiting room" i]'],
    text: 'button, [role="button"], h1, h2, [role="heading"]',
    starts: [
      "Ready to join",
      "Join now",
      "Ask to join",
      "Switch here",
      "Asking to be let in",
      "Waiting for the host to let you in",
      "You left the meeting",
      "Rejoin",
      "Return to home screen",
      "Call ended",
      "Meeting ended",
    ],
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

/** Whether Meet draws a participant's tile, the sign the person is in the call. */
function admitted(doc) {
  return tiles(doc).length > 0;
}

/** Whether Meet draws one of its screens outside a call: joining, waiting to be let in, or left. */
function outsideScreen(doc) {
  if (firstMatch(doc, SELECTORS.outside.css)) return true;
  for (const element of doc.querySelectorAll(SELECTORS.outside.text)) {
    const text = (element.textContent ?? "").replace(/\s+/g, " ").trim();
    if (SELECTORS.outside.starts.some((start) => text.startsWith(start))) return true;
  }
  return false;
}

// ADR 0018 D2
/** Where the page is: away from a meeting, on a screen outside its call, in the call, or between screens. */
function pagePhase(doc, code) {
  if (code === null) return "away";
  if (admitted(doc)) return "in";
  return outsideScreen(doc) ? "outside" : "between";
}

function tileLabel(tile) {
  for (const css of SELECTORS.name.css) {
    const name = cleanName(tile.querySelector(css)?.textContent);
    if (name) return name;
  }
  return null;
}

/** The toggle that carries the person's microphone state, or null. */
function micToggle(doc) {
  return firstMatch(doc, SELECTORS.mic.css);
}

function micMuted(doc) {
  const value = micToggle(doc)?.getAttribute("data-is-muted");
  return value === "true" ? true : value === "false" ? false : null;
}

/** Reads the call Meet draws: each participant's label, the self name on its tile itself, whether it speaks; and the mic. */
function readCall(doc) {
  const marker = SELECTORS.selfName.attribute;
  const found = new Map();
  for (const tile of tiles(doc)) {
    const id = tile.getAttribute("data-participant-id");
    if (!id) continue;
    const seen = found.get(id) ?? { label: null, ownName: null, marked: false, speaks: false };
    seen.label ??= tileLabel(tile);
    if (tile.hasAttribute(marker)) {
      seen.marked = true;
      seen.ownName ??= cleanName(tile.getAttribute(marker));
    }
    seen.speaks ||= holds(tile, SELECTORS.speaking.css);
    found.set(id, seen);
  }
  return { people: [...found].map(([id, seen]) => ({ id, ...seen })), muted: micMuted(doc) };
}

/** Turns the page's phases and the reads of its call into the messages for Awaaz: roster, muted, speaking and stopped edges, left. */
class Call {
  constructor(hold = HOLD_MS) {
    this.hold = hold;
    this.page = null;
    this.armed = false;
    this.code = null;
    this.self = null;
    this.roster = null;
    this.muted = null;
    this.talking = new Map();
  }

  /** Whether a call is open. */
  get inCall() {
    return this.code !== null;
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

  // ADR 0018 D11
  /** Moves the page to a phase on a meeting code, null off one. A call opens only on a step into it from a screen outside it on the same code; returns what closes a call that ends. */
  enter(code, phase, now) {
    const out = [];
    if (code !== this.page) {
      out.push(...this.end(now));
      this.page = code;
      this.armed = false;
    }
    if (phase === "outside" || phase === "away") {
      out.push(...this.end(now));
      this.armed = phase === "outside";
    } else if (phase === "in" && this.code === null && this.armed) {
      this.code = code;
      this.armed = false;
    }
    return out;
  }

  /** A read of the open call; its people are null while Meet draws no tile between screens. */
  next(read, now) {
    if (this.code === null) return [];
    const out = [];
    const speaking = new Set();
    if (read.people !== null) {
      // ADR 0018 D4
      const bound = this.identify(read.people);
      const names = new Set();
      if (this.self?.name) names.add(this.self.name);
      for (const person of read.people) {
        if (person.label === null) continue;
        if (this.self !== null && (person.id === this.self.id || person.label === this.self.label)) continue;
        names.add(person.label);
        if (bound && person.speaks) speaking.add(person.label);
      }
      const sorted = [...names].sort();
      const roster = sorted.join("\n");
      if (roster !== this.roster) {
        this.roster = roster;
        out.push({ type: "roster", code: this.code, names: sorted });
      }
    }
    if (this.roster !== null && read.muted !== null && read.muted !== this.muted) {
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

  /** Confirms the person's own tile from the self name on one tile itself, and keeps it; rebinds its id only on the same sign once that tile is gone. Returns whether it is drawn now. */
  identify(people) {
    const marked = people.filter((person) => person.marked);
    const clear = marked.length === 1 ? marked[0] : null;
    const drawn = () => people.some((person) => person.id === this.self.id);
    if (this.self === null) {
      if (clear !== null) this.self = { id: clear.id, name: clear.ownName, label: clear.label };
    } else if (clear !== null && !drawn()) {
      this.self.id = clear.id;
    }
    return this.self !== null && drawn();
  }

  /** Closes the call: a stop for each open turn, then left, when anything was sent. */
  end(now) {
    if (this.code === null) return [];
    const out = [];
    if (this.roster !== null) {
      for (const [name, turn] of this.talking) out.push({ type: "stopped", name, end: turn.quietSince ?? now });
      out.push({ type: "left" });
    }
    this.code = null;
    this.self = null;
    this.roster = null;
    this.muted = null;
    this.talking.clear();
    return out;
  }
}
