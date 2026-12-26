"""GitHub-only experimental releases. Never change LAN, Latest or news."""
import base64
import hashlib
import json
import re
import urllib.request

import announcements
import common
import helper_review
import publish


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


def reserve(mode, version, blob, *, write):
    """Reserve before asking for signatures, even across abandoned stages."""
    root = common.UPDATE / "generations/builds"
    record = root / str(version)
    track = "prerelease" if mode == "prerelease" else "release"
    expected = track + " " + hashlib.sha256(blob).hexdigest()
    if any(int(p.name) > version for p in root.glob("*") if p.name.isdecimal()):
        raise SystemExit("a higher build has already been reserved")
    if record.exists():
        if record.read_text() != expected:
            raise SystemExit("build already reserved for different bytes or track")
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
