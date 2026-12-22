"""Stands in front of the made-up server and answers as if the person had signed in: macOS sends no password over plain http, and a certificate it trusts cannot be added on this Mac."""
import base64
import http.client
import re
import socketserver
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ME = sys.argv[1]
SIGNED_IN = "Basic " + base64.b64encode(f"{ME}:x".encode()).decode()
ADDRESSES = re.compile(rb"(<(\w+:)?calendar-user-address-set>).*?(</(\w+:)?calendar-user-address-set>)", re.S)


class Front(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def body(self):
        if "chunked" not in self.headers.get("Transfer-Encoding", ""):
            return self.rfile.read(int(self.headers.get("Content-Length") or 0))
        parts = []
        while size := int(self.rfile.readline().split(b";")[0], 16):
            parts.append(self.rfile.read(size))
            self.rfile.readline()
        self.rfile.readline()
        return b"".join(parts)

    def pass_on(self):
        sent = self.body()
        dropped = {"authorization", "accept-encoding", "content-length", "transfer-encoding", "connection"}
        headers = {k: v for k, v in self.headers.items() if k.lower() not in dropped}
        headers["Authorization"] = SIGNED_IN
        server = http.client.HTTPConnection("127.0.0.1", 5231)
        server.request(self.command, self.path, sent or None, headers)
        answer = server.getresponse()
        told = answer.read()
        told = ADDRESSES.sub(rb"\1<href>mailto:" + ME.encode() + rb"</href>\3", told)
        print(self.command, self.path, answer.status, self.headers.get("User-Agent"), flush=True)
        self.send_response(answer.status)
        for name, value in answer.getheaders():
            if name.lower() not in {"content-length", "transfer-encoding", "connection", "server", "date"}:
                self.send_header(name, value)
        if answer.status != 204:
            self.send_header("Content-Length", str(len(told)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(told)

    def log_message(self, *_):
        pass


for verb in "GET HEAD PUT POST DELETE OPTIONS PROPFIND PROPPATCH REPORT MKCALENDAR MKCOL MOVE".split():
    setattr(Front, "do_" + verb, Front.pass_on)


class Quiet(ThreadingHTTPServer):
    def server_bind(self):
        # The usual one looks this Mac's name up on the network, and macOS then asks about local networks.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "localhost", 5232


Quiet(("127.0.0.1", 5232), Front).serve_forever()
