"""Optional headless exercise of the in-game Win32 launch and real file operations."""
import os
import subprocess

import client_check
import common
import embed
import publish

# Reuse the production launcher, linking only the reachable adapter functions.
# A minimal stand-in for the game stays alive after launching InsFix.exe.
HOST = r"""
#include "upd_win.c"
#include <stdio.h>
__attribute__((dllimport,stdcall)) void *LoadLibraryExA(const char *,void *,unsigned);
__attribute__((dllimport,stdcall)) void *GetProcAddress(void *,const char *);
__attribute__((dllimport,stdcall)) int CloseHandle(void *);
__attribute__((dllimport,stdcall)) void Sleep(unsigned);
int main(void) {
    struct win_ctx ctx = {.load=LoadLibraryExA,.proc=GetProcAddress,.close=CloseHandle};
    if (w_launch(&ctx)) return 1;
    Sleep(2000);
    if (fopen(".insfix/installed", "rb") || fopen(".insfix/pending/hashes.json", "rb")) return 2;
    return 0;
}
"""


def check(root, keys, assets, pristine, expected):
    game = root / "test game"
    client_check.stock(game, pristine)
    version, _ = common.read_version()
    for name, tail in [("manifest.json", "json"), ("manifest.json.insig", "json.insig"),
                       (f"{version}.zip", "zip")]:
        (game / "insurgency" / f"insfix-request.{tail}").write_bytes(assets[name])
    (root / "host.c").write_text(HOST)
    subprocess.run(["i686-w64-mingw32-gcc", "-I", common.ROOT / "patch", "-O2",
                    "-fwhole-program", root / "host.c", "-o", game / "insurgency.exe"], check=True)

    # Keep software-test credentials and binaries entirely inside the fixture.
    header = root / "fixture.h"
    embed.write_key_header(header, keys)
    target = "i686-pc-windows-gnu"
    env = dict(os.environ, INSFIX_KEY_HEADER=str(header), CARGO_TARGET_DIR=str(root / "target"))
    subprocess.run(["cargo", "build", "--locked", "--release", "--target", target],
                   cwd=publish.UPDATER, check=True, env=env)
    exe = root / "target" / target / "release/insfix.exe"
    (game / "InsFix.exe").write_bytes(exe.read_bytes())

    env.update(WINEPREFIX=str(root / "wine"), WINEDEBUG="-all", WINEDLLOVERRIDES="mscoree,mshtml=")
    for name in ("DISPLAY", "WAYLAND_DISPLAY"):
        env.pop(name, None)

    def wine(*args):
        subprocess.run(["wine", *args], check=True, timeout=120, cwd=game, env=env)
        subprocess.run(["wineserver", "-w"], check=True, timeout=60, cwd=game, env=env)

    wine("insurgency.exe")
    for name in publish.FILES:
        if (game / name).read_bytes() != expected[name]:
            raise SystemExit(f"Wine handoff failed for {name}")
    wine("InsFix.exe", "verify")
    (game / publish.HOME).unlink()
    wine("InsFix.exe", "repair")
    wine("InsFix.exe", "uninstall")
    for name in publish.DLLS:
        if (game / name).read_bytes() != (pristine / name).read_bytes():
            raise SystemExit(f"Wine uninstall failed for {name}")
    print("Win32 launch, wait, install, verify, repair and uninstall passed.")
