"""Release channels for incompatible upgrades and signer changes."""
import hashlib
import json
import re
import tempfile
from pathlib import Path

import common
import embed
import publish


def begin(rotate):
    """Change the *next* build's public header, never an enrollment record."""
    path = common.ROOT / "patch/upd_embed.h"
    old = common.public_keys()
    history = common.key_history()
    version, label = common.read_version()
    previous = int(re.search(r"^#define UPD_VERSION (\d+)$", path.read_text(), re.M)[1])
    if version <= previous:
        raise SystemExit("increment VERSION before generating the transition header")
    keys = common.enrollment_keys() if rotate else old
    if rotate and len(set(old).intersection(keys)) != 1:
        raise SystemExit("replace exactly one credential and retain the other to sign the transition")
    history.append((version, old))
    common.validate_history(history, keys, version)
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        header = Path(tmp) / path.name
        embed.write_key_header(header, keys, history=history)
        header.replace(path)
    embed.write_label(label, path.parent)
    print(f"Prepared transition to channel {version}. Review both generated files and VERSION.")
    print("Sign the transition release with a credential shared by both channels.")


def signing_keys(version, history, active):
    if version == common.channel(history):
        return [pair for pair in active if pair in history[-1][1]]
    return active


def pair(files, channel):
    name = common.channel_manifest(channel)
    return {name: files["manifest.json"], name + ".insig": files["manifest.json.insig"]}


def archive(target, version):
    return common.UPDATE / "generations" / "transitions" / target / str(version)


def remember(target, files):
    """Keep the exact signed pair for later releases, independent of staging."""
    version = json.loads(files["manifest.json"])["version"]
    if version != common.channel(common.key_history()):
        return
    dest = archive(target, version)
    dest.parent.mkdir(parents=True, exist_ok=True)
    if not dest.exists():
        with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
            bundle = Path(tmp) / "offer"
            bundle.mkdir()
            for name in ("manifest.json", "manifest.json.insig"):
                (bundle / name).write_bytes(files[name])
            bundle.rename(dest)
    if (dest / "manifest.json").read_bytes() != files["manifest.json"]:
        raise SystemExit("conflicting archived transition")


def routes(target, version, history, active):
    """An old channel stays pinned to its first compatible successor."""
    common.validate_history(history, active, version)
    result = {}
    channel = 0
    for i, (end, old) in enumerate(history):
        if end == version:
            break  # The release being signed supplies both aliases.
        new = history[i + 1][1] if i + 1 < len(history) else active
        folder = archive(target, end)
        files = {name: (folder / name).read_bytes() for name in ("manifest.json", "manifest.json.insig")}
        msg = files["manifest.json"]
        publish.verify(msg, files["manifest.json.insig"], set(old).intersection(new))
        offer = json.loads(msg)
        url = f"{common.DEV_BASE}/{end}.zip" if target == "dev" else common.github_zip_url(end)
        if msg != common.canonical_manifest(end, offer["label"], offer["size"], offer["sha256"], url):
            raise SystemExit(f"incompatible {target} transition for build {end}")
        if target == "dev":
            path = common.UPDATE / "generations/patches" / f"{end}.zip"
            with path.open("rb") as stream:
                if (path.stat().st_size != offer["size"]
                        or hashlib.file_digest(stream, "sha256").hexdigest() != offer["sha256"]):
                    raise SystemExit(f"missing or altered transition package {end}")
        result.update(pair(files, channel))
        channel = end
    return result


def fingerprint(targets, version, history, active):
    digest = hashlib.sha256()
    for end, keys in history:
        digest.update(end.to_bytes(4, "little"))
        for key, cred in keys:
            digest.update(key + cred)
    for target in targets:
        for name, data in routes(target, version, history, active).items():
            digest.update(target.encode() + name.encode() + hashlib.sha256(data).digest())
    return digest.hexdigest()


def add_channels(files, target, version, history, active):
    files.update(routes(target, version, history, active))
    files.update(pair(files, common.channel(history)))
    if version == common.channel(history):
        files.update(pair(files, common.channel(history[:-1])))
