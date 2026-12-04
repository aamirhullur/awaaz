import { appendFileSync } from "node:fs";

const [, , out] = process.argv;
let buffer = Buffer.alloc(0);
process.stdin.on("data", (chunk) => {
  buffer = Buffer.concat([buffer, chunk]);
  while (buffer.length >= 4) {
    const size = buffer.readUInt32LE(0);
    if (buffer.length < 4 + size) break;
    appendFileSync(out, `${buffer.subarray(4, 4 + size).toString("utf8")}\n`);
    buffer = buffer.subarray(4 + size);
  }
});
