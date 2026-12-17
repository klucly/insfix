#!/usr/bin/env python3
"""Serve a signed insfix manifest.

    python3 update/serve.py       LAN dev server, 0.0.0.0:8767, UDP 8766

The client asks this server on every boot. No gate file is required.
The manifest signature is manifest.json.insig. A missing signature is
not an install.
"""

import socket
import sys
import threading
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

import common

DEV_ROOT = common.UPDATE / "dev"


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def make_handler(root):
    directory = str(root)

    def handler(*args, **kwargs):
        return Handler(*args, directory=directory, **kwargs)

    return handler


def beacon():
    message = b"INSFIX " + common.DEV_BASE.encode("ascii")
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind(("0.0.0.0", common.DEV_UDP))
    while True:
        data, addr = sock.recvfrom(128)
        if data.startswith(b"INSFIX?"):
            sock.sendto(message, addr)


def main():
    if len(sys.argv) > 2 or (len(sys.argv) == 2 and sys.argv[1] != "dev"):
        raise SystemExit("usage: python3 update/serve.py")
    root = DEV_ROOT
    port = 8767
    if not (root / "manifest.json").exists():
        raise SystemExit(f"{root}/manifest.json is missing; run update/publish.py dev")
    threading.Thread(target=beacon, daemon=True).start()
    httpd = ThreadingHTTPServer(("0.0.0.0", port), make_handler(root))
    print(f"serving {root} at http://0.0.0.0:{port}/manifest.json", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
