import { createServer } from "node:https";
import { readFileSync } from "node:fs";

const [, , port, key, cert] = process.argv;
const fixtures = new URL("../fixtures/", import.meta.url);
const pages = { "/abc-defg-hij": "lobby.html", "/call.html": "call.html", "/left.html": "left.html" };

createServer({ key: readFileSync(key), cert: readFileSync(cert) }, (request, response) => {
  const page = pages[new URL(request.url, "https://meet.google.com").pathname];
  if (!page) {
    response.writeHead(404).end();
    return;
  }
  response.writeHead(200, { "content-type": "text/html; charset=utf-8" }).end(readFileSync(new URL(page, fixtures)));
}).listen(Number(port), "127.0.0.1");
