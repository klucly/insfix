#!/usr/bin/env python3
"""Compile the updater and check FIDO assertion verification.

The test binary trusts two software keys. The production header trusts
the two enrolled Security Key credentials. This file checks both.
"""

import base64
import io
import zipfile
import hashlib
import tempfile
from unittest.mock import patch
import json
import shutil
import subprocess
import sys
import os
from pathlib import Path
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common

PATCH = common.ROOT / "patch"
WORK = None
BIN = None
SIGNERS = []
OFFER = common.channel_manifest(0)
ASSERTION = OFFER + ".insig"


def test_signers(names=(b"A", b"B")):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    hw = {pk for pk, _cred in common.public_keys()}
    out = []
    for name in names:
        seed = hashlib.sha256(b"insfix-upd-test-seed-" + name).digest()
        pk = Ed25519PrivateKey.from_private_bytes(seed).public_key().public_bytes_raw()
        cred = hashlib.sha256(b"insfix-upd-test-cred-" + name).digest()
        cred += hashlib.sha256(b"insfix-upd-test-cred2-" + name).digest()[:16]
        if len(cred) != 48 or pk in hw:
            raise SystemExit("test signer is not a distinct 48-byte credential")
        out.append({"seed": seed, "pk": pk, "cred": cred})
    return out


def sign_man(message, which=0, **kw):
    signer = SIGNERS[which]
    return common.sign_assertion_software(message, signer["seed"], signer["cred"], **kw)


def check_production_header():
    import embed
    expected = (WORK / "insfix-upd-expected.h")
    embed.write_key_header(expected, common.public_keys(), history=common.key_history())
    actual = (PATCH / "upd_embed.h").read_text()
    want = expected.read_text()
    expected.unlink()
    if actual != want:
        raise SystemExit("production header is not exactly the two hardware credentials")


def compile_test(signers):
    from client_check import compile_client
    check_production_header()
    if any((common.KEYS / name).exists() for name in ("fido-a", "fido-b")):
        common.load_fido_keys()
    compile_client(BIN, [(s["pk"], s["cred"]) for s in signers])


def release_dir(www):
    dest = www / urlsplit(common.GITHUB_RELEASE_BASE).path.lstrip("/")
    dest.mkdir(parents=True, exist_ok=True)
    return dest


def github_zip_path(www, version):
    return www / urlsplit(common.github_zip_url(version)).path.lstrip("/")


def write_case(www, manifest_label, version, zip_bytes, which=0, flip=None,
               flags=0x05, counter=1, rp_hash=None, cred_override=None, extra=b""):
    signer = SIGNERS[which]
    cred = signer["cred"] if cred_override is None else cred_override
    url = common.github_zip_url(version)
    manifest = common.canonical_manifest(version, manifest_label, len(zip_bytes), hashlib.sha256(zip_bytes).hexdigest(), url)
    sig = common.sign_assertion_software(
        manifest, signer["seed"], cred, counter=counter, flags=flags, rp_hash=rp_hash,
    )
    if len(sig) != 153:
        raise SystemExit("assertion file is not 153 bytes")
    if flip == "manifest":
        manifest = bytearray(manifest)
        manifest[12] ^= 1
        manifest = bytes(manifest)
    if flip == "sig":
        sig = bytearray(sig)
        sig[-1] ^= 1
        sig = bytes(sig)
    if extra:
        sig += extra
    dest = release_dir(www)
    (dest / OFFER).write_bytes(manifest)
    (dest / ASSERTION).write_bytes(sig)
    archive = github_zip_path(www, version)
    archive.parent.mkdir(parents=True, exist_ok=True)
    archive.write_bytes(zip_bytes)


def prepare(name):
    root = (WORK / "upd-cases") / name
    if root.exists():
        shutil.rmtree(root)
    game = root / "game"
    www = root / "www"
    (game / "bin").mkdir(parents=True)
    (game / "html").mkdir()
    www.mkdir()
    (game / "bin" / "client.dll").write_bytes(b"old-dll")
    # These bytes are not an http base, so the dev server is skipped and
    # the GitHub release is used. The file is not required for an update.
    (game / "insfix.dev").write_text("1\n")
    return game, www


def check(game, www, state, rc, zips, label=None):
    cmd = [str(BIN), "check", str(game), str(www), state, str(rc), str(zips)]
    if label:
        cmd.append(label)
    proc = subprocess.run(
        cmd,
        text=True,
        capture_output=True,
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        raise SystemExit(f"check failed for {game.parent.name}")
    print(proc.stdout.strip())


def boot(game, www, state, rc, label=None, zips=0):
    cmd = [str(BIN), "boot", str(game), str(www), state, str(rc), str(zips)]
    if label:
        cmd.append(label)
    proc = subprocess.run(
        cmd,
        text=True,
        capture_output=True,
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        raise SystemExit(f"boot failed for {game.parent.name}")
    print(proc.stdout.strip())


def check_publish_plan():
    sys.path.insert(0, str(common.UPDATE))
    import pipeline
    if pipeline.targets_for("dev") != ["dev"]:
        raise SystemExit("dev pipeline targets drifted")
    if pipeline.targets_for("all") != ["dev", "github"]:
        raise SystemExit("all pipeline targets drifted")
    try:
        pipeline.targets_for("public")
    except SystemExit:
        pass
    else:
        raise SystemExit("pipeline accepted an unknown mode")
    url = common.github_zip_url(1)
    common.canonical_manifest(1, "t", 1, "ab" * 32, url)
    try:
        common.canonical_manifest(1, "t", 1, "ab" * 32, "https://127.0.0.1/x.zip")
    except SystemExit:
        pass
    else:
        raise SystemExit("https loopback was accepted as a zip URL")
    try:
        pipeline.read_changes(WORK / "does-not-exist-insfix-changes")
    except SystemExit:
        pass
    else:
        raise SystemExit("missing changelog was accepted")
    notes = (WORK / "insfix-changes.txt")
    notes.write_text("  \n")
    try:
        pipeline.read_changes(notes)
    except SystemExit:
        pass
    else:
        raise SystemExit("empty changelog was accepted")
    notes.write_text("Fixed the menu.\n")
    if pipeline.read_changes(notes) != "Fixed the menu.":
        raise SystemExit("changelog text was not kept")
    blob = common.news_with_changes("1.0.0 alpha", "Hello from the notes.")
    post = json.loads(blob)["posts"][0]
    if post["text"] != "Hello from the notes." or post["label"] != "1.0.0 alpha":
        raise SystemExit("news post was not added")
    notes.unlink()


def check_tracks(version):
    game, www = prepare("tracks")
    write_case(www, "stable", version + 1, b"release")
    folder = www / common.GITHUB_REPO / "refs/heads" / common.PRERELEASE_BRANCH
    folder.mkdir(parents=True)
    track = game.parent / ".insfix/track"
    track.parent.mkdir()
    data = b"preview"
    number = version + 2
    archive = github_zip_path(www, number)
    archive.parent.mkdir(parents=True)
    archive.write_bytes(data)

    def offer(n=number, generation=0):
        msg = common.canonical_manifest(n, "test-pre.1", len(data),
                                        hashlib.sha256(data).hexdigest(), common.github_zip_url(n),
                                        generation=generation)
        (folder / OFFER).write_bytes(msg)
        (folder / ASSERTION).write_bytes(sign_man(msg))
        return msg

    msg = offer()
    boot(game, www, "idle", 0, "stable")
    track.write_bytes(b"prerelease\njunk")
    boot(game, www, "idle", 0, "stable")
    track.write_bytes(b"prerelease\n")
    boot(game, www, "idle", 0, "test-pre.1")
    check(game, www, "queued", 1, 1, "test-pre.1")
    for tail, value in (("json", msg), ("json.insig", sign_man(msg)), ("zip", data)):
        if (game / ("insfix-request." + tail)).read_bytes() != value:
            raise SystemExit("client queued mismatched preview documents")
    if 'window.UPDATE_TRACK="Prerelease"' not in (game / "html/update_status.js").read_text():
        raise SystemExit("track status missing")
    with patch.dict(os.environ, INSFIX_TEST_DELAYED="1"):
        check(game, www, "idle", 0, 0)
    with patch.dict(os.environ, INSFIX_TEST_SWITCH_TWICE="1"):
        check(game, www, "idle", 0, 1)
    if list(game.glob("insfix-request.*")):
        raise SystemExit("reselected track retained a cancelled request")
    offer(generation=1)
    boot(game, www, "idle", 0, "stable")
    offer(n=version + 1)
    boot(game, www, "fail", -1)
    offer()
    (folder / ASSERTION).write_bytes(b"x" * 153)
    check(game, www, "queued", 1, 1, "stable")
    offer()
    write_case(www, "hotfix", number + 1, b"hotfix")
    boot(game, www, "idle", 0, "hotfix")
    lan = common.canonical_manifest(number, "wrong", len(data), hashlib.sha256(data).hexdigest(),
                                    f"http://127.0.0.1/{number}.zip")
    (release_dir(www) / OFFER).write_bytes(lan)
    (release_dir(www) / ASSERTION).write_bytes(sign_man(lan))
    boot(game, www, "fail", -1)
    write_case(www, "stable", version, b"release")
    (folder / ASSERTION).write_bytes(b"x" * 153)
    boot(game, www, "limited", 0)
    (folder / ASSERTION).unlink()
    boot(game, www, "limited", 0)
    (folder / OFFER).unlink()
    boot(game, www, "no_preview", 0)
    check(game, www, "no_preview", 0, 0)
    with patch.dict(os.environ, INSFIX_TEST_PREVIEW_OFFLINE="1"):
        boot(game, www, "limited", 0)
    write_case(www, "hotfix", number + 1, b"hotfix")
    boot(game, www, "idle", 0, "hotfix")
    (release_dir(www) / ASSERTION).unlink()
    boot(game, www, "down", 0)


def check_recovery(version):
    game, www = prepare("auto-recovery")
    write_case(www, "next", version + 1, b"update")
    saved = game.parent / ".insfix/installed"
    saved.parent.mkdir()
    helper = b"MZsigned contents"
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w") as z:
        z.writestr("insfix.json", b"inventory")
        z.writestr("InsFix.exe", helper)
    blob = output.getvalue()

    def receipt(data=blob, n=version, generation=None):
        msg = common.canonical_manifest(n, "current", len(data), hashlib.sha256(data).hexdigest(),
                                        common.github_zip_url(n), generation=generation)
        return len(msg).to_bytes(4, "little") + msg + sign_man(msg) + data

    restored = game / "restored.exe"
    with patch.dict(os.environ, INSFIX_TEST_RECOVER="1"):
        for bad in (receipt()[:-1], receipt()[:-1] + b"x", receipt(n=version-1),
                    receipt(n=version+1), receipt(blob[:38]), receipt(blob.replace(b"MZ", b"zz")),
                    receipt()[:6] + b"!" + receipt()[7:]):
            saved.write_bytes(bad)
            check(game, www, "helper", -1, 1, "next")
            if restored.exists() or list(game.glob("insfix-request.*")):
                raise SystemExit("rejected receipt restored or queued an update")
        for valid in (receipt(), receipt(generation=0)):
            saved.write_bytes(valid)
            check(game, www, "queued", 1, 1, "next")
            if restored.read_bytes() != helper or saved.read_bytes() != valid:
                raise SystemExit("client did not restore the exact verified helper")
            restored.unlink()


def main():
    global SIGNERS
    SIGNERS = test_signers()
    check_publish_plan()
    compile_test(SIGNERS)
    proc = subprocess.run([str(BIN), "units"], text=True, capture_output=True)
    sys.stdout.write(proc.stdout)
    sys.stderr.write(proc.stderr)
    if proc.returncode != 0:
        raise SystemExit("units failed")

    version, label = common.read_version()
    check_tracks(version)
    check_recovery(version)
    dll = b"new-dll-bytes"
    # The client transports opaque signed bytes. The external updater tests
    # below the release pipeline exercise the archive format and installation.
    blob = b"signed package bytes"

    game, www = prepare("same")
    write_case(www, "not-the-running-label", version, blob)
    check(game, www, "same", 0, 0)
    # The same assertion is checked again. The counter is not stored.
    check(game, www, "same", 0, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("equal version replaced the dll")

    game, www = prepare("lower")
    # version 0 is a legal manifest integer but not newer.
    write_case(www, label, 0, blob, counter=0)
    check(game, www, "same", 0, 0)

    game, www = prepare("install")
    write_case(www, "manifest-label-is-not-shown-yet", version + 1, blob)
    check(game, www, "queued", 1, 1, label="manifest-label-is-not-shown-yet")
    if (game / "bin/client.dll").read_bytes() != b"old-dll" or (game / "html/news_home.html").exists():
        raise SystemExit("click changed the running game")
    for tail in (".json", ".json.insig"):
        if (game / ("insfix-request" + tail)).read_bytes() != (release_dir(www) / (Path(OFFER).stem + tail)).read_bytes():
            raise SystemExit("wrong signed handoff")
    if (game / "insfix-request.zip").read_bytes() != blob:
        raise SystemExit("incomplete download")

    game, www = prepare("large")
    (game / "insfix-request.zip").write_bytes(b"stale")
    write_case(www, label, version + 1, bytes((12 << 20) + 1))
    check(game, www, "queued", 1, 0)
    if (game / "insfix-request.zip").exists() or not (game / "insfix-request.json.insig").exists():
        raise SystemExit("large offer did not delegate a fresh download")

    game, www = prepare("key-b")
    write_case(www, label, version + 1, blob, which=1, counter=0xFFFFFFFF)
    check(game, www, "queued", 1, 1)
    if (game / "insfix-request.zip").read_bytes() != blob:
        raise SystemExit("key B did not queue the update")

    game, www = prepare("badsig")
    write_case(www, label, version + 1, blob, flip="sig")
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("bad signature replaced the dll")

    game, www = prepare("badman")
    write_case(www, label, version + 1, blob, flip="manifest")
    check(game, www, "fail", -1, 0)

    game, www = prepare("minisign")
    write_case(www, label, version + 1, blob)
    dest = release_dir(www)
    # Old format, signed with an in-memory fixture. No legacy key files.
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    key = Ed25519PrivateKey.from_private_bytes(SIGNERS[0]["seed"])
    sig = key.sign((dest / OFFER).read_bytes())
    legacy = (b"untrusted comment: legacy fixture\n" + base64.b64encode(b"Ed" + bytes(8) + sig)
              + b"\ntrusted comment: version:old\n" + base64.b64encode(key.sign(sig + b"version:old")) + b"\n")
    (dest / ASSERTION).write_bytes(legacy)
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a minisign file installed an update")

    game, www = prepare("no-uv")
    write_case(www, label, version + 1, blob, flags=0x01)
    check(game, www, "fail", -1, 0)

    game, www = prepare("no-up")
    write_case(www, label, version + 1, blob, flags=0x04)
    check(game, www, "fail", -1, 0)

    game, www = prepare("extension")
    write_case(www, label, version + 1, blob, flags=0x85)
    check(game, www, "fail", -1, 0)

    game, www = prepare("attested")
    write_case(www, label, version + 1, blob, flags=0x45)
    check(game, www, "fail", -1, 0)

    game, www = prepare("bad-rp")
    write_case(www, label, version + 1, blob, rp_hash=b"\x11" * 32)
    check(game, www, "fail", -1, 0)

    game, www = prepare("wrong-key")
    write_case(www, label, version + 1, blob, which=1, cred_override=SIGNERS[0]["cred"])
    check(game, www, "fail", -1, 0)

    game, www = prepare("unknown-key")
    write_case(www, label, version + 1, blob, cred_override=b"\xab" * 48)
    check(game, www, "fail", -1, 0)

    game, www = prepare("trail")
    write_case(www, label, version + 1, blob, extra=b"\n")
    check(game, www, "fail", -1, 0)

    game, www = prepare("cred-tail")
    flipped = bytearray(SIGNERS[0]["cred"])
    flipped[-1] ^= 1
    write_case(www, label, version + 1, blob, cred_override=bytes(flipped))
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a credential id with a flipped tail installed an update")

    game, www = prepare("rfu")
    write_case(www, label, version + 1, blob, flags=0x07)
    check(game, www, "fail", -1, 0)
    game, www = prepare("rfu2")
    write_case(www, label, version + 1, blob, flags=0x25)
    check(game, www, "fail", -1, 0)

    game, www = prepare("backup-bits")
    write_case(www, label, version + 1, blob, flags=0x1D)
    check(game, www, "queued", 1, 1)
    if (game / "insfix-request.zip").read_bytes() != blob:
        raise SystemExit("UP|UV|BE|BS was rejected")

    game, www = prepare("noncanon")
    write_case(www, label, version + 1, blob)
    dest = release_dir(www)
    sig = bytearray((dest / ASSERTION).read_bytes())
    order = bytes([
        0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58,
        0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10,
    ])
    carry = 0
    for i in range(32):
        carry += sig[121 + i] + order[i]
        sig[121 + i] = carry & 0xFF
        carry >>= 8
    if carry:
        raise SystemExit("S+L did not fit in the signature scalar")
    (dest / ASSERTION).write_bytes(sig)
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a non-canonical signature installed an update")

    game, www = prepare("bad-magic")
    write_case(www, label, version + 1, blob)
    dest = release_dir(www)
    sig = bytearray((dest / ASSERTION).read_bytes())
    sig[0:4] = b"IFA0"
    (dest / ASSERTION).write_bytes(sig)
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a file with the wrong magic installed an update")

    game, www = prepare("badhash")
    write_case(www, label, version + 1, blob)
    # Keep the signature, change the zip the URL names.
    github_zip_path(www, version + 1).write_bytes(blob + b"x")
    check(game, www, "fail", -1, 1)
    if (game / "insfix-request.zip").exists():
        raise SystemExit("bad hash left an update request")

    game, www = prepare("https")
    # The publisher refuses an https URL. The client must refuse one too.
    man = (
        '{"version":%d,"label":"%s","size":%d,"sha256":"%s","url":"%s"}\n'
        % (version + 1, label, len(blob), hashlib.sha256(blob).hexdigest(), "https://127.0.0.1/x.zip")
    ).encode("ascii")
    sig = sign_man(man)
    dest = release_dir(www)
    (dest / OFFER).write_bytes(man)
    (dest / ASSERTION).write_bytes(sig)
    check(game, www, "fail", -1, 0)

    game, www = prepare("missing-helper")
    write_case(www, label, version + 1, blob)
    with patch.dict(os.environ, INSFIX_TEST_NO_HELPER="1"):
        check(game, www, "helper", -1, 1)
    if (game / "bin/client.dll").read_bytes() != b"old-dll":
        raise SystemExit("failed launch changed the game")

    game, www = prepare("boot-idle")
    boot(game, www, "down", 0)

    game, www = prepare("click-down")
    check(game, www, "down", 0, 0)

    game, www = prepare("boot-same")
    write_case(www, label, version, blob)
    boot(game, www, "same", 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("boot replaced the dll for the same version")

    game, www = prepare("boot-nogate")
    (game / "insfix.dev").unlink()
    write_case(www, "offered-build", version + 1, blob)
    boot(game, www, "idle", 0, label="offered-build", zips=0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("boot installed without a click")

    game, www = prepare("click-nogate")
    (game / "insfix.dev").unlink()
    write_case(www, "offered-build", version + 1, blob)
    check(game, www, "queued", 1, 1, label="offered-build")
    if (game / "insfix-request.zip").read_bytes() != blob:
        raise SystemExit("click did not queue without insfix.dev")

    game, www = prepare("boot-offer")
    write_case(www, "offered-build", version + 1, blob)
    boot(game, www, "idle", 0, label="offered-build", zips=0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("boot installed a newer dll without a click")
    if (game / "bin" / "client.dll.new").exists():
        raise SystemExit("boot staged a dll without a click")

    game, www = prepare("boot-badsig")
    write_case(www, label, version, blob, flip="sig")
    boot(game, www, "fail", -1)

    game, www = prepare("boot-swap")
    (game / "bin" / "client.dll.new").write_bytes(dll)
    boot(game, www, "down", 0)
    if (game / "bin/client.dll").read_bytes() != b"old-dll":
        raise SystemExit("boot accepted a legacy staged swap")

    game, www = prepare("no-public")
    # A signed manifest at the old public path is not a source.
    orphan = common.canonical_manifest(
        version + 1, "public-server", len(blob), hashlib.sha256(blob).hexdigest(),
        f"http://127.0.0.1:9/{version + 1}.zip",
    )
    orphan_sig = sign_man(orphan)
    (www / OFFER).write_bytes(orphan)
    (www / ASSERTION).write_bytes(orphan_sig)
    (www / f"{version + 1}.zip").write_bytes(blob)
    check(game, www, "down", 0, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a manifest outside GitHub and the dev server was installed")

    game, www = prepare("github-bad")
    write_case(www, "from-github", version + 1, blob)
    gdir = release_dir(www)
    good_man = (gdir / OFFER).read_bytes()
    good_sig = (gdir / ASSERTION).read_bytes()
    bad = bytearray(good_sig)
    bad[-4] ^= 1
    (gdir / ASSERTION).write_bytes(bad)
    (www / OFFER).write_bytes(good_man)
    (www / ASSERTION).write_bytes(good_sig)
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a bad GitHub signature fell through to another server")

    game, www = prepare("dev-first")
    (game / "insfix.dev").write_text("http://127.0.0.1:9/fromdev\n")
    dev_dir = www / "fromdev"
    dev_dir.mkdir()
    dev_url = f"http://127.0.0.1:9/fromdev/{version + 1}.zip"
    dev_man = common.canonical_manifest(
        version + 1, "from-dev", len(blob), hashlib.sha256(blob).hexdigest(), dev_url
    )
    dev_sig = sign_man(dev_man)
    (dev_dir / OFFER).write_bytes(dev_man)
    (dev_dir / ASSERTION).write_bytes(dev_sig)
    (dev_dir / f"{version + 1}.zip").write_bytes(blob)
    check(game, www, "queued", 1, 1, label="from-dev")
    if (game / "insfix-request.zip").read_bytes() != blob:
        raise SystemExit("dev server did not queue the zip")

    def news_dir(www):
        folder = www / urlsplit(common.GITHUB_NEWS_BASE).path.lstrip("/")
        folder.mkdir(parents=True, exist_ok=True)
        return folder

    def write_news(folder, text, flip=False):
        payload = common.canonical_news([{
            "date": "2026-11-18",
            "label": "notes",
            "text": text,
        }])
        header = common.news_header(payload)
        sig = header + sign_man(header or payload)
        if flip:
            sig = bytearray(sig)
            sig[-1] ^= 1
            sig = bytes(sig)
        (folder / "news.json").write_bytes(payload)
        (folder / "news.json.insig").write_bytes(sig)

    game, www = prepare("news")
    write_case(www, label, version, blob)
    write_news(news_dir(www), "Hello from the server.")
    check(game, www, "same", 0, 0)
    page = (game / "html" / "announcements.js").read_text()
    if "Hello from the server." not in page or "ANNOUNCEMENTS_RAW" not in page:
        raise SystemExit("news was not written for the page")

    game, www = prepare("independent-news")
    dest = news_dir(www)
    # No manifest or game release exists. Exercise multi-byte text and
    # escaping across the legacy boundary, including the final character.
    message = 'Ж😀\n"\\' * 8000 + "end"
    write_news(dest, message)
    boot(game, www, "down", 0)
    cache = game / "html/announcements.js"
    marker = game / "html/announcements_rev.js"
    original = cache.read_text(), marker.read_text()
    raw = json.loads(original[0].split("=", 1)[1].rstrip(";\n"))
    if json.loads(raw)["posts"][0]["text"] != message:
        raise SystemExit("large announcement was truncated")
    data = dest / "news.json"
    sig = dest / "news.json.insig"
    good = data.read_bytes()
    signed = sig.read_bytes()
    for bad, assertion in ((good[:-1], signed), (good + b"x", signed),
                           (good.replace(b"end", b"bad"), signed),
                           (good, signed[:4] + b"\xff"*4 + signed[8:]),
                           (good, signed[:-1]), (good, sign_man(good))):
        data.write_bytes(bad)
        sig.write_bytes(assertion)
        boot(game, www, "down", 0)
        if original != (cache.read_text(), marker.read_text()):
            raise SystemExit("bad large news changed the cache")
    write_news(dest, "changed")
    (game / ".failmove").touch()
    boot(game, www, "down", 0)
    if original != (cache.read_text(), marker.read_text()) or (game / "html/announcements.tmp").exists():
        raise SystemExit("failed news replacement damaged the cache")
    (game / ".failmove").unlink()
    boot(game, www, "down", 0)
    if "changed" not in cache.read_text() or marker.read_text() == original[1]:
        raise SystemExit("the news cache did not recover")

    game, www = prepare("news-manifest")
    write_case(www, label, version, blob)
    dest = release_dir(www)
    (news_dir(www) / "news.json").write_bytes((dest / OFFER).read_bytes())
    (news_dir(www) / "news.json.insig").write_bytes((dest / ASSERTION).read_bytes())
    check(game, www, "same", 0, 0)
    if (game / "html" / "announcements.js").exists():
        raise SystemExit("a signed manifest was written as news")

    game, www = prepare("news-bad")
    write_case(www, label, version, blob)
    (game / "html" / "announcements.js").write_text('window.ANNOUNCEMENTS_RAW="old";\n')
    write_news(news_dir(www), "should not replace", flip=True)
    check(game, www, "same", 0, 0)
    if (game / "html" / "announcements.js").read_text() != 'window.ANNOUNCEMENTS_RAW="old";\n':
        raise SystemExit("bad news signature replaced the posts")

    print("selftest ok")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="insfix-tests-") as tmp:
        WORK = Path(tmp)
        BIN = WORK / "upd_test"
        main()
