#!/usr/bin/env python3
"""Build the client or all four x86 DLLs into a new directory without changing the checkout."""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

if __package__:
    from .build_paths import PATCH, ROOT
    from .release_inputs import BUILD_ASSETS, GENERATED, MANUAL, fingerprint
else:
    from build_paths import PATCH, ROOT
    from release_inputs import BUILD_ASSETS, GENERATED, MANUAL, fingerprint


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pristine", type=Path, default=ROOT / "pristine")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--models", type=Path, help="build all four DLLs using this model or VPK directory")
    mode.add_argument("--client-only", action="store_true", help="build just the updater payload")
    parser.add_argument("--out", type=Path, required=True, help="new output directory")
    args = parser.parse_args()
    if (args.models and not args.models.is_dir()) or not args.pristine.is_dir():
        parser.error("provide existing model and pristine directories")
    out = args.out.absolute()
    if out.resolve().is_relative_to(PATCH):
        parser.error("choose an output directory outside patch/")
    if out.exists() or out.is_symlink():
        parser.error("output directory already exists")
    if any(out.resolve().is_relative_to(path.resolve()) for path in (args.pristine, args.models) if path):
        parser.error("choose an output directory outside the input directories")
    env = dict(os.environ, INSFIX_PRISTINE=str(args.pristine.resolve()))
    scripts = ["build.py"]
    assets = list(BUILD_ASSETS)
    if args.models:
        env["INSFIX_MODELS"] = str(args.models.resolve())
        scripts.extend(["build_engine.py", "build_datacache.py", "build_vaudio.py"])
        assets.extend(MANUAL)
    inputs = fingerprint()
    env.pop("SBX_ORIGINAL", None)
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        tree = Path(tmp) / "build"
        # Quoted C includes must resolve to this run's generated files.
        src = tree / "patch"
        shutil.copytree(PATCH, src, ignore=shutil.ignore_patterns(
            "__pycache__", *GENERATED))
        for script in scripts:
            cmd = [sys.executable, "-B", str(src / script)]
            if script == "build.py":
                cmd.extend(["--source-root", str(ROOT)])
            subprocess.run(cmd, cwd=tree, env=env, check=True)
        sums = tree / "SHA256SUMS.txt"
        lines = sorted(sums.read_text().splitlines(), key=lambda line: line.split()[1])
        sums.write_text("\n".join(lines) + "\n")
        generated = tree / "generated"
        generated.mkdir()
        for name in GENERATED:
            (src / name).rename(generated / name)
        src.rename(Path(tmp) / "sources")
        for name in assets:
            if (ROOT / name).resolve() != ROOT / name:
                raise SystemExit(f"linked release asset: {name}")
            dest = tree / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, dest)
        if inputs != fingerprint():
            raise SystemExit("release inputs changed during the build")
        hashes = {path.relative_to(tree).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
                  for path in tree.rglob("*") if path.is_file()}
        receipt = dict(inputs=inputs, files=hashes)
        (tree / "build.json").write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
        tree.rename(out)
    print(f"Built isolated artifacts in {out}")


if __name__ == "__main__":
    main()
