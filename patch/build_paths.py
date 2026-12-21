"""Shared file layout for standalone and isolated x86 builds."""
import os
import tempfile
from pathlib import Path

PATCH = Path(__file__).resolve().parent
ROOT = PATCH.parent
INPUTS = Path(os.environ.get("INSFIX_PRISTINE", ROOT / "pristine"))


def model_root():
    path = os.environ.get("INSFIX_MODELS")
    if not path or not Path(path).is_dir():
        raise SystemExit("set INSFIX_MODELS to a directory containing stock models or VPKs")
    return Path(path)


def write_dll(output, original, data):
    # Never follow existing links into a stock image or live installation.
    if output.resolve() != output or output == original.resolve():
        raise SystemExit(f"unsafe output path: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists() and output.stat().st_nlink != 1:
        raise SystemExit(f"refusing to replace linked output: {output}")
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        staged = Path(tmp) / output.name
        staged.write_bytes(data)
        staged.replace(output)
