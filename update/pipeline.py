#!/usr/bin/env python3
"""Prepare, sign, verify and promote InsFix releases. See RELEASES.md."""
import fcntl
import hashlib
import tempfile
import json
import os
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common
import publish
import notices


def targets_for(mode):
    if mode == "dev":
        return ["dev"]
    if mode == "all":
        return ["dev", "github"]
    raise SystemExit("usage: python3 update/pipeline.py dev|all")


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
    if len(text) > 4000:
        raise SystemExit("changelog file is longer than 4000 characters")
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


def require_release_commit(changes_path):
    """The GitHub tag points at origin/dev. That commit has to be this version."""
    skip = set()
    ignored = _ignore_path(changes_path)
    if ignored:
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
            "commit these on dev before publishing everywhere:\n" + "\n".join(dirty)
        )
    head = _git("rev-parse", "HEAD")
    origin = _git("rev-parse", "origin/dev")
    if head != origin:
        raise SystemExit("push dev before publishing everywhere; origin/dev is behind")
    branch = _git("rev-parse", "--abbrev-ref", "HEAD")
    if branch != "dev":
        raise SystemExit(f"publishing everywhere runs from dev, and this checkout is {branch}")
    version, label = common.read_version()
    shown = _git("show", "HEAD:update/VERSION")
    lines = [item for item in shown.splitlines() if item.strip()]
    if lines != [str(version), label]:
        raise SystemExit("update/VERSION on dev does not match this checkout")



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
    tag = f"v{info['version']}"
    sha = info["commit"]

    def call(method, path, **kwargs):
        return api(method, base + path, token, **kwargs)

    def check_tag():
        refs = call("GET", f"/git/matching-refs/tags/{tag}")
        for ref in refs:
            if ref["ref"] == "refs/tags/" + tag and ref["object"]["sha"] != sha:
                raise SystemExit("existing tag points elsewhere")

    check_tag()
    page = 1
    matches = []
    while True:
        releases = call("GET", f"/releases?per_page=100&page={page}")
        matches.extend(r for r in releases if r["tag_name"] == tag)
        if len(releases) < 100:
            break
        page += 1
    if len(matches) > 1:
        raise SystemExit("ambiguous releases for " + tag)
    expected = dict(tag_name=tag, target_commitish=sha, name=info["label"],
                    body=info["changes"], prerelease=False)
    release = matches[0] if matches else call("POST", "/releases", payload=dict(expected, draft=True))
    for key, value in expected.items():
        actual = release[key]
        if key == "body":
            actual = actual.replace("\r\n", "\n")
        if actual != value:
            raise SystemExit(f"conflicting {tag} release field {key}")
    path = f"/releases/{release['id']}"

    def checked_assets():
        found = set()
        for asset in call("GET", path + "/assets?per_page=100"):
            name = asset["name"]
            if name not in files or name in found:
                raise SystemExit(f"unexpected release asset {name}")
            data = files[name]
            if (asset["state"] == "starter" and release["draft"] and asset["size"] == 0):
                call("DELETE", f"/releases/assets/{asset['id']}")
                continue
            if (asset["state"] != "uploaded" or asset["size"] != len(data)
                    or asset.get("digest") != "sha256:" + hashlib.sha256(data).hexdigest()):
                raise SystemExit(f"conflicting or unverifiable release asset {name}")
            found.add(name)
        return found

    existing = checked_assets()
    for name, data in files.items():
        if name in existing:
            continue
        if not release["draft"]:
            raise SystemExit("incomplete public release, refusing to mutate it")
        url = f"https://uploads.github.com/repos/{repo}{path}/assets?"
        api("POST", url + urllib.parse.urlencode({"name": name}), token,
            body=data, content_type="application/octet-stream")
    if checked_assets() != set(files):
        raise SystemExit("draft incomplete")
    if release["draft"]:
        check_tag()
        result = call("PATCH", path, payload={"draft": False})
        if result["draft"]:
            raise SystemExit("GitHub draft still unpublished")
    print(f"GitHub release {tag} complete")


def stage_root():
    return common.UPDATE / "staging"


def stage():
    return stage_root() / "pending"


def prepare(mode, changelog=None, build=None):
    targets = targets_for(mode)
    changes = read_changes(changelog) if mode == "all" else None
    if changes:
        require_release_commit(changelog)
    credentials = key_set()
    head = _git("rev-parse", "HEAD")
    version, label = common.read_version()
    blob = release_archive(build)
    news = (common.news_with_changes(label, changes) if changes else
            common.canonical_news(common.load_news()))
    docs = publish.documents(targets, version, label, blob, news)
    check_dev({"manifest.json": docs["dev/manifest.json"], f"{version}.zip": blob})
    if key_set() != credentials:
        raise SystemExit("signing records changed during preparation")
    info = dict(key_set=credentials, mode=mode, version=version, label=label, commit=head, changes=changes,
                changelog=_ignore_path(changelog), source_news=source_news_hash())
    if changes:
        require_release_commit(changelog)
    if _git("rev-parse", "HEAD") != head:
        raise SystemExit("HEAD changed during preparation")
    root = stage_root()
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        folder = Path(tmp) / "bundle"
        folder.mkdir()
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
    return hashlib.sha256(common.canonical_news(common.load_news())).hexdigest()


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
    if info["key_set"] != key_set():
        raise SystemExit("public credentials changed since preparation")
    if (version, label) != (info["version"], info["label"]):
        raise SystemExit("VERSION changed since preparation")
    if info["commit"] != _git("rev-parse", "HEAD") or info["source_news"] != source_news_hash():
        raise SystemExit("commit or news changed since preparation")
    targets = targets_for(info["mode"])
    blob = (folder / f"{version}.zip").read_bytes()
    news = (folder / "news.json").read_bytes()
    docs = publish.documents(targets, version, label, blob, news)
    if hashlib.sha256(raw + blob + b"".join(docs.values())).hexdigest() != folder.name:
        raise SystemExit("staged contents changed")
    for name, data in docs.items():
        if (folder / name).read_bytes() != data:
            raise SystemExit(f"staged {name} changed")
    return folder, info, blob, docs


def sign_stage(device):
    from sign_manifest import sign
    folder, info, _, docs = load_stage()
    keys = common.load_fido_keys()
    print(f"Signing {info['mode']} version {info['version']} ({info['label']})")
    for name, data in docs.items():
        dest = folder / (name + ".insig")
        print(f"Checking {name}", flush=True)
        if dest.exists():
            publish.verify(data, dest.read_bytes(), keys)
            continue
        assertion = sign(data, device)
        publish.verify(data, assertion, keys)
        tmp = dest.with_suffix(".insig.new")
        tmp.write_bytes(assertion)
        tmp.replace(dest)
    print("Signed. Run python3 update/pipeline.py verify, then promote.")


def verified():
    folder, info, blob, docs = load_stage()
    keys = common.load_fido_keys()
    signatures = {name: (folder / (name + ".insig")).read_bytes() for name in docs}
    outputs = {t: publish.assets(t, info["version"], blob, docs, signatures, keys)
               for t in targets_for(info["mode"])}
    from client_check import check_release
    check_release(outputs, keys, info["version"])
    print(f"Verified {info['mode']} version {info['version']}")
    return info, outputs


def check_dev(files):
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
        if path.exists() and path.read_bytes() != files[path.name]:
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


def promote():
    info, outputs = verified()
    check_dev(outputs["dev"])
    if "github" in outputs:
        changes = info["changelog"]
        require_release_commit(common.ROOT / changes if changes else None)
        upload_github(info, outputs["github"])
    promote_dev(outputs["dev"])
    if info["changes"]:
        tmp = common.NEWS_FILE.with_suffix(".json.new")
        tmp.write_bytes(outputs["dev"]["news.json"])
        tmp.replace(common.NEWS_FILE)
        print("Review and commit update/news.json before the next release.")


def status():
    """Report local files only. Never contact a release destination or signer."""
    version, label = common.read_version()
    result = {"checkout": {"version": version, "label": label, "commit": _git("rev-parse", "HEAD")},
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
        keys = common.load_fido_keys()
        for name, data in docs.items():
            sig = folder / (name + ".insig")
            if sig.exists():
                publish.verify(data, sig.read_bytes(), keys)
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
    if len(args) >= 3 and args[-2] == "--build" and args[0] in ("dev", "all", "inventory"):
        build = Path(args[-1]).resolve(strict=True)
        args = args[:-2]
    stage_root().mkdir(exist_ok=True)
    with (stage_root() / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if args and args[0] in ("sign", "verify", "promote") and not stage().is_dir():
            raise SystemExit("no pending release, prepare dev or all first")
        if args == ["inventory"]:
            publish.inventory(build)
        elif args == ["dev"]:
            prepare("dev", build=build)
        elif len(args) == 2 and args[0] == "all":
            prepare("all", args[1], build)
        elif len(args) == 2 and args[0] == "sign":
            sign_stage(args[1])
        elif args == ["verify"]:
            verified()
        elif args == ["promote"]:
            promote()
        else:
            raise SystemExit("usage: pipeline.py status | dev [--build DIR] | all CHANGES.txt [--build DIR] | sign DEVICE | verify | promote | inventory [--build DIR]")


if __name__ == "__main__":
    try:
        main()
    except FileNotFoundError as exc:
        raise SystemExit(f"missing release input: {exc.filename}") from None
