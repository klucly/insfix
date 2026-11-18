#!/usr/bin/env python3
"""Build the current update/VERSION and publish it.

    python3 update/pipeline.py dev
        Dev server only. Use this before a commit.

    python3 update/pipeline.py all
        Dev server, public server, and a GitHub release.
        The tree must be committed and pushed on dev first.
        This does not merge into main.

The zip includes insurgency/html/news_home.html as it is now.
Announcement text is not generated here. A private GitHub release
is still uploaded, and the game cannot download it until the repo
is public. The release is not marked as a prerelease, because the
client asks for releases/latest and GitHub hides prereleases there.

TEMPORARY TEST KEY. Replace update/keys before any real release.
"""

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


def targets_for(mode):
    if mode == "dev":
        return ["dev"]
    if mode == "all":
        return ["dev", "public", "github"]
    raise SystemExit("usage: python3 update/pipeline.py dev|all")


def build_client():
    original = common.ROOT / "pristine" / "insurgency" / "bin" / "client.dll"
    if not original.exists():
        raise SystemExit(f"pristine client is missing: {original}")
    env = os.environ.copy()
    env["SBX_ORIGINAL"] = str(original)
    subprocess.run(
        [sys.executable, str(common.ROOT / "patch" / "build.py")],
        cwd=common.ROOT,
        env=env,
        check=True,
    )


def _git(*args):
    return subprocess.check_output(
        ["git", "-C", str(common.ROOT), *args],
        text=True,
    ).strip()


def require_release_commit():
    """The GitHub tag points at origin/dev. That commit has to be this version."""
    dirty = []
    for line in _git("status", "--porcelain").splitlines():
        path = line[3:]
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
    path = Path.home() / ".git-credentials"
    if not path.exists():
        raise SystemExit("no GitHub credential stored for github.com")
    for line in path.read_text().splitlines():
        if "github.com" not in line or not line.startswith("https://"):
            continue
        auth = line.split("://", 1)[1].split("@", 1)[0]
        if ":" not in auth:
            continue
        token = auth.split(":", 1)[1]
        if token:
            return token
    raise SystemExit("no GitHub credential stored for github.com")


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
        with urllib.request.urlopen(req) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", "replace")
        try:
            message = json.loads(raw).get("message", "")
        except json.JSONDecodeError:
            message = "unparsed error"
        raise SystemExit(f"GitHub {method} failed ({err.code}): {message}") from None


def upload_github(info):
    token = _token()
    repo = common.GITHUB_REPO
    version = info["version"]
    tag = f"v{version}"
    meta = _api("GET", f"https://api.github.com/repos/{repo}", token)
    if meta.get("private"):
        print("The repo is private. The game cannot download this release until it is public.")
    existing = urllib.request.Request(
        f"https://api.github.com/repos/{repo}/releases/tags/{tag}",
        headers={
            "Authorization": "Bearer " + token,
            "Accept": "application/vnd.github+json",
            "User-Agent": "insfix",
        },
    )
    try:
        with urllib.request.urlopen(existing):
            raise SystemExit(f"GitHub release {tag} already exists")
    except urllib.error.HTTPError as err:
        if err.code != 404:
            raise SystemExit(f"GitHub tag lookup failed ({err.code})") from None
    release = _api(
        "POST",
        f"https://api.github.com/repos/{repo}/releases",
        token,
        payload={
            "tag_name": tag,
            "target_commitish": "dev",
            "name": info["label"],
            "body": "",
            "draft": False,
            "prerelease": False,
        },
    )
    upload_url = release.get("upload_url") or ""
    if not upload_url:
        raise SystemExit("GitHub did not return an upload URL")
    upload_root = upload_url.split("{", 1)[0]
    out_dir = info["out_dir"]
    names = ["manifest.json", "manifest.json.minisig", info["zip_name"]]
    for name in names:
        payload = (out_dir / name).read_bytes()
        query = urllib.parse.urlencode({"name": name})
        _api(
            "POST",
            upload_root + "?" + query,
            token,
            body=payload,
            content_type="application/octet-stream",
        )
        print(f"uploaded {name}")
    print(release.get("html_url", tag))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    targets = targets_for(mode)
    if "github" in targets:
        require_release_commit()
        _token()
    build_client()
    published = None
    for target in targets:
        info = publish.publish_target(target)
        if target == "github":
            published = info
    if published:
        upload_github(published)


if __name__ == "__main__":
    main()
