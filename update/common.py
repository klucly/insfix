"""Manifest bytes and the FIDO assertion the client verifies.

The client trusts the two enrolled FIDO credentials, not patch.key.
patch.key is the old unencrypted minisign seed. sign_bytes still
builds that old file. The client rejects it.
The client asks the dev server, then the GitHub release.
Plain HTTP is only for the dev server.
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
VERSION_FILE = UPDATE / "VERSION"

# This machine on the LAN. DHCP can change it. The beacon and the
# manifest URL both use this string, so a new address needs a new manifest.
DEV_BASE = "http://127.0.0.1:8767"
DEV_UDP = 8766
GITHUB_RELEASE_BASE = "https://github.com/klucly/insfix/releases/latest/download"
GITHUB_MANIFEST = GITHUB_RELEASE_BASE + "/manifest.json"
GITHUB_SIG = GITHUB_RELEASE_BASE + "/manifest.json.insig"
GITHUB_NEWS = GITHUB_RELEASE_BASE + "/news.json"
GITHUB_NEWS_SIG = GITHUB_RELEASE_BASE + "/news.json.insig"
# Relying party hashed into authenticator data. No trailing newline.
RP_ID = "update.insfix.dev"
# Fixed origin inside the clientDataJSON. The key never sees this string.
# It signs SHA-256 of the JSON. The client rebuilds these exact bytes.
CD_PRE = '{"type":"webauthn.get","challenge":"'
CD_SUF = '","origin":"https://update.insfix.dev"}'
CRED_LEN = 48
AUTH_LEN = 37
ASSERT_MAGIC = b"IFA1"
GITHUB_REPO = "klucly/insfix"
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


def load_fido_keys():
    """Public halves of the two enrolled credentials. No private key is read."""
    found = []
    for name, raw_name in (("fido-a", "key-a.raw"), ("fido-b", "key-b.raw")):
        folder = KEYS / name
        pk = (folder / raw_name).read_bytes()
        cred_b64 = "".join((folder / "cred-id.b64").read_text().split())
        pad = (-len(cred_b64)) % 4
        cred = base64.b64decode(cred_b64 + ("=" * pad))
        rp = (folder / "rp-id").read_text().strip()
        if len(pk) != 32 or len(cred) != CRED_LEN:
            raise SystemExit(f"{name} is not a 32-byte key and a {CRED_LEN}-byte credential id")
        if rp != RP_ID:
            raise SystemExit(f"{name} relying party is {rp}, expected {RP_ID}")
        found.append((pk, cred))
    if found[0][0] == found[1][0] or found[0][1] == found[1][1]:
        raise SystemExit("the two update credentials are not distinct")
    return found


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def client_data_json(message):
    """Exact JSON the client rebuilds. challenge is unpadded base64url(SHA-256(message))."""
    challenge = b64url(hashlib.sha256(message).digest())
    if len(challenge) != 43:
        raise SystemExit("SHA-256 challenge did not encode to 43 base64url characters")
    return (CD_PRE + challenge + CD_SUF).encode("ascii")


def make_authdata(counter=1, flags=0x05, rp_hash=None):
    """37-byte authenticatorData: rpIdHash || flags || big-endian counter."""
    if rp_hash is None:
        rp_hash = hashlib.sha256(RP_ID.encode("ascii")).digest()
    if len(rp_hash) != 32:
        raise SystemExit("rpId hash must be 32 bytes")
    if not isinstance(flags, int) or flags < 0 or flags > 255:
        raise SystemExit("authenticator flags do not fit in one byte")
    if not isinstance(counter, int) or counter < 0 or counter > 0xFFFFFFFF:
        raise SystemExit("sign counter does not fit in four bytes")
    return rp_hash + bytes([flags]) + counter.to_bytes(4, "big")


def pack_assertion(cred_id, authdata, sig):
    """IFA1 file. The client requires this length and nothing after it."""
    if len(cred_id) != CRED_LEN or len(authdata) != AUTH_LEN or len(sig) != 64:
        raise SystemExit("assertion field has the wrong length")
    return ASSERT_MAGIC + cred_id + authdata + sig


def sign_assertion_software(message, seed, cred_id, counter=1, flags=0x05, rp_hash=None):
    """Software stand-in for one FIDO assertion.

    The Security Key signs the same bytes: authenticatorData || SHA-256(clientDataJSON).
    A test uses this. A release has to be signed on the stick.
    """
    if len(seed) != 32 or len(cred_id) != CRED_LEN:
        raise SystemExit("software assertion signer has the wrong key length")
    auth = make_authdata(counter=counter, flags=flags, rp_hash=rp_hash)
    payload = auth + hashlib.sha256(client_data_json(message)).digest()
    sig = Ed25519PrivateKey.from_private_bytes(seed).sign(payload)
    if len(sig) != 64:
        raise SystemExit("ed25519 signature is not 64 bytes")
    return pack_assertion(cred_id, auth, sig)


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
