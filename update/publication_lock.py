"""Serialize GitHub writes across checkout hosts using fast-forward-only commits."""
from contextlib import contextmanager
import re
import secrets

import common

BRANCH = "heads/insfix-publication"
REF = "refs/" + BRANCH
PREFIX = "InsFix publisher "


class Lock:
    def __init__(self, api, token):
        self.api = api
        self.token = token

    def call(self, method, path, **kwargs):
        base = f"https://api.github.com/repos/{common.GITHUB_REPO}/git/"
        return self.api(method, base + path, self.token, **kwargs)

    def head(self):
        refs = self.call("GET", "matching-refs/" + BRANCH)
        sha = next((r["object"]["sha"] for r in refs if r["ref"] == REF), None)
        if not sha:
            return None, "free"
        commit = self.call("GET", "commits/" + sha)
        message = commit["message"]
        if not re.fullmatch(PREFIX + r"(free|busy) [a-f0-9]{32}", message):
            raise SystemExit("unexpected publication branch, refusing to change it")
        return sha, message.split()[2]

    def advance(self, parent, state):
        # Two contenders create different children of the same parent. Only
        # the first is a fast-forward. Never force, delete or steal a lock.
        message = PREFIX + state + " " + secrets.token_hex(16)
        owner = common.GITHUB_REPO.split("/")[0]
        identity = dict(name="InsFix", email=f"{owner}@users.noreply.github.com")
        tree = self.call("POST", "trees", payload={"tree": [
            dict(path="state.txt", mode="100644", type="blob", content=message + "\n")
        ]})
        sha = self.call("POST", "commits", payload=dict(
            message=message, tree=tree["sha"], parents=[parent] if parent else [],
            author=identity, committer=identity))["sha"]
        if parent:
            ref = self.call("PATCH", "refs/" + BRANCH, payload=dict(sha=sha, force=False))
        else:
            ref = self.call("POST", "refs", payload=dict(ref=REF, sha=sha))
        if ref["ref"] != REF or ref["object"]["sha"] != sha:
            raise SystemExit("could not confirm publication lock")
        return sha

    def unlock(self, expected):
        sha, state = self.head()
        if state != "busy" or sha != expected:
            raise SystemExit("publication lock changed, refusing to unlock")
        self.advance(sha, "free")

    @contextmanager
    def hold(self):
        sha, state = self.head()
        if state != "free":
            raise SystemExit(f"GitHub publication locked at {sha}, check for another publisher")
        acquired = self.advance(sha, "busy")
        try:
            print(f"GitHub publication lock {acquired}", flush=True)
            yield
        finally:
            self.unlock(acquired)
