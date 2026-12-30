"""GitHub-only experimental releases. Never change LAN, Latest or news."""
import base64
import hashlib
import json
import re
import subprocess
import urllib.request

import announcements
import common
import helper_review
import publish

# Last public build before reservations were introduced.
BASE_BUILD = 48


def validate(mode, version, label):
    if version >= 0xffffffff:
        raise SystemExit("reserve a higher build for recovery")
    if mode == "prerelease":
        if not re.fullmatch(r".+-pre\.[1-9][0-9]*", label):
            raise SystemExit("prerelease label must end in -pre.N")
        if version <= common.channel(common.key_history()):
            raise SystemExit("publish transitions on stable first")
    elif "-pre." in label:
        raise SystemExit("prerelease labels require prerelease mode")


def published_builds():
    tags = subprocess.check_output(["git", "-C", str(common.ROOT), "tag", "--list", "v*"], text=True)
    return {int(t[1:]) for t in tags.splitlines() if re.fullmatch(r"v[1-9][0-9]*", t)}


def high_water():
    generations = common.UPDATE / "generations"
    reserved = {int(p.name) for p in (generations / "builds").glob("*") if p.name.isdecimal()}
    archives = {int(p.stem) for root in (generations / "patches", generations / "packages", common.UPDATE / "dev")
                for p in root.glob("*.zip") if p.stem.isdecimal()}
    known = published_builds() | archives | reserved
    if not known or max(known) < BASE_BUILD:
        raise SystemExit("fetch release tags or restore local build history before allocating a build")
    # A stray large tag or archive must not silently raise the limit.
    latest = max(known)
    if sum(BASE_BUILD < n <= latest for n in known) != latest - BASE_BUILD:
        raise SystemExit(f"gap in build history after v{BASE_BUILD}, fetch tags and restore reservations")
    return latest


def check_number(version):
    latest = high_water()
    if version >= 0xffffffff:
        raise SystemExit("reserve a higher build for recovery")
    if version < latest:
        raise SystemExit("a higher build has already been reserved")
    if version > latest + 1:
        raise SystemExit(f"unexpected build jump from {latest} to {version}, use {latest + 1}")
    if version == latest and not (common.UPDATE / "generations/builds" / str(version)).is_file():
        raise SystemExit(f"build {version} already exists without a matching reservation, use {latest + 1}")


def reserve(mode, version, blob, *, write, required=False):
    """Reserve before asking for signatures, even across abandoned stages."""
    root = common.UPDATE / "generations/builds"
    record = root / str(version)
    track = "prerelease" if mode == "prerelease" else "release"
    expected = track + " " + hashlib.sha256(blob).hexdigest()
    check_number(version)
    if record.exists():
        if record.read_text() != expected:
            raise SystemExit("build already reserved for different bytes or track")
    elif required:
        raise SystemExit("missing build reservation, restore the signing history")
    elif write:
        root.mkdir(parents=True, exist_ok=True)
        with record.open("x") as out:
            out.write(expected)


def stable(call, version):
    """Require the reviewed helper of a real, already published stable build."""
    latest = call("GET", "/releases/latest")
    tag = latest["tag_name"]
    if (latest["draft"] or latest["prerelease"] or not re.fullmatch(r"v[1-9][0-9]*", tag)
            or not common.channel(common.key_history()) <= int(tag[1:]) < version):
        raise SystemExit("need an earlier compatible stable release")
    ref = call("GET", "/git/ref/tags/" + tag)["object"]
    if ref["type"] != "commit":
        raise SystemExit("expected a stable release commit")
    baseline = call("GET", "/contents/update/helper_review.json?ref=" + ref["sha"])
    if json.loads(base64.b64decode(baseline["content"])) != json.loads(helper_review.BASELINE.read_text()):
        raise SystemExit("release this reviewed updater on stable before prereleasing")
    return latest["id"], tag, ref["sha"]


def confirm_public(base, files):
    # Anonymous downloads exercise the same public path used by the helper.
    for name, expected in files.items():
        with urllib.request.urlopen(base + "/" + name, timeout=90) as response:
            if hashlib.file_digest(response, "sha256").digest() != hashlib.sha256(expected).digest():
                raise SystemExit(f"public bytes differ for {name}, retry promotion after propagation")


def advance(files, api, token):
    doc = json.loads(files["manifest.json"])
    name = common.channel_manifest(doc["generation"])
    pair = {name + suffix: files["manifest.json" + suffix] for suffix in ("", ".insig")}

    def check_previous(entries, call):
        paths = {entry["path"]: entry["sha"] for entry in entries}
        old = next((p for p in paths if re.fullmatch(r"g[0-9]+-manifest.json", p)), None)
        if not old or set(paths) != {old, old + ".insig"}:
            raise SystemExit("unexpected prerelease branch files")

        def get(path):
            return base64.b64decode(call("GET", "/blobs/" + paths[path])["content"])

        msg = get(old)
        prior = json.loads(msg)
        keys = common.load_fido_keys()
        for end, previous in common.key_history():
            if prior["version"] < end:
                keys = previous
                break
        publish.verify(msg, get(old + ".insig"), keys)
        if (prior.get("track") != "prerelease" or old != common.channel_manifest(prior["generation"])
                or prior["version"] > doc["version"]
                or (prior["version"] == doc["version"] and msg != files["manifest.json"])):
            raise SystemExit("refusing stale or conflicting prerelease")

    announcements.upload(pair, api, token, branch_name=common.PRERELEASE_BRANCH,
                         check_previous=check_previous)
    confirm_public(f"https://raw.githubusercontent.com/{common.GITHUB_REPO}/refs/heads/{common.PRERELEASE_BRANCH}", pair)
