import { appendFileSync } from "node:fs";

const [, , out, origin] = process.argv;
const note = (text) => appendFileSync(out, `# ${text}\n`);

note(`host started for ${origin}`);
let buffer = Buffer.alloc(0);
process.stdin.on("data", (chunk) => {
  buffer = Buffer.concat([buffer, chunk]);
  while (buffer.length >= 4) {
    const size = buffer.readUInt32LE(0);
    if (buffer.length < 4 + size) break;
    const message = buffer.subarray(4, 4 + size).toString("utf8");
    appendFileSync(out, `${message}\n`);
    buffer = buffer.subarray(4 + size);
    if (JSON.parse(message).type === "left") {
      note("left, host exits");
      process.exit(0);
    }
  }
});
process.stdin.on("end", () => note("input ended"));
