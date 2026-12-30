"""Rehearse a stable upgrade from a trusted local release tag, using test keys."""
import hashlib
import io
from pathlib import Path
import re
import subprocess
import sys
import tarfile
from urllib.parse import urlsplit


def export(tag, root):
    import common

    version, label = common.read_version()
    if (not re.fullmatch(r"v[1-9][0-9]*", tag) or int(tag[1:]) >= version
            or "-pre." in label or common.key_history()):
        raise SystemExit("choose an earlier numeric stable tag and a generation-zero stable candidate")
    commit = subprocess.check_output(
        ["git", "rev-parse", "--verify", f"refs/tags/{tag}^{{commit}}"],
        cwd=common.ROOT, text=True).strip()
    print(f"Rehearsing upgrade from {tag} ({commit})")
    source = root / "previous"
    archive = subprocess.check_output(["git", "archive", "--format=tar", commit], cwd=common.ROOT)
    with tarfile.open(fileobj=io.BytesIO(archive)) as tree:
        tree.extractall(source, filter="data")
    number, old_label = (source / "update/VERSION").read_text().splitlines()
    if tag != "v" + number or "-pre." in old_label:
        raise SystemExit("tag does not match a stable source version")
    return source


def build_previous(source, pristine, models):
    # Run only in a fresh interpreter. Every project import must come from
    # the archived checkout, including the old reader, packager and helper.
    sys.path.insert(0, str(source / "update"))
    import check_builds
    import client_check
    import common
    import publish
    import selftest

    if common.ROOT != source or common.key_history():
        raise SystemExit("expected archived generation-zero sources")
    root = source.parent
    game = root / "upgrade game"
    version, label = common.read_version()
    check_builds.build(root / "prior-build", pristine, models)
    files = publish.checked_build(root / "prior-build", full=True)
    originals = {name: (pristine / name).read_bytes() for name in publish.DLLS}
    ledger = {name: digest for digest, name in (line.split() for line in
              (source / "SHA256SUMS.txt").read_text().splitlines() if line.strip())}
    for name, original in originals.items():
        if (hashlib.sha256(original).hexdigest() != ledger.get("original-" + name)
                or hashlib.sha256(files[name]).hexdigest() != ledger.get(name)):
            raise SystemExit(f"previous DLL differs from the tagged ledger for {name}")
    signers = selftest.test_signers()
    keys = [(s["pk"], s["cred"]) for s in signers]
    client_check.compile_client(root / "reader", keys, version)
    helper = publish.compile_helper(root / "upd_embed.h").read_bytes()
    package = publish.archive(files, originals, helper)
    msg = common.canonical_manifest(version, label, len(package), hashlib.sha256(package).hexdigest(),
                                    common.github_zip_url(version))
    sig = common.sign_assertion_software(msg, signers[0]["seed"], signers[0]["cred"])
    client_check.stock(game, pristine)
    (game / "InsFix.exe").write_bytes(helper)
    for suffix, data in (("json", msg), ("json.insig", sig), ("zip", package)):
        (game / "insurgency" / f"insfix-request.{suffix}").write_bytes(data)


def upgrade(source, pristine, models, expected, successor, offer, wine):
    import common
    import publish

    root = source.parent
    subprocess.run([sys.executable, "-IB", Path(__file__).resolve(), source, pristine.resolve(),
                    models.resolve()], cwd=source, check=True)
    game = root / "upgrade game"
    receipt = game / ".insfix/installed"
    wine("InsFix.exe", "update", "--request", cwd=game)
    wine("InsFix.exe", "verify", cwd=game)
    before = receipt.read_bytes()
    if (game / publish.CLIENT).read_bytes() != (root / "prior-build" / publish.CLIENT).read_bytes():
        raise SystemExit("previous helper did not install the archived client")

    version, label = common.read_version()
    msg, sig, package = offer
    web = root / "upgrade web"
    manifest = common.GITHUB_RELEASE_BASE + "/" + common.channel_manifest(0)
    for url, data in [(manifest, msg), (manifest + ".insig", sig),
                      (common.github_zip_url(version), package)]:
        path = web / urlsplit(url).path.lstrip("/")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    reader = [root / "reader", "check", game / "insurgency", web, "queued", "1"]
    direct = len(package) <= 12 << 20
    subprocess.run([*reader, str(int(direct)), label], check=True)
    if not direct:
        # The helper would fetch the body from GitHub after exit. Stay offline.
        with (game / "insurgency/insfix-request.zip").open("xb") as out:
            out.write(package)
    for suffix, data in (("json", msg), ("json.insig", sig), ("zip", package)):
        if (game / "insurgency" / f"insfix-request.{suffix}").read_bytes() != data:
            raise SystemExit(f"archived reader queued incorrect {suffix} bytes")
    wine("InsFix.exe", "update", "--request", cwd=game)
    after = len(msg).to_bytes(4, "little") + msg + sig + package
    if receipt.read_bytes() != after or (game / "InsFix.exe").read_bytes() != successor:
        raise SystemExit("archived helper did not promote the candidate and receipt")
    for name in publish.FILES:
        if (game / name).read_bytes() != expected[name]:
            raise SystemExit(f"upgrade from archived release failed for {name}")
    wine("InsFix.exe", "verify", cwd=game)
    wine("InsFix.exe", "rollback", cwd=game)
    wine("InsFix.exe", "verify", cwd=game)
    if receipt.read_bytes() != before or (game / "InsFix.exe").read_bytes() != successor:
        raise SystemExit("rollback lost the archived receipt or downgraded the candidate helper")
    print("Archived stable reader, Windows handoff and rollback passed.")


if __name__ == "__main__":
    build_previous(*map(Path, sys.argv[1:]))
