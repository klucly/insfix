#!/usr/bin/env python3
"""Create deterministic, client-compatible release artifacts without serving them."""
import io
import json
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
import hashlib
import re
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common
import embed

sys.path.insert(0, str(common.ROOT))
from patch.release_inputs import BUILD_ASSETS, CLIENT, GENERATED, HOME, MANUAL, RESOURCES, fingerprint


REQUIRED = [b"bin/client.dll", b"html/news_home.html"]
OPTIONAL = [
    b"custom/insfix/resource/ui/gameui/basemodpanel.res",
    b"custom/insfix/resource/ui/gameui/options.res",
    b"custom/insfix/resource/ui/gameui/gamesettings.res",
]


def _check_stored(blob):
    off = 0
    names = []
    while off + 4 <= len(blob):
        sig = struct.unpack_from("<I", blob, off)[0]
        if sig in (0x02014B50, 0x06054B50):
            break
        if sig != 0x04034B50:
            raise SystemExit(f"zip signature {sig:#x} at {off}")
        flag, method = struct.unpack_from("<HH", blob, off + 6)
        comp, un = struct.unpack_from("<II", blob, off + 18)
        nl, el = struct.unpack_from("<HH", blob, off + 26)
        if flag & ~0x800 or method != 0 or comp != un:
            raise SystemExit("zip is not a stored archive the client will accept")
        name = blob[off + 30 : off + 30 + nl]
        names.append(name)
        off += 30 + nl + el + comp
    if names[: len(REQUIRED)] != REQUIRED:
        raise SystemExit(f"zip names are {names!r}")
    extra = names[len(REQUIRED) :]
    if len(extra) != len(set(extra)) or any(name not in OPTIONAL for name in extra):
        raise SystemExit(f"zip names are {names!r}")


def _require_this_build(version, label):
    header = (common.ROOT / "patch" / "upd_embed.h").read_text()
    inc = (common.ROOT / "patch" / "upd_label.inc").read_text()
    ver = re.search(r"(?m)^#define UPD_VERSION (\d+)\s*$", header)
    lab = re.search(r'(?m)^#define UPD_LABEL "([^"]*)"\s*$', header)
    if not ver or int(ver.group(1)) != version or not lab or lab.group(1) != label:
        raise SystemExit(
            "patch/upd_embed.h does not match update/VERSION. Rebuild before publishing."
        )
    if '.asciz " insfix %s"' % label not in inc:
        raise SystemExit(
            "patch/upd_label.inc does not match update/VERSION. Rebuild before publishing."
        )


def archive(dll, html, license_text):
    if not dll or not 0 < len(html) <= 256 * 1024:
        raise SystemExit("empty client or invalid HTML size")
    if not license_text.strip() or len(license_text) > 65535:
        raise SystemExit("LICENSE must fit in the ZIP comment without truncation")
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        # Existing clients reject additional file names. The signed manifest
        # covers the ZIP comment without changing what gets installed.
        zf.comment = license_text
        for name, data in zip(REQUIRED, (dll, html)):
            info = zipfile.ZipInfo(name.decode("ascii"), (1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            zf.writestr(info, data)
    blob = buf.getvalue()
    if len(blob) > 12 * 1024 * 1024:
        raise SystemExit("update exceeds client ZIP limit")
    _check_stored(blob)
    return blob


def check_payload(files):
    ledger = {name: digest for digest, name in
              (line.split() for line in files["SHA256SUMS.txt"].decode().splitlines() if line.strip())}
    for name, data in files.items():
        if name.endswith(".dll") and hashlib.sha256(data).hexdigest() != ledger.get(name):
            raise SystemExit(f"{name} differs from build ledger")
    if any(files[name] not in files[CLIENT] for name in RESOURCES):
        raise SystemExit("embedded resources differ from build assets")
    if (" insfix " + common.read_version()[1]).encode() not in files[CLIENT]:
        raise SystemExit("client version label mismatch")


def checked_build(folder, full=False):
    """Check a trusted local snapshot. Package the same bytes we verify."""
    receipt = json.loads((folder / "build.json").read_bytes())
    if receipt["inputs"] != fingerprint():
        raise SystemExit("build inputs changed, rebuild before staging")
    names = [CLIENT, *BUILD_ASSETS, "SHA256SUMS.txt", "BYTELOG.md"]
    names.extend("generated/" + name for name in GENERATED)
    if full:
        names.extend((*MANUAL, *OUTER))
    files = {}
    for name in names:
        data = (folder / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != receipt["files"].get(name):
            raise SystemExit(f"build output changed: {name}")
        files[name] = data
    with tempfile.TemporaryDirectory() as tmp:
        embed.main(Path(tmp))
        for name in GENERATED:
            if (Path(tmp) / name).read_bytes() != files["generated/" + name]:
                raise SystemExit(f"generated input differs from checkout: {name}")
    for name in (*BUILD_ASSETS, *(MANUAL if full else ())):
        if files[name] != (common.ROOT / name).read_bytes():
            raise SystemExit(f"stale build asset: {name}")
    check_payload(files)
    return files


def build_archive(folder):
    files = checked_build(folder)
    return archive(files[CLIENT], files[HOME], files["LICENSE"])


def documents(targets, version, label, blob, news):
    if not 0 < version <= 0xffffffff or not label.isascii():
        raise SystemExit("version or label outside client format")
    if common.canonical_news(json.loads(news)["posts"]) != news:
        raise SystemExit("noncanonical news")
    result = {"news.json": news}
    bases = {"dev": common.DEV_BASE, "github": common.GITHUB_RELEASE_BASE}
    for target in targets:
        url = f"{bases[target]}/{version}.zip"
        if len(url) >= 180:
            raise SystemExit("update URL too long")
        result[f"{target}/manifest.json"] = common.canonical_manifest(
            version, label, len(blob), hashlib.sha256(blob).hexdigest(), url)
    return result


def verify(message, assertion, keys):
    if len(assertion) != 153 or assertion[:4] != common.ASSERT_MAGIC:
        raise SystemExit("invalid .insig format")
    cred, auth, sig = assertion[4:52], assertion[52:89], assertion[89:]
    key = next((pk for pk, identity in keys if identity == cred), None)
    if key is None or auth[:32] != hashlib.sha256(common.RP_ID.encode()).digest():
        raise SystemExit("unexpected credential or relying party")
    if auth[32] & 0xe7 != 5:
        raise SystemExit("invalid authenticator flags")
    payload = auth + hashlib.sha256(common.client_data_json(message)).digest()
    try:
        Ed25519PublicKey.from_public_bytes(key).verify(sig, payload)
    except InvalidSignature:
        raise SystemExit("signature does not match staged document") from None


def assets(target, version, blob, docs, signatures, keys):
    result = {f"{version}.zip": blob}
    for path in ("news.json", f"{target}/manifest.json"):
        verify(docs[path], signatures[path], keys)
        name = Path(path).name
        result[name] = docs[path]
        result[name + ".insig"] = signatures[path]
    return result


OUTER = ("bin/engine.dll", "bin/datacache.dll", "bin/vaudio_celt.dll")


def inventory(folder=None):
    """Record a full isolated build or the local checkout."""
    version, label = common.read_version()
    entries = {}
    paths = {CLIENT: "update", HOME: "update"}
    paths.update({name: "embedded" for name in RESOURCES})
    paths.update({name: "manual" for name in (*OUTER, *MANUAL)})
    if folder is not None:
        files = checked_build(folder, full=True)
    else:
        files = {name: (common.ROOT / name).read_bytes() for name in paths}
        _require_this_build(version, label)
        files["SHA256SUMS.txt"] = (common.ROOT / "SHA256SUMS.txt").read_bytes()
        check_payload(files)
    for name, channel in paths.items():
        data = files[name]
        entries[name] = dict(delivery=channel, size=len(data), sha256=hashlib.sha256(data).hexdigest())
    dest = common.UPDATE / "staging" / f"inventory-{version}.json"
    dest.write_text(json.dumps(dict(version=version, label=label, files=entries),
                               indent=2, sort_keys=True) + "\n")
    print(f"Local installation inventory: {dest}")
    return entries


if __name__ == "__main__":
    raise SystemExit("Use python3 update/pipeline.py dev or all CHANGES.txt to stage a release.")
