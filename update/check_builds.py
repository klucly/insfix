"""Compare isolated production builds and inspect the unsigned update in memory."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
from zipfile import ZipFile

import publish
from patch.build_paths import INPUTS, PATCH
from patch.pe import parse_pe, pe_checksum


def build(folder, pristine, models):
    mode = ["--models", models] if models else ["--client-only"]
    result = subprocess.run([sys.executable, "-B", PATCH / "build_all.py", "--pristine",
                             pristine, "--out", folder, *mode],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.returncode:
        raise SystemExit(result.stdout)
    for line in result.stdout.splitlines():
        if line.startswith(("stock models", "synthetic headers")):
            print(line)


def compare(first, second):
    for name in (publish.CLIENT, *publish.OUTER):
        data = first[name]
        if data != second[name]:
            raise SystemExit(f"builds differ for {name}")
        pe = parse_pe(data)
        if pe_checksum(data, pe["checksum_off"]) != pe["checksum"]:
            raise SystemExit(f"checksum mismatch for {name}")
        if struct.unpack_from("<II", data, pe["sec_dir"]) != (0, 0):
            raise SystemExit(f"unexpected certificate directory for {name}")
        print(f"Verified {name} ({len(data)} bytes)")
    if first != second:
        raise SystemExit("generated headers, assets or ledgers differ")


def check(pristine, models, root):
    full, repeat, client = root / "full", root / "repeat", root / "client"
    with ThreadPoolExecutor(max_workers=2) as workers:
        jobs = [workers.submit(build, path, pristine, corpus)
                for path, corpus in ((full, models), (repeat, models), (client, None))]
        for job in jobs:
            job.result()
    verified = publish.checked_build(full, full=True)
    compare(verified, publish.checked_build(repeat, full=True))
    archive = publish.build_archive(full)
    if archive != publish.build_archive(client):
        raise SystemExit("client-only and full builds produce different updates")
    expected = {"bin/client.dll": verified[publish.CLIENT],
                "html/news_home.html": verified[publish.HOME]}
    with ZipFile(BytesIO(archive)) as package:
        if package.comment != verified["LICENSE"]:
            raise SystemExit("update license differs from verified build")
        if package.namelist() != list(expected):
            raise SystemExit("unexpected update contents or order")
        for name, data in expected.items():
            if package.read(name) != data:
                raise SystemExit(f"archive differs from verified file {name}")
    print("Full builds agree and the client-only update matches the full build.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", required=True, type=Path)
    parser.add_argument("--pristine", type=Path, default=INPUTS)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="insfix-compare-") as tmp:
        check(args.pristine, args.models, Path(tmp))
