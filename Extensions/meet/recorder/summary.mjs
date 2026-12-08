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

function count(node) {
  return node.text !== undefined ? 0 : 1 + (node.kids ?? []).reduce((sum, kid) => sum + count(kid), 0);
}

function element(node) {
  const attrs = Object.entries(node.attrs ?? {}).map(([key, value]) => `${key}=${value}`);
  const extra = [node.drawn, node.display && node.display !== "block" ? `display=${node.display}` : null, node.more ? `+${node.more} more` : null].filter(Boolean);
  return `${node.tag ?? "?"}${(node.cls ?? []).map((token) => `.${token}`).join("")}${attrs.length ? ` [${attrs.join(" ")}]` : ""}${extra.length ? ` ${extra.join(" ")}` : ""}`;
}

function tree(node, depth, lines) {
  const pad = " ".repeat(depth * 2);
  if (node.text !== undefined) {
    lines.push(`${pad}${JSON.stringify(node.text)}`);
    return;
  }
  lines.push(`${pad}${element(node)}`);
  for (const kid of node.kids ?? []) tree(kid, depth + 1, lines);
}

function rootName(root) {
  return root.why === "tile" ? `tile ${root.p}` : root.why === "text" ? `text "${root.words}"` : root.why;
}

/** A recorder log as lines a person can read: each page state, port and message in order, then the markup snapshots and observer batches in sum. With markup, each snapshot's trees too. */
export function summary(text, { markup = false } = {}) {
  const entries = text.split("\n").filter(Boolean).map((line) => JSON.parse(line));
  const start = entries[0]?.t ?? 0;
  const lines = [];
  const batches = { count: 0, entries: 0, changes: {}, phaseMs: { max: 0, total: 0 }, pageMs: { max: 0, total: 0 }, changesMs: { max: 0, total: 0 } };
  const snapshots = { count: 0, nodes: 0, ms: 0 };
  for (const entry of entries) {
    const at = `+${String(entry.t - start).padStart(6)} ms`;
    if (entry.kind === "markup") {
      const nodes = (entry.roots ?? []).reduce((sum, root) => sum + count(root.tree ?? {}), 0);
      snapshots.count += 1;
      snapshots.nodes += nodes;
      snapshots.ms = Math.max(snapshots.ms, entry.ms ?? 0);
      if (!markup) continue;
      lines.push(`${at}   markup ${entry.reason}: ${(entry.roots ?? []).map(rootName).join(", ")}; ${nodes} nodes, ${entry.ms} ms`);
      for (const root of entry.roots ?? []) {
        lines.push(`  ${rootName(root)} in ${(root.path ?? []).map(element).join(" < ")}`);
        if (root.tree) tree(root.tree, 2, lines);
      }
    } else if (entry.kind === "aliases" && entry.event === "same") {
      lines.push(`${at}   aliases same ${entry.name} = ${entry.text}`);
    } else if (entry.kind === "batches") {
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
  if (snapshots.count > 0) lines.push(`${snapshots.count} markup snapshots, ${snapshots.nodes} elements, max ${snapshots.ms} ms${markup ? "" : "; --markup prints them"}`);
  lines.push(`${batches.count} observer batches in ${batches.entries} entries; ${ms("phaseMs")}; ${ms("pageMs")}; ${ms("changesMs")}; changes ${JSON.stringify(batches.changes)}`);
  return lines.join("\n");
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  if (!process.argv[2]) {
    console.error("Usage: node recorder/summary.mjs <log from RECORD=<file> npm run browser> [--markup]");
    process.exit(1);
  }
  console.log(summary(readFileSync(process.argv[2], "utf8"), { markup: process.argv.includes("--markup") }));
}
