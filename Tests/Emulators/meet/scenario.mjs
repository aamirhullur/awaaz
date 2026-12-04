import { readFileSync } from "node:fs";
import { types } from "node:util";

export const SELF = "self";
const MEETING_CODE = /^[a-z]{3}-[a-z]{4}-[a-z]{3}$/;
const DEEPEST = 32;
const PERSON_ID = /^[a-z0-9][a-z0-9_-]*$/;
const INSTANTS = ["join", "leave", "mute", "unmute"];
const UNITS = { ms: 1, s: 1000, m: 60_000, h: 3_600_000 };
const LOADED = new WeakSet();

/** A scenario that cannot be played, with where in the file and why. */
export class ScenarioError extends Error {}

/** Milliseconds from a number of milliseconds, "1.5s", "250ms", "1m30s" or "1:30". */
export function parseTime(value, where) {
  const counted = (ms) => {
    if (!Number.isSafeInteger(ms)) throw new ScenarioError(`${where}: ${JSON.stringify(value)} is too large to count in milliseconds`);
    return ms;
  };
  if (typeof value === "number" && Number.isFinite(value) && value >= 0) return counted(Math.round(value));
  if (typeof value !== "string") throw new ScenarioError(`${where}: a time is a number of milliseconds or a string such as "1.5s"`);
  const text = value.trim();
  const clock = /^(?:(\d+):)?(\d+):(\d{2}(?:\.\d+)?)$/.exec(text);
  if (clock) {
    const [, hours = "0", minutes, seconds] = clock;
    return counted(Math.round(Number(hours) * UNITS.h + Number(minutes) * UNITS.m + Number(seconds) * UNITS.s));
  }
  const parts = [...text.matchAll(/(\d+(?:\.\d+)?)(ms|s|m|h)/g)];
  if (parts.length === 0 || parts.map((part) => part[0]).join("") !== text) {
    throw new ScenarioError(`${where}: "${value}" is not a time such as "1.5s", "250ms", "1m30s" or "1:30"`);
  }
  return counted(Math.round(parts.reduce((total, [, amount, unit]) => total + Number(amount) * UNITS[unit], 0)));
}

function object(value, where) {
  if (value === null || typeof value !== "object" || Array.isArray(value)) throw new ScenarioError(`${where}: expected an object`);
  return value;
}

function only(value, allowed, where) {
  for (const key of Object.keys(value)) {
    if (!allowed.includes(key)) throw new ScenarioError(`${where}: unknown key "${key}" (expected one of ${allowed.join(", ")})`);
  }
}

function text(value, where, fallback) {
  if (value === undefined && fallback !== undefined) return fallback;
  if (typeof value !== "string" || value.trim() === "") throw new ScenarioError(`${where}: expected a non-empty string`);
  return value.trim();
}

function flag(value, where, fallback) {
  if (value === undefined) return fallback;
  if (typeof value !== "boolean") throw new ScenarioError(`${where}: expected true or false`);
  return value;
}

/** Reads a scenario from a JSON file path or an object, checks it, and returns it frozen with every time in milliseconds; a scenario it returned before comes back as it is. */
export function loadScenario(source) {
  if (LOADED.has(source)) return source;
  const label = typeof source === "string" ? source : "scenario";
  let raw = source;
  if (typeof source === "string") {
    try {
      raw = JSON.parse(readFileSync(source, "utf8"));
    } catch (error) {
      throw new ScenarioError(`${label}: ${error.message}`);
    }
  }
  try {
    const scenario = freeze(normalize(plain(raw, "the scenario", [])));
    LOADED.add(scenario);
    return scenario;
  } catch (error) {
    if (error instanceof ScenarioError) error.message = `${label}: ${error.message}`;
    throw error;
  }
}

/** Freezes a value and everything inside it, so whoever holds it can only read it. */
export function freeze(value, seen = new WeakSet()) {
  if (value === null || typeof value !== "object" || seen.has(value)) return value;
  seen.add(value);
  Object.freeze(value);
  for (const inner of Object.values(value)) freeze(inner, seen);
  return value;
}

function plain(value, where, above) {
  if (value === null || typeof value === "string" || typeof value === "boolean" || typeof value === "number") return value;
  if (typeof value !== "object") throw new ScenarioError(`${where}: ${typeof value === "undefined" ? "undefined" : `a ${typeof value}`} is not JSON data`);
  if (types.isProxy(value)) throw new ScenarioError(`${where}: a proxy is not JSON data`);
  if (above.includes(value)) throw new ScenarioError(`${where}: refers back to itself`);
  if (above.length >= DEEPEST) throw new ScenarioError(`${where}: nested deeper than ${DEEPEST} levels, which no scenario needs`);
  const list = Array.isArray(value);
  const prototype = Object.getPrototypeOf(value);
  if (list ? prototype !== Array.prototype : prototype !== Object.prototype && prototype !== null) {
    throw new ScenarioError(`${where}: expected a plain ${list ? "array" : "object"}, as JSON gives`);
  }
  if (Object.getOwnPropertySymbols(value).length > 0) throw new ScenarioError(`${where}: a symbol key is not JSON data`);
  const fields = Object.getOwnPropertyDescriptors(value);
  const copy = list ? [] : {};
  const inside = [...above, value];
  if (list) {
    for (let index = 0; index < fields.length.value; index++) {
      if (!(index in fields)) throw new ScenarioError(`${where}[${index}]: a hole is not JSON data`);
    }
  }
  for (const [key, field] of Object.entries(fields)) {
    if (list && key === "length") continue;
    const at = list ? `${where}[${key}]` : where === "the scenario" ? key : `${where}.${key}`;
    if (list && !/^(0|[1-9]\d*)$/.test(key)) throw new ScenarioError(`${at}: an array with named keys is not JSON data`);
    if (!("value" in field)) throw new ScenarioError(`${at}: a getter or setter is not JSON data`);
    if (!field.enumerable) throw new ScenarioError(`${at}: a hidden property is not JSON data`);
    copy[key] = plain(field.value, at, inside);
  }
  return copy;
}

function normalize(raw) {
  object(raw, "the scenario");
  only(raw, ["meeting", "self", "participants", "timeline", "page"], "the scenario");

  const meeting = object(raw.meeting, "meeting");
  only(meeting, ["code", "title"], "meeting");
  const code = text(meeting.code, "meeting.code");
  if (!MEETING_CODE.test(code)) throw new ScenarioError(`meeting.code: "${code}" is not a Meet code such as abc-defg-hij`);
  const title = text(meeting.title, "meeting.title", "Meeting");

  const rawSelf = object(raw.self, "self");
  only(rawSelf, ["name", "muted", "prejoin", "voice"], "self");
  const self = {
    id: SELF,
    name: text(rawSelf.name, "self.name"),
    muted: flag(rawSelf.muted, "self.muted", false),
    prejoin: flag(rawSelf.prejoin, "self.prejoin", false),
    voice: rawSelf.voice === undefined ? null : text(rawSelf.voice, "self.voice"),
  };

  if (!Array.isArray(raw.participants)) throw new ScenarioError("participants: expected a list");
  const participants = raw.participants.map((entry, index) => {
    const where = `participants[${index}]`;
    object(entry, where);
    only(entry, ["id", "name", "muted", "voice"], where);
    const id = text(entry.id, `${where}.id`);
    if (id === SELF || !PERSON_ID.test(id)) throw new ScenarioError(`${where}.id: "${id}" must be lowercase letters, digits, - or _, and not "self"`);
    return {
      id,
      name: text(entry.name, `${where}.name`),
      muted: flag(entry.muted, `${where}.muted`, false),
      voice: entry.voice === undefined ? null : text(entry.voice, `${where}.voice`),
    };
  });
  const ids = new Set();
  for (const [index, person] of participants.entries()) {
    if (ids.has(person.id)) throw new ScenarioError(`participants[${index}].id: "${person.id}" is used twice`);
    ids.add(person.id);
  }
  const known = (who, where) => {
    if (who !== SELF && !ids.has(who)) throw new ScenarioError(`${where}: no participant has the id "${who}"`);
    return who;
  };

  const page = raw.page === undefined ? {} : object(raw.page, "page");
  only(page, ["peoplePanel", "selfNameOnEveryTile"], "page");

  if (!Array.isArray(raw.timeline)) throw new ScenarioError("timeline: expected a list");
  const events = [];
  const speech = [];
  for (const [index, entry] of raw.timeline.entries()) {
    const where = `timeline[${index}]`;
    object(entry, where);
    const actions = [...INSTANTS, "speak"].filter((action) => action in entry);
    if (actions.length !== 1) throw new ScenarioError(`${where}: needs exactly one of join, leave, mute, unmute, speak`);
    const [action] = actions;
    if (action === "speak") {
      only(entry, ["speak", "from", "to", "say"], where);
      const from = parseTime(entry.from, `${where}.from`);
      const to = parseTime(entry.to, `${where}.to`);
      if (to <= from) throw new ScenarioError(`${where}: "to" must be after "from"`);
      speech.push({
        who: known(text(entry.speak, `${where}.speak`), `${where}.speak`),
        from,
        to,
        say: entry.say === undefined ? null : text(entry.say, `${where}.say`),
        where,
      });
    } else {
      only(entry, [action, "at"], where);
      const list = Array.isArray(entry[action]) ? entry[action] : [entry[action]];
      if (list.length === 0) throw new ScenarioError(`${where}.${action}: names no one`);
      const at = parseTime(entry.at, `${where}.at`);
      for (const who of list) events.push({ at, kind: action, who: known(text(who, `${where}.${action}`), `${where}.${action}`), where });
    }
  }
  events.sort((a, b) => a.at - b.at);
  speech.sort((a, b) => a.from - b.from);

  const scenario = {
    code,
    title,
    self,
    participants,
    page: {
      peoplePanel: flag(page.peoplePanel, "page.peoplePanel", false),
      selfNameOnEveryTile: flag(page.selfNameOnEveryTile, "page.selfNameOnEveryTile", false),
    },
    events,
    speech,
  };
  check(scenario);
  for (const event of events) delete event.where;
  for (const span of speech) delete span.where;
  return scenario;
}

function startWorld(scenario, prejoin) {
  const people = new Map([[SELF, { present: false, muted: scenario.self.muted, device: null, phase: prejoin ? "prejoin" : "lobby" }]]);
  for (const person of scenario.participants) people.set(person.id, { present: false, muted: person.muted, device: null });
  return { people, devices: 0 };
}

// ADR 0013 D339
const MIC = { mute: { by: "either" }, unmute: { by: "either" } };
const SELF_MOVES = {
  prejoin: { ...MIC, ask: { to: "lobby", by: "page" }, join: { to: "call", by: "page" } },
  lobby: { ...MIC, join: { to: "call", by: "timeline" }, leave: { to: "leftWaiting", by: "page" } },
  call: { ...MIC, leave: { to: "left", by: "either" } },
  left: { join: { to: "call", by: "either" } },
  leftWaiting: { join: { to: "lobby", by: "page" } },
};
const SHOWN_AS = { leftWaiting: "left" };
const SELF_REFUSALS = {
  "call join": "self is already in the call",
  "lobby join": "self is waiting to be let in",
  "lobby leave": "self is waiting to be let in; only the page's Leave call can leave here",
  "prejoin join": "self has not asked to join",
  "leftWaiting join": "self left before being let in; only the page's Rejoin asks again",
};

function moveSelf(world, kind, page) {
  const person = world.people.get(SELF);
  const move = SELF_MOVES[person.phase][kind];
  if (!move || (move.by !== "either" && move.by !== (page ? "page" : "timeline"))) {
    const reason = SELF_REFUSALS[`${person.phase} ${kind}`];
    if (reason) return reason;
    return kind === "ask" ? `self cannot ask to join on the ${person.phase} screen` : "self is not in the call";
  }
  if (kind === "mute" || kind === "unmute") {
    const muting = kind === "mute";
    if (person.muted === muting) return `self is already ${muting ? "muted" : "unmuted"}`;
    person.muted = muting;
  }
  if (move.to === "call") {
    person.present = true;
    person.device = ++world.devices;
  } else if (move.to === "left") {
    person.present = false;
    person.device = null;
  }
  if (move.to) person.phase = move.to;
  return null;
}

function apply(world, { kind, who, page = false }) {
  if (who === SELF) return moveSelf(world, kind, page);
  const person = world.people.get(who);
  const name = `"${who}"`;
  if (kind === "join") {
    if (person.present) return `${name} is already in the call`;
    person.present = true;
    person.device = ++world.devices;
  } else {
    if (!person.present) return `${name} is not in the call`;
    if (kind === "leave") {
      person.present = false;
      person.device = null;
    } else {
      const muting = kind === "mute";
      if (person.muted === muting) return `${name} is already ${muting ? "muted" : "unmuted"}`;
      person.muted = muting;
    }
  }
  return null;
}

function merged(scenario, actions) {
  return actions.length === 0 ? scenario.events : [...scenario.events, ...actions].sort((a, b) => a.at - b.at);
}

function worldAt(scenario, time, actions = [], prejoin = scenario.self.prejoin) {
  const world = startWorld(scenario, prejoin);
  for (const event of merged(scenario, actions)) {
    if (event.at > time) break;
    apply(world, event);
  }
  return world;
}

// ADR 0013 D332
function check(scenario) {
  const world = startWorld(scenario, false);
  for (const event of scenario.events) {
    const problem = apply(world, event);
    if (problem) throw new ScenarioError(`${event.where}: at ${event.at} ms ${problem}`);
  }
  const lastEnd = new Map();
  for (const span of scenario.speech) {
    const name = span.who === SELF ? "self" : `"${span.who}"`;
    if ((lastEnd.get(span.who) ?? -1) > span.from) throw new ScenarioError(`${span.where}: ${name} is already speaking at ${span.from} ms`);
    lastEnd.set(span.who, span.to);
    const person = worldAt(scenario, span.from, [], false).people.get(span.who);
    if (!person.present) throw new ScenarioError(`${span.where}: ${name} is not in the call at ${span.from} ms`);
    if (person.muted) throw new ScenarioError(`${span.where}: ${name} is muted at ${span.from} ms`);
    const cut = scenario.events.find((event) => event.who === span.who && event.at > span.from && event.at < span.to && (event.kind === "leave" || event.kind === "mute"));
    if (cut) throw new ScenarioError(`${span.where}: ${name} ${cut.kind === "leave" ? "leaves" : "mutes"} at ${cut.at} ms, while speaking`);
  }
}

function joinButton(scenario, time) {
  const next = scenario.events.find((event) => event.who === SELF && (event.kind === "join" || event.kind === "leave") && event.at > time);
  return next?.kind === "join" ? "Ask to join" : "Join now";
}

/** What a click on the page now (join, leave, mute, unmute by self) does: `{ action }` to record, or `{ refused }` with why it cannot happen. */
export function pageAction(source, time, actions, kind) {
  const scenario = loadScenario(source);
  const world = worldAt(scenario, time, actions);
  const resolved = kind === "join" && world.people.get(SELF).phase === "prejoin" && joinButton(scenario, time) === "Ask to join" ? "ask" : kind;
  const action = { at: time, kind: resolved, who: SELF, page: true };
  const problem = apply(world, action);
  return problem ? { refused: problem } : { action };
}

/** Whether an action taken on the page now (join, leave, mute, unmute by self) can happen, as an error message or null. */
export function refusal(scenario, time, actions, kind) {
  return pageAction(scenario, time, actions, kind).refused ?? null;
}

/** What the call looks like at `time`: the page's screen, the person's mic, and everyone in the call in join order. */
export function stateAt(source, time, actions = []) {
  const scenario = loadScenario(source);
  const world = worldAt(scenario, time, actions);
  const space = `spaces/${scenario.code.replaceAll("-", "")}`;
  const talking = new Map();
  for (const span of scenario.speech) {
    if (span.from <= time && time < span.to) talking.set(span.who, span.say);
  }
  const self = world.people.get(SELF);
  const people = [];
  for (const [id, person] of world.people) {
    if (!person.present) continue;
    const speaking = talking.has(id) && !person.muted;
    people.push({
      id,
      name: id === SELF ? scenario.self.name : scenario.participants.find((p) => p.id === id).name,
      self: id === SELF,
      participantId: `${space}/devices/${100 + person.device}`,
      device: person.device,
      muted: person.muted,
      speaking,
      say: speaking ? talking.get(id) : null,
    });
  }
  people.sort((a, b) => a.device - b.device);
  for (const person of people) delete person.device;
  return {
    time,
    code: scenario.code,
    title: scenario.title,
    phase: SHOWN_AS[self.phase] ?? self.phase,
    ...(self.phase === "prejoin" ? { joinButton: joinButton(scenario, time) } : {}),
    self: { name: scenario.self.name, muted: self.muted },
    people,
  };
}

/** The first moment after `time` at which the call changes, or null when nothing more happens. */
export function nextChange(source, time, actions = []) {
  const scenario = loadScenario(source);
  let next = null;
  const consider = (at) => {
    if (at > time && (next === null || at < next)) next = at;
  };
  for (const event of merged(scenario, actions)) consider(event.at);
  for (const span of scenario.speech) {
    consider(span.from);
    consider(span.to);
  }
  return next;
}
