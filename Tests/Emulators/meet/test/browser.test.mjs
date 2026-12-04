import { test } from "node:test";
import assert from "node:assert/strict";
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { browser } from "./browser.mjs";

const LAUNCH = ["--session", "--profile", "--args", "--ignore-https-errors"];

function launchFlags(args) {
  const flags = {};
  for (let index = 0; index < args.length; index++) {
    if (args[index] === "--ignore-https-errors") flags[args[index]] = true;
    else if (LAUNCH.includes(args[index])) flags[args[index]] = args[++index];
  }
  return flags;
}

test("every agent-browser command carries the session's profile and launch flags, cleanup included", async (t) => {
  const bin = mkdtempSync(join(tmpdir(), "meet-emulator-fake-browser-"));
  const log = join(bin, "calls.jsonl");
  const fake = join(bin, "agent-browser");
  writeFileSync(
    fake,
    `#!/usr/bin/env node
const args = process.argv.slice(2);
require("node:fs").appendFileSync(${JSON.stringify(log)}, JSON.stringify(args) + "\\n");
if (args.includes("eval")) process.stdout.write(JSON.stringify({ success: true, data: { result: "1" } }));
`,
  );
  chmodSync(fake, 0o755);
  const path = process.env.PATH;
  process.env.PATH = `${bin}:${path}`;
  t.after(() => {
    process.env.PATH = path;
    rmSync(bin, { recursive: true, force: true });
  });

  const page = browser("flags", { meetPort: 4443 });
  await page.open("https://meet.google.com/abc-defg-hij");
  await page.open("https://meet.google.com/abc-defg-hij");
  assert.equal(await page.evaluate("1"), 1);
  await page.waitFor("true");
  await page.click("[data-mute-button]");
  await page.press("Leave call");
  await page.close();

  const calls = readFileSync(log, "utf8").trim().split("\n").map((line) => JSON.parse(line));
  assert.equal(calls.length, 7);
  assert.equal(calls.at(-1).at(-1), "close", "the last command is the cleanup");
  const expected = launchFlags(calls[0]);
  assert.equal(expected["--profile"], page.profile);
  assert.equal(expected["--ignore-https-errors"], true);
  assert.match(expected["--args"], /--headless=new\n--no-proxy-server\n--host-resolver-rules=/);
  for (const call of calls) assert.deepEqual(launchFlags(call), expected, call.join(" "));
});
