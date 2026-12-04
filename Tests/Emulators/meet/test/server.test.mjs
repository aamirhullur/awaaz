import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { request as httpsRequest } from "node:https";
import { get } from "node:http";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { start } from "../server.mjs";

const standup = new URL("../scenarios/standup.json", import.meta.url).pathname;
const cli = new URL("../../../../script/emulate-meet.sh", import.meta.url).pathname;

async function post(url) {
  const response = await fetch(url, { method: "POST" });
  return { status: response.status, body: await response.json() };
}

function messages(url) {
  const queue = [];
  const waiting = [];
  let request;
  const opened = new Promise((resolve, reject) => {
    request = get(url, (response) => {
      resolve(response);
      let buffer = "";
      response.setEncoding("utf8");
      response.on("data", (chunk) => {
        buffer += chunk;
        let end;
        while ((end = buffer.indexOf("\n\n")) !== -1) {
          const data = JSON.parse(buffer.slice(0, end).replace(/^data: /, ""));
          buffer = buffer.slice(end + 2);
          if (waiting.length) waiting.shift()(data);
          else queue.push(data);
        }
      });
    });
    request.on("error", reject);
  });
  return {
    opened,
    next: () => (queue.length ? Promise.resolve(queue.shift()) : new Promise((resolve) => waiting.push(resolve))),
    close: () => request.destroy(),
  };
}

test("the call page is served at the meeting code with the state it starts in", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  assert.equal(meet.callUrl, `${meet.url}/qrs-tuvw-xyz`);
  assert.match(meet.url, /^http:\/\/127\.0\.0\.1:\d+$/);
  const page = await fetch(meet.callUrl);
  assert.equal(page.status, 200);
  const html = await page.text();
  assert.match(html, /<title>Meet - qrs-tuvw-xyz<\/title>/);
  assert.match(html, /self\.__meetBoot = \{"page":\{"peoplePanel":false,"selfNameOnEveryTile":false\},"state":\{"time":0,/);
  assert.equal((await fetch(`${meet.url}/zzz-zzzz-zzz`)).status, 404);
  assert.equal((await fetch(`${meet.url}/`)).status, 200);
  assert.equal((await fetch(`${meet.url}/favicon.ico`)).status, 204);
  assert.equal((await fetch(`${meet.url}/__emulator/page.js`)).headers.get("content-type"), "text/javascript; charset=utf-8");
  assert.equal((await fetch(`${meet.url}/__emulator/nothing`)).status, 404);
});

test("the clock moves only when told, by HTTP or by the returned controls", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  const state = await (await fetch(`${meet.url}/__emulator/state`)).json();
  assert.deepEqual([state.time, state.phase, state.clock], [0, "lobby", { mode: "manual", playing: false }]);
  assert.deepEqual((await post(`${meet.url}/__emulator/clock?to=4s`)).body.people.map((p) => p.speaking), [true, false, false]);
  assert.equal((await post(`${meet.url}/__emulator/clock?advance=1500`)).body.time, 5500);
  assert.equal((await post(`${meet.url}/__emulator/clock?advance=1m`)).body.phase, "left");
  assert.equal((await post(`${meet.url}/__emulator/clock?to=bad`)).status, 400);
  assert.equal((await post(`${meet.url}/__emulator/clock`)).status, 400);
  assert.equal((await fetch(`${meet.url}/__emulator/clock?to=1s`)).status, 405);
  assert.equal((await post(`${meet.url}/__emulator/state`)).status, 405);
  assert.equal(meet.jump(14_000).people[1].muted, false);
  assert.equal(meet.advance(1000).people[1].speaking, true);
  assert.equal(meet.now(), 15_000);
  const scenario = await (await fetch(`${meet.url}/__emulator/scenario`)).json();
  assert.equal(scenario.speech[0].say, "Yesterday I finished the export screen. Today I start on import.");
});

test("an open page hears every move of the clock as it happens", async (t) => {
  const meet = await start({ scenario: standup });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  const response = await stream.opened;
  assert.equal(response.headers["content-type"], "text/event-stream");
  assert.equal((await stream.next()).time, 0);
  meet.jump(2000);
  const joined = await stream.next();
  assert.deepEqual([joined.time, joined.phase], [2000, "call"]);
  await post(`${meet.url}/__emulator/clock?advance=2s`);
  assert.equal((await stream.next()).people[0].speaking, true);
});

test("the page's buttons act on the call at the current moment, and reset forgets them", async (t) => {
  const meet = await start({ scenario: standup });
  t.after(() => meet.stop());
  meet.jump(5000);
  const muted = await post(`${meet.url}/__emulator/act?do=mute`);
  assert.deepEqual([muted.status, muted.body.self.muted], [200, true]);
  assert.deepEqual(await post(`${meet.url}/__emulator/act?do=mute`), { status: 409, body: { error: "self is already muted" } });
  assert.equal((await post(`${meet.url}/__emulator/act?do=dance`)).status, 400);
  assert.equal((await post(`${meet.url}/__emulator/act?do=leave`)).body.phase, "left");
  const back = await post(`${meet.url}/__emulator/act?do=join`);
  assert.equal(back.body.phase, "call");
  assert.equal(back.body.people.find((person) => person.self).participantId, "spaces/qrstuvwxyz/devices/104");
  assert.equal(meet.jump(4000).self.muted, false);
  assert.equal(meet.jump(5000).self.muted, true);
  const reset = (await post(`${meet.url}/__emulator/reset`)).body;
  assert.deepEqual([reset.time, reset.phase, reset.self.muted], [0, "lobby", false]);
  assert.equal(meet.jump(5000).self.muted, false);
});

test("a real clock plays the timeline by itself", async (t) => {
  const meet = await start({
    clock: "real",
    scenario: {
      meeting: { code: "abc-defg-hij" },
      self: { name: "Sam Example" },
      participants: [{ id: "ana", name: "Ana Example" }],
      timeline: [
        { at: "60ms", join: ["self", "ana"] },
        { from: "120ms", to: "180ms", speak: "ana" },
      ],
    },
  });
  const stream = messages(`${meet.url}/__emulator/events`);
  t.after(async () => {
    stream.close();
    await meet.stop();
  });
  assert.equal((await stream.next()).clock.playing, true);
  meet.reset();
  const seen = [];
  while (seen.length < 4) {
    const state = await stream.next();
    seen.push(`${state.phase} ${state.people.filter((person) => person.speaking).length}`);
    assert.ok(state.time >= [0, 60, 120, 180][seen.length - 1], `${state.time} ms is before its change`);
  }
  assert.deepEqual(seen, ["lobby 0", "call 0", "call 1", "call 0"]);
  meet.pause();
  const paused = meet.now();
  assert.equal(meet.state().time, paused);
});

test("with a key and certificate it serves HTTPS, so a browser can reach it as meet.google.com", async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "meet-emulator-tls-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  try {
    execFileSync("openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-subj", "/CN=meet.google.com", "-addext", "subjectAltName=DNS:meet.google.com", "-keyout", join(dir, "key.pem"), "-out", join(dir, "cert.pem")], { stdio: "ignore" });
  } catch {
    t.skip("openssl is not installed");
    return;
  }
  const meet = await start({ scenario: standup, tls: { key: join(dir, "key.pem"), cert: join(dir, "cert.pem") } });
  t.after(() => meet.stop());
  assert.match(meet.callUrl, /^https:\/\/127\.0\.0\.1:\d+\/qrs-tuvw-xyz$/);
  const status = await new Promise((resolve, reject) => {
    httpsRequest(meet.callUrl, { ca: readFileSync(join(dir, "cert.pem")), servername: "meet.google.com" }, (response) => {
      response.resume();
      resolve(response.statusCode);
    })
      .on("error", reject)
      .end();
  });
  assert.equal(status, 200);
});

test("the CLI serves a scenario until it is stopped, and names a bad file", async () => {
  const child = spawn(cli, ["--scenario", standup, "--port", "0", "--clock", "manual"], { stdio: ["ignore", "pipe", "pipe"] });
  let output = "";
  const url = await new Promise((resolve, reject) => {
    child.stdout.on("data", (chunk) => {
      output += chunk;
      const found = /state +(http:\/\/127\.0\.0\.1:\d+)\/__emulator\/state/.exec(output);
      if (found) resolve(found[1]);
    });
    child.on("exit", (code) => reject(new Error(`exited ${code}: ${output}`)));
  });
  assert.match(output, /Meet emulator: Team standup, 3 people, clock manual/);
  assert.equal((await post(`${url}/__emulator/clock?to=2s`)).body.phase, "call");
  const exited = new Promise((resolve) => child.on("exit", (code, signal) => resolve(code ?? signal)));
  child.kill("SIGTERM");
  assert.equal(await exited, 0);

  const bad = spawn(cli, ["--scenario", new URL("../scenario.mjs", import.meta.url).pathname, "--port", "0"], { stdio: ["ignore", "pipe", "pipe"] });
  let errors = "";
  bad.stderr.on("data", (chunk) => (errors += chunk));
  assert.equal(await new Promise((resolve) => bad.on("exit", resolve)), 1);
  assert.match(errors, /scenario\.mjs: /);
  const usage = spawn(cli, [], { stdio: "ignore" });
  assert.equal(await new Promise((resolve) => usage.on("exit", resolve)), 2);
});
