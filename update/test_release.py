"""Offline producer-to-client and interrupted promotion tests."""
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
import client_check
import pipeline
import publish
import notices
import selftest
import serve
import sign_manifest


class PublicBuildTest(unittest.TestCase):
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
        self.change(common, "UPDATE", self.root)
        self.change(common, "NEWS_FILE", self.root / "news.json")
        self.change(common, "load_fido_keys", lambda: self.keys)
        self.change(pipeline, "build_full", lambda folder: None)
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
        with patch.object(common, "public_keys", return_value=self.keys[::-1]):
            with self.assertRaisesRegex(SystemExit, "generated input differs"):
                publish.checked_build(folder)
        client.write_bytes(b"changed")
        with self.assertRaisesRegex(SystemExit, "output changed"):
            publish.checked_build(folder)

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
        self.assertEqual(dev[notices.NAME], notices.checked())
        self.assertEqual(github[notices.NAME], dev[notices.NAME])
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
        dll.write_bytes(b"damaged")
        run("verify", False)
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
        run("uninstall")
        self.assertEqual(dll.read_bytes(), self.originals[publish.CLIENT])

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
