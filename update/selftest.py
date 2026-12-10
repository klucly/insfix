#!/usr/bin/env python3
"""Compile the updater and check it against the temporary test key."""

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


def run(cmd):
    subprocess.run(cmd, check=True)


def compile_test():
    subprocess.run([sys.executable, str(common.UPDATE / "embed.py")], check=True)
    cmd = [
        "gcc", "-m32", "-O2", "-Wall", "-Wextra",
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


def write_case(www, manifest_label, version, zip_bytes, legacy=True, trusted=None, flip=None):
    _ver, label = common.read_version()
    url = f"{common.GITHUB_RELEASE_BASE}/{version}.zip"
    manifest = common.canonical_manifest(version, manifest_label, len(zip_bytes), hashlib.sha256(zip_bytes).hexdigest(), url)
    sig = common.sign_bytes(manifest, legacy=legacy, trusted=trusted or f"version:{version}")
    if flip == "manifest":
        manifest = bytearray(manifest)
        manifest[12] ^= 1
        manifest = bytes(manifest)
    if flip == "sig":
        sig = bytearray(sig)
        sig[-4] ^= 1
        sig = bytes(sig)
    dest = release_dir(www)
    (dest / "manifest.json").write_bytes(manifest)
    (dest / "manifest.json.minisig").write_bytes(sig)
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
    # Presence allows an update. These bytes are not an http base, so the
    # dev server is skipped and the public manifest is used.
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
    check_publish_plan()
    compile_test()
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
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("equal version replaced the dll")

    game, www = prepare("lower")
    write_case(www, label, 0 if version > 0 else version, blob)
    # version 0 is a legal manifest integer but not newer.
    dest = release_dir(www)
    man = common.canonical_manifest(0, label, len(blob), hashlib.sha256(blob).hexdigest(), f"{common.GITHUB_RELEASE_BASE}/0.zip")
    sig = common.sign_bytes(man, legacy=True, trusted="version:0")
    (dest / "manifest.json").write_bytes(man)
    (dest / "manifest.json.minisig").write_bytes(sig)
    (dest / "0.zip").write_bytes(blob)
    check(game, www, "same", 0, 0)

    game, www = prepare("legacy")
    write_case(www, "manifest-label-is-not-shown-yet", version + 1, blob, legacy=True)
    check(game, www, "ready", 1, 1, label="manifest-label-is-not-shown-yet")
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("legacy update did not swap the dll")
    if (game / "bin" / "client.dll.old").read_bytes() != b"old-dll":
        raise SystemExit("legacy update did not keep the old dll")
    if (game / "html" / "news_home.html").read_bytes() != html:
        raise SystemExit("legacy update did not write the page")
    if (game / "bin" / "client.dll.new").exists():
        raise SystemExit("legacy update left client.dll.new behind")

    game, www = prepare("prehash")
    write_case(www, label, version + 1, blob, legacy=False)
    check(game, www, "ready", 1, 1)
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("prehash update did not swap the dll")

    game, www = prepare("badsig")
    write_case(www, label, version + 1, blob, flip="sig")
    check(game, www, "fail", -1, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("bad signature replaced the dll")

    game, www = prepare("badman")
    write_case(www, label, version + 1, blob, flip="manifest")
    check(game, www, "fail", -1, 0)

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
    sig = common.sign_bytes(man, legacy=True, trusted="version:https")
    dest = release_dir(www)
    (dest / "manifest.json").write_bytes(man)
    (dest / "manifest.json.minisig").write_bytes(sig)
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

    game, www = prepare("boot-closed")
    (game / "insfix.dev").unlink()
    write_case(www, "offered-build", version + 1, blob)
    boot(game, www, "same", 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("boot updated without insfix.dev")
    if (game / "bin" / "client.dll.new").exists():
        raise SystemExit("boot staged a dll without insfix.dev")

    game, www = prepare("click-closed")
    (game / "insfix.dev").unlink()
    write_case(www, "offered-build", version + 1, blob)
    check(game, www, "same", 0, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("click updated without insfix.dev")

    game, www = prepare("boot-install")
    write_case(www, "offered-build", version + 1, blob)
    boot(game, www, "ready", 1, label="offered-build", zips=1)
    if (game / "bin" / "client.dll").read_bytes() != dll:
        raise SystemExit("boot did not install a newer dll")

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
    orphan_sig = common.sign_bytes(orphan, legacy=True, trusted=f"version:{version + 1}")
    (www / "manifest.json").write_bytes(orphan)
    (www / "manifest.json.minisig").write_bytes(orphan_sig)
    (www / f"{version + 1}.zip").write_bytes(blob)
    check(game, www, "down", 0, 0)
    if (game / "bin" / "client.dll").read_bytes() != b"old-dll":
        raise SystemExit("a manifest outside GitHub and the dev server was installed")

    game, www = prepare("github-bad")
    write_case(www, "from-github", version + 1, blob)
    gdir = release_dir(www)
    good_man = (gdir / "manifest.json").read_bytes()
    good_sig = (gdir / "manifest.json.minisig").read_bytes()
    bad = bytearray(good_sig)
    bad[-4] ^= 1
    (gdir / "manifest.json.minisig").write_bytes(bad)
    (www / "manifest.json").write_bytes(good_man)
    (www / "manifest.json.minisig").write_bytes(good_sig)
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
    dev_sig = common.sign_bytes(dev_man, legacy=True, trusted=f"version:{version + 1}")
    (dev_dir / "manifest.json").write_bytes(dev_man)
    (dev_dir / "manifest.json.minisig").write_bytes(dev_sig)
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
        sig = common.sign_bytes(payload, legacy=True, trusted="news")
        if flip:
            sig = bytearray(sig)
            sig[-4] ^= 1
            sig = bytes(sig)
        (folder / "news.json").write_bytes(payload)
        (folder / "news.json.minisig").write_bytes(sig)

    game, www = prepare("news")
    write_case(www, label, version, blob)
    write_news(release_dir(www), "Hello from the server.")
    check(game, www, "same", 0, 0)
    page = (game / "html" / "announcements.js").read_text()
    if "Hello from the server." not in page or "ANNOUNCEMENTS_RAW" not in page:
        raise SystemExit("news was not written for the page")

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
