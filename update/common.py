"""Manifest bytes and the FIDO assertion the client verifies.

Ordinary builds use the checked-in public header. Only maintainers need
local enrollment records for official release preparation and signing.
The client asks the dev server, then the GitHub release.
Plain HTTP is only for the dev server.
"""

import base64
import hashlib
import json
import os
import re
from ipaddress import IPv4Address
from datetime import date
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

ROOT = Path(__file__).resolve().parents[1]
UPDATE = Path(__file__).resolve().parent
KEYS = UPDATE / "keys"
VERSION_FILE = UPDATE / "VERSION"

# Use the same address when preparing and serving a LAN release.
DEV_HOST = str(IPv4Address(os.environ.get("INSFIX_DEV_HOST", "127.0.0.1")))
DEV_BASE = f"http://{DEV_HOST}:8767"
DEV_UDP = 8766
GITHUB_REPO = "klucly/insfix"
GITHUB_RELEASES = f"https://github.com/{GITHUB_REPO}/releases"
GITHUB_RELEASE_BASE = GITHUB_RELEASES + "/latest/download"
PRERELEASE_BRANCH = "insfix-prerelease"
NEWS_BRANCH = "insfix-news"
GITHUB_NEWS_BASE = f"https://raw.githubusercontent.com/{GITHUB_REPO}/refs/heads/{NEWS_BRANCH}"
GITHUB_NEWS = GITHUB_NEWS_BASE + "/news.json"
GITHUB_NEWS_SIG = GITHUB_NEWS + ".insig"
# Relying party hashed into authenticator data. No trailing newline.
RP_ID = "update.insfix.dev"
# Fixed origin inside the clientDataJSON. The key never sees this string.
# It signs SHA-256 of the JSON. The client rebuilds these exact bytes.
CD_PRE = '{"type":"webauthn.get","challenge":"'
CD_SUF = '","origin":"https://update.insfix.dev"}'
CRED_LEN = 48
AUTH_LEN = 37
ASSERT_MAGIC = b"IFA1"
NEWS_FILE = UPDATE / "news.json"


def github_tag(version):
    return f"v{version}"


def github_zip_url(version):
    # A client may not fetch the archive until long after it saw the offer.
    return f"{GITHUB_RELEASES}/download/{github_tag(version)}/{version}.zip"


def channel_manifest(channel):
    return f"g{channel}-manifest.json"


def key_history():
    """Public receipt verifiers, each ending before the indicated build."""
    text = (ROOT / "patch/upd_embed.h").read_text(encoding="ascii")
    history = []
    for line in text.splitlines():
        if line.startswith("// UPD_BEFORE "):
            fields = line.split()
            if len(fields) != 5 or not all(re.fullmatch("[0-9a-f]{160}", x) for x in fields[3:]):
                raise SystemExit("invalid receipt key history")
            history.append((int(fields[2]), [(bytes.fromhex(x[:64]), bytes.fromhex(x[64:]))
                                             for x in fields[3:]]))
    validate_history(history, public_keys(), read_version()[0])
    if f"#define UPD_CHANNEL {channel(history)}" not in text.splitlines():
        raise SystemExit("update channel differs from receipt history")
    return history


def channel(history):
    return history[-1][0] if history else 0


def validate_history(history, keys, version):
    previous = 0
    retired = set()
    for i, (end, old) in enumerate(history):
        if not previous < end <= version <= 0xffffffff:
            raise SystemExit("transition versions must increase through the current build")
        new = history[i + 1][1] if i + 1 < len(history) else keys
        if (len(old) != 2 or len(set(pk for pk, _ in old)) != 2
                or len(set(cred for _, cred in old)) != 2 or not set(old).intersection(new)):
            raise SystemExit("a transition requires an overlapping trusted credential")
        retired.update(set(old) - set(new))
        if any(pk == prior_pk or cred == prior_id for pk, cred in new for prior_pk, prior_id in retired):
            raise SystemExit("refusing to reuse a retired key or credential ID")
        previous = end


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


def canonical_manifest(version, label, size, sha_hex, url, *, generation=None):
    if not manifest_url_ok(url):
        raise SystemExit("manifest zip URL is not one the client will fetch")
    text = (
        '{"version":%d,"label":"%s","size":%d,"sha256":"%s","url":"%s"}\n'
        % (version, label, size, sha_hex, url)
    )
    if generation is not None:
        if url != github_zip_url(version) or not 0 <= generation < version:
            raise SystemExit("invalid prerelease source or generation")
        text = text[:-2] + ',"track":"prerelease","generation":%d}\n' % generation
    return text.encode("ascii")


def public_keys():
    """The checked-in header is also the Windows helper's build input."""
    text = (ROOT / "patch/upd_embed.h").read_text(encoding="ascii")

    def array(name, width):
        pattern = rf"^static const unsigned char {name}\[{2*width}\] = \{{ ([^}}]+) \}};$"
        matches = re.findall(pattern, text, flags=re.MULTILINE)
        if len(matches) != 1 or not re.fullmatch(r"0x[0-9a-f]{2}(, 0x[0-9a-f]{2})*", matches[0]):
            raise SystemExit(f"invalid public array {name} in patch/upd_embed.h")
        data = bytes(int(item, 16) for item in matches[0].split(", "))
        if len(data) != 2 * width or data[:width] == data[width:]:
            raise SystemExit(f"expected two distinct entries in {name}")
        return data[:width], data[width:]

    return list(zip(array("UPD_PKS", 32), array("UPD_IDS", CRED_LEN)))


def enrollment_keys():
    """Public halves of the two enrolled credentials. No private key is read."""
    found = []
    for name, raw_name in (("fido-a", "key-a.raw"), ("fido-b", "key-b.raw")):
        folder = KEYS / name
        if not all((folder / f).is_file() for f in (raw_name, "cred-id.b64", "rp-id")):
            raise SystemExit(f"missing {name} enrollment for official release signing")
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


def load_fido_keys():
    keys = enrollment_keys()
    if keys != public_keys():
        raise SystemExit("enrollment differs from the public keys in patch/upd_embed.h")
    return keys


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
    return (json.dumps({"posts": clean}, ensure_ascii=True, separators=(",", ":")) + "\n").encode("ascii")


def news_header(body):
    """Legacy feeds use a direct assertion. Larger feeds authenticate their
    byte count before the 32-bit client allocates space for the response."""
    if len(body) <= 32 * 1024:
        return b""
    if len(body) > (2**31 - 1 - 80) // 2:
        raise SystemExit("news cannot fit the 32-bit client's escaped output buffer")
    return b"IFN1" + len(body).to_bytes(4, "little") + hashlib.sha256(body).hexdigest().encode("ascii") + b"\n"


def load_news():
    if not NEWS_FILE.exists():
        return []
    data = json.loads(NEWS_FILE.read_text(encoding="utf-8"))
    posts = data.get("posts") if isinstance(data, dict) else None
    if not isinstance(posts, list):
        raise SystemExit("news.json has no posts list")
    canonical_news(posts)
    return posts


def news_with_changes(label, changes):
    post = {"date": date.today().isoformat(), "label": label, "text": changes}
    return canonical_news([post] + load_news())
