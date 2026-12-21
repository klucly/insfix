"""Offline path checks using placeholder files only."""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

if __package__:
    from .build_paths import PATCH, write_dll
else:
    from build_paths import PATCH, write_dll


class BuildPathsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.stock = self.root / "stock"
        self.stock.write_bytes(b"stock")

    def test_output_is_separate(self):
        dest = self.root / "bin/client.dll"
        write_dll(dest, self.stock, b"first")
        write_dll(dest, self.stock, b"second")
        self.assertEqual(dest.read_bytes(), b"second")
        self.assertEqual(self.stock.read_bytes(), b"stock")

    def test_refuse_aliases(self):
        link = self.root / "link"
        link.symlink_to(self.stock)
        hard = self.root / "hard"
        hard.hardlink_to(self.stock)
        for dest in (self.stock, link, hard):
            with self.assertRaises(SystemExit):
                write_dll(dest, self.stock, b"changed")
        self.assertEqual(self.stock.read_bytes(), b"stock")

    def test_standalone_source_is_the_checkout(self):
        result = subprocess.run(
            [sys.executable, "-B", "-c",
             "import build; assert build.ROOT == build.build.__defaults__[0] == build.PATCH.parent"],
            cwd=PATCH, env=dict(os.environ, INSFIX_SOURCE=str(self.root)), check=False)
        self.assertEqual(result.returncode, 0)

    def test_driver_rejects_bad_inputs_without_publishing(self):
        client = self.root / "inputs/insurgency/bin/client.dll"
        client.parent.mkdir(parents=True)
        client.write_bytes(b"unsupported")
        output = self.root / "result"
        (self.root / "models").mkdir()
        (self.root / "alias").symlink_to(self.root / "models")
        cmd = [sys.executable, str(PATCH / "build_all.py"), "--models", "models",
               "--pristine", "inputs", "--out"]
        for dest, message in ((self.root, "already exists"), (PATCH / "out", "outside patch/"),
                              (self.root / "inputs/out", "outside the input"),
                              (self.root / "alias/out", "outside the input"),
                              (output, "unexpected pristine client")):
            result = subprocess.run([*cmd, dest], cwd=self.root, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(message, result.stderr)
        self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
