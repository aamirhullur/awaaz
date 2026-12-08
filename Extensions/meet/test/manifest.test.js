import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { extensionFiles, source } from "./load.js";

const manifest = JSON.parse(source("manifest.json"));
const helper = readFileSync(new URL("../../../Sources/AwaazCommand/MeetHost.swift", import.meta.url), "utf8");

function extensionId(key) {
  const digest = createHash("sha256").update(Buffer.from(key, "base64")).digest("hex").slice(0, 32);
  return [...digest].map((digit) => String.fromCharCode(97 + parseInt(digit, 16))).join("");
}

test("it asks only for native messaging and runs only on meet.google.com", () => {
  assert.deepEqual(manifest.permissions, ["nativeMessaging"]);
  for (const key of ["host_permissions", "optional_permissions", "optional_host_permissions", "web_accessible_resources", "externally_connectable"]) {
    assert.equal(manifest[key], undefined, key);
  }
  assert.deepEqual(manifest.content_scripts, [
    { matches: ["https://meet.google.com/*"], js: ["call.js", "content.js"], run_at: "document_idle" },
  ]);
});

test("it needs Chrome 121, the first with checkVisibility's visibilityProperty, so a tile hidden by visibility is never counted as drawn", () => {
  assert.equal(manifest.minimum_chrome_version, "121");
});

// ADR 0018 D7
test("the key fixes the extension id the helper admits", () => {
  const id = extensionId(manifest.key);
  assert.equal(id, "blcliebjnpmobfcgbkaaoobiebhcjmoa");
  assert.ok(helper.includes(`static let extensionID = "${id}"`));
});

// ADR 0018 D15
test("the host name is one constant, and the helper's is the same", () => {
  const names = source("background.js").match(/com\.razah\.awaaz[\w.]*/g);
  assert.deepEqual(names, ["com.razah.awaaz.meet"]);
  assert.ok(helper.includes('static let name = "com.razah.awaaz.meet"'));
});

test("every file of the extension is ASCII and is one the manifest loads", () => {
  const loaded = new Set(["manifest.json", manifest.background.service_worker, ...manifest.content_scripts.flatMap((script) => script.js)]);
  assert.deepEqual(extensionFiles().sort(), [...loaded].sort());
  for (const file of loaded) assert.match(source(file), /^[\x09\x0a\x0d\x20-\x7e]*$/, file);
});
