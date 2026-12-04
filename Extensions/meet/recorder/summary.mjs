import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

function tiles(list) {
  const drawn = list.filter((tile) => tile.drawn === "drawn").length;
  const selves = list.filter((tile) => tile.self !== null).map((tile) => `${tile.p}=${JSON.stringify(tile.self)}`);
  return `tiles ${drawn}/${list.length} drawn${selves.length ? `, self ${selves.join(" ")}` : ""}`;
}

/** A recorder log as lines a person can read: each page state, port and message in order, then the observer batches in sum. */
export function summary(text) {
  const entries = text.split("\n").filter(Boolean).map((line) => JSON.parse(line));
  const start = entries[0]?.t ?? 0;
  const lines = [];
  const batches = { count: 0, maxPhaseMs: 0, changes: {} };
  for (const entry of entries) {
    const at = `+${String(entry.t - start).padStart(6)} ms`;
    if (entry.kind === "batch" || entry.kind === "navigate") {
      batches.count += 1;
      batches.maxPhaseMs = Math.max(batches.maxPhaseMs, entry.phaseMs ?? 0);
      for (const [key, n] of Object.entries(entry.changes ?? {})) batches.changes[key] = (batches.changes[key] ?? 0) + n;
      if (entry.kind === "navigate") lines.push(`${at} navigate`);
    } else if (entry.kind === "page") {
      const screen = entry.screen ? ` on "${entry.screen.words}" (${entry.screen.tag}${entry.screen.role ? ` role=${entry.screen.role}` : ""})` : "";
      const near = entry.near?.length ? `, near ${JSON.stringify(entry.near)}` : "";
      const mic = entry.mic ? `, mic muted=${entry.mic.muted}` : "";
      lines.push(`${at} ${entry.path} ${entry.phase}${screen}${entry.tiles ? `, ${tiles(entry.tiles)}` : ""}${mic}${near}`);
    } else if (entry.kind === "sent") {
      lines.push(`${at}   sent ${JSON.stringify(entry.message)}`);
    } else if (entry.kind === "port") {
      lines.push(`${at}   port ${entry.event}`);
    } else {
      lines.push(`${at} ${entry.kind}`);
    }
  }
  lines.push(`${batches.count} observer batches, slowest phase check ${batches.maxPhaseMs} ms, changes ${JSON.stringify(batches.changes)}`);
  return lines.join("\n");
}

if (process.argv[1] === fileURLToPath(import.meta.url)) console.log(summary(readFileSync(process.argv[2], "utf8")));
