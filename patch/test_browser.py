"""Replay synthetic Play events against the production x86 routines."""
import difflib
import subprocess
import tempfile
import unittest
from pathlib import Path

if __package__:
    from . import build
else:
    import build

FIXTURES = build.PATCH / "replay"


def compile_replay(work):
    # Shadow only the game address bindings in a test-only directory.
    build.write_import_stores()
    (work / "upd_stores.inc").write_bytes((build.WORK / "upd_stores.inc").read_bytes())
    base = (build.PATCH / "cave32/base.s").read_text()
    for original, fake in (
        (".equ STRICMP,  0x103df230", ".equ STRICMP, replay_stricmp"),
        (".equ SHOWHIDE, 0x10447fc0", ".equ SHOWHIDE, replay_showhide"),
        ("add eax, 0x10175791 - 1b", "add eax, replay_globals_slot - 1b"),
    ):
        if base.count(original) != 1:
            raise ValueError(f"review changed game binding: {original}")
        base = base.replace(original, fake)
    (work / "cave32").mkdir(exist_ok=True)
    (work / "cave32/base.s").write_text(base)
    subprocess.run(["as", "--32", "-I", build.PATCH, "-o", "adapter.o", FIXTURES / "adapter.s"],
                   cwd=work, check=True)
    subprocess.run(["gcc", "-m32", "-O2", "-Wall", "-Wextra", "-Werror", "-no-pie",
                    FIXTURES / "scenarios.c", "adapter.o", "-o", "replay"], cwd=work, check=True)
    return work / "replay"


def compare(expected, actual):
    if expected != actual:
        diff = difflib.unified_diff(expected.splitlines(True), actual.splitlines(True),
                                    fromfile="expected", tofile="replayed")
        raise AssertionError("".join(diff))


class BrowserReplay(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.expected = (FIXTURES / "expected.txt").read_text()
        with tempfile.TemporaryDirectory(prefix="insfix-replay-") as tmp:
            binary = compile_replay(Path(tmp))
            cls.first, cls.second = [
                subprocess.check_output([binary], text=True, timeout=5) for _ in range(2)
            ]

    def test_repeatable(self):
        compare(self.first, self.second)

    def test_baseline(self):
        compare(self.expected, self.first)

    def test_mismatch(self):
        changed = self.expected.replace("t=3000 timeout=1", "t=3000 timeout=0")
        self.assertNotEqual(changed, self.expected)
        with self.assertRaisesRegex(AssertionError, r"\+t=3000 timeout=1"):
            compare(changed, self.first)


if __name__ == "__main__":
    unittest.main()
