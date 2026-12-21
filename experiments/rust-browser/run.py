"""Run a disposable C/Rust comparison. The checkout remains the C reference."""
from pathlib import Path
import hashlib
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT))
from patch import build

TARGET = "i586-unknown-linux-gnu"
FUNCTIONS = ("browser_matches", "browser_humans", "browser_flag_rejects")


def run(*args, cwd=None, env=None):
    result = subprocess.run(args, cwd=cwd, env=env, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    if result.returncode:
        raise SystemExit(result.stdout or f"{args[0]} exited with {result.returncode}")
    return result.stdout


def compile_objects(work):
    c = work / "c.o"
    rust = work / "rust.o"
    run(*build.CC, "-c", ROOT / "patch/browser.c", "-o", c)
    run("rustc", "--edition=2024", "--crate-type=lib", "--emit=obj", "--target", TARGET,
        "-Copt-level=s", "-Cpanic=abort", "-Crelocation-model=pic", "-Coverflow-checks=yes",
        "-Dwarnings", HERE / "browser.rs", "-o", rust)
    build.check_relocations([c, rust])
    for obj in (c, rust):
        symbols = {line.split()[-1] for line in run("nm", "-u", obj).splitlines()}
        if symbols - {"_GLOBAL_OFFSET_TABLE_", "browser_compare"}:
            raise SystemExit(f"unexpected imports in {obj.name}: {symbols}")
    return c, rust


def replace_once(path, original, replacement):
    text = path.read_text()
    if text.count(original) != 1:
        raise SystemExit(f"review compiler integration in {path.name}")
    path.write_text(text.replace(original, replacement))


def client(work, name, rust=None):
    tree = work / name
    patch = tree / "patch"
    shutil.copytree(ROOT / "patch", patch, ignore=shutil.ignore_patterns("__pycache__"))
    # Replay imports the checkout's updater helpers for resource generation.
    (tree / "update").symlink_to(ROOT / "update", target_is_directory=True)
    env = dict(os.environ, INSFIX_PRISTINE=str(build.INPUTS.resolve()))
    env.pop("SBX_ORIGINAL", None)
    if rust is not None:
        # Only temporary copies of these two compiler invocations change.
        # Install the identical object in both links under the usual object name.
        (patch / "pilot.o").write_bytes(rust.read_bytes())
        command = 'run(CC + ["-c", "-o", str(obj), str(PATCH / name)])'
        replace_once(patch / "build.py", command,
                     'if name == "browser.c":\n'
                     '            obj.write_bytes((PATCH / "pilot.o").read_bytes())\n'
                     '        else:\n            ' + command)
        replace_once(patch / "test_browser.py", '    subprocess.run(build.CC + ["-c", *sources],',
                     '    (work / "browser.o").write_bytes((build.PATCH / "pilot.o").read_bytes())\n'
                     '    subprocess.run(build.CC + ["-c", *(s for s in sources if s.name != "browser.c")],')
    python = [sys.executable, "-B"]
    print(name, run(*python, "patch/test_browser.py", cwd=tree, env=env).strip(), flush=True)
    run(*python, "patch/build.py", "--source-root", ROOT, cwd=tree, env=env)
    log = (tree / "BYTELOG.md").read_text()
    sizes = dict(re.findall(r'\| `([\w. ]+)` \| (\d+) \|', log))
    sections = dict(re.findall(r'Section `(\.\w+)` .*?bytes `(\d+)`', log))
    dll = (tree / "insurgency/bin/client.dll").read_bytes()
    digest = hashlib.sha256(dll).hexdigest()
    if name == "C" and digest not in (ROOT / "SHA256SUMS.txt").read_text():
        print("Note: local C build differs from checkout ledger")
    print(name, "browser.o", sizes["browser.o"], "padding", sizes.get("linker padding", "0"),
          sections, "DLL", len(dll), digest, flush=True)


def benchmark(work, c, rust):
    renamed = work / "reference.o"
    run("objcopy", *(f"--redefine-sym={f}=c_{f}" for f in FUNCTIONS), c, renamed)
    cpu = min(os.sched_getaffinity(0))
    print("CPU", cpu)
    for first, second in ((renamed, rust), (rust, renamed)):
        exe = work / "compare"
        run("gcc", "-m32", "-O2", "-no-pie", "-Wall", "-Wextra", "-Werror",
            HERE / "compare.c", first, second, "-o", exe)
        print("Link order:", first.name, second.name)
        output = run("taskset", "-c", str(cpu), exe)
        print(output, end="")
        summarize(output)


def summarize(output):
    for kind in ("match", "numeric"):
        pairs = [tuple(map(float, line.split()[1:])) for line in output.splitlines()
                 if line.startswith(kind + " ")]
        c_ns, rust_ns = map(statistics.median, zip(*pairs))
        deltas = [100 * (b / a - 1) for a, b in pairs]
        quartiles = statistics.quantiles(deltas, n=4, method="inclusive")
        print(f"{kind}: median C {c_ns:.3f} ns, Rust {rust_ns:.3f} ns, "
              f"paired change p25/50/75 (%) {[round(q, 2) for q in quartiles]}")


if __name__ == "__main__":
    print(run("rustc", "-V").strip(), run("gcc", "-dumpfullversion").strip())
    with tempfile.TemporaryDirectory(prefix="insfix-rust-") as folder:
        work = Path(folder)
        c, rust = compile_objects(work)
        client(work, "C")
        client(work, "Rust", rust)
        benchmark(work, c, rust)
