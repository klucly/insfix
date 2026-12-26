"""Compare release helper inputs with the last explicitly reviewed baseline."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

import common
import embed

BASELINE = Path(__file__).with_suffix(".json")


def inputs(root, header):
    # The build and display label change on every release. Preserve all
    # discovery, signing and generation data exactly as supplied to build.rs.
    header = re.sub(rb"(?m)^#define UPD_VERSION [0-9]+$", b"#define UPD_VERSION N", header)
    header = re.sub(rb'(?m)^#define UPD_LABEL "[^"\n]*"$', b'#define UPD_LABEL "label"', header)
    files = {"generated/upd_embed.h": hashlib.sha256(header).hexdigest()}

    def visit(path):
        if path.is_symlink():
            raise SystemExit(f"linked helper input: {path}")
        if path.is_dir():
            for child in path.iterdir():
                if child != root / "updater/target":
                    visit(child)
        elif path.is_file():
            files[path.relative_to(root).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
        else:
            raise SystemExit(f"invalid helper input: {path}")

    for name in ("updater", "LICENSE", "THIRD_PARTY_NOTICES.txt"):
        visit(root / name)
    return files


def sources():
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "upd_embed.h"
        embed.write_key_header(path, common.public_keys(), history=common.key_history())
        return inputs(common.ROOT, path.read_bytes())


def tools():
    commands = {"rustc": "--version", "cargo": "--version",
                "i686-w64-mingw32-gcc": "-dumpfullversion", "i686-w64-mingw32-ld": "--version"}
    return {cmd: subprocess.check_output([cmd, arg], cwd=common.ROOT / "updater",
                                         text=True).splitlines()[0] for cmd, arg in commands.items()}


def check(*, building=False):
    reviewed = json.loads(BASELINE.read_text())
    current = sources()
    expected = reviewed["inputs"]
    changed = sorted(k for k in current.keys() | expected.keys() if current.get(k) != expected.get(k))
    if changed:
        raise SystemExit("unreviewed InsFix.exe inputs: " + ", ".join(changed))
    if building and tools() != reviewed["tools"]:
        raise SystemExit("unreviewed InsFix.exe toolchain")
    return hashlib.sha256(json.dumps(reviewed, sort_keys=True).encode()).hexdigest()


if __name__ == "__main__":
    print(json.dumps({"inputs": sources(), "tools": tools()}, indent=2, sort_keys=True))
