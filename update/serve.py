#!/usr/bin/env python3
"""Serve a signed insfix manifest.

    python3 update/serve.py       dev server, TCP 8767, UDP 8766

The client asks this server on every boot. No gate file is required.
The manifest signature is manifest.json.insig. A missing signature is
not an install.
"""

import json
import re
import socket
from pathlib import Path
from urllib.parse import urlsplit
import sys
import threading
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

import common

DEV_ROOT = common.UPDATE / "dev"


def asset_path(root, name):
    # Resolve the active generation once per request. Previous versioned
    # payloads remain available to clients that already fetched a manifest.
    if re.fullmatch(r"[0-9]+\.zip", name):
        return root.parent / "generations" / "patches" / name
    channel = re.fullmatch(r"g[0-9]{1,10}-manifest\.json(?:\.insig)?", name)
    if channel or name in ("InsFix.exe", "THIRD_PARTY_NOTICES.txt", "manifest.json", "news.json",
                           "manifest.json.insig", "news.json.insig"):
        link = root.parent / "current"
        if link.is_symlink():
            active = link.resolve(strict=True)
            if (active / "InsFix.exe").is_file():
                if name.startswith("g0-") and not (active / name).exists() and not (active / "g0-manifest.json").exists():
                    # Compatibility with dev generations created before channels.
                    if json.loads((active / "manifest.json").read_bytes())["version"] < 47:
                        return active / name[3:]
                return active / name
    return None


class Handler(SimpleHTTPRequestHandler):
    def send_head(self):
        path = asset_path(Path(self.directory), urlsplit(self.path).path.lstrip("/"))
        if path is None or not path.is_file():
            self.send_error(404)
            return None
        self.asset = path
        return super().send_head()

    def translate_path(self, path):
        return str(self.asset)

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
    active = asset_path(root, "manifest.json")
    if not active or not active.is_file():
        raise SystemExit(f"{root}/manifest.json is missing; promote a signed release first")
    offer = json.loads(active.read_bytes())
    if offer["url"] != f"{common.DEV_BASE}/{offer['version']}.zip":
        raise SystemExit("set INSFIX_DEV_HOST to the address used to sign the active manifest")
    httpd = ThreadingHTTPServer((common.DEV_HOST, port), make_handler(root))
    threading.Thread(target=beacon, daemon=True).start()
    print(f"serving {root} at {common.DEV_BASE}/manifest.json", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
