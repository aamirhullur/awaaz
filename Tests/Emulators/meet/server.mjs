import { createServer as createHttpServer } from "node:http";
import { createServer as createHttpsServer } from "node:https";
import { readFileSync } from "node:fs";
import { performance } from "node:perf_hooks";
import { freeze, loadScenario, nextChange, parseTime, refusal, stateAt, ScenarioError } from "./scenario.mjs";

const PAGE = new URL("./page/", import.meta.url);
const CONTROL = "/__emulator";
const HOST = "127.0.0.1";
const OPTIONS = ["scenario", "port", "clock", "tls", "timeSource"];
const LONGEST_TIMER = 2 ** 31 - 1;
const ACTS = ["join", "leave", "mute", "unmute"];

class Clock {
  constructor(source) {
    this.source = source;
    this.base = 0;
    this.startedAt = null;
  }

  get playing() {
    return this.startedAt !== null;
  }

  now() {
    return this.playing ? Math.floor(this.base + this.source() - this.startedAt) : this.base;
  }

  play() {
    if (!this.playing) this.startedAt = this.source();
  }

  pause(at = this.now()) {
    this.base = at;
    this.startedAt = null;
  }

  set(time) {
    this.base = time;
    if (this.playing) this.startedAt = this.source();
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
export async function start(options = {}) {
  for (const key of Object.keys(options)) {
    if (!OPTIONS.includes(key)) throw new Error(`unknown option "${key}" (expected one of ${OPTIONS.join(", ")})`);
  }
  const { scenario, port = 0, clock = "manual", tls = null, timeSource = () => performance.now() } = options;
  const call = loadScenario(scenario);
  if (clock !== "manual" && clock !== "real") throw new Error(`clock: "${clock}" is not manual or real`);
  if (!Number.isInteger(port) || port < 0 || port > 65_535) throw new Error(`port: ${port} is not a port number`);
  if (tls !== null && (typeof tls?.key !== "string" || typeof tls?.cert !== "string")) throw new Error("tls: expected { key, cert }, each a file path or PEM text");
  if (typeof timeSource !== "function") throw new Error("timeSource: expected a function that returns milliseconds");
  const time = new Clock(timeSource);
  const clients = new Set();
  let actions = [];
  let timer = null;
  let stopped = false;
  let revision = 0;
  let resets = 0;
  let published = null;

  const send = (state) => {
    const message = `data: ${JSON.stringify(state)}\n\n`;
    for (const client of clients) client.write(message);
  };

  const announce = (at) => {
    revision += 1;
    published = freeze({ ...stateAt(call, at, actions), revision, resets, clock: { mode: clock, playing: time.playing } });
    send(published);
    return published;
  };

  // ADR 0013 D328
  const current = (now = time.now()) => {
    for (let next = nextChange(call, published.time, actions); next !== null && next <= now; next = nextChange(call, next, actions)) announce(next);
    schedule();
    return published;
  };

  const catchUp = () => current();

  const schedule = () => {
    clearTimeout(timer);
    timer = null;
    if (stopped || !time.playing) return;
    const next = nextChange(call, published.time, actions);
    if (next !== null) timer = setTimeout(catchUp, Math.min(LONGEST_TIMER, Math.max(0, next - time.now())));
  };

  const publish = (at) => {
    const state = announce(at);
    schedule();
    return state;
  };

  const setTime = (to, where) => {
    if (!Number.isSafeInteger(to)) throw new ScenarioError(`${where}: ${to} ms is too large to count`);
    time.set(to);
    return publish(to);
  };

  const controls = {
    scenario: call,
    now: () => time.now(),
    state: () => current(),
    advance(by) {
      const step = parseTime(by, "advance");
      const now = time.now();
      current(now);
      return setTime(now + step, "advance");
    },
    jump(to) {
      const target = parseTime(to, "jump");
      current();
      return setTime(target, "jump");
    },
    play() {
      const now = time.now();
      current(now);
      time.play();
      return publish(now);
    },
    pause() {
      const now = time.now();
      current(now);
      time.pause(now);
      return publish(now);
    },
    reset() {
      current();
      actions = [];
      resets += 1;
      time.set(0);
      return publish(0);
    },
    act(kind) {
      if (!ACTS.includes(kind)) throw new Error(`"${kind}" is not one of ${ACTS.join(", ")}`);
      const now = time.now();
      current(now);
      const problem = refusal(call, now, actions, kind);
      if (problem) return { refused: problem };
      actions = [...actions, { at: now, kind, who: "self" }];
      return publish(now);
    },
  };

  const page = (response) => {
    const boot = JSON.stringify({ page: call.page, state: current() }).replaceAll("<", "\\u003c");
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
    const state = current();
    response.writeHead(200, { "content-type": "text/event-stream", "cache-control": "no-store", connection: "keep-alive" });
    response.write(`data: ${JSON.stringify(state)}\n\n`);
    clients.add(response);
    request.on("close", () => clients.delete(response));
  };

  const control = (request, response, url) => {
    const route = url.pathname.slice(CONTROL.length);
    const read = { "/state": () => current(), "/scenario": () => call };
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
    server.listen(port, HOST, resolve);
  });
  const address = server.address();
  const url = `${tls ? "https" : "http"}://${address.address}:${address.port}`;
  if (clock === "real") time.play();
  publish(0);

  return {
    ...controls,
    url,
    port: address.port,
    callUrl: `${url}/${call.code}`,
    async stop() {
      stopped = true;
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
