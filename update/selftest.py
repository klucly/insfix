#!/usr/bin/env python3
"""Compile the updater and check FIDO assertion verification.

The test binary trusts two software keys. The production header trusts
the two enrolled Security Key credentials. This file checks both.
"""

import hashlib
import json
import shutil
import struct
import subprocess
import sys
import zlib
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common

PATCH = common.ROOT / "patch"
BIN = Path("/tmp/upd_test")
SIGNERS = []


def test_signers():
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    hw = {pk for pk, _cred in common.load_fido_keys()}
    out = []
    for name in (b"A", b"B"):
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


def run(cmd):
    subprocess.run(cmd, check=True)


def check_production_header():
    sys.path.insert(0, str(common.UPDATE))
    import embed
    expected = Path("/tmp/insfix-upd-expected.h")
    embed.write_key_header(expected, common.load_fido_keys())
    actual = (PATCH / "upd_embed.h").read_text()
    want = expected.read_text()
    expected.unlink()
    if actual != want:
        raise SystemExit("production header is not exactly the two hardware credentials")


def compile_test(signers):
    subprocess.run([sys.executable, str(common.UPDATE / "embed.py")], check=True)
    check_production_header()
    inc = Path("/tmp/insfix-upd-inc")
    inc.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(common.UPDATE))
    import embed
    embed.write_key_header(inc / "upd_embed.h", [(s["pk"], s["cred"]) for s in signers])
    cmd = [
        "gcc", "-m32", "-O2", "-Wall", "-Wextra",
        # upd.c includes "upd_embed.h" from its own directory first.
        # -include supplies the test keys before that guard is set.
        "-include", str(inc / "upd_embed.h"),
        "-I", str(PATCH),
        "-I", str(PATCH / "vendor"),
        "-o", str(BIN),
        str(PATCH / "upd_test.c"),
        str(PATCH / "upd.c"),
        str(PATCH / "sha256.c"),
        str(PATCH / "blake2b.c"),
        str(PATCH / "vendor" / "tweetnacl.c"),
    ]
    run(cmd)


def local(name, data, method=0, flag=0):
    nb = name.encode("ascii")
    crc = zlib.crc32(data) & 0xFFFFFFFF
    hdr = struct.pack(
        "<IHHHHHIIIHH",
        0x04034B50, 20, flag, method, 0, 0, crc, len(data), len(data), len(nb), 0,
    )
    return hdr + nb + data


def finish(parts):
    blob = b"".join(parts)
    eocd = struct.pack("<IHHHHIIH", 0x06054B50, 0, 0, len(parts), len(parts), 0, 0, 0)
    return blob + eocd


def good_zip(dll, html):
    buf = Path("/tmp/upd-good.zip")
    if buf.exists():
        buf.unlink()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_STORED) as zf:
        zf.writestr("bin/client.dll", dll)
        zf.writestr("html/news_home.html", html)
    return buf.read_bytes()


def release_dir(www):
    dest = www / "klucly" / "insfix" / "releases" / "latest" / "download"
    dest.mkdir(parents=True, exist_ok=True)
    return dest


def write_case(www, manifest_label, version, zip_bytes, which=0, flip=None,
               flags=0x05, counter=1, rp_hash=None, cred_override=None, extra=b""):
    signer = SIGNERS[which]
    cred = signer["cred"] if cred_override is None else cred_override
    url = f"{common.GITHUB_RELEASE_BASE}/{version}.zip"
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
    (dest / "manifest.json").write_bytes(manifest)
    (dest / "manifest.json.insig").write_bytes(sig)
    (dest / f"{version}.zip").write_bytes(zip_bytes)


def prepare(name):
    root = Path("/tmp/upd-cases") / name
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
    url = common.GITHUB_RELEASE_BASE + "/1.zip"
    common.canonical_manifest(1, "t", 1, "ab" * 32, url)
    try:
        common.canonical_manifest(1, "t", 1, "ab" * 32, "https://127.0.0.1/x.zip")
    except SystemExit:
        pass
    else:
        raise SystemExit("https loopback was accepted as a zip URL")
    try:
        pipeline.read_changes("/tmp/does-not-exist-insfix-changes")
    except SystemExit:
        pass
    else:
        raise SystemExit("missing changelog was accepted")
    notes = Path("/tmp/insfix-changes.txt")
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
    dll = b"new-dll-bytes"
    html = b"<html>new</html>"
    blob = good_zip(dll, html)

    game, www = prepare("same")
    write_case(www, "not-the-running-label", version, blob)
    check(game, www, "same", 0, 0)
    # The same assertion is checked again. The counter is not stored.
    check(game, www, "same", 0, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("equal version replaced the dll")

    game, www = prepare("lower")
    write_case(www, label, 0 if version > 0 else version, blob)
    # version 0 is a legal manifest integer but not newer.
    dest = release_dir(www)
    man = common.canonical_manifest(0, label, len(blob), hashlib.sha256(blob).hexdigest(), f"{common.GITHUB_RELEASE_BASE}/0.zip")
    sig = sign_man(man, counter=0)
    (dest / "manifest.json").write_bytes(man)
    (dest / "manifest.json.insig").write_bytes(sig)
    (dest / "0.zip").write_bytes(blob)
    check(game, www, "same", 0, 0)

    game, www = prepare("install")
    write_case(www, "manifest-label-is-not-shown-yet", version + 1, blob)
    check(game, www, "ready", 1, 1, label="manifest-label-is-not-shown-yet")
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("update did not swap the dll")
    if (game / "bin" / "client.dll.old").read_bytes() != b"old-dll":
        raise SystemExit("update did not keep the old dll")
    if (game / "html" / "news_home.html").read_bytes() != html:
        raise SystemExit("update did not write the page")
    if (game / "bin" / "client.dll.new").exists():
        raise SystemExit("update left client.dll.new behind")

    game, www = prepare("key-b")
    write_case(www, label, version + 1, blob, which=1, counter=0xFFFFFFFF)
    check(game, www, "ready", 1, 1)
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("key B did not install the update")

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
    (dest / "manifest.json.insig").write_bytes(
        common.sign_bytes((dest / "manifest.json").read_bytes(), legacy=True, trusted="version:old")
    )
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
    check(game, www, "ready", 1, 1)
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("UP|UV|BE|BS was rejected")

    game, www = prepare("noncanon")
    write_case(www, label, version + 1, blob)
    dest = release_dir(www)
    sig = bytearray((dest / "manifest.json.insig").read_bytes())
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
    (dest / "manifest.json.insig").write_bytes(sig)
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a non-canonical signature installed an update")

    game, www = prepare("bad-magic")
    write_case(www, label, version + 1, blob)
    dest = release_dir(www)
    sig = bytearray((dest / "manifest.json.insig").read_bytes())
    sig[0:4] = b"IFA0"
    (dest / "manifest.json.insig").write_bytes(sig)
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a file with the wrong magic installed an update")

    game, www = prepare("badhash")
    write_case(www, label, version + 1, blob)
    # Keep the signature, change the zip the URL names.
    (release_dir(www) / f"{version + 1}.zip").write_bytes(blob + b"x")
    check(game, www, "fail", -1, 1)
    if (game / "bin" / "client.dll.new").exists():
        raise SystemExit("bad hash left client.dll.new")

    hostile = [
        ("dotdot", finish([
            local("../bin/client.dll", dll),
            local("html/news_home.html", html),
        ])),
        ("absolute", finish([
            local("/bin/client.dll", dll),
            local("html/news_home.html", html),
        ])),
        ("deflate", finish([
            local("bin/client.dll", dll, method=8),
            local("html/news_home.html", html),
        ])),
        ("descriptor", finish([
            local("bin/client.dll", dll, flag=8),
            local("html/news_home.html", html),
        ])),
        ("extra", finish([
            local("bin/client.dll", dll),
            local("html/news_home.html", html),
            local("bin/other.dll", b"no"),
        ])),
        ("missing", finish([local("bin/client.dll", dll)])),
    ]
    for name, bad in hostile:
        game, www = prepare(name)
        write_case(www, label, version + 1, bad)
        check(game, www, "fail", -1, 1)
        if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
            raise SystemExit(f"{name} replaced the dll")

    game, www = prepare("https")
    # The publisher refuses an https URL. The client must refuse one too.
    man = (
        '{"version":%d,"label":"%s","size":%d,"sha256":"%s","url":"%s"}\n'
        % (version + 1, label, len(blob), hashlib.sha256(blob).hexdigest(), "https://127.0.0.1/x.zip")
    ).encode("ascii")
    sig = sign_man(man)
    dest = release_dir(www)
    (dest / "manifest.json").write_bytes(man)
    (dest / "manifest.json.insig").write_bytes(sig)
    check(game, www, "fail", -1, 0)

    game, www = prepare("staged")
    write_case(www, label, version + 1, blob)
    (game / ".failmove").write_text("1")
    check(game, www, "ready", 2, 1)
    if (game / "bin" / "client.dll.new").read_bytes() != dll:
        raise SystemExit("staged update did not leave client.dll.new")
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("staged update renamed the live dll")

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
    check(game, www, "ready", 1, 1, label="offered-build")
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("click did not install without insfix.dev")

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
    boot(game, www, "ready", 1)
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("boot did not finish a staged swap")

    game, www = prepare("no-public")
    # A signed manifest at the old public path is not a source.
    orphan = common.canonical_manifest(
        version + 1, "public-server", len(blob), hashlib.sha256(blob).hexdigest(),
        f"http://127.0.0.1:9/{version + 1}.zip",
    )
    orphan_sig = sign_man(orphan)
    (www / "manifest.json").write_bytes(orphan)
    (www / "manifest.json.insig").write_bytes(orphan_sig)
    (www / f"{version + 1}.zip").write_bytes(blob)
    check(game, www, "down", 0, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a manifest outside GitHub and the dev server was installed")

    game, www = prepare("github-bad")
    write_case(www, "from-github", version + 1, blob)
    gdir = release_dir(www)
    good_man = (gdir / "manifest.json").read_bytes()
    good_sig = (gdir / "manifest.json.insig").read_bytes()
    bad = bytearray(good_sig)
    bad[-4] ^= 1
    (gdir / "manifest.json.insig").write_bytes(bad)
    (www / "manifest.json").write_bytes(good_man)
    (www / "manifest.json.insig").write_bytes(good_sig)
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
    (dev_dir / "manifest.json").write_bytes(dev_man)
    (dev_dir / "manifest.json.insig").write_bytes(dev_sig)
    (dev_dir / f"{version + 1}.zip").write_bytes(blob)
    check(game, www, "ready", 1, 1, label="from-dev")
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("dev server did not install the zip")

    def write_news(folder, text, flip=False):
        payload = common.canonical_news([{
            "date": "2026-11-18",
            "label": "notes",
            "text": text,
        }])
        sig = sign_man(payload)
        if flip:
            sig = bytearray(sig)
            sig[-1] ^= 1
            sig = bytes(sig)
        (folder / "news.json").write_bytes(payload)
        (folder / "news.json.insig").write_bytes(sig)

    game, www = prepare("news")
    write_case(www, label, version, blob)
    write_news(release_dir(www), "Hello from the server.")
    check(game, www, "same", 0, 0)
    page = (game / "html" / "announcements.js").read_text()
    if "Hello from the server." not in page or "ANNOUNCEMENTS_RAW" not in page:
        raise SystemExit("news was not written for the page")

    game, www = prepare("news-manifest")
    write_case(www, label, version, blob)
    dest = release_dir(www)
    (dest / "news.json").write_bytes((dest / "manifest.json").read_bytes())
    (dest / "news.json.insig").write_bytes((dest / "manifest.json.insig").read_bytes())
    check(game, www, "same", 0, 0)
    if (game / "html" / "announcements.js").exists():
        raise SystemExit("a signed manifest was written as news")

    game, www = prepare("news-bad")
    write_case(www, label, version, blob)
    (game / "html" / "announcements.js").write_text('window.ANNOUNCEMENTS_RAW="old";\n')
    write_news(release_dir(www), "should not replace", flip=True)
    check(game, www, "same", 0, 0)
    if (game / "html" / "announcements.js").read_text() != 'window.ANNOUNCEMENTS_RAW="old";\n':
        raise SystemExit("bad news signature replaced the posts")

    game, www = prepare("res")
    res_zip = finish([
        local("bin/client.dll", dll),
        local("html/news_home.html", html),
        local("custom/insfix/resource/ui/gameui/basemodpanel.res", b"menu-res"),
        local("custom/insfix/resource/ui/gameui/options.res", b"options-res"),
    ])
    write_case(www, label, version + 1, res_zip)
    check(game, www, "ready", 1, 1)
    menu_res = game / "custom" / "insfix" / "resource" / "ui" / "gameui" / "basemodpanel.res"
    opt_res = game / "custom" / "insfix" / "resource" / "ui" / "gameui" / "options.res"
    if menu_res.read_bytes() != b"menu-res" or opt_res.read_bytes() != b"options-res":
        raise SystemExit("settings resources were not installed")

    print("selftest ok")


if __name__ == "__main__":
    main()
