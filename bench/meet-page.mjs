// Throwaway: what the Meet extension's script costs the page, in headless Chrome on a made-up call.
import { createServer } from "node:http";
import { readFileSync, mkdtempSync } from "node:fs";
import { spawn } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dir = new URL("../Extensions/meet/extension/", import.meta.url);
const chrome = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const file = (name) => readFileSync(new URL(name, dir), "utf8");

// Candidate: audio-level flicker inside a tile waits for the 250 ms read, which checks the phase itself.
const now = "function changed() {\n    if (stopped) return;\n    step();";
const lazy = `function changed(records) {
    if (stopped) return;
    const flicker = call.inCall && Array.isArray(records) && records.every((r) => r.type === "attributes" && (r.attributeName === "class" || r.attributeName === "data-audio-level") && r.target.closest("[data-participant-id]"));
    if (!flicker) step();`;
if (!file("content.js").includes(now)) throw new Error("content.js changed");

const page = (tiles, filler, candidate) => `<!doctype html><meta charset=utf-8><style>.t{display:inline-block;width:120px;height:90px}.a{height:4px}.a.on{height:8px}</style>
<body><div id=root><h1>Ready to join</h1></div>
<div id=filler>${Array.from({ length: filler }, (_, i) => `<div><button aria-label="Item ${i}"><i>icon</i><span>Row ${i}</span></button><p>chat text ${i}</p></div>`).join("")}</div>
<button aria-label="Turn off microphone" data-is-muted="false"></button>
<script>window.chrome = window.chrome || {}; const sent = []; chrome.runtime = { id: "x", connect: () => ({ onDisconnect: { addListener() {} }, postMessage(m) { sent.push(m.type); }, disconnect() {} }) };</script>
<script>${file("call.js")}</script>
<script>
const spent = { phase: [], read: [] };
const keep = (name, into) => { const real = window[name]; window[name] = (...a) => { const t = performance.now(); try { return real(...a); } finally { into.push(performance.now() - t); } }; };
keep("pagePhase", spent.phase); keep("readCall", spent.read);
</script>
<script>${candidate ? file("content.js").replace(now, lazy) : file("content.js")}</script>
<script>
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
  await wait(300);
  document.getElementById("root").innerHTML = Array.from({ length: ${tiles} }, (_, i) => '<div class=t data-participant-id="p' + i + '"' + (i ? '' : ' data-self-name="Sam"') + '><span class=notranslate>Person ' + i + '</span><div class=a data-audio-level="0"></div></div>').join("");
  await wait(600);
  spent.phase.length = 0; spent.read.length = 0;
  const bars = document.querySelectorAll(".a");
  const began = performance.now();
  let frames = 0;
  while (performance.now() - began < 5000) {
    await new Promise(requestAnimationFrame);
    const bar = bars[1]; bar.setAttribute("data-audio-level", String(frames % 9)); bar.classList.toggle("on");
    frames++;
  }
  const wall = performance.now() - began;
  const stat = (list) => { const s = [...list].sort((a, b) => a - b); return { calls: s.length, medianMs: s[s.length >> 1], worstMs: s.at(-1), msPerSecond: s.reduce((a, b) => a + b, 0) / wall * 1000 }; };
  await fetch("/result", { method: "POST", body: JSON.stringify({ candidate: ${candidate}, tiles: ${tiles}, filler: ${filler}, elements: document.querySelectorAll("*").length, frames, sent: [...new Set(sent)], phase: stat(spent.phase), read: stat(spent.read) }) });
})();
</script>`;

for (const [tiles, filler, candidate] of [[16, 100], [49, 100], [49, 1000]].flatMap((size) => [[...size, false], [...size, true]])) {
  await new Promise((resolve) => {
    let child;
    const end = () => {
      clearTimeout(limit);
      child?.kill("SIGKILL");
      server.close(resolve);
      server.closeAllConnections();
    };
    const limit = setTimeout(() => {
      console.log(`BENCH meet page ${tiles}/${filler}: no answer`);
      end();
    }, 40000);
    const server = createServer((request, response) => {
      if (request.url !== "/result") {
        response.setHeader("content-type", "text/html");
        return response.end(page(tiles, filler, candidate));
      }
      let body = "";
      request.on("data", (piece) => (body += piece));
      request.on("end", () => {
        console.log(`BENCH meet page ${body}`);
        response.end();
        end();
      });
    });
    server.listen(0, "127.0.0.1", () => {
      const profile = mkdtempSync(join(tmpdir(), "meet-bench-"));
      const address = `http://127.0.0.1:${server.address().port}/abc-defg-hij`;
      child = spawn(chrome, ["--headless=new", "--no-first-run", "--use-mock-keychain", "--password-store=basic", `--user-data-dir=${profile}`, address], { stdio: "ignore" });
      child.on("error", (error) => console.log(`BENCH meet page: ${error.message}`));
    });
  });
}
process.exit(0);
