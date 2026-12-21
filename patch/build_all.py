#!/usr/bin/env python3
"""Build all four x86 DLLs into a new directory without changing the checkout."""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

if __package__:
    from .build_paths import PATCH, ROOT
else:
    from build_paths import PATCH, ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pristine", type=Path, default=ROOT / "pristine")
    parser.add_argument("--models", type=Path, required=True, help="stock model or VPK directory")
    parser.add_argument("--out", type=Path, required=True, help="new output directory")
    args = parser.parse_args()
    if not args.models.is_dir() or not args.pristine.is_dir():
        parser.error("provide existing model and pristine directories")
    out = args.out.absolute()
    if out.resolve().is_relative_to(PATCH):
        parser.error("choose an output directory outside patch/")
    if out.exists() or out.is_symlink():
        parser.error("output directory already exists")
    if any(out.resolve().is_relative_to(path.resolve()) for path in (args.pristine, args.models)):
        parser.error("choose an output directory outside the input directories")
    env = dict(os.environ, INSFIX_PRISTINE=str(args.pristine.resolve()),
               INSFIX_MODELS=str(args.models.resolve()))
    env.pop("SBX_ORIGINAL", None)
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        tree = Path(tmp) / "build"
        # Quoted C includes must resolve to this run's generated files.
        src = tree / "patch"
        shutil.copytree(PATCH, src, ignore=shutil.ignore_patterns(
            "__pycache__", "upd_embed.h", "upd_label.inc", "res_embed.h"))
        for script in ("build.py", "build_engine.py", "build_datacache.py", "build_vaudio.py"):
            cmd = [sys.executable, "-B", str(src / script)]
            if script == "build.py":
                cmd.extend(["--source-root", str(ROOT)])
            subprocess.run(cmd, cwd=tree, env=env, check=True)
        sums = tree / "SHA256SUMS.txt"
        lines = sorted(sums.read_text().splitlines(), key=lambda line: line.split()[1])
        sums.write_text("\n".join(lines) + "\n")
        generated = tree / "generated"
        generated.mkdir()
        for name in ("upd_embed.h", "upd_label.inc", "res_embed.h"):
            (src / name).rename(generated / name)
        src.rename(Path(tmp) / "sources")
        tree.rename(out)
    print(f"Built all four DLLs in {out}")


if __name__ == "__main__":
    main()
