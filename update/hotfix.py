"""Reissue a known stable game's sources using the current stable updater."""
import re
import common
import prerelease


def pin(tag, git):
    if not re.fullmatch(r"v[1-9][0-9]*", tag):
        raise SystemExit("hotfix requires a numeric stable tag")
    version = common.read_version()[0]
    if not common.channel(common.key_history()) <= int(tag[1:]) < version:
        raise SystemExit("choose an earlier stable tag in this compatibility generation")
    commit = git("rev-parse", "--verify", f"refs/tags/{tag}^{{commit}}")
    # Build metadata is regenerated and pinned by the release pipeline.
    changed = git("diff", "--name-only", commit, "HEAD", "--", "patch", "insurgency",
                  "update/files.txt", ":(exclude)patch/upd_label.inc", ":(exclude)patch/upd_embed.h")
    if changed:
        raise SystemExit(f"game sources differ from {tag}: {changed}")
    return dict(tag=tag, commit=commit)


def check_remote(info, call):
    pin = info["hotfix"]
    tag = pin["tag"]
    release = call("GET", "/releases/tags/" + tag)
    if (release["draft"] or release["prerelease"] or release["tag_name"] != tag or
            call("GET", "/git/ref/tags/" + tag)["object"]["sha"] != pin["commit"]):
        raise SystemExit("hotfix base must be the pinned public stable release")
    # The published hotfix itself may already be Latest after an interruption.
    return prerelease.stable(call, info["version"] + 1)
