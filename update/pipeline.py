#!/usr/bin/env python3
"""Prepare, sign, verify and promote InsFix releases. See RELEASES.md."""
import fcntl
import hashlib
import tempfile
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import announcements
import common
import helper_review
import hotfix
import publish
import prerelease
import publication_lock
import notices
import transitions


def targets_for(mode):
    if mode == "prerelease":
        return [mode]
    if mode == "dev":
        return ["dev"]
    if mode in ("all", "hotfix"):
        return ["dev", "github"]
    raise SystemExit("usage: python3 update/pipeline.py dev|all|prerelease|hotfix")


def build_full(folder):
    from patch.build_paths import model_root
    subprocess.run([sys.executable, "-B", str(common.ROOT / "patch/build_all.py"),
                    "--models", str(model_root()), "--out", str(folder)], cwd=common.ROOT, check=True)


def release_archive(build=None):
    if build is not None:
        return publish.build_archive(build)
    with tempfile.TemporaryDirectory(prefix="insfix-release-") as tmp:
        folder = Path(tmp) / "build"
        build_full(folder)
        return publish.build_archive(folder)


def _git(*args):
    return subprocess.check_output(
        ["git", "-C", str(common.ROOT), *args],
        text=True,
    ).strip()


def read_changes(path):
    file = Path(path)
    if not file.is_file():
        raise SystemExit(f"changelog file is missing: {path}")
    text = file.read_text(encoding="utf-8")
    if text.startswith("\ufeff"):
        raise SystemExit("changelog file has a byte-order mark")
    text = text.replace("\r\n", "\n").replace("\r", "\n").strip()
    if not text:
        raise SystemExit("changelog file is empty")
    for ch in text:
        o = ord(ch)
        if ch in "\n\t":
            continue
        if o < 32 or o == 127:
            raise SystemExit("changelog file has a control character")
    return text


def _ignore_path(path):
    if not path:
        return None
    try:
        return str(Path(path).resolve().relative_to(common.ROOT))
    except ValueError:
        return None


def require_release_commit(changes_path, branch="dev", *, preparing=True):
    """Check the pushed, reviewed release source and VERSION."""
    skip = set()
    ignored = _ignore_path(changes_path)
    if ignored:
        if ignored != "CHANGES.txt":
            raise SystemExit("use root CHANGES.txt or a changelog outside the checkout")
        skip.add(ignored)
    dirty = []
    for line in subprocess.check_output(
        ["git", "-C", str(common.ROOT), "status", "--porcelain"], text=True
    ).splitlines():
        path = line[3:]
        if path in skip:
            continue
        dirty.append(path)
    if dirty:
        raise SystemExit(
            f"commit these on {branch} before publishing:\n" + "\n".join(dirty)
        )
    # On resume the branch may have moved since successful publication.
    # The live branch is checked under the lock before any new release.
    if preparing and _git("rev-parse", "HEAD") != _git("rev-parse", "origin/" + branch):
        raise SystemExit(f"push {branch} before publishing")
    if _git("rev-parse", "--abbrev-ref", "HEAD") != branch:
        raise SystemExit(f"expected release branch {branch}")
    version, label = common.read_version()
    shown = _git("show", "HEAD:update/VERSION")
    lines = [item for item in shown.splitlines() if item.strip()]
    if lines != [str(version), label]:
        raise SystemExit(f"update/VERSION on {branch} does not match this checkout")



def _token():
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if not token:
        raise SystemExit("set GH_TOKEN or GITHUB_TOKEN in your release environment")
    return token


def _api(method, url, token, payload=None, body=None, content_type=None):
    data = body
    headers = {
        "Authorization": "Bearer " + token,
        "Accept": "application/vnd.github+json",
        "User-Agent": "insfix",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=90) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", "replace")
        try:
            message = json.loads(raw).get("message", "")
        except json.JSONDecodeError:
            message = "unparsed error"
        raise SystemExit(f"GitHub {method} failed ({err.code}): {message}") from None


def upload_github(info, files, api=_api):
    token = _token()
    repo = common.GITHUB_REPO
    base = f"https://api.github.com/repos/{repo}"
    tag = common.github_tag(info["version"])
    sha = info["commit"]

    def call(method, path, **kwargs):
        return api(method, base + path, token, **kwargs)

    def check_order(name):
        if re.fullmatch(r"v[0-9]+", name) and int(name[1:]) > info["version"]:
            raise SystemExit("a newer GitHub build already exists")

    def remote_state():
        for ref in call("GET", "/git/matching-refs/tags/v"):
            name = ref["ref"].removeprefix("refs/tags/")
            check_order(name)
            if name == tag and ref["object"]["sha"] != sha:
                raise SystemExit("existing tag points elsewhere")
        page = 1
        matches = []
        while True:
            releases = call("GET", f"/releases?per_page=100&page={page}")
            for item in releases:
                check_order(item["tag_name"])
                if item["tag_name"] == tag:
                    matches.append(item)
            if len(releases) < 100:
                return matches
            page += 1

    preview = info.get("mode") == "prerelease"
    before = prerelease.stable(call, info["version"]) if preview else None
    if info.get("hotfix"):
        before = hotfix.check_remote(info, call)
    matches = remote_state()
    if len(matches) > 1:
        raise SystemExit("ambiguous releases for " + tag)

    def check_branch_head():
        branch = "hotfix" if info.get("hotfix") else "dev"
        if call("GET", "/git/ref/heads/" + branch)["object"]["sha"] != sha:
            raise SystemExit(f"remote {branch} branch moved, review release source again")

    # A matching already-published release can finish interrupted follow-up
    # work. New drafts and publication must use the current remote branch.
    if not matches or matches[0]["draft"]:
        check_branch_head()
    expected = dict(tag_name=tag, target_commitish=sha, name=info["label"],
                    body=info["changes"], prerelease=preview)
    release = matches[0] if matches else call("POST", "/releases", payload=dict(expected, draft=True))
    release_id = release["id"]
    path = f"/releases/{release_id}"

    def check_release(item, draft):
        if item["id"] != release_id or item["draft"] is not draft:
            raise SystemExit(f"unexpected {tag} release ID or draft state")
        for key, value in expected.items():
            actual = item.get(key)
            if key == "body" and isinstance(actual, str):
                actual = actual.replace("\r\n", "\n")
            if actual != value:
                raise SystemExit(f"conflicting {tag} release field {key}")

    draft = not matches or release["draft"]
    check_release(release, draft)

    def checked_assets(*, clean_starters=False):
        found = set()
        page = 1
        assets = []
        while True:
            batch = call("GET", path + f"/assets?per_page=100&page={page}")
            assets.extend(batch)
            if len(batch) < 100:
                break
            page += 1
        for asset in assets:
            name = asset["name"]
            if name not in files or name in found:
                raise SystemExit(f"unexpected release asset {name}")
            data = files[name]
            if clean_starters and asset["state"] == "starter" and asset["size"] == 0:
                call("DELETE", f"/releases/assets/{asset['id']}")
                continue
            if (asset["state"] != "uploaded" or asset["size"] != len(data)
                    or asset.get("digest") != "sha256:" + hashlib.sha256(data).hexdigest()):
                raise SystemExit(f"conflicting or unverifiable release asset {name}")
            found.add(name)
        return found

    existing = checked_assets(clean_starters=draft)
    for name, data in files.items():
        if name in existing:
            continue
        if not draft:
            raise SystemExit("incomplete public release, refusing to mutate it")
        url = f"https://uploads.github.com/repos/{repo}{path}/assets?"
        api("POST", url + urllib.parse.urlencode({"name": name}), token,
            body=data, content_type="application/octet-stream")
    if draft:
        current = remote_state()
        if len(current) != 1:
            raise SystemExit("GitHub draft changed during upload")
        check_release(current[0], True)
        if preview and prerelease.stable(call, info["version"]) != before:
            raise SystemExit("stable Latest changed during upload")
        if info.get("hotfix") and hotfix.check_remote(info, call) != before:
            raise SystemExit("stable Latest changed during upload")
        check_branch_head()
        if checked_assets() != set(files):
            raise SystemExit("draft incomplete")
        # Re-read by ID immediately before publication, after all other preflight calls.
        check_release(call("GET", path), True)
        flags = {"draft": False, "prerelease": preview, "make_latest": "false" if preview else "true"}
        check_release(call("PATCH", path, payload=flags), False)
    # Also verify resumed publications before advancing news, LAN or the preview feed.
    check_release(call("GET", path), False)
    ref = call("GET", "/git/ref/tags/" + tag)["object"]
    if ref["type"] != "commit" or ref["sha"] != sha:
        raise SystemExit(f"published tag {tag} does not point to the reviewed commit")
    if checked_assets() != set(files):
        raise SystemExit(f"incomplete published release {tag}")
    if preview:
        if prerelease.stable(call, info["version"]) != before:
            raise SystemExit("cannot confirm unchanged stable Latest")
        prerelease.confirm_public(f"{common.GITHUB_RELEASES}/download/{tag}", files)
    elif info.get("hotfix"):
        if hotfix.check_remote(info, call) != (release_id, tag, sha):
            raise SystemExit("hotfix not confirmed as Latest")
    else:
        check_release(call("GET", "/releases/latest"), False)
    print(f"GitHub release {tag} complete")


def stage_root():
    return common.UPDATE / "staging"


def stage():
    return stage_root() / "pending"


def check_source(mode, changelog, base, *, preparing=True):
    if mode == "hotfix":
        require_release_commit(changelog, branch="hotfix", preparing=preparing)
        return hotfix.pin(base or "", _git)
    if mode != "dev":
        require_release_commit(changelog, preparing=preparing)
    return None


def prepare(mode, changelog=None, build=None, *, base=None):
    targets = targets_for(mode)
    changes = read_changes(changelog) if mode != "dev" else None
    pinned = check_source(mode, changelog, base)
    credentials = key_set()
    head = _git("rev-parse", "HEAD")
    version, label = common.read_version()
    preview = mode == "prerelease"
    prerelease.validate(mode, version, label)
    prerelease.check_number(version)
    channels = transitions.fingerprint([] if preview else targets, version, common.key_history(), common.load_fido_keys())
    reviewed = helper_review.check(building=True)
    blob = release_archive(build)
    if helper_review.check(building=True) != reviewed:
        raise SystemExit("updater review changed during preparation")
    news = None
    if not preview:
        news = (common.news_with_changes(label, changes) if changes
                else common.canonical_news(common.load_news()))
    docs = publish.documents(targets, version, label, blob, news)
    check_dev({"manifest.json": docs[f"{targets[0]}/manifest.json"], f"{version}.zip": blob}, preview=preview)
    prerelease.reserve(mode, version, blob, write=False)
    if key_set() != credentials:
        raise SystemExit("signing records changed during preparation")
    info = dict(helper_review=reviewed, key_set=credentials, channels=channels, mode=mode,
                version=version, label=label, commit=head, changes=changes,
                changelog=_ignore_path(changelog), source_news=None if preview else source_news_hash())
    if pinned != check_source(mode, changelog, base):
        raise SystemExit("hotfix source changed during preparation")
    if pinned:
        info["hotfix"] = pinned
    if _git("rev-parse", "HEAD") != head:
        raise SystemExit("HEAD changed during preparation")
    root = stage_root()
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        folder = Path(tmp) / "bundle"
        folder.mkdir()
        if "github" in targets:
            recovery = publish.recovery_image(blob)
            info["recovery_sha256"] = hashlib.sha256(recovery).hexdigest()
            (folder / publish.RECOVERY).write_bytes(recovery)
        (folder / "plan.json").write_text(json.dumps(info))
        (folder / f"{version}.zip").write_bytes(blob)
        for name, data in docs.items():
            dest = folder / name
            dest.parent.mkdir(exist_ok=True)
            dest.write_bytes(data)
        # Retain prior signed work for recovery, never edit a served directory.
        identity = hashlib.sha256((folder / "plan.json").read_bytes() + blob +
                                  b"".join(docs.values())).hexdigest()
        bundle = root / identity
        if not bundle.exists():
            folder.rename(bundle)
        switch(stage(), bundle)
    print(f"Prepared {mode} version {version} in {bundle}")
    print("Next: python3 update/pipeline.py sign /dev/hidrawN")


def key_set():
    return hashlib.sha256(b"".join(pk + cred for pk, cred in common.load_fido_keys())).hexdigest()


def source_news_hash():
    return announcements.history_hash()


def switch(link, dest):
    tmp = link.with_name(link.name + ".new")
    tmp.unlink(missing_ok=True)
    tmp.symlink_to(dest.relative_to(link.parent))
    tmp.replace(link)


def load_stage():
    folder = stage().resolve(strict=True)
    raw = (folder / "plan.json").read_bytes()
    info = json.loads(raw)
    version, label = common.read_version()
    if info.get("helper_review") != helper_review.check():
        raise SystemExit("updater review changed since preparation, prepare a new bundle")
    if info["key_set"] != key_set():
        raise SystemExit("public credentials changed since preparation")
    if (version, label) != (info["version"], info["label"]):
        raise SystemExit("VERSION changed since preparation")
    if info["mode"] == "hotfix":
        changes = info["changelog"]
        if check_source("hotfix", common.ROOT / changes if changes else None,
                        info["hotfix"]["tag"], preparing=False) != info["hotfix"]:
            raise SystemExit("hotfix base changed")
    preview = info["mode"] == "prerelease"
    prerelease.validate(info["mode"], version, label)
    if info["commit"] != _git("rev-parse", "HEAD") or (not preview and info["source_news"] != source_news_hash()):
        raise SystemExit("commit or news changed since preparation")
    targets = targets_for(info["mode"])
    routes = transitions.fingerprint([] if preview else targets, version, common.key_history(), common.load_fido_keys())
    if info.get("channels") != routes:
        raise SystemExit("transition routes changed since preparation")
    blob = (folder / f"{version}.zip").read_bytes()
    news = None if preview else (folder / "news.json").read_bytes()
    docs = publish.documents(targets, version, label, blob, news)
    if hashlib.sha256(raw + blob + b"".join(docs.values())).hexdigest() != folder.name:
        raise SystemExit("staged contents changed")
    for name, data in docs.items():
        if (folder / name).read_bytes() != data:
            raise SystemExit(f"staged {name} changed")
    if "github" in targets:
        staged_recovery(folder, info)
    return folder, info, blob, docs


def staged_recovery(folder, info):
    image = (folder / publish.RECOVERY).read_bytes()
    if hashlib.sha256(image).hexdigest() != info["recovery_sha256"]:
        raise SystemExit("staged recovery image changed")
    return image


def sign_documents(folder, docs, device, keys):
    from sign_manifest import sign
    for name, data in docs.items():
        dest = folder / (name + ".insig")
        print(f"Checking {name}", flush=True)
        if dest.exists():
            publish.verify_document(name, data, dest.read_bytes(), keys)
            continue
        header = publish.signature_header(name, data)
        assertion = header + sign(header or data, device)
        publish.verify_document(name, data, assertion, keys)
        tmp = dest.with_suffix(".insig.new")
        tmp.write_bytes(assertion)
        tmp.replace(dest)


def sign_stage(device):
    folder, info, blob, docs = load_stage()
    prerelease.reserve(info["mode"], info["version"], blob, write=True)
    print(f"Signing {info['mode']} version {info['version']} ({info['label']})")
    sign_documents(folder, docs, device,
                   transitions.signing_keys(info["version"], common.key_history(), common.load_fido_keys()))
    print("Signed. Run python3 update/pipeline.py verify, then promote.")


def verified():
    folder, info, blob, docs = load_stage()
    keys = common.load_fido_keys()
    history = common.key_history()
    allowed = transitions.signing_keys(info["version"], history, keys)
    signatures = {name: (folder / (name + ".insig")).read_bytes() for name in docs}
    outputs = {t: publish.assets(t, info["version"], blob, docs, signatures, allowed)
               for t in targets_for(info["mode"])}
    prerelease.reserve(info["mode"], info["version"], blob, write=False, required=True)
    import client_check
    if info["mode"] == "prerelease":
        client_check.check_prerelease(outputs["prerelease"], keys, info["version"], history)
    else:
        for target, files in outputs.items():
            transitions.add_channels(files, target, info["version"], history, keys)
        client_check.check_release(outputs, keys, info["version"], history=history)
    if "github" in outputs:
        outputs["github"][publish.RECOVERY] = staged_recovery(folder, info)
    print(f"Verified {info['mode']} version {info['version']}")
    return info, outputs


def check_dev(files, *, preview=False):
    version = json.loads(files["manifest.json"])["version"]
    current = common.UPDATE / "current"
    if not current.exists():
        current = common.UPDATE / "dev"
    old = current / "manifest.json"
    if old.exists() and json.loads(old.read_bytes())["version"] > version:
        raise SystemExit("refusing dev downgrade")
    for folder in (common.UPDATE / "dev", common.UPDATE / "generations" / "packages",
                   common.UPDATE / "generations" / "patches"):
        path = folder / f"{version}.zip"
        if path.exists() and (preview or path.read_bytes() != files[path.name]):
            raise SystemExit("version already used for different bytes, increment VERSION")


def promote_dev(files):
    check_dev(files)
    version = json.loads(files["manifest.json"])["version"]
    if publish.check_archive(files[f"{version}.zip"]) != files["InsFix.exe"]:
        raise SystemExit("updater differs from the signed archive")
    if files.get(notices.NAME) != notices.checked():
        raise SystemExit("missing or outdated third-party notices")
    root = common.UPDATE / "generations"
    packages = root / "patches"
    packages.mkdir(parents=True, exist_ok=True)
    identity = hashlib.sha256(b"".join(files[n] for n in sorted(files))).hexdigest()
    dest = root / identity
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        work = Path(tmp) / "bundle"
        work.mkdir()
        for name, data in files.items():
            (work / name).write_bytes(data)
        if not dest.exists():
            work.rename(dest)
        for name, data in files.items():
            if (dest / name).read_bytes() != data:
                raise SystemExit("stored generation differs from verified files")
            if name.endswith(".zip") and not (packages / name).exists():
                os.link(dest / name, packages / name)
        switch(common.UPDATE / "current", dest)
    print(f"Dev promoted {identity}")


def public_lock():
    return publication_lock.Lock(_api, _token()).hold()


def check_remote_news(source, files):
    announcements.check_remote(source, files["news.json"], _api, _token())


def upload_news(files):
    announcements.upload(files, _api, _token())


def save_news(data):
    tmp = common.NEWS_FILE.with_suffix(".json.new")
    tmp.write_bytes(data)
    tmp.replace(common.NEWS_FILE)
    print("Review and commit update/news.json before the next release.")


def news_command(args):
    pending = stage_root() / "pending-news"
    if len(args) in (1, 3) and args[0] in announcements.DESTINATIONS:
        data = (common.news_with_changes(args[1], read_changes(args[2])) if len(args) == 3
                else common.canonical_news(common.load_news()))
        # Explicit edits replace the checked-in history. Pin that base in the
        # plan separately from the edited file used for local change checks.
        previous = None
        if len(args) == 1 and args[0] != "dev":
            posts = json.loads(_git("show", "HEAD:update/news.json"))["posts"]
            previous = hashlib.sha256(common.canonical_news(posts)).hexdigest()
        folder = announcements.prepare(stage_root(), args[0], data, key_set(), previous=previous)
        switch(pending, folder)
        print(f"Prepared {args[0]} announcements in {folder}. Review news.json before signing.")
        return
    if args not in (["verify"], ["promote"], ["status"]) and not (len(args) == 2 and args[0] == "sign"):
        raise SystemExit("usage: pipeline.py news dev|github|all [TITLE MESSAGE.txt] | sign DEVICE | verify | promote | status")
    if not pending.is_dir():
        raise SystemExit("no pending announcements, prepare news first")
    folder = pending.resolve(strict=True)
    destination, data, previous = announcements.load(folder, key_set())
    print(f"{destination} announcements, {len(data)} bytes in {folder}")
    if args[0] == "sign":
        sign_documents(folder, {"news.json": data}, args[1], common.load_fido_keys())
        return
    signature = folder / "news.json.insig"
    if args == ["status"] and not signature.is_file():
        print("Unsigned")
        return
    files = {"news.json": data, "news.json.insig": signature.read_bytes()}
    keys = common.load_fido_keys()
    publish.verify_document("news.json", data, files["news.json.insig"], keys)
    print("Verified signed announcements")
    if args != ["promote"]:
        return
    # Validate the LAN target before making any public change.
    if destination != "github":
        generation = announcements.dev_generation(files, keys)
    if destination != "dev":
        with public_lock():
            check_remote_news(previous, files)
            upload_news(files)
    if destination != "github":
        switch(common.UPDATE / "current", generation)
        print("Dev announcements promoted")
    # A LAN preview must never become part of the next public changelog.
    if destination != "dev" and (not common.NEWS_FILE.exists() or common.NEWS_FILE.read_bytes() != data):
        save_news(data)


def promote():
    info, outputs = verified()
    if info["mode"] == "prerelease":
        changes = info["changelog"]
        require_release_commit(common.ROOT / changes if changes else None, preparing=False)
        files = outputs["prerelease"]
        check_dev(files, preview=True)
        with public_lock():
            upload_github(info, files)
            prerelease.advance(files, _api, _token())
        return
    check_dev(outputs["dev"])
    if "github" in outputs:
        changes = info["changelog"]
        check_source(info["mode"], common.ROOT / changes if changes else None,
                     info.get("hotfix", {}).get("tag"), preparing=False)
        with public_lock():
            check_remote_news(info["source_news"], outputs["github"])
            upload_github(info, outputs["github"])
            transitions.remember("github", outputs["github"])
            upload_news(outputs["github"])
    promote_dev(outputs["dev"])
    transitions.remember("dev", outputs["dev"])
    if info["changes"]:
        save_news(outputs["dev"]["news.json"])


def status():
    """Report local files only. Never contact a release destination or signer."""
    version, label = common.read_version()
    history = common.key_history()
    result = {"checkout": {"version": version, "label": label, "commit": _git("rev-parse", "HEAD"),
                           "channel": common.channel(history),
                           "transition": version == common.channel(history)},
              "local_dev": None, "pending": None}
    current = common.UPDATE / "current"
    if not current.exists():
        current = common.UPDATE / "dev"
    manifest = current / "manifest.json"
    if manifest.is_file():
        doc = json.loads(manifest.read_bytes())
        result["local_dev"] = {key: doc.get(key) for key in ("version", "label", "sha256")}
    if not stage().is_dir():
        return result
    pending = result["pending"] = {"bundle": stage().resolve().name}
    try:
        folder, info, blob, docs = load_stage()
        pending.update(mode=info["mode"], version=info["version"], commit=info["commit"],
                       sha256=hashlib.sha256(blob).hexdigest(), signatures={})
        keys = transitions.signing_keys(version, common.key_history(), common.load_fido_keys())
        for name, data in docs.items():
            sig = folder / (name + ".insig")
            if sig.exists():
                publish.verify_document(name, data, sig.read_bytes(), keys)
                pending["signatures"][name] = "valid"
            else:
                pending["signatures"][name] = "missing"
    except (SystemExit, OSError, ValueError, KeyError) as exc:
        pending["error"] = str(exc)
    return result


def main():
    args = sys.argv[1:]
    if args == ["status"]:
        print(json.dumps(status(), indent=2))
        return
    build = None
    if len(args) >= 3 and args[-2] == "--build" and args[0] in ("dev", "all", "prerelease", "inventory"):
        build = Path(args[-1]).resolve(strict=True)
        args = args[:-2]
    stage_root().mkdir(exist_ok=True)
    with (stage_root() / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args and args[0] in ("sign", "verify", "promote") and not stage().is_dir():
            raise SystemExit("no pending release, prepare dev, all, hotfix or prerelease first")
        if args in (["transition"], ["transition", "--rotate"]):
            transitions.begin("--rotate" in args)
        elif len(args) == 2 and args[0] == "unlock-publication":
            publication_lock.Lock(_api, _token()).unlock(args[1])
        elif args and args[0] == "news":
            news_command(args[1:])
        elif args == ["inventory"]:
            publish.inventory(build)
        elif args == ["dev"]:
            prepare("dev", build=build)
        elif len(args) == 3 and args[0] == "hotfix":
            prepare("hotfix", args[2], base=args[1])
        elif len(args) == 2 and args[0] in ("all", "prerelease"):
            prepare(args[0], args[1], build)
        elif len(args) == 2 and args[0] == "sign":
            sign_stage(args[1])
        elif args == ["verify"]:
            verified()
        elif args == ["promote"]:
            promote()
        else:
            raise SystemExit("usage: pipeline.py status | dev [--build DIR] | all CHANGES.txt [--build DIR] | prerelease CHANGES.txt [--build DIR] | hotfix vN CHANGES.txt | sign DEVICE | verify | promote | inventory [--build DIR] | news ... | transition [--rotate] | unlock-publication SHA")


if __name__ == "__main__":
    try:
        main()
    except FileNotFoundError as exc:
        raise SystemExit(f"missing release input: {exc.filename}") from None
