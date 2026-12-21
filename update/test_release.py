"""Offline producer-to-client and interrupted promotion tests."""
import hashlib
import io
import json
import os
import tempfile
import unittest
import threading
import urllib.error
import urllib.request
import zipfile
from pathlib import Path
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

import common
import pipeline
import publish
import selftest
import serve
import sign_manifest


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="insfix-release-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.version, self.label = common.read_version()
        self.notice = (common.ROOT / "LICENSE").read_bytes()
        self.blob = publish.archive(b"new client", b"updated HTML", self.notice)
        self.signers = selftest.test_signers()
        self.keys = [(s["pk"], s["cred"]) for s in self.signers]
        self.change(common, "UPDATE", self.root)
        self.change(common, "NEWS_FILE", self.root / "news.json")
        self.change(common, "load_fido_keys", lambda: self.keys)
        self.change(pipeline, "build_client", lambda folder: None)
        self.change(pipeline, "require_release_commit", lambda path: None)
        self.change(pipeline, "_git", lambda *args: "a" * 40)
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
        with patch.object(common, "load_fido_keys", return_value=self.keys[::-1]):
            with self.assertRaisesRegex(SystemExit, "generated input differs"):
                publish.checked_build(folder)
        client.write_bytes(b"changed")
        with self.assertRaisesRegex(SystemExit, "output changed"):
            publish.checked_build(folder)

    def test_reuse_skips_builder(self):
        with patch.object(pipeline, "build_client", side_effect=AssertionError("unexpected rebuild")):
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
        with patch.object(pipeline, "upload_github") as github:
            with patch.object(pipeline, "switch", side_effect=OSError("interrupted dev activation")):
                with self.assertRaises(OSError):
                    pipeline.promote()
            self.assertIsNone(pipeline.status()["local_dev"])
            self.assertFalse(common.NEWS_FILE.exists())
            pipeline.promote()
            self.assertEqual(github.call_count, 2)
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

        with patch.object(pipeline, "upload_github") as github:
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

    def test_contract(self):
        pipeline.prepare("all", self.notes)
        self.assertFalse((self.root / "current").exists())
        with self.assertRaises(FileNotFoundError):
            pipeline.verified()
        pipeline.sign_stage("fake")
        pipeline.sign_stage("fake")
        self.assertEqual(self.calls, 3)
        _, outputs = pipeline.verified()
        dev, github = outputs["dev"], outputs["github"]
        self.assertEqual(dev["news.json.insig"], github["news.json.insig"])
        self.assertNotEqual(dev["manifest.json"], github["manifest.json"])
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

    def test_dev_interruption_and_version_reuse(self):
        def generation(v, blob):
            docs = publish.documents(["dev"], v, self.label, blob, common.canonical_news([]))
            sigs = {k: self.sign(data, "fake") for k, data in docs.items()}
            return publish.assets("dev", v, blob, docs, sigs, self.keys)
        a = generation(1, self.blob)
        b = generation(2, publish.archive(b"second", b"page", self.notice))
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

        self.assertEqual(fetch("manifest.json"), b"legacy")
        (root / "manifest.json").write_bytes(b'{"version":42}')
        pipeline.prepare("dev")
        pipeline.sign_stage("fake")
        self.assertEqual(self.calls, 2)
        self.assertEqual(fetch("manifest.json"), b'{"version":42}')
        pipeline.promote()
        self.assertEqual(fetch("manifest.json"), (pipeline.stage() / "dev/manifest.json").read_bytes())
        self.assertEqual(fetch("42.zip"), b"old")
        self.assertEqual(fetch(f"{self.version}.zip"), self.blob)
        with self.assertRaises(urllib.error.HTTPError) as err:
            fetch("plan.json")
        self.assertEqual(err.exception.code, 404)
        err.exception.close()

    def test_deterministic(self):
        path = self.root / "file"
        path.write_bytes(b"new client")
        os.utime(path, (100000, 100000))
        self.assertEqual(self.blob, publish.archive(path.read_bytes(), b"updated HTML", self.notice))

    def test_license_travels_with_update(self):
        with zipfile.ZipFile(io.BytesIO(self.blob)) as package:
            self.assertEqual(package.comment, self.notice)
            self.assertEqual(package.namelist(), ["bin/client.dll", "html/news_home.html"])
        for invalid in (b"", b"x" * 65536):
            with self.assertRaisesRegex(SystemExit, "LICENSE"):
                publish.archive(b"dll", b"page", invalid)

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

        with self.assertRaises(OSError):
            pipeline.upload_github(info, files, api)
        self.assertTrue(state["draft"])
        with self.assertRaises(SystemExit):
            pipeline.upload_github(info, dict(files, **{"news.json": b"other"}), api)
        pipeline.upload_github(info, files, api)
        self.assertFalse(state["draft"])
        pipeline.upload_github(info, files, api)
        self.assertEqual(len(assets), 2)


if __name__ == "__main__":
    unittest.main()
