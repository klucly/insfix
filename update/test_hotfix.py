"""Hotfix source provenance checks with isolated local Git history."""
import base64
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import announcements
import common
import helper_review
import hotfix
import pipeline


class HotfixTest(unittest.TestCase):
    def test_pinned_source_and_remote(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(common, "ROOT", Path(tmp)), \
                patch.object(common, "key_history", return_value=[]), \
                patch.object(common, "read_version", return_value=(52, "hotfix")):
            def git(*args):
                return pipeline._git("-c", "user.name=Fixture", "-c", "user.email=test@example.org", *args)
            git("init", "-q", "-b", "hotfix")
            src = Path(tmp) / "patch"
            src.mkdir()
            file = src / "client.rs"
            file.write_text("good")
            git("add", ".")
            git("commit", "-qm", "good")
            git("tag", "v49")
            pin = hotfix.pin("v49", git)
            (src / "upd_label.inc").write_text("52")
            git("add", ".")
            git("commit", "-qm", "release")
            self.assertEqual(hotfix.pin("v49", git), pin)
            head = git("rev-parse", "HEAD")
            release = dict(tag_name="v49", prerelease=False, draft=False, id=1)
            responses = {
                "/releases/latest": release, "/releases/tags/v49": release,
                "/git/ref/tags/v49": {"object": {"type": "commit", "sha": pin["commit"]}},
                "/git/ref/heads/hotfix": {"object": {"sha": head}},
                "/contents/update/helper_review.json?ref=" + pin["commit"]:
                    {"content": base64.b64encode(helper_review.BASELINE.read_bytes())},
            }
            def check():
                return hotfix.check_remote(dict(hotfix=pin, commit=head, version=52),
                                           lambda method, path: responses[path])
            self.assertEqual(check()[1], "v49")
            release["prerelease"] = True
            with self.assertRaises(SystemExit):
                check()
            with self.assertRaisesRegex(SystemExit, "changelog outside"):
                pipeline.require_release_commit(file, "hotfix")
            file.write_text("experiment")
            git("commit", "-qam", "experiment")
            with self.assertRaisesRegex(SystemExit, "game sources differ"):
                hotfix.pin("v49", git)

    def test_stale_news(self):
        def api(method, url, token):
            if "matching-refs" in url:
                return [dict(ref="refs/heads/insfix-news", object=dict(sha="current"))]
            if "/contents/" in url:
                return {"encoding": "none", "sha": "news"}
            self.assertTrue(url.endswith("/git/blobs/news"))
            return {"content": base64.b64encode(b"newer")}
        with self.assertRaisesRegex(SystemExit, "synchronize"):
            announcements.check_remote("stale", b"different", api, "test")
        announcements.check_remote("stale", b"newer", api, "test")
