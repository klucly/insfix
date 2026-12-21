"""Compare the production Rust object with the last C browser revision."""
from pathlib import Path
import os
import statistics
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT))
from patch import build

BASELINE = "5ffd196d46b0f124f993522b14470a76f8400de6"


def run(*args, cwd=None, env=None):
    result = subprocess.run(args, cwd=cwd, env=env, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    if result.returncode:
        raise SystemExit(result.stdout or f"{args[0]} exited with {result.returncode}")
    return result.stdout


def compile_objects(work):
    objects = []
    for name in ("browser", "browser_pool", "browser_home", "browser_cache"):
        source = work / (name + ".c")
        source.write_text(run("git", "show", f"{BASELINE}:patch/{source.name}", cwd=ROOT))
        obj = source.with_suffix(".o")
        run(*build.CC, "-c", source, "-o", obj)
        objects.append(obj)
    c = work / "reference.o"
    run("ld", "-m", "elf_i386", "-r", *objects, "-o", c)
    symbols = [line.split()[-1] for line in run("nm", "-g", "--defined-only", c).splitlines()
               if " T " in line]
    run("objcopy", "--redefine-sym=spam_hit=c_spam_hit", *(f"--redefine-sym={f}=c_{f}" for f in symbols), c)
    rust = work / "runtime.o"
    build.compile_rust(rust)
    return c, rust


def benchmark(work, renamed, rust):
    cpu = min(os.sched_getaffinity(0))
    print("CPU", cpu)
    for first, second in ((renamed, rust), (rust, renamed)):
        exe = work / "compare"
        run("gcc", "-m32", "-O2", "-no-pie", "-Wall", "-Wextra", "-Werror",
            "-I", build.PATCH, HERE / "compare.c", HERE / "tables.c",
            first, second, "-Wl,--gc-sections", "-o", exe)
        print("Link order:", first.name, second.name)
        output = run("taskset", "-c", str(cpu), exe, *sys.argv[1:])
        print(output, end="")
        if "--check" in sys.argv:
            break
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
        benchmark(work, c, rust)
