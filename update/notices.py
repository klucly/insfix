"""Collect redistribution notices from the locked Windows build inputs."""
import argparse
import hashlib
import html
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
UPDATER = ROOT / "updater"
NAME = "THIRD_PARTY_NOTICES.txt"
TARGET = "i686-pc-windows-gnu"


def build_id():
    digest = hashlib.sha256()
    for name in ("Cargo.toml", "Cargo.lock"):
        digest.update((UPDATER / name).read_bytes())
    return "Updater dependency inputs SHA-256 " + digest.hexdigest()


def checked():
    data = (ROOT / NAME).read_bytes()
    if build_id().encode() not in data.splitlines()[:5]:
        raise SystemExit("updater dependencies changed, regenerate and review " + NAME)
    return data


def output(*cmd):
    return subprocess.check_output(cmd, cwd=UPDATER, text=True).strip()


def generate(mingw):
    metadata = json.loads(output("cargo", "metadata", "--format-version", "1", "--locked",
                                 "--offline", "--filter-platform", TARGET))
    rust = output("rustc", "--version")
    docs = Path(output("rustc", "--print", "sysroot")) / "share/doc/rust"
    parts = [
        "InsFix third-party notices", build_id(), rust, "",
        "InsFix's BSD 3-Clause license applies to the project's original work.",
        "New World Interactive's game content remains subject to its own terms.",
        "For the included Insurgency menu layouts and other game content, the",
        "mod distribution incorporates the NWI supplemental agreement by reference.",
        "https://store.steampowered.com/eula/447820_eula_0",
        "https://store.steampowered.com/subscriber_agreement/",
        "The noncommercial mod grant excludes game software code.",
        "See DISTRIBUTION.md in the source tree for scope and open questions.",
        "",
        "TweetNaCl by Daniel J. Bernstein and contributors is in the public domain.",
        "",
        "Windows updater dependencies", "============================",
        "Includes build tools and optional dependencies reported by Cargo.",
        "Repeated texts are printed once and referenced by number.", "",
    ]
    texts = {}

    def reference(data):
        text = "\n".join(line.rstrip() for line in data.strip().splitlines())
        if not text:
            raise SystemExit("empty license text")
        return f"[{texts.setdefault(text, len(texts) + 1)}]"

    for pkg in sorted(metadata["packages"], key=lambda p: (p["name"], p["version"])):
        if pkg["id"] == metadata["resolve"]["root"]:
            continue
        base = Path(pkg["manifest_path"]).parent
        files = sorted(f for f in base.rglob("*") if f.is_file() and
                       f.name.lower().startswith(("license", "licence", "copyright", "copying",
                                                  "notice", "unlicense")))
        if not pkg["license"] or not files:
            raise SystemExit("review license files for " + pkg["name"])
        parts.append(f"{pkg['name']} {pkg['version']} ({pkg['license']})")
        parts.extend(f"  {f.relative_to(base).as_posix()} {reference(f.read_text())}" for f in files)
    parts += ["", "MinGW-w64 runtime " + reference(mingw.read_text()), "",
              "Rust standard library", "====================="]
    for name in ("MIT", "Apache-2.0", "BSD-2-Clause", "Unicode-3.0"):
        parts.append(name + " " + reference((docs / "licenses" / (name + ".txt")).read_text()))
    # The compiler's library report contains a separate notice per dependency.
    # Keep each attribution while sharing identical license bodies.
    report = (docs / "COPYRIGHT-library.html").read_text()
    if "<pre>" not in report or "Copyright notices for The Rust Standard Library" not in report:
        raise SystemExit("review the rustc library notice format")
    report = re.sub(r"<pre>(.*?)</pre>", lambda m: reference(html.unescape(m[1])), report, flags=re.S)
    lines = html.unescape(re.sub(r"<[^>]+>", "", report)).splitlines()
    parts += [line.strip() for line in lines if line.strip()]
    for text, n in texts.items():
        parts.extend(["", f"[{n}]", text])
    return ("\n".join(parts) + "\n").encode("utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mingw", type=Path, required=True, help="COPYING.MinGW-w64-runtime.txt")
    parser.add_argument("--write", action="store_true", help="replace the checked-in notices")
    args = parser.parse_args()
    result = generate(args.mingw)
    if args.write:
        (ROOT / NAME).write_bytes(result)
    elif checked() != result:
        raise SystemExit("notices differ, regenerate and review " + NAME)
    print(f"{NAME} verified ({len(result)} bytes)")
