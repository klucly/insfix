"""Replay synthetic Play events against the production x86 routines."""
import difflib
import re
import sys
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
    for symbol in ("IAT_LOADLIB", "IAT_GETPROC", "IAT_VALLOC", "IAT_VFREE", "IAT_GETMOD",
                   "STATS_OBJ", "IAT_CREATE", "IAT_MODNAME", "IAT_WRITE", "IAT_READ", "IAT_CLOSE",
                   "IAT_LOG", "STEAM", "POSTRULE", "REQUEST", "R_CLEAR", "QSORT", "SETSEL", "SETPH",
                   "MALLOC", "CTOR", "ITEMCOPY", "KV_INT", "FINDKEY", "VOICE_OBJ", "PLAYER_BLOCKED"):
        base, hits = re.subn(rf"(?m)^\.equ {symbol},\s*0x[0-9a-f]+$",
                             f".equ {symbol}, fake_{symbol}", base)
        if hits != 1:
            raise ValueError(f"review changed game binding: {symbol}")
    (work / "cave32").mkdir(exist_ok=True)
    (work / "cave32/base.s").write_text(base)
    for source, target, stub in (
        ("home_requests.s", "lea_va ecx, 0x1072cfc8", "lea_va ecx, replay_no_version"),
        ("scheduler.s", "jmp 0x10240355", "jmp replay_ping_tail"),
        ("callbacks.s", "jmp 0x101e5f20", "jmp replay_frame_tail"),
        ("visibility.s", "lea_va edx, 0x10650d20", "lea_va edx, replay_comparators"),
    ):
        code = (build.PATCH / "cave32" / source).read_text()
        if code.count(target) != 1:
            raise ValueError(f"review changed game continuation: {target}")
        (work / "cave32" / source).write_text(code.replace(target, stub))
    mute = (build.PATCH / "cave32/mute.s").read_text()
    if mute.count("lea_va eax, 0x106d33b8") != 2 or mute.count("jmp 0x101382e8") != 1:
        raise ValueError("review changed mute bindings")
    mute = mute.replace("lea_va eax, 0x106d33b8", "lea_va eax, replay_voice_ready")
    (work / "cave32/mute.s").write_text(mute.replace("jmp 0x101382e8", "jmp replay_chat_tail"))
    for file, stubs in (("services.s", ("vm_install", "menu_begin", "fav_on_menu")),
                        ("profile.s", ("nwi_lookup",))):
        code = (build.PATCH / "cave32" / file).read_text()
        for name in stubs:
            code, hits = re.subn(rf"(call|jmp) {name}\b", rf"\1 fake_{name}", code)
            if not hits:
                raise ValueError(f"review changed menu binding: {name}")
        code = code.replace("jmp 0x10226ee2", "ret").replace("jmp 0x10226c6c", "pop edi\n    ret")
        (work / "cave32" / file).write_text(code)
    responses = (build.PATCH / "cave32/responses.s").read_text()
    for addr, stub, n in (("0x10240285", "replay_construct", 1), ("0x10240345", "replay_skip", 2)):
        if responses.count("jmp " + addr) != n:
            raise ValueError(f"review changed arrival continuation: {addr}")
        responses = responses.replace("jmp " + addr, "jmp " + stub)
    (work / "cave32/responses.s").write_text(responses)
    # Compile the actual spam reader with its unrelated services discarded.
    subprocess.run([sys.executable, "-B", "-c",
                    "import embed; from pathlib import Path; import sys; embed.write_resources(Path(sys.argv[1]))",
                    work / "res_embed.h"], cwd=build.ROOT / "update", check=True)
    (work / "upd.c").write_bytes((build.PATCH / "upd.c").read_bytes())
    subprocess.run(["gcc", "-m32", "-O2", "-mstackrealign", "-ffunction-sections",
                    "-I", build.PATCH, "-c", "upd.c"], cwd=work, check=True)
    build.compile_rust(work / "runtime.o")
    subprocess.run(["as", "--32", "-I", build.PATCH, "-o", "adapter.o", FIXTURES / "adapter.s"],
                   cwd=work, check=True)
    subprocess.run(["gcc", "-m32", "-O2", "-Wall", "-Wextra", "-Werror", "-no-pie",
                    FIXTURES / "scenarios.c", FIXTURES / "cache.c", FIXTURES / "refresh.c",
                    FIXTURES / "arrival.c", FIXTURES / "services.c", FIXTURES / "mute.c",
                    FIXTURES / "tables.c", FIXTURES / "home.c", FIXTURES / "runtime.c", "adapter.o",
                    "runtime.o",
                    "upd.o", "-Wl,--gc-sections", "-o", "replay"], cwd=work, check=True)
    return work / "replay"


def compare(expected, actual):
    if expected != actual:
        diff = difflib.unified_diff(expected.splitlines(True), actual.splitlines(True),
                                    fromfile="expected", tofile="replayed")
        raise AssertionError("".join(diff))


class BrowserReplay(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(prefix="insfix-replay-")
        cls.addClassCleanup(tmp.cleanup)
        cls.binary = compile_replay(Path(tmp.name))

    def check_scenario(self, name, fixture):
        expected = (FIXTURES / fixture).read_text()
        traces = []
        for _ in range(2):
            result = subprocess.run([self.binary, name], cwd=self.binary.parent,
                                    capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            traces.append(result.stdout)
        compare(*traces)
        compare(expected, traces[0])

    def test_filters(self):
        self.check_scenario("filters", "expected.txt")

    def test_arrival(self):
        self.check_scenario("arrival", "arrival.txt")

    def test_cache(self):
        self.check_scenario("cache", "cache.txt")

    def test_refresh(self):
        self.check_scenario("refresh", "refresh.txt")

    def test_services(self):
        subprocess.run([self.binary, "services"], cwd=self.binary.parent, check=True, timeout=5)

    def test_home(self):
        for case in ("favorites", "partial", "cancel", "refused", "empty", "blocked",
                     "removed", "offline", "unavailable"):
            with self.subTest(case=case):
                result = subprocess.run([self.binary, "home-" + case], cwd=self.binary.parent,
                                        capture_output=True, text=True, timeout=5)
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_home_cycles(self):
        subprocess.run([self.binary, "home-cycles"], cwd=self.binary.parent, check=True, timeout=10)

    def test_runtime(self):
        subprocess.run([self.binary, "runtime"], cwd=self.binary.parent, check=True, timeout=5)

    def test_tables(self):
        subprocess.run([self.binary, "tables"], cwd=self.binary.parent, check=True, timeout=5)

    def test_mute(self):
        subprocess.run([self.binary, "mute"], cwd=self.binary.parent, check=True, timeout=5)

    def test_mismatch(self):
        expected = (FIXTURES / "expected.txt").read_text()
        changed = expected.replace("t=3000 timeout=1", "t=3000 timeout=0")
        self.assertNotEqual(changed, expected)
        with self.assertRaisesRegex(AssertionError, r"\+t=3000 timeout=1"):
            compare(changed, expected)


if __name__ == "__main__":
    unittest.main()
