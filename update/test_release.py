"""Offline producer-to-client and interrupted promotion tests."""
import base64
from contextlib import nullcontext
import hashlib
import io
import json
import os
import shutil
import tempfile
import subprocess
import unittest
import threading
import urllib.error
import urllib.request
import zipfile
from pathlib import Path
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

import common
import helper_review
import client_check
import pipeline
import prerelease
import publication_lock
import publish
import notices
import selftest
import serve
import sign_manifest
import transitions
from test_hotfix import HotfixTest  # Include provenance checks in the offline release suite.


class PublicBuildTest(unittest.TestCase):
    def test_reviewed_helper_inputs(self):
        expected = helper_review.check()
        version = common.read_version()[0]
        with patch.object(common, "read_version", return_value=(version + 1, "next")):
            self.assertEqual(helper_review.check(), expected)
        with patch.object(common, "GITHUB_RELEASE_BASE", "https://example.invalid"):
            with self.assertRaisesRegex(SystemExit, "generated/upd_embed.h"):
                helper_review.check()
        with patch.object(helper_review, "tools", return_value={}):
            with self.assertRaisesRegex(SystemExit, "toolchain"):
                helper_review.check(building=True)

    def test_helper_tree_excludes_only_build_outputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "updater/target").mkdir(parents=True)
            for name in ("LICENSE", notices.NAME, "updater/Cargo.lock"):
                (root / name).write_bytes(b"old")
            initial = helper_review.inputs(root, b"header")
            (root / "updater/target/temp").touch()
            self.assertEqual(helper_review.inputs(root, b"header"), initial)
            extra = root / "updater/new.rs"
            extra.touch()
            self.assertNotEqual(helper_review.inputs(root, b"header"), initial)
            extra.unlink()
            (root / "updater/Cargo.lock").write_bytes(b"changed")
            self.assertNotEqual(helper_review.inputs(root, b"header"), initial)
            extra.symlink_to(root / "LICENSE")
            with self.assertRaisesRegex(SystemExit, "linked helper"):
                helper_review.inputs(root, b"header")

    def test_transition_header_and_key_recovery(self):
        records = selftest.test_signers((b"A", b"B", b"C", b"D"))
        a, b, c, d = [(r["pk"], r["cred"]) for r in records]
        with tempfile.TemporaryDirectory() as tmp, patch.object(common, "ROOT", Path(tmp)):
            dest = common.ROOT / "patch/upd_embed.h"
            publish.embed.write_key_header(dest, [a, b], 47)
            with (patch.object(common, "read_version", return_value=(48, "48")),
                  patch.object(common, "enrollment_keys", return_value=[c, d])):
                with self.assertRaisesRegex(SystemExit, "retain the other"):
                    transitions.begin(True)
                self.assertEqual(common.public_keys(), [a, b])
            with (patch.object(common, "read_version", return_value=(48, "48")),
                  patch.object(common, "enrollment_keys", return_value=[c, b])):
                transitions.begin(True)
                self.assertEqual(common.key_history(), [(48, [a, b])])
                self.assertEqual(common.public_keys(), [c, b])
                self.assertEqual(transitions.signing_keys(48, common.key_history(), [c, b]), [b])
                with self.assertRaisesRegex(SystemExit, "increment VERSION"):
                    transitions.begin(False)
            with (patch.object(common, "read_version", return_value=(50, "50")),
                  patch.object(common, "enrollment_keys", return_value=[c, d])):
                transitions.begin(True)
                self.assertEqual(common.key_history(), [(48, [a, b]), (50, [c, b])])
                self.assertEqual(common.public_keys(), [c, d])
            with patch.object(common, "read_version", return_value=(51, "51")):
                transitions.begin(False)
                self.assertEqual(common.channel(common.key_history()), 51)
                self.assertEqual(common.public_keys(), [c, d])
                with self.assertRaisesRegex(SystemExit, "retired"):
                    common.validate_history(common.key_history(), [a, d], 51)

    def test_public_build_without_enrollment(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with patch.object(common, "KEYS", root / "absent"):
                publish.embed.main(root)
                for name in ("upd_embed.h", "upd_label.inc"):
                    self.assertEqual((root / name).read_bytes(), (common.ROOT / "patch" / name).read_bytes())
                with self.assertRaisesRegex(SystemExit, "enrollment"):
                    pipeline.prepare("dev")
                self.assertFalse(common.KEYS.exists())

    def test_release_requires_matching_enrollment(self):
        keys = common.public_keys()
        with patch.object(common, "enrollment_keys", return_value=keys[::-1]):
            with self.assertRaisesRegex(SystemExit, "enrollment differs"):
                pipeline.prepare("dev")
        with patch.object(common, "enrollment_keys", return_value=keys):
            self.assertEqual(common.load_fido_keys(), keys)

    def test_public_header_validation(self):
        keys = common.public_keys()
        with tempfile.TemporaryDirectory() as tmp, patch.object(common, "ROOT", Path(tmp)):
            dest = common.ROOT / "patch/upd_embed.h"
            for duplicate in ([keys[0], keys[0]], [keys[0], (keys[1][0], keys[0][1])]):
                publish.embed.write_key_header(dest, duplicate)
                with self.assertRaisesRegex(SystemExit, "distinct"):
                    common.public_keys()
            dest.write_text("missing arrays")
            with self.assertRaisesRegex(SystemExit, "invalid public array"):
                common.public_keys()

    def test_notices_track_dependency_inputs(self):
        self.assertIn(b"LICENSE-BoringSSL", notices.checked())
        with patch.object(notices, "build_id", return_value="changed lockfile"):
            with self.assertRaisesRegex(SystemExit, "dependencies changed"):
                notices.checked()


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="insfix-release-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.version, self.label = common.read_version()
        self.notice = (common.ROOT / "LICENSE").read_bytes()
        self.originals = {name: bytes([i]) * 4096 for i, name in enumerate(publish.DLLS)}
        self.payload = {name: data[:-5] + b"patch" for name, data in self.originals.items()}
        self.payload.update({name: name.encode() for name in publish.LOOSE})
        self.payload["LICENSE"] = self.notice
        self.payload[notices.NAME] = notices.checked()
        self.helper = b"MZfixture"
        self.blob = publish.archive(self.payload, self.originals, self.helper)
        pristine = self.root / "pristine"
        for name, data in self.originals.items():
            path = pristine / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(data)
        self.change(client_check, "INPUTS", pristine)
        self.signers = selftest.test_signers()
        self.keys = [(s["pk"], s["cred"]) for s in self.signers]
        # Simulated key transitions and MZfixture never invoke a Windows build.
        reviewed = json.loads(helper_review.BASELINE.read_text())
        self.change(helper_review, "tools", lambda: reviewed["tools"])
        self.change(helper_review, "sources", lambda: reviewed["inputs"])
        self.change(common, "UPDATE", self.root)
        # Replay the fixture release at v48, one before the production floor.
        self.change(prerelease, "BASE_BUILD", 47)
        self.change(prerelease, "published_builds", lambda: set(range(47, self.version)))
        self.change(common, "NEWS_FILE", self.root / "news.json")
        self.change(common, "load_fido_keys", lambda: self.keys)
        self.change(common, "key_history", lambda: [])
        self.change(pipeline, "public_lock", nullcontext)
        self.change(pipeline, "check_remote_news", lambda *args: None)
        self.change(pipeline, "build_full", lambda folder: None)
        self.change(pipeline, "require_release_commit", lambda path, **kwargs: None)
        self.change(pipeline, "_git", lambda *args: "a" * 40)
        self.change(publish, "recovery_image", lambda blob: b"MZrecovery")
        self.change(publish, "build_archive", lambda folder: self.blob)
        self.change(sign_manifest, "sign", self.sign)
        self.notes = self.root / "changes.txt"
        self.notes.write_text("A test announcement")
        pipeline.stage_root().mkdir()
        self.calls = 0

    def change(self, obj, name, replacement):
        mocked = patch.object(obj, name, replacement)
        mocked.start()
        self.addCleanup(mocked.stop)

    def sign(self, message, device):
        key = self.signers[self.calls % 2]
        self.calls += 1
        return common.sign_assertion_software(message, key["seed"], key["cred"])

    def test_isolated_snapshot(self):
        folder = self.root / "build"
        generated = folder / "generated"
        generated.mkdir(parents=True)
        publish.embed.main(generated)
        for name in publish.BUILD_ASSETS:
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_bytes((common.ROOT / name).read_bytes())
        client = folder / publish.CLIENT
        client.parent.mkdir(parents=True)
        client.write_bytes((" insfix " + self.label).encode() + b"".join(
            (folder / name).read_bytes() for name in publish.RESOURCES))
        digest = hashlib.sha256(client.read_bytes()).hexdigest()
        (folder / "SHA256SUMS.txt").write_text(f"{digest}  {publish.CLIENT}\n")
        (folder / "BYTELOG.md").write_text("test")
        hashes = {str(p.relative_to(folder)): hashlib.sha256(p.read_bytes()).hexdigest()
                  for p in folder.rglob("*") if p.is_file()}
        receipt = dict(inputs=publish.fingerprint(), files=hashes)
        (folder / "build.json").write_text(json.dumps(receipt))
        self.assertEqual(publish.checked_build(folder)[publish.CLIENT], client.read_bytes())
        with patch.object(publish, "fingerprint", return_value="changed"):
            with self.assertRaisesRegex(SystemExit, "inputs changed"):
                publish.checked_build(folder)
        with patch.object(common, "public_keys", return_value=self.keys[::-1]):
            with self.assertRaisesRegex(SystemExit, "generated input differs"):
                publish.checked_build(folder)
        client.write_bytes(b"changed")
        with self.assertRaisesRegex(SystemExit, "output changed"):
            publish.checked_build(folder)

    def test_review_required_before_staging_and_on_resume(self):
        with patch.object(helper_review, "sources", return_value={}):
            with self.assertRaisesRegex(SystemExit, "unreviewed"):
                pipeline.prepare("dev")
        with patch.object(helper_review, "check", side_effect=["old", "new"]):
            with self.assertRaisesRegex(SystemExit, "during preparation"):
                pipeline.prepare("dev")
        pipeline.prepare("dev")
        with patch.object(helper_review, "check", return_value="new"):
            for action in (lambda: pipeline.sign_stage("fake"), pipeline.verified, pipeline.promote):
                with self.assertRaisesRegex(SystemExit, "review changed"):
                    action()
        self.assertEqual(self.calls, 0)

    def test_reuse_skips_builder(self):
        with patch.object(pipeline, "build_full", side_effect=AssertionError("unexpected rebuild")):
            pipeline.prepare("dev", build=self.root)
        self.assertEqual(pipeline.load_stage()[2], self.blob)

    def test_signing_resume_and_status(self):
        self.assertIsNone(pipeline.status()["pending"])
        pipeline.prepare("dev")
        def interrupt(message, device):
            if self.calls:
                raise OSError("key disconnected")
            return self.sign(message, device)
        with patch.object(sign_manifest, "sign", interrupt):
            with self.assertRaises(OSError):
                pipeline.sign_stage("fake")
        pending = pipeline.status()["pending"]
        self.assertEqual(sorted(pending["signatures"].values()), ["missing", "valid"])
        pipeline.sign_stage("fake")
        self.assertEqual(self.calls, 2)
        self.assertEqual(set(pipeline.status()["pending"]["signatures"].values()), {"valid"})
        (pipeline.stage() / "news.json.insig").write_bytes(b"broken")
        self.assertIn("error", pipeline.status()["pending"])
        with self.assertRaises(SystemExit):
            pipeline.sign_stage("fake")

    def test_github_done_before_dev_interruption(self):
        pipeline.prepare("all", self.notes)
        pipeline.sign_stage("fake")
        with patch.object(pipeline, "upload_github") as github, patch.object(pipeline, "upload_news") as feed:
            with patch.object(pipeline, "switch", side_effect=OSError("interrupted dev activation")):
                with self.assertRaises(OSError):
                    pipeline.promote()
            self.assertIsNone(pipeline.status()["local_dev"])
            self.assertFalse(common.NEWS_FILE.exists())
            pipeline.promote()
            self.assertEqual(github.call_count, 2)
            self.assertEqual(feed.call_count, 2)
            self.assertEqual(github.call_args_list[0], github.call_args_list[1])
        self.assertEqual(pipeline.status()["local_dev"]["version"], self.version)
        self.assertEqual(common.NEWS_FILE.read_bytes(), (pipeline.stage() / "news.json").read_bytes())

    def test_resume_after_dev_switch_before_news_replace(self):
        pipeline.prepare("all", self.notes)
        pipeline.sign_stage("fake")
        expected = (pipeline.stage() / "news.json").read_bytes()
        replace = Path.replace

        def interrupted(path, dest):
            if dest == common.NEWS_FILE:
                raise OSError("news write interrupted")
            return replace(path, dest)

        with patch.object(pipeline, "upload_github") as github, patch.object(pipeline, "upload_news"):
            with patch.object(Path, "replace", interrupted):
                with self.assertRaisesRegex(OSError, "news write interrupted"):
                    pipeline.promote()
            active = (self.root / "current").resolve(strict=True)
            self.assertEqual((active / "news.json").read_bytes(), expected)
            self.assertFalse(common.NEWS_FILE.exists())
            self.assertEqual(common.NEWS_FILE.with_suffix(".json.new").read_bytes(), expected)
            self.assertNotIn("error", pipeline.status()["pending"])
            pipeline.promote()
            self.assertEqual(github.call_count, 2)
            self.assertEqual(github.call_args_list[0], github.call_args_list[1])
        self.assertEqual((self.root / "current").resolve(strict=True), active)
        self.assertEqual(common.NEWS_FILE.read_bytes(), expected)
        self.assertFalse(common.NEWS_FILE.with_suffix(".json.new").exists())
        self.assertEqual(self.calls, 3)

    def test_remote_publication_lock(self):
        commits = {}
        head = None

        def api(method, url, token, payload=None):
            nonlocal head
            path = url.split("/git/")[1]
            if path.startswith("matching-refs/"):
                return [{"ref": publication_lock.REF, "object": {"sha": head}}] if head else []
            if path.startswith("commits/"):
                return commits[path.split("/")[1]]
            if path == "trees":
                return {"sha": "tree"}
            if path == "commits":
                sha = hashlib.sha1(payload["message"].encode()).hexdigest()
                commits[sha] = payload
                return {"sha": sha}
            self.assertFalse(payload.get("force"))
            sha = payload["sha"]
            if commits[sha]["parents"] != ([head] if head else []):
                raise OSError("non-fast-forward")
            head = sha
            return {"ref": publication_lock.REF, "object": {"sha": sha}}

        a, b = [publication_lock.Lock(api, "token") for _ in range(2)]
        with self.assertRaisesRegex(OSError, "upload"):
            with a.hold():
                with self.assertRaisesRegex(SystemExit, "locked"):
                    with b.hold():
                        self.fail()
                raise OSError("upload")
        prior = head
        with b.hold():
            with self.assertRaisesRegex(OSError, "non-fast-forward"):
                a.advance(prior, "busy")
            with self.assertRaisesRegex(SystemExit, "changed"):
                a.unlock(prior)
        self.assertEqual(a.head()[1], "free")
        stranded = a.advance(head, "busy")
        b.unlock(stranded)
        self.assertEqual(a.head()[1], "free")

    def test_build_number_guard(self):
        self.change(prerelease, "BASE_BUILD", 48)
        with patch.object(prerelease, "published_builds", return_value={47}):
            with self.assertRaisesRegex(SystemExit, "fetch release tags"):
                prerelease.check_number(48)
        with patch.object(prerelease, "published_builds", return_value=set()):
            with self.assertRaisesRegex(SystemExit, "fetch release tags"):
                prerelease.check_number(1)
        with patch.object(prerelease, "published_builds", return_value={48, 49999}):
            with self.assertRaisesRegex(SystemExit, "gap"):
                prerelease.check_number(50000)
        self.change(prerelease, "published_builds", lambda: {47, 48})
        with self.assertRaisesRegex(SystemExit, "missing build reservation"):
            prerelease.reserve("all", 49, self.blob, write=False, required=True)
        with self.assertRaisesRegex(SystemExit, "already exists"):
            prerelease.check_number(48)
        with self.assertRaisesRegex(SystemExit, "jump"):
            prerelease.reserve("dev", 490, self.blob, write=True)
        self.assertFalse((self.root / "generations/builds/490").exists())
        prerelease.reserve("dev", 49, self.blob, write=True)
        prerelease.reserve("all", 49, self.blob, write=True)
        prerelease.reserve("prerelease", 50, self.blob, write=True)
        for n in (49, 52, 0xffffffff):
            with self.assertRaises(SystemExit):
                prerelease.check_number(n)
        prerelease.check_number(51)

    def test_preview_pipeline(self):
        with self.assertRaisesRegex(SystemExit, "label"):
            pipeline.prepare("prerelease", self.notes)
        self.change(prerelease, "published_builds", lambda: set(range(47, self.version + 1)))
        self.change(common, "read_version", lambda: (self.version + 1, "1.2-pre.1"))
        for mode in ("dev", "all"):
            with self.assertRaisesRegex(SystemExit, "prerelease mode"):
                pipeline.prepare(mode, self.notes)
        pipeline.prepare("prerelease", self.notes)
        pipeline.sign_stage("fake")
        self.assertEqual(self.calls, 1)
        info, outputs = pipeline.verified()
        self.assertEqual(set(outputs), {"prerelease"})
        files = outputs["prerelease"]
        self.assertEqual(set(files), {"manifest.json", "manifest.json.insig", "InsFix.exe",
                                      notices.NAME, f"{self.version + 1}.zip"})
        doc = json.loads(files["manifest.json"])
        self.assertEqual((doc["track"], doc["generation"]), ("prerelease", 0))
        self.assertEqual(doc["url"], common.github_zip_url(self.version + 1))
        self.assertEqual(pipeline.status()["pending"]["mode"], "prerelease")
        with (patch.object(pipeline, "verified", return_value=(info, outputs)),
              patch.object(pipeline, "upload_github") as upload,
              patch.object(pipeline, "_token", return_value="test"),
              patch.object(prerelease, "advance", side_effect=[OSError("interrupted"), None]),
              patch.object(pipeline, "upload_news", side_effect=AssertionError("news touched")),
              patch.object(pipeline, "promote_dev", side_effect=AssertionError("LAN touched"))):
            with self.assertRaises(OSError):
                pipeline.promote()
            pipeline.promote()
            self.assertEqual(upload.call_count, 2)
        self.assertFalse(common.NEWS_FILE.exists())
        self.assertFalse((self.root / "current").exists())
        with self.assertRaisesRegex(SystemExit, "reserved"):
            prerelease.reserve("all", self.version + 1, self.blob, write=True)
        with self.assertRaisesRegex(SystemExit, "higher"):
            prerelease.reserve("dev", self.version, self.blob, write=True)
        with patch.object(common, "key_history", return_value=[(self.version + 1, self.keys)]):
            with self.assertRaisesRegex(SystemExit, "transition"):
                pipeline.prepare("prerelease", self.notes)

    def test_preview_helper(self):
        game = self.root / "game"
        client_check.stock(game, client_check.INPUTS)
        header = self.root / "updater.h"
        publish.embed.write_key_header(header, self.keys)
        helper = publish.compile_helper(header, windows=False)

        def run(*args, ok=True):
            result = subprocess.run([helper, *args, "--game", game], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0 if ok else 1, result.stderr)
            return result.stdout + result.stderr

        def offer(n, generation=None):
            msg = common.canonical_manifest(n, "Test", len(self.blob), hashlib.sha256(self.blob).hexdigest(),
                                            common.github_zip_url(n), generation=generation)
            (self.root / "manifest.json").write_bytes(msg)
            (self.root / "manifest.json.insig").write_bytes(self.sign(msg, "test"))
            (self.root / f"{n}.zip").write_bytes(self.blob)
            for src, ext in [("manifest.json", "json"), ("manifest.json.insig", "json.insig")]:
                (game / "insurgency" / ("insfix-request." + ext)).write_bytes((self.root / src).read_bytes())

        offline = ("update", "--bundle", self.root)
        offer(49)
        run(*offline)
        offer(50, 0)
        self.assertIn("explicit opt-in", run("update", "--request", ok=False))
        (game / "insurgency/insfix-request.zip").write_bytes(self.blob)
        self.assertIn("explicit opt-in", run("update", "--request", ok=False))
        run("track", "prerelease")
        run("update", "--request")
        offer(51, 1)
        self.assertIn("generation", run(*offline, ok=False))
        offer(51, 0)
        run(*offline)
        self.assertIn("Selected release. Installed prerelease build 51", run("track", "release"))
        run("verify")
        run("repair")
        offer(50)
        self.assertIn("downgrade", run(*offline, ok=False))
        offer(51)
        self.assertIn("conflicting", run(*offline, ok=False))
        offer(52)
        run(*offline)
        run("track", "prerelease")
        run("uninstall")
        self.assertIn("Selected release. Installed none", run("track"))

    @patch.dict(os.environ, GH_TOKEN="dummy")
    def test_hotfix_pipeline(self):
        pin = dict(tag="v47", commit="b" * 40)
        with (patch.object(pipeline, "require_release_commit") as commit,
              patch.object(pipeline.hotfix, "pin", return_value=pin) as source,
              patch.object(pipeline, "upload_github") as upload,
              patch.object(pipeline, "upload_news") as news,
              patch.object(pipeline, "public_lock", return_value=nullcontext()) as lock):
            pipeline.prepare("hotfix", self.notes, base="v47")
            pipeline.sign_stage("fake")
            self.assertEqual(self.calls, 3)
            pipeline.promote()
            self.assertEqual(source.call_args.args[0], "v47")
            self.assertEqual(commit.call_args.kwargs["branch"], "hotfix")
            self.assertTrue(commit.call_args_list[0].kwargs["preparing"])
            self.assertFalse(commit.call_args.kwargs["preparing"])
            self.assertEqual(upload.call_args.args[0]["hotfix"], pin)
            self.assertIn(publish.RECOVERY, upload.call_args.args[1])
            news.assert_called_once()
            lock.assert_called_once()
            self.assertEqual(pipeline.status()["local_dev"]["version"], self.version)

    @patch.dict(os.environ, GH_TOKEN="dummy")
    def test_hotfix_promotion_and_retry(self):
        base = "b" * 40
        head = "a" * 40
        info = dict(mode="hotfix", version=52, label="Stable fix", changes="restore", commit=head,
                    hotfix=dict(tag="v49", commit=base))
        previous = dict(id=1, tag_name="v49", draft=False, prerelease=False)
        release = {}
        assets = []
        published = False
        def api(method, url, token, payload=None, body=None, **kwargs):
            nonlocal published
            path = urlsplit(url).path
            if path.endswith("/git/ref/heads/hotfix"):
                return {"object": {"sha": "d" * 40 if published else head}}
            if path.endswith("/releases/tags/v49"):
                return previous
            if path.endswith("/latest"):
                return release if published else previous
            if "/contents/" in path:
                return {"content": base64.b64encode(helper_review.BASELINE.read_bytes())}
            if "/matching-refs/" in path:
                return []
            if "/git/ref/" in path:
                return {"object": {"type": "commit", "sha": base if path.endswith("/v49") else head}}
            if path.endswith("/releases"):
                if method == "GET":
                    return [previous] + ([release] if release else [])
                self.assertFalse(release)
                self.assertTrue(payload["draft"] and not payload["prerelease"])
                release.update(payload, id=2)
                return release
            if path.endswith("/assets"):
                if method == "GET":
                    return assets
                assets.append(dict(name="52.zip", state="uploaded", size=len(body),
                                   digest="sha256:" + hashlib.sha256(body).hexdigest()))
                return {}
            if method == "GET" and path.endswith("/releases/2"):
                return release
            self.assertFalse(published)
            self.assertEqual(payload, {"draft": False, "prerelease": False, "make_latest": "true"})
            published = True
            release.update(payload)
            raise OSError("lost publication response")

        with self.assertRaisesRegex(OSError, "lost publication"):
            pipeline.upload_github(info, {"52.zip": self.blob}, api)
        pipeline.upload_github(info, {"52.zip": self.blob}, api)
        self.assertTrue(published)
        self.assertEqual(len(assets), 1)

    @patch.dict(os.environ, GH_TOKEN="dummy")
    def test_github_preview_flags(self):
        info = dict(mode="prerelease", version=50, label="test-pre.1", changes="test", commit="a" * 40)
        latest = dict(id=1, tag_name="v49", draft=False, prerelease=False)
        release = {}
        assets = []
        def api(method, url, token, payload=None, body=None, **kwargs):
            path = urlsplit(url).path
            if path.endswith("/latest"):
                return latest
            if "/contents/" in path:
                return {"content": base64.b64encode(helper_review.BASELINE.read_bytes())}
            if "/matching-refs/" in path:
                return []
            if "/git/ref/" in path:
                return {"object": {"type": "commit", "sha": info["commit"]}}
            if path.endswith("/releases"):
                if method == "GET":
                    return [latest] + ([release] if release else [])
                self.assertTrue(payload["draft"] and payload["prerelease"])
                release.update(payload, id=2)
                return release
            if path.endswith("/assets"):
                if method == "GET":
                    return assets
                assets.append(dict(name="50.zip", state="uploaded", size=len(body),
                                   digest="sha256:" + hashlib.sha256(body).hexdigest()))
                return {}
            self.assertTrue(path.endswith("/releases/2"))
            if method == "PATCH":
                self.assertEqual(payload, {"draft": False, "prerelease": True, "make_latest": "false"})
                release.update(payload)
            return release

        with patch.object(prerelease, "confirm_public") as confirm:
            for _ in range(2):
                pipeline.upload_github(info, {"50.zip": self.blob}, api)
            self.assertEqual(confirm.call_count, 2)
            self.assertEqual(len(assets), 1)
            release["prerelease"] = False
            with self.assertRaisesRegex(SystemExit, "conflicting"):
                pipeline.upload_github(info, {"50.zip": self.blob}, api)

    def test_contract(self):
        self.notes.write_text("release notes " * 4000)
        pipeline.prepare("all", self.notes)
        self.assertFalse((self.root / "current").exists())
        with self.assertRaises(FileNotFoundError):
            pipeline.verified()
        pipeline.sign_stage("fake")
        pipeline.sign_stage("fake")
        self.assertEqual(self.calls, 3)
        _, outputs = pipeline.verified()
        dev, github = outputs["dev"], outputs["github"]
        self.assertEqual(github[publish.RECOVERY], b"MZrecovery")
        self.assertNotIn(publish.RECOVERY, dev)
        image = pipeline.stage() / publish.RECOVERY
        image.write_bytes(b"tampered")
        with self.assertRaisesRegex(SystemExit, "recovery image"):
            pipeline.load_stage()
        image.write_bytes(github[publish.RECOVERY])
        self.assertEqual(dev[notices.NAME], notices.checked())
        self.assertEqual(github[notices.NAME], dev[notices.NAME])
        self.assertEqual(dev["news.json.insig"], github["news.json.insig"])
        self.assertTrue(dev["news.json.insig"].startswith(b"IFN1"))
        self.assertEqual(json.loads(dev["news.json"])["posts"][0]["text"], self.notes.read_text().strip())
        self.assertNotEqual(dev["manifest.json"], github["manifest.json"])
        self.assertEqual(json.loads(dev["manifest.json"])["url"],
                         f"{common.DEV_BASE}/{self.version}.zip")
        self.assertEqual(json.loads(github["manifest.json"])["url"],
                         f"https://github.com/{common.GITHUB_REPO}/releases/download/"
                         f"v{self.version}/{self.version}.zip")
        with self.assertRaises(SystemExit):
            publish.verify(dev["manifest.json"], github["manifest.json.insig"], self.keys)
        pipeline.promote_dev(dev)
        for filename, expected in dev.items():
            self.assertEqual(serve.asset_path(self.root / "dev", filename).read_bytes(), expected)
        self.assertIsNone(serve.asset_path(self.root / "dev", "plan.json"))
        path = pipeline.stage() / "news.json"
        path.write_bytes(common.canonical_news([]))
        with self.assertRaises(SystemExit):
            pipeline.verified()
        self.assertEqual(serve.asset_path(self.root / "dev", "news.json").read_bytes(), dev["news.json"])

    def test_independent_announcement(self):
        pipeline.prepare("dev")
        pipeline.sign_stage("fake")
        release = pipeline.stage().resolve()
        files = pipeline.verified()[1]["dev"]
        pipeline.promote_dev(files)
        old = (self.root / "current").resolve()
        self.notes.write_text("Long post 🌟 " * 6000)
        with (patch.object(pipeline, "release_archive", side_effect=AssertionError("built a release")),
              patch.object(common, "read_version", side_effect=AssertionError("used checkout VERSION")),
              patch.object(pipeline, "upload_github", side_effect=AssertionError("edited a release")),
              patch.object(pipeline, "upload_news") as github):
            pipeline.news_command(["all", "Community event", self.notes])
            pipeline.news_command(["status"])
            pipeline.news_command(["sign", "fake"])
            pipeline.news_command(["sign", "fake"])
            pipeline.news_command(["verify"])
            github.assert_not_called()
            self.assertEqual((self.root / "current").resolve(), old)
            self.assertEqual(self.calls, 3)
            with patch.object(pipeline, "switch", side_effect=OSError("interrupted")):
                with self.assertRaisesRegex(OSError, "interrupted"):
                    pipeline.news_command(["promote"])
            self.assertEqual((self.root / "current").resolve(), old)
            pipeline.news_command(["promote"])
            pipeline.news_command(["promote"])
            self.assertEqual(github.call_count, 3)
            new = github.call_args.args[0]
        self.assertEqual(set(new), {"news.json", "news.json.insig"})
        self.assertEqual(pipeline.stage().resolve(), release)
        self.assertEqual(common.NEWS_FILE.read_bytes(), new["news.json"])
        post, = common.load_news()
        self.assertEqual((post["label"], post["text"]), ("Community event", self.notes.read_text().strip()))
        for name, before in files.items():
            path = serve.asset_path(self.root / "dev", name)
            self.assertEqual(path.read_bytes(), new.get(name, before))
            self.assertEqual((old / name).read_bytes(), before)
            if name not in new:
                self.assertTrue(path.samefile(old / name))
        # A previously staged game release cannot revert a newer announcement.
        with self.assertRaisesRegex(SystemExit, "news changed"):
            pipeline.load_stage()

    def test_multiple_pinned_github_transitions(self):
        records = selftest.test_signers((b"A", b"B", b"C", b"D"))
        a, b, c, d = [(r["pk"], r["cred"]) for r in records]
        history = []
        self.change(common, "key_history", lambda: history)
        for version, old, signer in ((48, [a, b], records[1]), (55, [c, b], records[2])):
            history.append((version, old))
            msg = common.canonical_manifest(version, "Transition", 1234, "a" * 64,
                                            common.github_zip_url(version))
            sig = common.sign_assertion_software(msg, signer["seed"], signer["cred"])
            transitions.remember("github", {"manifest.json": msg, "manifest.json.insig": sig})
        news = common.canonical_news([])
        docs = publish.documents(["github"], 72, self.label, self.blob, news)
        sigs = {name: common.sign_assertion_software(msg, records[3]["seed"], records[3]["cred"])
                for name, msg in docs.items()}
        files = publish.assets("github", 72, self.blob, docs, sigs, [c, d])
        transitions.add_channels(files, "github", 72, history, [c, d])
        for channel, version, trusted in ((0, 48, [a, b]), (48, 55, [c, b]), (55, 72, [c, d])):
            name = common.channel_manifest(channel)
            publish.verify(files[name], files[name + ".insig"], trusted)
            self.assertEqual(json.loads(files[name])["url"], common.github_zip_url(version))
        (transitions.archive("github", 48) / "manifest.json").unlink()
        with self.assertRaises(FileNotFoundError):
            transitions.routes("github", 72, history, [c, d])

    def test_rotation_and_automatic_transition(self):
        a, b, c = selftest.test_signers((b"A", b"B", b"C"))
        original = self.keys
        current = [(c["pk"], c["cred"]), original[1]]
        history = [(48, original)]
        server = serve.ThreadingHTTPServer(("127.0.0.1", 0), serve.make_handler(self.root / "dev"))
        self.addCleanup(server.server_close)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)
        self.change(common, "DEV_BASE", f"http://127.0.0.1:{server.server_port}")
        game = self.root / "game"
        client_check.stock(game, client_check.INPUTS)
        inner = game / "insurgency"
        header = self.root / "helper.h"

        def helper(version, keys, previous):
            publish.embed.write_key_header(header, keys, version, previous)
            path = publish.compile_helper(header, windows=False)
            return shutil.copy2(path, self.root / f"helper-{version}")

        def run(exe, *args, ok=True):
            proc = subprocess.run([exe, *args, "--game", game], text=True, capture_output=True, timeout=30)
            self.assertEqual(proc.returncode, 0 if ok else 1, proc.stdout + proc.stderr)
            return proc.stderr

        old = helper(47, original, [])
        bridge = helper(48, current, history)
        old_manifest = publish.documents(["dev"], 47, "Old", self.blob, common.canonical_news([]))["dev/manifest.json"]
        (self.root / "manifest.json").write_bytes(old_manifest)
        (self.root / "manifest.json.insig").write_bytes(self.sign(old_manifest, "fake"))
        (self.root / "47.zip").write_bytes(self.blob)
        run(old, "install", "--bundle", self.root)
        run(bridge, "verify")  # Key A authenticates saved build 47 only.
        run(bridge, "update", "--bundle", self.root, ok=False)

        self.change(common, "key_history", lambda: history)
        self.change(common, "load_fido_keys", lambda: current)
        self.change(prerelease, "published_builds", lambda: {47})
        self.change(common, "read_version", lambda: (48, "Bridge"))
        self.signers = [c, c]
        pipeline.prepare("dev")
        with self.assertRaisesRegex(SystemExit, "credential"):
            pipeline.sign_stage("fake")
        self.signers = [b, b]
        pipeline.sign_stage("fake")
        pipeline.promote()
        transition = (self.root / "current").resolve()
        self.assertEqual((transition / "g0-manifest.json").read_bytes(),
                         (transition / "g48-manifest.json").read_bytes())

        self.change(prerelease, "published_builds", lambda: {48, 49, 50, 51})
        self.change(common, "read_version", lambda: (52, "Current"))
        self.signers = [c, c]
        self.blob = publish.archive({**self.payload, publish.HOME: b"current"}, self.originals, self.helper)
        pipeline.prepare("dev")
        pipeline.sign_stage("fake")
        pipeline.promote()
        active = (self.root / "current").resolve()
        self.assertEqual(json.loads((active / "g0-manifest.json").read_bytes())["version"], 48)
        self.assertEqual(json.loads((active / "g48-manifest.json").read_bytes())["version"], 52)
        # The real old game reader queues the bridge even after the signing
        # key and latest package have changed.
        binary = self.root / "old-client"
        client_check.compile_client(binary, original, 47)
        (inner / "insfix.dev").write_text(common.DEV_BASE)
        www = self.root / "www"
        shutil.copytree(active, www)
        shutil.copy2(transition / "48.zip", www / "48.zip")
        def click():
            subprocess.run([binary, "check", inner, www, "queued", "1", "1", "Bridge"], check=True)
        click()
        run(bridge, "update", "--request")
        run(bridge, "verify")
        self.assertEqual((game / publish.HOME).read_bytes(), b"current")
        run(bridge, "rollback")
        run(bridge, "verify")
        self.assertEqual((game / publish.HOME).read_bytes(), self.payload[publish.HOME])

        # A retired key cannot sign a new offer or a current receipt.
        msg = (active / "g48-manifest.json").read_bytes()
        bad = common.sign_assertion_software(msg, a["seed"], a["cred"])
        (www / "g48-manifest.json.insig").write_bytes(bad)
        pipeline.switch(self.root / "current", www)
        click()
        self.assertIn("Build 48 installed", run(bridge, "update", "--request", ok=False))
        run(bridge, "verify")
        self.assertEqual((game / publish.HOME).read_bytes(), self.payload[publish.HOME])
        # After the bridge, both the client and helper use generation 48.
        (inner / "insfix.dev").unlink(missing_ok=True)
        next_client = self.root / "bridge-client"
        client_check.compile_client(next_client, current, 48, history)
        latest = selftest.release_dir(www)
        optional = www / common.GITHUB_REPO / "refs/heads" / common.PRERELEASE_BRANCH
        optional.mkdir(parents=True)
        def feed(folder, n, label, generation=None):
            data = common.canonical_manifest(n, label, len(self.blob), hashlib.sha256(self.blob).hexdigest(),
                                             common.github_zip_url(n), generation=generation)
            (folder / "g48-manifest.json").write_bytes(data)
            (folder / "g48-manifest.json.insig").write_bytes(self.sign(data, "fake"))
            archive = selftest.github_zip_path(www, n)
            archive.parent.mkdir(parents=True, exist_ok=True)
            archive.write_bytes(self.blob)
        feed(latest, 52, "Current")
        feed(optional, 53, "Test-pre.1", 48)
        run(bridge, "track", "prerelease")
        subprocess.run([next_client, "check", inner, www, "queued", "1", "1", "Test-pre.1"], check=True)
        run(bridge, "update", "--request")
        run(bridge, "track", "release")
        run(bridge, "verify")
        feed(latest, 54, "Stable")
        subprocess.run([next_client, "check", inner, www, "queued", "1", "1", "Stable"], check=True)
        run(bridge, "update", "--request")
        run(bridge, "verify")
        receipt = game / ".insfix/installed"
        receipt.write_bytes(len(msg).to_bytes(4, "little") + msg + bad + self.blob)
        self.assertIn("unknown release signer", run(bridge, "verify", ok=False))
        (transitions.archive("dev", 48) / "manifest.json.insig").write_bytes(bad)
        with self.assertRaises(SystemExit):
            pipeline.load_stage()

    def test_explicit_news_edit_preserves_remote_base(self):
        previous = common.news_with_changes("Old", "remove this")
        edited = common.canonical_news([])
        common.NEWS_FILE.write_bytes(edited)
        with patch.object(pipeline, "_git", return_value=previous.decode()):
            pipeline.news_command(["github"])
        pipeline.news_command(["sign", "fake"])
        with patch.object(pipeline, "check_remote_news") as check, patch.object(pipeline, "upload_news"):
            pipeline.news_command(["promote"])
            self.assertEqual(check.call_args.args[0], hashlib.sha256(previous).hexdigest())
            self.assertEqual(check.call_args.args[1]["news.json"], edited)

    def test_news_stage_guards(self):
        pipeline.news_command(["github", "Notice", self.notes])
        folder = self.root / "staging/pending-news"
        with patch.object(pipeline, "upload_news") as upload:
            with self.assertRaises(FileNotFoundError):
                pipeline.news_command(["promote"])
            pipeline.news_command(["sign", "fake"])
            signed = folder / "news.json.insig"
            saved = signed.read_bytes()
            signed.write_bytes(b"broken")
            with self.assertRaisesRegex(SystemExit, "invalid"):
                pipeline.news_command(["promote"])
            signed.write_bytes(saved)
            (folder / "news.json").write_bytes(b"edited")
            with self.assertRaisesRegex(SystemExit, "staged announcements"):
                pipeline.news_command(["promote"])
            upload.assert_not_called()
            pipeline.news_command(["dev", "LAN only", self.notes])
            pipeline.news_command(["sign", "fake"])
            with self.assertRaisesRegex(SystemExit, "dev release"):
                pipeline.news_command(["promote"])
            common.NEWS_FILE.write_bytes(common.news_with_changes("Other", "Changed"))
            with self.assertRaisesRegex(SystemExit, "history changed"):
                pipeline.news_command(["promote"])
            upload.assert_not_called()

    def test_dev_news_is_a_preview(self):
        pipeline.prepare("dev")
        pipeline.sign_stage("fake")
        folder, _, blob, docs = pipeline.load_stage()
        signatures = {name: (folder / (name + ".insig")).read_bytes() for name in docs}
        pipeline.promote_dev(publish.assets("dev", self.version, blob, docs, signatures, self.keys))
        with patch.object(pipeline, "upload_news") as github:
            pipeline.news_command(["dev", "Preview", self.notes])
            pipeline.news_command(["sign", "fake"])
            pipeline.news_command(["promote"])
            github.assert_not_called()
        self.assertIn(b"Preview", (self.root / "current/news.json").read_bytes())
        self.assertEqual(common.load_news(), [])

    @patch.dict(os.environ, GH_TOKEN="fixture")
    def test_github_news_branch(self):
        refs, commits, blobs, trees = [], {}, {}, {}
        branch = "refs/heads/insfix-news"
        def api(method, url, token, payload=None):
            self.assertEqual(token, "fixture")
            prefix = f"https://api.github.com/repos/{common.GITHUB_REPO}/git/"
            self.assertTrue(url.startswith(prefix))
            path = url[len(prefix):]
            if method == "GET" and path.startswith("blobs/"):
                return {"content": base64.b64encode(blobs[path.split("/")[1]])}
            if (method, path) == ("GET", "matching-refs/" + branch[5:]):
                return refs
            if method == "GET" and path.startswith("commits/"):
                return commits[path.split("/")[1]]
            if method == "GET" and path.startswith("trees/"):
                return trees[path.split("/")[1]]
            if method == "POST" and path in ("blobs", "trees", "commits"):
                sha = hashlib.sha256(json.dumps(payload).encode()).hexdigest()
                if path == "blobs":
                    blobs[sha] = base64.b64decode(payload["content"])
                elif path == "trees":
                    name = "news.json" if branch.endswith("-news") else "g0-manifest.json"
                    self.assertEqual({e["path"] for e in payload["tree"]}, {name, name + ".insig"})
                    trees[sha] = payload
                else:
                    self.assertEqual(payload["parents"], [refs[0]["object"]["sha"]] if refs else [])
                    commits[sha] = {"tree": {"sha": payload["tree"]}}
                return {"sha": sha}
            if refs:
                self.assertEqual((method, path, payload["force"]), ("PATCH", branch, False))
            else:
                self.assertEqual((method, path, payload["ref"]), ("POST", "refs", branch))
            refs[:] = [{"ref": branch, "object": {"sha": payload["sha"]}}]
            return refs[0]

        with patch.object(pipeline, "_api", api):
            for title in ("First", "Second"):
                pipeline.news_command(["github", title, self.notes])
                pipeline.news_command(["sign", "fake"])
                pipeline.news_command(["promote"])
                pipeline.news_command(["promote"])
                self.assertFalse((self.root / "current").exists())
                self.assertFalse(pipeline.stage().exists())
            self.assertEqual(len(commits), 2)
            tree = trees[commits[refs[0]["object"]["sha"]]["tree"]["sha"]]
            files = {e["path"]: blobs[e["sha"]] for e in tree["tree"]}
            publish.verify_document("news.json", files["news.json"], files["news.json.insig"], self.keys)
            self.assertEqual([p["label"] for p in json.loads(files["news.json"])["posts"]], ["Second", "First"])
            tree["tree"].append({"path": "README.md"})
            with self.assertRaisesRegex(SystemExit, "unexpected files"):
                pipeline.news_command(["promote"])

        refs.clear()
        branch = "refs/heads/insfix-prerelease"
        with patch.object(prerelease, "confirm_public"):
            def pair(n):
                msg = common.canonical_manifest(n, "test-pre.1", 1, "a"*64, common.github_zip_url(n), generation=0)
                return {"manifest.json": msg, "manifest.json.insig": self.sign(msg, "fake")}

            first = pair(50)
            prerelease.advance(first, api, "fixture")
            prerelease.advance(first, api, "fixture")
            self.assertEqual(len(commits), 3)
            prerelease.advance(pair(51), api, "fixture")
            self.assertEqual(len(commits), 4)
            with self.assertRaisesRegex(SystemExit, "stale"):
                prerelease.advance(first, api, "fixture")


    def test_dev_interruption_and_version_reuse(self):
        def generation(v, blob):
            docs = publish.documents(["dev"], v, self.label, blob, common.canonical_news([]))
            sigs = {k: self.sign(data, "fake") for k, data in docs.items()}
            return publish.assets("dev", v, blob, docs, sigs, self.keys)
        a = generation(1, self.blob)
        b = generation(2, publish.archive(self.payload, self.originals, self.helper + b"next"))
        pipeline.promote_dev(a)
        with self.assertRaises(SystemExit):
            pipeline.promote_dev(generation(1, b["2.zip"]))
        with patch.object(pipeline, "switch", side_effect=OSError("interrupted")):
            with self.assertRaises(OSError):
                pipeline.promote_dev(b)
        def read(name):
            return serve.asset_path(self.root / "dev", name).read_bytes()
        self.assertEqual(read("manifest.json"), a["manifest.json"])
        pipeline.promote_dev(b)
        self.assertEqual(read("manifest.json"), b["manifest.json"])
        self.assertEqual(read("1.zip"), a["1.zip"])
        with self.assertRaises(SystemExit):
            pipeline.promote_dev(a)

    def test_server_switch(self):
        root = self.root / "dev"
        root.mkdir()
        (root / "manifest.json").write_bytes(b"legacy")
        (root / "42.zip").write_bytes(b"old")
        server = serve.ThreadingHTTPServer(("127.0.0.1", 0), serve.make_handler(root))
        self.addCleanup(server.server_close)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)

        def fetch(name):
            url = f"http://127.0.0.1:{server.server_port}/{name}"
            with urllib.request.urlopen(url, timeout=3) as response:
                return response.read()

        with self.assertRaises(urllib.error.HTTPError):
            fetch("manifest.json")
        (root / "manifest.json").write_bytes(b'{"version":42}')
        pipeline.prepare("dev")
        pipeline.sign_stage("fake")
        self.assertEqual(self.calls, 2)
        with self.assertRaises(urllib.error.HTTPError):
            fetch("manifest.json")
        pipeline.promote()
        self.assertEqual(fetch("manifest.json"), (pipeline.stage() / "dev/manifest.json").read_bytes())
        with self.assertRaises(urllib.error.HTTPError):
            fetch("42.zip")
        self.assertEqual(fetch("InsFix.exe"), self.helper)
        self.assertEqual(fetch(f"{self.version}.zip"), self.blob)
        self.assertEqual(fetch(notices.NAME), notices.checked())
        with self.assertRaises(urllib.error.HTTPError) as err:
            fetch("plan.json")
        self.assertEqual(err.exception.code, 404)
        err.exception.close()

    def test_deterministic(self):
        path = self.root / "file"
        path.write_bytes(self.payload[publish.CLIENT])
        os.utime(path, (100000, 100000))
        self.assertEqual(self.blob, publish.archive({**self.payload, publish.CLIENT: path.read_bytes()},
                                                    self.originals, self.helper))

    def test_queued_github_archive_survives_new_release(self):
        # Move latest between accepting an offer and fetching its ZIP.
        releases = self.root / common.GITHUB_REPO / "releases"
        latest = releases / "latest/download"
        latest.mkdir(parents=True)

        def publish_fixture(version):
            blob = publish.archive({**self.payload, publish.HOME: str(version).encode()},
                                   self.originals, self.helper)
            docs = publish.documents(["github"], version, self.label, blob, common.canonical_news([]))
            tagged = releases / "download" / f"v{version}"
            tagged.mkdir(parents=True)
            (tagged / f"{version}.zip").write_bytes(blob)
            (latest / "manifest.json").write_bytes(docs["github/manifest.json"])

        publish_fixture(47)
        queued = json.loads((latest / "manifest.json").read_bytes())
        publish_fixture(48)
        self.assertEqual(json.loads((latest / "manifest.json").read_bytes())["version"], 48)
        path = self.root / urlsplit(queued["url"]).path.lstrip("/")
        self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), queued["sha256"])

    def test_license_travels_with_update(self):
        with zipfile.ZipFile(io.BytesIO(self.blob)) as package:
            self.assertEqual(package.comment, self.notice)
            self.assertEqual(package.read("LICENSE"), self.notice)
            self.assertEqual(package.read(notices.NAME), notices.checked())
            self.assertEqual(package.namelist(), list(publish.MEMBERS))
            self.assertFalse(any(name.lower().endswith(".dll") for name in package.namelist()))
            for name in publish.DLLS:
                self.assertNotIn(self.payload[name], self.blob)
                self.assertNotIn(self.originals[name], self.blob)
        with self.assertRaisesRegex(SystemExit, "third-party notices"):
            publish.archive({**self.payload, notices.NAME: b"stale"}, self.originals, self.helper)
        for invalid in (b"", b"x" * 65536):
            with self.assertRaisesRegex(SystemExit, "LICENSE"):
                publish.archive({**self.payload, "LICENSE": invalid}, self.originals, self.helper)

    def test_dll_release_refused(self):
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as package:
            package.writestr("bin/client.dll", b"client")
            package.writestr("html/news_home.html", b"page")
        with self.assertRaises(SystemExit):
            publish.documents(["dev"], self.version, self.label, buf.getvalue(), common.canonical_news([]))
        with self.assertRaises(SystemExit):
            publish.archive({**self.payload, publish.CLIENT: b"x" * 4096}, self.originals, self.helper)

    def test_installer(self):
        root = self.root / "disposable game"
        client_check.stock(root, client_check.INPUTS)
        header = self.root / "upd_embed.h"
        publish.embed.write_key_header(header, self.keys)
        exe = publish.compile_helper(header, windows=False)

        def stage(version, blob):
            docs = publish.documents(["dev"], version, self.label, self.blob, common.canonical_news([]))
            manifest = json.loads(docs["dev/manifest.json"])
            message = common.canonical_manifest(version, self.label, len(blob),
                                                hashlib.sha256(blob).hexdigest(), manifest["url"])
            (self.root / "manifest.json").write_bytes(message)
            (self.root / "manifest.json.insig").write_bytes(self.sign(message, "fixture"))
            (self.root / f"{version}.zip").write_bytes(blob)

        def run(action, success=True):
            args = [exe, action, "--game", root]
            if action in ("install", "update"):
                args.extend(["--bundle", self.root])
            result = subprocess.run(args, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0 if success else 1, result.stdout + result.stderr)
            return result.stderr

        dll = root / publish.CLIENT
        stage(1, self.blob)
        dll.write_bytes(b"unknown")
        run("install", False)
        self.assertFalse((root / ".insfix/stock").exists())
        dll.write_bytes(self.originals[publish.CLIENT])
        for name in ("manifest.json", "manifest.json.insig", "1.zip"):
            path = self.root / name
            original = path.read_bytes()
            path.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
            run("install", False)
            path.write_bytes(original)
        for name in ("../other", "/other", "bin/client.dll", "patches/engine.ifd", "compressed", None):
            buf = io.BytesIO()
            with zipfile.ZipFile(io.BytesIO(self.blob)) as src, zipfile.ZipFile(buf, "w") as altered:
                for index, member in enumerate(src.namelist()):
                    if index == 0 and name is None:
                        continue
                    if name == "compressed":
                        altered.writestr(member, src.read(member), zipfile.ZIP_DEFLATED)
                    else:
                        altered.writestr(member if index else name, src.read(member))
            stage(1, buf.getvalue())
            run("install", False)
        self.assertFalse((root / ".insfix/stock").exists())
        stage(1, self.blob)
        run("install")
        run("verify")
        self.assertEqual(dll.read_bytes(), self.payload[publish.CLIENT])

        # A changed DLL may be a Steam update or another mod. Check every
        # managed DLL, including one late in the sorted transaction.
        def snapshot():
            return {p.relative_to(root): p.read_bytes() for p in root.rglob("*") if p.is_file()}

        for name in publish.DLLS:
            path = root / name
            path.write_bytes(self.originals[name][:-5] + b"steam")
            # Even a repairable file earlier in the plan must stay untouched.
            if name == publish.CLIENT:
                (root / publish.OUTER[0]).unlink()
            before = snapshot()
            for action in ("verify", "repair", "uninstall"):
                with self.subTest(action=action, name=name):
                    error = run(action, False)
                    self.assertIn(f"{name} changed outside InsFix", error)
                    self.assertNotIn("Run repair", error)
                    self.assertEqual(snapshot(), before)
            path.write_bytes(self.payload[name])
            if name == publish.CLIENT:
                (root / publish.OUTER[0]).write_bytes(self.payload[publish.OUTER[0]])

        dll.write_bytes(self.originals[publish.CLIENT])
        run("repair")
        run("verify")
        dll.unlink()
        self.assertIn("Run repair", run("verify", False))
        run("repair")
        run("verify")
        changed = self.originals[publish.CLIENT][:-4] + b"next"
        next_zip = publish.archive({**self.payload, publish.CLIENT: changed}, self.originals, self.helper)
        stage(1, next_zip)
        run("update", False)
        stage(4, next_zip)
        run("update")
        self.assertEqual(dll.read_bytes(), changed)
        stage(1, self.blob)
        run("update", False)
        run("rollback")
        run("verify")
        self.assertEqual(dll.read_bytes(), self.payload[publish.CLIENT])
        dll.unlink()
        (root / publish.OUTER[0]).write_bytes(self.originals[publish.OUTER[0]])
        run("uninstall")
        for name in publish.DLLS:
            self.assertEqual((root / name).read_bytes(), self.originals[name])

    def test_interrupted_inventory_update(self):
        game = self.root / "test game"
        client_check.stock(game, client_check.INPUTS)
        header = self.root / "upd_embed.h"
        publish.embed.write_key_header(header, self.keys)
        exe = publish.compile_helper(header, windows=False)
        state = game / ".insfix"
        receipt = state / "installed"
        added = "insurgency/html/temporary.txt"
        changed = {**self.payload, added: b"new asset",
                   publish.CLIENT: self.originals[publish.CLIENT][:-4] + b"next"}
        expanded = publish.archive(changed, self.originals, self.helper, (*publish.FILES, added))

        def run(*args):
            subprocess.run([exe, *args, "--game", game], check=True)

        def install(number, blob):
            docs = publish.documents(["dev"], number, self.label, blob, common.canonical_news([]))
            message = docs["dev/manifest.json"]
            (self.root / "manifest.json").write_bytes(message)
            (self.root / "manifest.json.insig").write_bytes(self.sign(message, "fixture"))
            (self.root / f"{number}.zip").write_bytes(blob)
            run("update", "--bundle", self.root)

        def snapshot(directory):
            return {p.name: p.read_bytes() for p in directory.iterdir()}

        install(1, self.blob)
        before = receipt.read_bytes()
        snapshots = {name: snapshot(state / name) for name in ("stock", "previous")}
        for name in snapshots:
            shutil.copytree(state / name, self.root / name)

        # The final rename turns pending into previous. Use the real journal
        # and signed releases to replay interruptions without a timing race.
        for point in ("before receipt", "rotating stock", "rotating previous"):
            with self.subTest(point=point):
                install(2, expanded)
                self.assertNotEqual(receipt.read_bytes(), before)
                self.assertEqual((game / added).read_bytes(), changed[added])
                (state / "previous").rename(state / "pending")
                prior = "previous.old" if point == "rotating previous" else "previous"
                shutil.copytree(self.root / "previous", state / prior)
                if point != "rotating previous":
                    (state / "stock").rename(state / "stock.next")
                if point == "before receipt":
                    receipt.write_bytes(before)
                    shutil.copytree(self.root / "stock", state / "stock")
                else:
                    shutil.copytree(self.root / "stock", state / "stock.old")
                run("verify")
                self.assertEqual(receipt.read_bytes(), before)
                self.assertFalse((game / added).exists())
                for name in publish.FILES:
                    self.assertEqual((game / name).read_bytes(), self.payload[name], name)
                for name, saved in snapshots.items():
                    self.assertEqual(snapshot(state / name), saved)
                for name in ("pending", "stock.next", "stock.old", "previous.old"):
                    self.assertFalse((state / name).exists(), name)

        # The interrupted attempts must not consume the existing rollback.
        run("rollback")
        self.assertFalse(receipt.exists())
        self.assertEqual((game / publish.CLIENT).read_bytes(), self.originals[publish.CLIENT])
        run("rollback")
        run("verify")
        self.assertEqual(receipt.read_bytes(), before)

    def test_inventory_transitions_and_large_download(self):
        game = self.root / "test game"
        client_check.stock(game, client_check.INPUTS)
        header = self.root / "upd_embed.h"
        publish.embed.write_key_header(header, self.keys)
        exe = publish.compile_helper(header, windows=False)
        added = "insurgency/html/images/logo.png"
        replaced = "insurgency/custom/insfix/resource/banner.res"
        unrelated = game / "insurgency/cfg/profile.cfg"
        unrelated.parent.mkdir()
        unrelated.write_bytes(b"settings")
        (game / replaced).parent.mkdir(parents=True)
        (game / replaced).write_bytes(b"prior")
        server = serve.ThreadingHTTPServer(("127.0.0.1", 0), serve.make_handler(self.root / "dev"))
        self.addCleanup(server.server_close)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)
        base = f"http://127.0.0.1:{server.server_port}"
        assets = self.root / "generations/patches"
        assets.mkdir(parents=True)

        def run(*args, ok=True):
            result = subprocess.run([exe, *args, "--game", game], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0 if ok else 1, result.stdout + result.stderr)

        def offer(version, release):
            message = common.canonical_manifest(version, self.label, len(release),
                                                hashlib.sha256(release).hexdigest(), f"{base}/{version}.zip")
            (assets / f"{version}.zip").write_bytes(release)
            (game / "insurgency/insfix-request.json").write_bytes(message)
            (game / "insurgency/insfix-request.json.insig").write_bytes(self.sign(message, "fixture"))

        for name in ["../escape.txt", "insurgency/cfg/autoexec.cfg", "bin/other.exe",
                     "insurgency/html/aux.txt", "insurgency/html/test.dll", "insurgency/html/x./a.txt",
                     "insurgency/html/test:stream.js", "insurgency/html/Logo.png", publish.CLIENT]:
            with self.assertRaises(SystemExit):
                publish.validate_names((*publish.FILES, name))
        # Start with the pre-inventory format. A manually upgraded helper
        # must still understand the installed receipt after rollback.
        legacy = io.BytesIO()
        with zipfile.ZipFile(legacy, "w") as zf:
            for name in (publish.UPDATER / "legacy-paths.txt").read_text().splitlines():
                if name.endswith(".dll"):
                    path = game / name
                    if not path.exists():
                        path.parent.mkdir(parents=True, exist_ok=True)
                        path.write_bytes(bytes(4096))
                    stock = path.read_bytes()
                    zf.writestr("patches/" + Path(name).stem + ".ifd",
                                publish.delta.encode(stock, stock[:-3] + b"old"))
                else:
                    zf.writestr(name, b"legacy")
            zf.writestr("LICENSE", self.notice)
            zf.writestr("InsFix.exe", self.helper)
        offer(1, legacy.getvalue())
        run("update", "--request")
        run("verify")
        large = b"x" * ((12 << 20) + 1)
        entries = {**self.payload, added: large, replaced: b"new"}
        expanded = publish.archive(entries, self.originals, self.helper,
                                   (added, *reversed(publish.FILES), replaced))
        offer(3, expanded)
        (assets / "3.zip").write_bytes(expanded[:-1])
        run("update", "--request", ok=False)
        self.assertFalse((game / added).exists())
        self.assertEqual((game / replaced).read_bytes(), b"prior")
        offer(3, expanded)
        run("update", "--request")
        self.assertEqual((game / added).read_bytes(), large)
        self.assertEqual((game / replaced).read_bytes(), b"new")
        run("verify")
        run("rollback")
        run("verify")
        self.assertEqual((game / publish.HOME).read_bytes(), b"legacy")
        run("rollback")
        run("verify")
        offer(4, self.blob)
        (game / replaced).write_bytes(b"edited")
        run("update", "--request", ok=False)
        self.assertEqual((game / replaced).read_bytes(), b"edited")
        run("repair")
        run("update", "--request")
        self.assertFalse((game / added).exists())
        self.assertEqual((game / replaced).read_bytes(), b"prior")
        run("rollback")
        run("verify")
        self.assertEqual((game / added).read_bytes(), large)
        self.assertEqual((game / replaced).read_bytes(), b"new")
        run("uninstall")
        self.assertFalse((game / added).exists())
        self.assertEqual((game / replaced).read_bytes(), b"prior")
        self.assertEqual(unrelated.read_bytes(), b"settings")

    @patch.dict(os.environ, GH_TOKEN="dummy")
    def test_github_publication_drift(self):
        info = dict(version=49, label="Stable", changes="line\nnext", commit="a" * 40)
        expected = dict(id=3, draft=True, tag_name="v49", target_commitish=info["commit"],
                        name=info["label"], body="line\r\nnext", prerelease=False)
        asset = dict(name="49.zip", state="uploaded", size=len(self.blob),
                     digest="sha256:" + hashlib.sha256(self.blob).hexdigest())

        def api(method, url, token, payload=None, **kwargs):
            nonlocal published
            path = urlsplit(url).path
            if "/matching-refs/" in path:
                return []
            if path.endswith("/git/ref/heads/dev"):
                return {"object": {"sha": info["commit"]}}
            if path.endswith("/releases"):
                return [expected.copy()]
            if path.endswith("/assets"):
                return [] if published and fault == "assets" else [asset]
            if path.endswith("/git/ref/tags/v49"):
                return {"object": {"type": "commit", "sha": "b" * 40 if fault == "ref" else info["commit"]}}
            if path.endswith("/releases/latest"):
                return dict(expected, draft=False, id=7 if fault == "latest" else 3)
            self.assertTrue(path.endswith("/releases/3"))
            if method == "PATCH":
                self.assertEqual(payload, {"draft": False, "prerelease": False, "make_latest": "true"})
                published = True
                return dict(expected, draft=False)
            item = dict(expected, draft=not published)
            if not published and fault in expected:
                item[fault] = False if fault == "draft" else True if fault == "prerelease" else "changed"
            if published and fault == "public":
                item["body"] = "edited after publication"
            return item

        for fault in [*expected, "public", "ref", "latest", "assets"]:
            with self.subTest(fault=fault):
                published = False
                with self.assertRaises(SystemExit):
                    pipeline.upload_github(info, {"49.zip": self.blob}, api)
                self.assertEqual(published, fault not in expected)

    @patch.dict(os.environ, GH_TOKEN="dummy")
    def test_github_resume(self):
        state = {}
        assets = []
        info = dict(version=10, label="test", changes="line", commit="a" * 40)
        files = {"news.json": b"news", "10.zip": self.blob}
        interrupted = True

        def api(method, url, token, payload=None, body=None, **kwargs):
            nonlocal interrupted
            path = urlsplit(url).path
            if path.endswith("/git/ref/heads/dev"):
                return {"object": {"sha": remote}}
            if path.endswith("/git/ref/tags/v10"):
                return {"object": {"type": "commit", "sha": info["commit"]}}
            if method == "GET" and path.endswith(("/releases/7", "/releases/latest")):
                return state
            if "matching-refs" in path:
                return []
            if path.endswith("/releases"):
                if method == "GET":
                    return [state] if state else []
                self.assertTrue(payload["draft"])
                state.update(payload, id=7)
                return state
            if path.endswith("/assets"):
                if method == "GET":
                    return assets
                if assets and interrupted:
                    interrupted = False
                    raise OSError("dropped upload")
                name = parse_qs(urlsplit(url).query)["name"][0]
                assets.append(dict(name=name, state="uploaded", size=len(body),
                                   digest="sha256:" + hashlib.sha256(body).hexdigest()))
                return {}
            self.assertEqual(method, "PATCH")
            self.assertEqual(len(assets), len(files))
            state.update(payload)
            return state

        remote = "b" * 40
        with self.assertRaisesRegex(SystemExit, "remote dev branch moved"):
            pipeline.upload_github(info, files, api)
        self.assertFalse(state)
        remote = info["commit"]
        with self.assertRaises(OSError):
            pipeline.upload_github(info, files, api)
        self.assertTrue(state["draft"])
        with self.assertRaises(SystemExit):
            pipeline.upload_github(info, dict(files, **{"news.json": b"other"}), api)
        pipeline.upload_github(info, files, api)
        self.assertFalse(state["draft"])
        remote = "b" * 40
        pipeline.upload_github(info, files, api)
        self.assertEqual(len(assets), 2)


if __name__ == "__main__":
    unittest.main()
