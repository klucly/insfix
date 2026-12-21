"""Exercise actual release bytes with the 32-bit updater and a local fake host."""
import io
import json
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from urllib.parse import urlsplit

import common
import embed

sys.path.insert(0, str(common.ROOT))
from patch import build


def compile_client(binary, keys, running_version=None):
    src = common.ROOT / "patch"
    work = binary.parent
    header = work / "upd_embed.h"
    embed.write_key_header(header, keys, running_version)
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


def check_release(outputs, keys, version):
    with tempfile.TemporaryDirectory(prefix="insfix-verify-") as tmp:
        root = Path(tmp)
        binary = root / "client"
        compile_client(binary, keys, running_version=version - 1)
        for target, files in outputs.items():
            base = common.DEV_BASE if target == "dev" else common.GITHUB_RELEASE_BASE
            game = root / target / "game"
            www = root / target / "www"
            folder = www / urlsplit(base).path.lstrip("/")
            folder.mkdir(parents=True)
            for name, data in files.items():
                (folder / name).write_bytes(data)
            (game / "bin").mkdir(parents=True)
            (game / "html").mkdir()
            dll = game / "bin/client.dll"
            dll.write_bytes(b"old-client")
            if target == "dev":
                (game / "insfix.dev").write_text(base)
            label = json.loads(files["manifest.json"])["label"]
            subprocess.run([binary, "boot", game, www, "idle", "0", "0", label], check=True)
            if dll.read_bytes() != b"old-client" or not (game / "html/announcements.js").is_file():
                raise SystemExit(f"{target} boot or signed news failed")
            subprocess.run([binary, "check", game, www, "ready", "1", "1", label], check=True)
            with zipfile.ZipFile(io.BytesIO(files[f"{version}.zip"])) as package:
                if package.namelist() != ["bin/client.dll", "html/news_home.html"]:
                    raise SystemExit("unexpected update members")
                for name in package.namelist():
                    if (game / name).read_bytes() != package.read(name):
                        raise SystemExit(f"{target} failed to install {name}")
