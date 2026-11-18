"""Temporary test key and the signed manifest format.

TEMPORARY TEST KEY. Replace update/keys before any real release.
The secret key is unencrypted on purpose, and only for this test.
The client bakes PUBLIC_BASE. Plain HTTP is only for the local server.
"""

import base64
import hashlib
import json
import os
from datetime import date
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

ROOT = Path(__file__).resolve().parents[1]
UPDATE = Path(__file__).resolve().parent
KEYS = UPDATE / "keys"
PUBLIC = UPDATE / "public"
VERSION_FILE = UPDATE / "VERSION"

# TEMPORARY. Change this, then rebuild, before any real release.
# Development defaults to the local machine.
PUBLIC_BASE = "http://127.0.0.1:8765"
DEV_BASE = "http://127.0.0.1:8767"
DEV_UDP = 8766
MANIFEST_URL = PUBLIC_BASE + "/manifest.json"
SIG_URL = PUBLIC_BASE + "/manifest.json.minisig"
GITHUB_RELEASE_BASE = "https://github.com/klucly/insfix/releases/latest/download"
GITHUB_MANIFEST = GITHUB_RELEASE_BASE + "/manifest.json"
GITHUB_SIG = GITHUB_RELEASE_BASE + "/manifest.json.minisig"
GITHUB_NEWS = GITHUB_RELEASE_BASE + "/news.json"
GITHUB_NEWS_SIG = GITHUB_RELEASE_BASE + "/news.json.minisig"
GITHUB_REPO = "klucly/insfix"
NEWS_URL = PUBLIC_BASE + "/news.json"
NEWS_SIG = PUBLIC_BASE + "/news.json.minisig"
NEWS_FILE = UPDATE / "news.json"
NEWS_CAP = 32768
UNTRUSTED = "TEMPORARY TEST KEY. Replace before any real release."

KEY_COMMENT = "untrusted comment: " + UNTRUSTED + "\n"


def read_version():
    lines = []
    for line in VERSION_FILE.read_text().splitlines():
        if line.strip():
            lines.append(line)
    if len(lines) != 2:
        raise SystemExit("update/VERSION needs two lines: integer, then label")
    version = int(lines[0], 10)
    if str(version) != lines[0] or version < 1:
        raise SystemExit("update/VERSION line 1 must be a positive integer")
    label = lines[1]
    if not label or any(c in label for c in '"\\') or any(ord(c) < 32 for c in label):
        raise SystemExit("update/VERSION label has a character the client will not quote")
    if len(label) > 48:
        raise SystemExit("update/VERSION label is longer than 48 characters")
    return version, label


def _b64(data):
    return base64.b64encode(data).decode("ascii")


def _key_blob(seed, pk, keynum):
    sig_alg = b"Ed"
    sk = seed + pk
    chk = hashlib.blake2b(sig_alg + keynum + sk, digest_size=32).digest()
    blob = sig_alg + b"\0\0" + b"B2" + bytes(32) + bytes(8) + bytes(8) + keynum + sk + chk
    if len(blob) != 158:
        raise SystemExit(f"secret key blob is {len(blob)} bytes, expected 158")
    return blob


def ensure_keys():
    KEYS.mkdir(parents=True, exist_ok=True)
    sk_path = KEYS / "patch.key"
    pk_path = KEYS / "patch.pub"
    if sk_path.exists() and pk_path.exists():
        return
    if sk_path.exists() or pk_path.exists():
        raise SystemExit("update/keys has only one of patch.key and patch.pub")
    private = Ed25519PrivateKey.generate()
    seed = private.private_bytes_raw()
    pk = private.public_key().public_bytes_raw()
    keynum = os.urandom(8)
    blob = _key_blob(seed, pk, keynum)
    kid = int.from_bytes(keynum, "little")
    sk_path.write_text(KEY_COMMENT + _b64(blob) + "\n")
    os.chmod(sk_path, 0o600)
    pub = b"Ed" + keynum + pk
    pk_path.write_text(
        f"untrusted comment: minisign public key {kid:016X}\n" + _b64(pub) + "\n"
    )


def load_key():
    ensure_keys()
    sk_lines = (KEYS / "patch.key").read_text().splitlines()
    pk_lines = (KEYS / "patch.pub").read_text().splitlines()
    if len(sk_lines) < 2 or not sk_lines[0].startswith("untrusted comment: "):
        raise SystemExit("patch.key is not a minisign secret key")
    blob = base64.b64decode(sk_lines[1])
    if len(blob) != 158 or blob[:2] != b"Ed" or blob[2:4] != b"\0\0" or blob[4:6] != b"B2":
        raise SystemExit("patch.key is not the unencrypted test key this client expects")
    keynum = blob[54:62]
    sk = blob[62:126]
    seed, pk = sk[:32], sk[32:]
    pub = base64.b64decode(pk_lines[1])
    if pub != b"Ed" + keynum + pk:
        raise SystemExit("patch.pub does not match patch.key")
    return seed, keynum, pk


def manifest_url_ok(url):
    """Match the client. Plain http is a local server. https is GitHub only."""
    if "\\" in url or " " in url or '"' in url:
        return False
    if url.startswith("http://"):
        rest = url[len("http://"):]
        return bool(rest) and not rest.startswith("/")
    if not url.startswith("https://"):
        return False
    rest = url[len("https://"):]
    slash = rest.find("/")
    if slash <= 0:
        return False
    hostport = rest[:slash]
    if "@" in hostport:
        return False
    host = hostport.split(":", 1)[0].lower()
    return host == "github.com" or host.endswith(".githubusercontent.com")


def canonical_manifest(version, label, size, sha_hex, url):
    if not manifest_url_ok(url):
        raise SystemExit("manifest zip URL is not one the client will fetch")
    text = (
        '{"version":%d,"label":"%s","size":%d,"sha256":"%s","url":"%s"}\n'
        % (version, label, size, sha_hex, url)
    )
    return text.encode("ascii")


def sign_bytes(message, legacy, trusted):
    """Minisign signature file. legacy=True is alg Ed over the raw bytes.
    legacy=False is alg ED over the BLAKE2b-512 of the bytes."""
    seed, keynum, _pk = load_key()
    key = Ed25519PrivateKey.from_private_bytes(seed)
    if legacy:
        signed = message
        alg = b"Ed"
    else:
        signed = hashlib.blake2b(message, digest_size=64).digest()
        alg = b"ED"
    sig = key.sign(signed)
    if len(sig) != 64:
        raise SystemExit("ed25519 signature is not 64 bytes")
    struct = alg + keynum + sig
    global_msg = sig + trusted.encode("ascii")
    global_sig = key.sign(global_msg)
    body = (
        "untrusted comment: " + UNTRUSTED + "\n"
        + _b64(struct) + "\n"
        + "trusted comment: " + trusted + "\n"
        + _b64(global_sig) + "\n"
    )
    return body.encode("ascii")


def _news_text_ok(text):
    for ch in text:
        o = ord(ch)
        if ch in "\n\t":
            continue
        if o < 32 or o == 127:
            return False
    return True


def canonical_news(posts):
    """One JSON object the client will accept. Newest post first."""
    clean = []
    for post in posts:
        if not isinstance(post, dict):
            raise SystemExit("news post is not an object")
        item = {}
        for key in ("date", "label", "text"):
            value = post.get(key)
            if not isinstance(value, str) or value == "":
                raise SystemExit(f"news post needs a {key}")
            if not _news_text_ok(value):
                raise SystemExit("news post has a control character")
            item[key] = value
        clean.append(item)
    blob = (json.dumps({"posts": clean}, ensure_ascii=True, separators=(",", ":")) + "\n").encode("ascii")
    if len(blob) > NEWS_CAP or not blob.startswith(b'{"posts":'):
        raise SystemExit("news file is too large for the client")
    return blob


def load_news():
    if not NEWS_FILE.exists():
        return []
    data = json.loads(NEWS_FILE.read_text(encoding="ascii"))
    posts = data.get("posts") if isinstance(data, dict) else None
    if not isinstance(posts, list):
        raise SystemExit("news.json has no posts list")
    canonical_news(posts)
    return posts


def news_with_changes(label, changes):
    post = {"date": date.today().isoformat(), "label": label, "text": changes}
    return canonical_news([post] + load_news())
