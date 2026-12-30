"""Compare isolated production builds and inspect the unsigned update in memory."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

import common
import publish
import client_check
import selftest
import transitions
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


def check(pristine, models, root, wine=False, previous=None):
    full, repeat, client = root / "full", root / "repeat", root / "client"
    with ThreadPoolExecutor(max_workers=2) as workers:
        jobs = [workers.submit(build, path, pristine, corpus)
                for path, corpus in ((full, models), (repeat, models), (client, None))]
        for job in jobs:
            job.result()
    verified = publish.checked_build(full, full=True)
    compare(verified, publish.checked_build(repeat, full=True))
    if publish.checked_build(client)[publish.CLIENT] != verified[publish.CLIENT]:
        raise SystemExit("client-only and full builds produce different clients")
    archive = publish.build_archive(full, pristine)
    recovery = publish.recovery_image(archive)
    if archive != publish.build_archive(repeat, pristine):
        raise SystemExit("patch archives differ")
    if recovery != publish.recovery_image(archive):
        raise SystemExit("recovery executables differ")
    signers = selftest.test_signers()
    keys = [(s["pk"], s["cred"]) for s in signers]
    version, label = common.read_version()
    docs = publish.documents(["dev", "github"], version, label, archive, common.canonical_news([]))
    sigs = {path: common.sign_assertion_software(msg, signers[i%2]["seed"], signers[i%2]["cred"])
            for i, (path, msg) in enumerate(docs.items())}
    outputs = {t: publish.assets(t, version, archive, docs, sigs, keys) for t in ["dev", "github"]}
    for target, files in outputs.items():
        transitions.add_channels(files, target, version, [], keys)
    client_check.check_release(outputs, keys, version, pristine, verified)
    if wine:
        import check_windows
        check_windows.check(root, signers, pristine, verified, previous=previous, models=models)
    print(f"Full builds and {len(archive)}-byte updates agree. All {len(publish.FILES)} installed files match.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", required=True, type=Path)
    parser.add_argument("--pristine", type=Path, default=INPUTS)
    parser.add_argument("--wine", action="store_true", help="also exercise the Win32 handoff headlessly")
    parser.add_argument("--from-stable", metavar="TAG",
                        help="also build a trusted local stable tag and rehearse its upgrade under Wine")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="insfix-compare-") as tmp:
        previous = None
        if args.from_stable:
            import check_previous
            previous = check_previous.export(args.from_stable, Path(tmp))
        check(args.pristine, args.models, Path(tmp), args.wine or bool(previous), previous)
