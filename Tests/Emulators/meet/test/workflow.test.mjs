import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const workflows = new URL("../../../../.github/workflows/", import.meta.url);
const watched = ["Tests/Emulators/**", "script/emulate-meet.sh", ".github/workflows/emulators.yml"];

test("the emulator's CI lives in its own workflow and leaves the main CI as it is", () => {
  const main = readFileSync(new URL("ci.yml", workflows), "utf8");
  assert.doesNotMatch(main, /Emulators|emulate-meet|emulators\.yml/);
  const own = readFileSync(new URL("emulators.yml", workflows), "utf8");
  const filters = [...own.matchAll(/^ {4}paths: \[(.*)\]$/gm)].map((match) => JSON.parse(`[${match[1]}]`));
  assert.deepEqual(filters, [watched, watched], "push and pull_request watch the emulator's paths");
});
