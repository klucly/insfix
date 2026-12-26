"""Exercise actual release bytes with the 32-bit updater and a local fake host."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlsplit

import common
import embed
import publish
from patch.build_paths import INPUTS

sys.path.insert(0, str(common.ROOT))
from patch import build


def compile_client(binary, keys, running_version=None, history=()):
    src = common.ROOT / "patch"
    work = binary.parent
    header = work / "upd_embed.h"
    embed.write_key_header(header, keys, running_version, history)
    embed.write_resources(work / "res_embed.h")
    # The test translation unit must use the freshly generated resources,
    # even if a previous production build left headers in patch/.
    (work / "upd.c").write_bytes((src / "upd.c").read_bytes())
    runtime = work / "runtime.o"
    build.compile_rust(runtime)
    subprocess.run([
        "gcc", runtime, "-Wl,--gc-sections", "-m32", "-O2", "-Wall", "-Wextra", "-Wno-sign-compare",
        "-include", str(header), "-I", str(src), "-I", str(src / "vendor"),
        "-o", str(binary), str(src / "upd_test.c"), str(work / "upd.c"),
        str(src / "sha256.c"), str(src / "blake2b.c"), str(src / "vendor/tweetnacl.c"),
    ], check=True)


def stock(root, pristine):
    (root / "insurgency/html").mkdir(parents=True)
    (root / "insurgency.exe").touch()
    for name in publish.DLLS:
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes((pristine / name).read_bytes())
    (root / publish.HOME).write_bytes(b"original menu")


def check_release(outputs, keys, version, pristine=None, expected=None, history=()):
    """Check the game and the external installer against disposable stock."""
    pristine = pristine or INPUTS
    with tempfile.TemporaryDirectory(prefix="insfix-verify-") as tmp:
        root = Path(tmp)
        binary = root / "client"
        transition = version == common.channel(history)
        previous = history[-1][1] if transition else keys
        compile_client(binary, previous, version - 1, history[:-1] if transition else history)
        embed.write_key_header(root / "helper.h", keys, version, history)
        helper = publish.compile_helper(root / "helper.h", windows=False)
        for target, files in outputs.items():
            base = common.DEV_BASE if target == "dev" else common.GITHUB_RELEASE_BASE
            install = root / target / "game"
            game = install / "insurgency"
            stock(install, pristine)
            www = root / target / "www"
            folder = www / urlsplit(base).path.lstrip("/")
            folder.mkdir(parents=True)
            for name, data in files.items():
                dest = folder / name
                if target == "github" and name == f"{version}.zip":
                    dest = www / urlsplit(common.github_zip_url(version)).path.lstrip("/")
                if target == "github" and name in ("news.json", "news.json.insig"):
                    dest = www / urlsplit(common.GITHUB_NEWS_BASE).path.lstrip("/") / name
                if target == "github":
                    dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
            if target == "dev":
                (game / "insfix.dev").write_text(base)
            label = json.loads(files["manifest.json"])["label"]
            subprocess.run([binary, "boot", game, www, "idle", "0", "0", label], check=True)
            cache = (game / "html/announcements.js").read_text()
            if (not cache.startswith("window.ANNOUNCEMENTS_RAW=")
                    or json.loads(cache.split("=", 1)[1].rstrip(";\n")).encode() != files["news.json"]
                    or not (game / "html/announcements_rev.js").is_file()):
                raise SystemExit(f"{target} signed news failed")
            # Large requests carry just the signed metadata. Supply the
            # fixture body locally here so promotion never needs a live URL.
            direct = len(files[f"{version}.zip"]) <= 12 << 20
            subprocess.run([binary, "check", game, www, "queued", "1", str(int(direct)), label], check=True)
            if not direct:
                with (game / "insfix-request.zip").open("xb") as f:
                    f.write(files[f"{version}.zip"])
            for name in publish.DLLS:
                if (install / name).read_bytes() != (pristine / name).read_bytes():
                    raise SystemExit(f"game replaced {name} during handoff")
            def run(*args):
                subprocess.run([helper, *args, "--game", install], check=True)
            if transition:
                # The online successor normally looks up the next channel.
                # Keep verification offline and consume the exact queued bytes.
                offline = root / target / "offline"
                offline.mkdir()
                for suffix, name in (("json", "manifest.json"), ("json.insig", "manifest.json.insig"),
                                     ("zip", f"{version}.zip")):
                    (offline / name).hardlink_to(game / ("insfix-request." + suffix))
                run("update", "--bundle", offline)
            else:
                run("update", "--request")
            run("verify")
            if expected:
                for name in publish.FILES:
                    if (install / name).read_bytes() != expected[name]:
                        raise SystemExit(f"{target} failed to reconstruct {name}")
            (install / publish.CLIENT).unlink()
            run("repair")
            run("verify")
            run("uninstall")
            for name in publish.DLLS:
                if (install / name).read_bytes() != (pristine / name).read_bytes():
                    raise SystemExit(f"{target} failed to restore {name}")
            if (install / publish.HOME).read_bytes() != b"original menu" or any(
                    (install / name).exists() for name in publish.LOOSE if name != publish.HOME):
                raise SystemExit(f"{target} failed to restore original assets")


def check_prerelease(files, keys, version, history):
    """The unchanged game must reject even a genuinely signed misrouted preview."""
    with tempfile.TemporaryDirectory(prefix="insfix-preview-") as tmp:
        root = Path(tmp)
        binary = root / "client"
        compile_client(binary, keys, version - 1, history)
        embed.write_key_header(root / "helper.h", keys, version, history)
        helper = publish.compile_helper(root / "helper.h", windows=False)
        install = root / "game"
        stock(install, INPUTS)
        www = root / "www"
        latest = www / urlsplit(common.GITHUB_RELEASE_BASE).path.lstrip("/")
        latest.mkdir(parents=True)
        name = common.channel_manifest(common.channel(history))
        for suffix in ("", ".insig"):
            (latest / (name + suffix)).write_bytes(files["manifest.json" + suffix])
        subprocess.run([binary, "check", install / "insurgency", www, "fail", "-1", "0"], check=True)
        for name in ("manifest.json", "manifest.json.insig", f"{version}.zip"):
            (root / name).write_bytes(files[name])

        def run(*args):
            subprocess.run([helper, *args, "--game", install], check=True)

        refused = subprocess.run([helper, "update", "--bundle", root, "--game", install],
                                 capture_output=True)
        if refused.returncode != 1 or b"explicit opt-in" not in refused.stderr:
            raise SystemExit("default track did not reject the signed prerelease")
        run("track", "prerelease")
        run("update", "--bundle", root)
        run("track", "release")
        run("verify")
        run("uninstall")
        for name in publish.DLLS:
            if (install / name).read_bytes() != (INPUTS / name).read_bytes():
                raise SystemExit(f"prerelease failed to restore {name}")
