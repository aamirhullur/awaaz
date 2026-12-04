import { parseArgs } from "node:util";
import { start } from "./server.mjs";
import { ScenarioError } from "./scenario.mjs";

const usage = `Usage: script/emulate-meet.sh --scenario <file> [--port <n>] [--host <address>] [--clock real|manual] [--tls-key <file> --tls-cert <file>]

Serves a fake Google Meet call page for the scenario on this machine. With --clock real the timeline plays
as it is written; with --clock manual it moves only when asked:
  curl -X POST '<url>/__emulator/clock?advance=2s'   (or to=1m30s, play, pause)
  curl <url>/__emulator/state`;

let options;
try {
  ({ values: options } = parseArgs({
    options: {
      scenario: { type: "string" },
      port: { type: "string", default: "4100" },
      host: { type: "string", default: "127.0.0.1" },
      clock: { type: "string", default: "real" },
      "tls-key": { type: "string" },
      "tls-cert": { type: "string" },
      help: { type: "boolean", short: "h" },
    },
  }));
} catch (error) {
  console.error(`${error.message}\n\n${usage}`);
  process.exit(2);
}
if (options.help) {
  console.log(usage);
  process.exit(0);
}
if (!options.scenario || Boolean(options["tls-key"]) !== Boolean(options["tls-cert"]) || !/^\d+$/.test(options.port)) {
  console.error(usage);
  process.exit(2);
}

try {
  const meet = await start({
    scenario: options.scenario,
    port: Number(options.port),
    host: options.host,
    clock: options.clock,
    tls: options["tls-key"] ? { key: options["tls-key"], cert: options["tls-cert"] } : null,
  });
  const people = meet.scenario.participants.length + 1;
  console.log(`Meet emulator: ${meet.scenario.title}, ${people} people, clock ${options.clock}`);
  console.log(`  call     ${meet.callUrl}`);
  console.log(`  state    ${meet.url}/__emulator/state`);
  console.log(`  clock    POST ${meet.url}/__emulator/clock?advance=1s | to=30s | play | pause`);
  const stop = async () => {
    await meet.stop();
    process.exit(0);
  };
  process.on("SIGINT", stop);
  process.on("SIGTERM", stop);
} catch (error) {
  console.error(error instanceof ScenarioError ? error.message : error);
  process.exit(1);
}
