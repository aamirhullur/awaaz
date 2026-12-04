import { execFile } from "node:child_process";
import { existsSync, mkdtempSync, readdirSync, rmSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";

const run = promisify(execFile);

/** Why the browser tests cannot run here, or null when agent-browser is on the PATH. */
export async function missing() {
  try {
    await run("agent-browser", ["--version"]);
    return null;
  } catch {
    return "agent-browser is not installed (npm i -g agent-browser && agent-browser install)";
  }
}

/** A throwaway headless browser with its own profile that can reach only this machine, optionally with meet.google.com mapped to a local port. */
export function browser(name, { meetPort = null } = {}) {
  const session = `meet-emulator-${name}-${process.pid}`;
  const profile = mkdtempSync(join(tmpdir(), "meet-emulator-profile-"));
  // ADR 0013 D331
  const rules = [...(meetPort ? [`MAP meet.google.com:443 127.0.0.1:${meetPort}`] : []), "MAP * ~NOTFOUND", "EXCLUDE 127.0.0.1"].join(", ");
  let launched = false;
  const ab = async (...args) => (await run("agent-browser", ["--session", session, ...args], { timeout: 60_000 })).stdout;

  return {
    profile,
    async open(url) {
      if (launched) return ab("open", url);
      launched = true;
      return ab("--profile", profile, ...(meetPort ? ["--ignore-https-errors"] : []), "--args", `--headless=new\n--no-proxy-server\n--host-resolver-rules=${rules}`, "open", url);
    },
    async evaluate(expression) {
      const script = Buffer.from(`Promise.resolve(${expression}).then((value) => JSON.stringify(value))`).toString("base64");
      const reply = JSON.parse(await ab("--json", "eval", "-b", script));
      if (!reply.success) throw new Error(reply.error);
      return JSON.parse(reply.data.result);
    },
    async waitFor(expression) {
      await ab("wait", "--fn", expression);
    },
    async click(selector) {
      await ab("click", selector);
    },
    async press(button) {
      await ab("find", "role", "button", "click", "--name", button);
    },
    async processes() {
      const { stdout } = await run("ps", ["-axo", "pid=,command="]);
      return stdout.split("\n").filter((line) => line.includes(`--user-data-dir=${profile}`) && !line.includes("--type="));
    },
    async close() {
      await ab("close").catch(() => {});
      await run("pkill", ["-f", `--user-data-dir=${profile}`]).catch(() => {});
      rmSync(profile, { recursive: true, force: true });
      const state = join(homedir(), ".agent-browser");
      if (!existsSync(state)) return;
      for (const file of readdirSync(state).filter((entry) => entry.startsWith(`${session}.`))) rmSync(join(state, file), { force: true });
    },
  };
}
