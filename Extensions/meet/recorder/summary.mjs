import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

function tiles(list) {
  const drawn = list.filter((tile) => tile.drawn === "drawn").length;
  const selves = list.filter((tile) => tile.self).map((tile) => `${tile.p}=${tile.self.empty ? "(empty)" : tile.self.alias}${tile.self.empty || tile.self.first ? "" : " (not the first)"}`);
  return `tiles ${drawn}/${list.length} drawn${selves.length ? `, self ${selves.join(" ")}` : ""}`;
}

function timing(sum, ms) {
  if (!ms) return;
  sum.max = Math.max(sum.max, ms.max);
  sum.total = Math.round((sum.total + ms.total) * 10) / 10;
}

/** A recorder log as lines a person can read: each page state, port and message in order, then the observer batches in sum. */
export function summary(text) {
  const entries = text.split("\n").filter(Boolean).map((line) => JSON.parse(line));
  const start = entries[0]?.t ?? 0;
  const lines = [];
  const batches = { count: 0, entries: 0, changes: {}, phaseMs: { max: 0, total: 0 }, pageMs: { max: 0, total: 0 }, changesMs: { max: 0, total: 0 } };
  for (const entry of entries) {
    const at = `+${String(entry.t - start).padStart(6)} ms`;
    if (entry.kind === "batches") {
      batches.count += entry.batches;
      batches.entries += 1;
      for (const [key, n] of Object.entries(entry.changes ?? {})) batches.changes[key] = (batches.changes[key] ?? 0) + n;
      for (const key of ["phaseMs", "pageMs", "changesMs"]) timing(batches[key], entry[key]);
    } else if (entry.kind === "navigate") {
      lines.push(`${at} navigate`);
    } else if (entry.kind === "page") {
      const screen = entry.screen ? ` on "${entry.screen.words}" (${entry.screen.tag}${entry.screen.role ? ` role=${entry.screen.role}` : ""})` : "";
      const near = entry.near?.length ? `, near ${JSON.stringify(entry.near)}` : "";
      const mic = entry.mic ? `, mic muted=${entry.mic.muted}` : "";
      lines.push(`${at} ${entry.code ?? "away"} ${entry.phase}${screen}${entry.tiles ? `, ${tiles(entry.tiles)}` : ""}${mic}${near}`);
    } else if (entry.kind === "sent") {
      lines.push(`${at}   sent ${JSON.stringify(entry.message)}`);
    } else if (entry.kind === "port" || entry.kind === "aliases") {
      lines.push(`${at}   ${entry.kind} ${entry.event}`);
    } else {
      lines.push(`${at} ${entry.kind}`);
    }
  }
  const ms = (key) => `${key.replace("Ms", "")} max ${batches[key].max} ms, total ${batches[key].total} ms`;
  lines.push(`${batches.count} observer batches in ${batches.entries} entries; ${ms("phaseMs")}; ${ms("pageMs")}; ${ms("changesMs")}; changes ${JSON.stringify(batches.changes)}`);
  return lines.join("\n");
}

if (process.argv[1] === fileURLToPath(import.meta.url)) console.log(summary(readFileSync(process.argv[2], "utf8")));
