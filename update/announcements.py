"""Stage and publish a signed news feed independently of game releases."""
import base64
import hashlib
import json
import os
import tempfile
from pathlib import Path

import common
import publish

DESTINATIONS = ("dev", "github", "all")
NEWS = ("news.json", "news.json.insig")


def history_hash():
    return hashlib.sha256(common.canonical_news(common.load_news())).hexdigest()


def prepare(root, destination, data, credentials, *, previous=None):
    common.news_header(data)  # Check representability before asking for a signature.
    plan = json.dumps(dict(destination=destination, key_set=credentials,
                           source=history_hash(), previous=previous, repository=common.GITHUB_REPO),
                      sort_keys=True).encode()
    dest = root / hashlib.sha256(plan + data).hexdigest()
    if not dest.exists():
        with tempfile.TemporaryDirectory(dir=root) as tmp:
            bundle = Path(tmp) / "bundle"
            bundle.mkdir()
            (bundle / "plan.json").write_bytes(plan)
            (bundle / "news.json").write_bytes(data)
            bundle.rename(dest)
    return dest


def load(folder, credentials):
    plan = (folder / "plan.json").read_bytes()
    data = (folder / "news.json").read_bytes()
    if hashlib.sha256(plan + data).hexdigest() != folder.name:
        raise SystemExit("staged announcements changed")
    info = json.loads(plan)
    if (info["destination"] not in DESTINATIONS or info["key_set"] != credentials
            or info["repository"] != common.GITHUB_REPO):
        raise SystemExit("announcement destination or credentials changed")
    if data != common.canonical_news(json.loads(data)["posts"]):
        raise SystemExit("noncanonical news")
    # The second value permits an idempotent retry after promotion.
    if history_hash() not in (info["source"], hashlib.sha256(data).hexdigest()):
        raise SystemExit("news history changed since preparation")
    return info["destination"], data, info.get("previous") or info["source"]


def dev_generation(files, keys):
    """Keep the signed game offer byte-for-byte, including older dev releases."""
    root = common.UPDATE / "generations"
    active = common.UPDATE / "current"
    if not active.is_symlink() or not (active / "InsFix.exe").is_file():
        raise SystemExit("promote a dev release before publishing LAN announcements")
    active = active.resolve(strict=True)
    manifest = (active / "manifest.json").read_bytes()
    publish.verify(manifest, (active / "manifest.json.insig").read_bytes(), keys)
    version = json.loads(manifest)["version"]
    keep = ["manifest.json", "manifest.json.insig", "InsFix.exe", f"{version}.zip"]
    keep.extend(path.name for path in active.glob("g*-manifest.json*"))
    if (active / "THIRD_PARTY_NOTICES.txt").exists():
        keep.append("THIRD_PARTY_NOTICES.txt")
    if all((active / name).read_bytes() == files[name] for name in NEWS):
        return active
    # Only the two news files get new bytes. A single symlink switch makes
    # the generation visible without rebuilding or copying the package.
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        bundle = Path(tmp) / "bundle"
        bundle.mkdir()
        for name in keep:
            os.link(active / name, bundle / name)
        for name in NEWS:
            (bundle / name).write_bytes(files[name])
        dest = root / ("news-" + hashlib.sha256(manifest + files["news.json.insig"]).hexdigest())
        if not dest.exists():
            bundle.rename(dest)
        if (any(not (dest / name).samefile(active / name) for name in keep)
                or any((dest / name).read_bytes() != files[name] for name in NEWS)):
            raise SystemExit("stored news generation differs from the active release")
        return dest


def upload(files, api, token, *, branch_name=common.NEWS_BRANCH, check_previous=None):
    """Publish both files in a single commit on a dedicated GitHub branch."""
    base = f"https://api.github.com/repos/{common.GITHUB_REPO}/git"
    branch = "heads/" + branch_name
    topic = "prereleases" if check_previous else "announcements"
    names = tuple(files) if check_previous else NEWS
    ref = "refs/" + branch

    def call(method, path, **kwargs):
        return api(method, base + path, token, **kwargs)

    refs = call("GET", "/matching-refs/" + branch)
    head = next((r["object"]["sha"] for r in refs if r["ref"] == ref), None)
    previous = None
    if head:
        previous = call("GET", "/commits/" + head)["tree"]["sha"]
        tree = call("GET", "/trees/" + previous)
        if tree.get("truncated") or any(entry.get("mode") != "100644" for entry in tree["tree"]):
            raise SystemExit(f"unexpected files on the {topic} branch")
        if check_previous:
            check_previous(tree["tree"], call)
        elif {entry["path"] for entry in tree["tree"]} != set(NEWS):
            raise SystemExit("unexpected files on the announcements branch")
    entries = []
    for name in names:
        content = base64.b64encode(files[name]).decode("ascii")
        blob = call("POST", "/blobs", payload=dict(content=content, encoding="base64"))
        entries.append(dict(path=name, mode="100644", type="blob", sha=blob["sha"]))
    tree = call("POST", "/trees", payload=dict(tree=entries))["sha"]
    if tree == previous:
        print(f"GitHub {topic} already current")
        return
    # Keep account email settings and local checkout history out of this branch.
    owner = common.GITHUB_REPO.split("/")[0]
    identity = dict(name="InsFix", email=f"{owner}@users.noreply.github.com")
    commit = call("POST", "/commits", payload=dict(
        message=f"Publish signed InsFix {topic}", tree=tree, parents=[head] if head else [],
        author=identity, committer=identity))
    sha = commit["sha"]
    if head:
        result = call("PATCH", "/refs/" + branch, payload=dict(sha=sha, force=False))
    else:
        result = call("POST", "/refs", payload=dict(ref=ref, sha=sha))
    if result["ref"] != ref or result["object"]["sha"] != sha:
        raise SystemExit(f"could not confirm the {topic} branch")
    print(f"GitHub {topic} published at {sha}")

def check_remote(source, desired, api, token):
    """Under the publication lock, allow the starting feed or an exact retry."""
    base = f"https://api.github.com/repos/{common.GITHUB_REPO}"
    branch = "heads/" + common.NEWS_BRANCH
    refs = api("GET", base + "/git/matching-refs/" + branch, token)
    head = next((r["object"]["sha"] for r in refs if r["ref"] == "refs/" + branch), None)
    if head:
        response = api("GET", base + "/contents/news.json?ref=" + head, token)
        # Larger files can be represented by a pointer in Contents.
        if response.get("encoding") == "none":
            response = api("GET", base + "/git/blobs/" + response["sha"], token)
        data = base64.b64decode(response["content"])
        if data != desired and hashlib.sha256(data).hexdigest() != source:
            raise SystemExit("remote announcements changed, synchronize news before publishing")
