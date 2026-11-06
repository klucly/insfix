#!/usr/bin/env python3
"""Serve update/public on 127.0.0.1:8765.

TEMPORARY. This is the local test server. It binds the loopback address
only. The client bakes that URL. Replace the key and the URL before any
real release. Restart this after it exits with:

    python3 update/serve.py
"""

from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path

ROOT = Path(__file__).resolve().parent / "public"
HOST = "127.0.0.1"
PORT = 8765


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main():
    if not (ROOT / "manifest.json").exists():
        raise SystemExit("update/public/manifest.json is missing; run update/publish.py")
    httpd = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"serving {ROOT} at http://{HOST}:{PORT}/manifest.json", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
