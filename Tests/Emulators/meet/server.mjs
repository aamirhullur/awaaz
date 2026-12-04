import { createServer as createHttpServer } from "node:http";
import { createServer as createHttpsServer } from "node:https";
import { readFileSync } from "node:fs";
import { performance } from "node:perf_hooks";
import { loadScenario, nextChange, parseTime, refusal, stateAt, ScenarioError } from "./scenario.mjs";

const PAGE = new URL("./page/", import.meta.url);
const CONTROL = "/__emulator";
const ACTS = ["join", "leave", "mute", "unmute"];

class Clock {
  constructor() {
    this.base = 0;
    this.startedAt = null;
  }

  get playing() {
    return this.startedAt !== null;
  }

  now() {
    return this.playing ? Math.floor(this.base + performance.now() - this.startedAt) : this.base;
  }

  play() {
    if (!this.playing) this.startedAt = performance.now();
  }

  pause() {
    this.base = this.now();
    this.startedAt = null;
  }

  set(time) {
    this.base = time;
    if (this.playing) this.startedAt = performance.now();
  }
}

function pem(value) {
  return value.includes("-----BEGIN") ? value : readFileSync(value);
}

function json(response, status, body) {
  response.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" });
  response.end(`${JSON.stringify(body, null, 2)}\n`);
}

function escapeHtml(value) {
  return value.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
}

/** Starts a fake Meet call on 127.0.0.1 and returns its address and the controls for its clock. */
export async function start({ scenario, port = 0, host = "127.0.0.1", clock = "manual", tls = null } = {}) {
  const call = typeof scenario === "string" || !Array.isArray(scenario?.events) ? loadScenario(scenario) : scenario;
  if (clock !== "manual" && clock !== "real") throw new Error(`clock: "${clock}" is not manual or real`);
  const time = new Clock();
  const clients = new Set();
  let actions = [];
  let timer = null;

  const snapshot = () => ({ ...stateAt(call, time.now(), actions), clock: { mode: clock, playing: time.playing } });

  const publish = () => {
    const message = `data: ${JSON.stringify(snapshot())}\n\n`;
    for (const client of clients) client.write(message);
  };

  // ADR 0013 D328
  const schedule = () => {
    clearTimeout(timer);
    timer = null;
    if (!time.playing) return;
    const now = time.now();
    const next = nextChange(call, now, actions);
    if (next === null) return;
    timer = setTimeout(() => {
      if (time.now() >= next) publish();
      schedule();
    }, next - now);
  };

  const moved = () => {
    publish();
    schedule();
    return snapshot();
  };

  const controls = {
    scenario: call,
    now: () => time.now(),
    state: snapshot,
    advance(ms) {
      time.set(time.now() + ms);
      return moved();
    },
    jump(to) {
      time.set(to);
      return moved();
    },
    play() {
      time.play();
      return moved();
    },
    pause() {
      time.pause();
      return moved();
    },
    reset() {
      actions = [];
      time.set(0);
      return moved();
    },
    act(kind) {
      if (!ACTS.includes(kind)) throw new Error(`"${kind}" is not one of ${ACTS.join(", ")}`);
      const now = time.now();
      const problem = refusal(call, now, actions, kind);
      if (problem) return { refused: problem };
      actions = [...actions, { at: now, kind, who: "self" }];
      return moved();
    },
  };

  const page = (response) => {
    const boot = JSON.stringify({ page: call.page, state: snapshot() }).replaceAll("<", "\\u003c");
    response.writeHead(200, { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" });
    response.end(`<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Meet - ${escapeHtml(call.code)}</title>
<link rel="stylesheet" href="${CONTROL}/page.css">
</head>
<body>
<script>self.__meetBoot = ${boot};</script>
<script src="${CONTROL}/page.js"></script>
</body>
</html>
`);
  };

  const landing = (response) => {
    response.writeHead(200, { "content-type": "text/html; charset=utf-8" });
    response.end(`<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>Meet</title><link rel="stylesheet" href="${CONTROL}/page.css"></head>
<body><div role="main" class="home"><h1>Meet emulator</h1><p><a href="/${call.code}">${escapeHtml(call.title)} (${call.code})</a></p></div></body>
</html>
`);
  };

  const events = (request, response) => {
    response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store", connection: "keep-alive" });
    response.write(`data: ${JSON.stringify(snapshot())}\n\n`);
    clients.add(response);
    request.on("close", () => clients.delete(response));
  };

  const control = (request, response, url) => {
    const route = url.pathname.slice(CONTROL.length);
    const read = { "/state": snapshot, "/scenario": () => call };
    const write = {
      "/clock": () => {
        const query = url.searchParams;
        if (query.has("to")) return controls.jump(parseTimeQuery(query.get("to")));
        if (query.has("advance")) return controls.advance(parseTimeQuery(query.get("advance")));
        if (query.has("play")) return controls.play();
        if (query.has("pause")) return controls.pause();
        throw new ScenarioError("clock: pass to=<time>, advance=<time>, play or pause");
      },
      "/reset": () => controls.reset(),
      "/act": () => {
        const kind = url.searchParams.get("do");
        if (!ACTS.includes(kind)) throw new ScenarioError(`act: do=${ACTS.join("|")}`);
        const result = controls.act(kind);
        if (result.refused) {
          json(response, 409, { error: result.refused });
          return null;
        }
        return result;
      },
    };
    if (route === "/page.js" || route === "/page.css") {
      if (request.method !== "GET") return json(response, 405, { error: "GET only" });
      const type = route.endsWith(".js") ? "text/javascript" : "text/css";
      response.writeHead(200, { "content-type": `${type}; charset=utf-8`, "cache-control": "no-store" });
      return response.end(readFileSync(new URL(route.slice(1), PAGE)));
    }
    if (route === "/events") return request.method === "GET" ? events(request, response) : json(response, 405, { error: "GET only" });
    if (read[route]) return request.method === "GET" ? json(response, 200, read[route]()) : json(response, 405, { error: "GET only" });
    if (write[route]) {
      if (request.method !== "POST") return json(response, 405, { error: "POST only" });
      try {
        const result = write[route]();
        if (result) json(response, 200, result);
      } catch (error) {
        if (!(error instanceof ScenarioError)) throw error;
        json(response, 400, { error: error.message });
      }
      return;
    }
    json(response, 404, { error: `no ${url.pathname}` });
  };

  const handler = (request, response) => {
    const url = new URL(request.url, "http://emulator");
    if (url.pathname.startsWith(`${CONTROL}/`)) return control(request, response, url);
    if (request.method !== "GET") return json(response, 405, { error: "GET only" });
    if (url.pathname === `/${call.code}`) return page(response);
    if (url.pathname === "/") return landing(response);
    if (url.pathname === "/favicon.ico") return response.writeHead(204).end();
    response.writeHead(404, { "content-type": "text/plain; charset=utf-8" }).end(`No meeting at ${url.pathname}\n`);
  };

  const server = tls ? createHttpsServer({ key: pem(tls.key), cert: pem(tls.cert) }, handler) : createHttpServer(handler);
  await new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(port, host, resolve);
  });
  const address = server.address();
  const url = `${tls ? "https" : "http"}://${host}:${address.port}`;
  if (clock === "real") time.play();
  schedule();

  return {
    ...controls,
    url,
    port: address.port,
    callUrl: `${url}/${call.code}`,
    async stop() {
      clearTimeout(timer);
      for (const client of clients) client.end();
      clients.clear();
      server.closeAllConnections();
      await new Promise((resolve) => server.close(resolve));
    },
  };
}

function parseTimeQuery(value) {
  return parseTime(/^\d+$/.test(value) ? Number(value) : value, "time");
}
