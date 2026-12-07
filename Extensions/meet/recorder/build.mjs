import { copyFileSync, cpSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const extension = fileURLToPath(new URL("../extension/", import.meta.url));
const recorder = fileURLToPath(new URL("./", import.meta.url));

/** Writes the recorder build into an empty folder: the extension's own files unchanged, plus the recorder's page script, markup rules and worker. */
export function build(out) {
  mkdirSync(out, { recursive: true });
  if (readdirSync(out).length > 0) throw new Error(`${out} is not empty`);
  cpSync(extension, out, { recursive: true });
  copyFileSync(join(recorder, "page.js"), join(out, "recorder-page.js"));
  copyFileSync(join(recorder, "worker.js"), join(out, "recorder-worker.js"));
  copyFileSync(join(recorder, "markup.js"), join(out, "recorder-markup.js"));
  const manifest = JSON.parse(readFileSync(join(out, "manifest.json"), "utf8"));
  manifest.name = `${manifest.name} (recorder, dev only)`;
  manifest.background.service_worker = "recorder-worker.js";
  manifest.content_scripts[0].js = ["call.js", "recorder-markup.js", "recorder-page.js", "content.js"];
  writeFileSync(join(out, "manifest.json"), `${JSON.stringify(manifest, null, 2)}\n`);
  return out;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  if (!process.argv[2]) {
    console.error("Usage: node recorder/build.mjs <empty folder>");
    process.exit(1);
  }
  console.log(build(process.argv[2]));
}
