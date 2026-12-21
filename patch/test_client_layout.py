"""Offline checks for the 32-bit client layout and position independence."""
import subprocess
import tempfile
import unittest
from pathlib import Path

if __package__:
    from . import build
else:
    import build


class ClientLayoutTest(unittest.TestCase):
    def test_absolute_pointer_is_rejected_before_linking(self):
        with tempfile.TemporaryDirectory() as tmp:
            obj = Path(tmp) / "pointer.o"
            subprocess.run(["as", "--32", "-o", obj], input=b".data\n.long target\n.text\ntarget: ret\n",
                           check=True)
            with self.assertRaisesRegex(SystemExit, "R_386_32"):
                build.check_relocations([obj])
