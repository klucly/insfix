#!/usr/bin/env python3
"""Create deterministic, client-compatible release artifacts without serving them."""
import io
import json
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
import hashlib
import re
import os
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common
import embed
import notices
import delta

sys.path.insert(0, str(common.ROOT))
from patch.build_paths import INPUTS
from patch.release_inputs import (BUILD_ASSETS, CLIENT, DLLS, FILES, GENERATED, HOME, LOOSE,
                                  MANUAL, OUTER, RESOURCES, fingerprint, validate_names)


def member(name):
    return "patches/" + name[:-4] + ".ifd" if name.endswith(".dll") else name


def members(names):
    return ("insfix.json", *map(member, names), "LICENSE", notices.NAME, "InsFix.exe")


MEMBERS = members(FILES)
UPDATER = common.ROOT / "updater"


def compile_helper(header, windows=True):
    target = "i686-pc-windows-gnu"
    cmd = ["cargo", "build", "--locked"]
    env = dict(os.environ, INSFIX_KEY_HEADER=str(header.resolve()))
    if windows:
        cmd.extend(["--release", "--target", target])
    # Keep fixture signers out of the production Windows output directory.
    directory = UPDATER / "target"
    if not windows:
        directory /= "verification"
        cmd.extend(["--bin", "insfix"])
    env["CARGO_TARGET_DIR"] = str(directory)
    subprocess.run(cmd, cwd=UPDATER, env=env, check=True)
    if windows:
        exe = directory / target / "release/insfix.exe"
        data = exe.read_bytes()
        if notices.checked() not in data or (common.ROOT / "LICENSE").read_bytes() not in data:
            raise SystemExit("standalone helper is missing its license or notices")
        return exe
    return directory / "debug/insfix"


RECOVERY = "InsFixRecovery.exe"


def recovery_image(blob):
    directory = UPDATER / "target/i686-pc-windows-gnu/release"
    if (directory / "insfix.exe").read_bytes() != check_archive(blob):
        raise SystemExit("recovery build does not match the release helper")
    data = (directory / "recovery.exe").read_bytes()
    if (not data.startswith(b"MZ") or notices.checked() not in data
            or (common.ROOT / "LICENSE").read_bytes() not in data):
        raise SystemExit("invalid recovery tool or missing notices")
    return data


def check_archive(blob):
    """Recheck at staging, signing and promotion, including resumed stages."""
    if len(blob) > 0xffffffff:
        raise SystemExit("archive exceeds the unsigned 32-bit manifest field")
    with zipfile.ZipFile(io.BytesIO(blob)) as zf:
        if not zf.infolist() or zf.infolist()[0].filename != "insfix.json":
            raise SystemExit("missing release inventory")
        info = zf.infolist()[0]
        if info.compress_type != zipfile.ZIP_STORED or info.file_size > 1 << 20:
            raise SystemExit("invalid inventory")
        layout = json.loads(zf.read(info))
        names = layout.get("files") if isinstance(layout, dict) else None
        if (not isinstance(names, list) or not all(isinstance(n, str) for n in names)
                or layout != {"format": 2, "files": names}):
            raise SystemExit("unknown release format")
        validate_names(names)
        if tuple(zf.namelist()) != members(names):
            raise SystemExit("expected only patches, game assets, license, notices and updater")
        for info in zf.infolist():
            if (info.compress_type != zipfile.ZIP_STORED or info.flag_bits or
                    not 0 < info.file_size <= len(blob) or info.compress_size != info.file_size):
                raise SystemExit(f"invalid release member {info.filename}")
            data = zf.read(info)
            if info.filename.startswith("patches/"):
                if len(data) < delta.HEADER.size or not data.startswith(b"IFD1"):
                    raise SystemExit("missing delta header")
                if len(data) * 4 >= delta.HEADER.unpack_from(data)[1]:
                    raise SystemExit("delta too large")
            elif info.filename == "InsFix.exe":
                if not data.startswith(b"MZ") or len(data) > 32 << 20:
                    raise SystemExit("missing or oversized Windows updater")
            elif data.startswith(b"MZ"):
                raise SystemExit("unexpected executable in release assets")
        if zf.read(notices.NAME) != notices.checked():
            raise SystemExit("third-party notices differ from this checkout")
        if zf.comment != (common.ROOT / "LICENSE").read_bytes() or zf.comment != zf.read("LICENSE"):
            raise SystemExit("missing LICENSE")
        return zf.read("InsFix.exe")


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


def archive(files, originals, helper, names=FILES):
    license_text = files["LICENSE"]
    if not license_text.strip() or len(license_text) > 65535:
        raise SystemExit("LICENSE must fit in the ZIP comment without truncation")
    validate_names(names)
    index = json.dumps({"format": 2, "files": names}, separators=(",", ":")).encode()
    entries = {"insfix.json": index}
    for name in names:
        entries[member(name)] = (delta.encode(originals[name], files[name])
                                 if name.endswith(".dll") else files[name])
    entries.update({"LICENSE": license_text, notices.NAME: files[notices.NAME], "InsFix.exe": helper})
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        zf.comment = license_text
        for name in members(names):
            info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            zf.writestr(info, entries[name])
    blob = buf.getvalue()
    check_archive(blob)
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


def build_archive(folder, pristine=INPUTS):
    if not all((folder / name).is_file() for name in FILES):
        raise SystemExit("release preparation requires a full build with --models")
    files = checked_build(folder, full=True)
    ledger = {name: digest for digest, name in
              (line.split() for line in files["SHA256SUMS.txt"].decode().splitlines() if line.strip())}
    originals = {name: (pristine / name).read_bytes() for name in DLLS}
    for name, data in originals.items():
        if hashlib.sha256(data).hexdigest() != ledger.get("original-" + name):
            raise SystemExit(f"wrong pristine DLL for {name}")
    with tempfile.TemporaryDirectory() as tmp:
        header = Path(tmp) / "upd_embed.h"
        header.write_bytes(files["generated/upd_embed.h"])
        helper = compile_helper(header).read_bytes()
    return archive(files, originals, helper)


def documents(targets, version, label, blob, news):
    check_archive(blob)
    if not 0 < version <= 0xffffffff or not label.isascii():
        raise SystemExit("version or label outside client format")
    preview = targets == ["prerelease"]
    if not preview and common.canonical_news(json.loads(news)["posts"]) != news:
        raise SystemExit("noncanonical news")
    result = {} if preview else {"news.json": news}
    urls = {"dev": f"{common.DEV_BASE}/{version}.zip", "github": common.github_zip_url(version)}
    for target in targets:
        url = urls["github" if preview else target]
        if len(url) >= 180:
            raise SystemExit("update URL too long")
        result[f"{target}/manifest.json"] = common.canonical_manifest(
            version, label, len(blob), hashlib.sha256(blob).hexdigest(), url,
            generation=common.channel(common.key_history()) if preview else None)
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


def signature_header(name, data):
    return common.news_header(data) if name == "news.json" else b""


def verify_document(name, data, signed, keys):
    header = signature_header(name, data)
    if not signed.startswith(header):
        raise SystemExit("signed news size or digest differs")
    verify(header or data, signed[len(header):], keys)


def assets(target, version, blob, docs, signatures, keys):
    result = {f"{version}.zip": blob, "InsFix.exe": check_archive(blob)}
    with zipfile.ZipFile(io.BytesIO(blob)) as package:
        result[notices.NAME] = package.read(notices.NAME)
    paths = [f"{target}/manifest.json"]
    if target != "prerelease":
        paths.append("news.json")
    for path in paths:
        verify_document(path, docs[path], signatures[path], keys)
        name = Path(path).name
        result[name] = docs[path]
        result[name + ".insig"] = signatures[path]
    return result


def inventory(folder=None):
    """Record a full isolated build or the local checkout."""
    version, label = common.read_version()
    entries = {}
    paths = {name: "delta" if name in DLLS else "asset" for name in FILES}
    if folder is not None:
        files = checked_build(folder, full=True)
    else:
        files = {name: (common.ROOT / name).read_bytes() for name in set(paths).union(RESOURCES)}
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
