"""Optional headless exercise of the in-game Win32 launch and real file operations."""
import hashlib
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
#include <stdlib.h>
int main(int argc, char **argv) {
    void *k = LoadLibraryExA("kernel32.dll", 0, 0);
    struct win_ctx ctx = {.load=LoadLibraryExA,.proc=GetProcAddress,.close=CloseHandle,.kernel=k,
        .create=(pfn_CreateFileW)GetProcAddress(k, "CreateFileW"),
        .write=(pfn_WriteFile)GetProcAddress(k, "WriteFile"),
        .read=(pfn_ReadFile)GetProcAddress(k, "ReadFile"),
        .move=(pfn_MoveFileExW)GetProcAddress(k, "MoveFileExW"),
        .del=(pfn_DeleteFileW)GetProcAddress(k, "DeleteFileW")};
    if (argc == 2 && atoi(argv[1]) != 9) {
        int mode = atoi(argv[1]);
        if (mode == 10) {
            void *file = ctx.create(u"insurgency\\insfix-request.json", GENERIC_READ, 0, 0,
                                    OPEN_EXISTING, FILE_NORMAL, 0);
            if (bad_handle(file)) return 10;
            int status = w_track(&ctx, 7);
            ctx.close(file);
            return status != -1 || w_track(&ctx, 6) != 1;
        }
        if (w_track(&ctx, mode)) return 4;
        return w_track(&ctx, 6) != (mode == 8);
    }
    /* The portable client tests authenticate the bytes. Here exercise the
       production Windows error handling and atomic write with the same PE. */
    if (w_launch(&ctx, 0, 0) != 1) return 5;
    FILE *saved = fopen("test-image", "rb");
    if (!saved || fseek(saved, 0, SEEK_END)) return 6;
    long len = ftell(saved);
    rewind(saved);
    unsigned char *image = malloc(len);
    if (!image || fread(image, 1, len, saved) != (unsigned)len) return 7;
    fclose(saved);
    if (w_launch(&ctx, image, len)) return 8;
    if (argc == 2) {
        Sleep(500);
        return w_track(&ctx, 7);
    }
    if (w_launch(&ctx, 0, 0)) return 9;
    Sleep(2000);
    if (fopen(".insfix/pending/hashes.json", "rb")) return 2;
    FILE *menu = fopen("insurgency/html/news_home.html", "rb");
    if (!menu || fgetc(menu) != '!' || fgetc(menu) != EOF) return 3;
    fclose(menu);
    return 0;
}
"""


def check(root, signers, pristine, expected, *, previous=None, models=None):
    game = root / "test game"
    client_check.stock(game, pristine)
    version, label = common.read_version()
    keys = [(s["pk"], s["cred"]) for s in signers]
    (root / "host.c").write_text(HOST)
    subprocess.run(["i686-w64-mingw32-gcc", "-I", common.ROOT / "patch", "-O2",
                    "-fwhole-program", root / "host.c", "-o", game / "insurgency.exe"], check=True)

    # Keep software-test credentials and binaries entirely inside the fixture.
    header = root / "fixture.h"
    target = "i686-pc-windows-gnu"
    env = dict(os.environ, INSFIX_KEY_HEADER=str(header), CARGO_TARGET_DIR=str(root / "target"))
    def build(number):
        embed.write_key_header(header, keys, number)
        subprocess.run(["cargo", "build", "--locked", "--release", "--target", target],
                       cwd=publish.UPDATER, check=True, env=env)
        return (root / "target" / target / "release/insfix.exe").read_bytes()

    older = build(version - 1)
    successor = build(version)
    (game / publish.RECOVERY).write_bytes((root / "target" / target / "release/recovery.exe").read_bytes())
    recovery = build(version + 1)
    if len({older, successor, recovery}) != 3:
        raise SystemExit("updater versions should be distinct")
    (game / "InsFix.exe").write_bytes(older)
    originals = {n: (pristine / n).read_bytes() for n in publish.DLLS}

    def signed_package(number, files, helper, preview=False):
        package = publish.archive(files, originals, helper)
        msg = common.canonical_manifest(number, label + "-pre.1" if preview else label, len(package),
                                        hashlib.sha256(package).hexdigest(), common.github_zip_url(number),
                                        generation=0 if preview else None)
        sig = common.sign_assertion_software(msg, signers[0]["seed"], signers[0]["cred"])
        return msg, sig, package

    def request(number, files, helper):
        msg, sig, package = signed_package(number, files, helper, preview=number == version)
        for tail, data in [("json", msg), ("json.insig", sig), ("zip", package)]:
            (game / "insurgency" / f"insfix-request.{tail}").write_bytes(data)

    env.update(WINEPREFIX=str(root / "wine"), WINEDEBUG="-all", WINEDLLOVERRIDES="mscoree,mshtml=")
    for name in ("DISPLAY", "WAYLAND_DISPLAY"):
        env.pop(name, None)

    def wine(*args, cwd=game):
        subprocess.run(["wine", *args], check=True, timeout=120, cwd=cwd, env=env)
        subprocess.run(["wineserver", "-w"], check=True, timeout=60, cwd=cwd, env=env)

    if previous:
        import check_previous
        check_previous.upgrade(previous, pristine, models, expected, successor,
                               signed_package(version, expected, successor), wine)

    # A fresh install alone cannot detect a locked receipt on replacement.
    receipt = game / ".insfix/installed"
    request(version - 1, {**expected, publish.HOME: b"!"}, older)
    wine("InsFix.exe", "update", "--request")
    before = receipt.read_bytes()
    (game / ".insfix/track.tmp").write_bytes(b"interrupted")
    wine("insurgency.exe", "8")
    request(version, expected, successor)
    wine("insurgency.exe", "10")  # Locked request must keep the old selection.
    wine("insurgency.exe", "7")
    if list((game / "insurgency").glob("insfix-request.*")):
        raise SystemExit("switching tracks did not cancel the request")
    wine("insurgency.exe", "8")
    request(version, expected, successor)
    (game / "InsFix.exe").rename(game / "test-image")
    wine("insurgency.exe", "9")  # Recover the missing helper, then cancel while it waits.
    if (game / "InsFix.exe").read_bytes() != older or receipt.read_bytes() != before:
        raise SystemExit("cancelled request changed the installed release")
    wine("insurgency.exe", "8")
    (game / "InsFix.exe").write_bytes(b"damaged PE image")
    request(version, expected, successor)
    wine("insurgency.exe")
    if (game / "InsFix.exe").read_bytes() != successor:
        raise SystemExit("signed Windows helper upgrade failed")
    licenses = subprocess.check_output(["wine", "InsFix.exe", "--licenses"], cwd=game, env=env,
                                       timeout=90).replace(b"\r\n", b"\n")
    for name in ("LICENSE", "THIRD_PARTY_NOTICES.txt"):
        if expected[name] not in licenses:
            raise SystemExit(f"standalone Windows helper omitted {name}")
    for name in publish.FILES:
        if (game / name).read_bytes() != expected[name]:
            raise SystemExit(f"Wine handoff failed for {name}")
    wine("InsFix.exe", "verify")
    wine("InsFix.exe", "track", "release")
    after = receipt.read_bytes()
    if before == after or list((game / "insurgency").glob("insfix-request.*")):
        raise SystemExit("Windows handoff did not commit the new receipt and consume the request")
    helper = game / "InsFix.exe"
    helper.unlink()
    wine(publish.RECOVERY, "--restore")
    if helper.read_bytes() != successor or receipt.read_bytes() != after:
        raise SystemExit("standalone recovery did not restore the signed updater")
    helper.write_bytes(b"broken")
    receipt.write_bytes(after[:-1])
    if subprocess.run(["wine", publish.RECOVERY, "--restore", "--replace"], cwd=game,
                      env=env, timeout=90).returncode == 0 or helper.read_bytes() != b"broken":
        raise SystemExit("standalone recovery accepted a damaged receipt")
    receipt.write_bytes(after)
    wine(publish.RECOVERY, "--restore", "--replace")
    if helper.read_bytes() != successor:
        raise SystemExit("standalone recovery failed to replace damaged updater")
    for saved, menu in [(before, b"!"), (after, expected[publish.HOME])]:
        wine("InsFix.exe", "rollback")
        wine("InsFix.exe", "verify")
        if receipt.read_bytes() != saved or (game / publish.HOME).read_bytes() != menu:
            raise SystemExit("Windows rollback did not restore the matching release")
        if (game / "InsFix.exe").read_bytes() != successor:
            raise SystemExit("Windows rollback changed the upgraded helper")

    # The installed successor must be able to hand off again without a working
    # game launcher. Check the committed bytes because the parent exits first.
    recovered = {**expected, publish.HOME: b"recovered menu"}
    msg, sig, package = signed_package(version + 1, recovered, recovery)
    bundle = game / "offline recovery"
    bundle.mkdir()
    (bundle / "manifest.json").write_bytes(msg)
    (bundle / "manifest.json.insig").write_bytes(sig)
    (bundle / f"{version + 1}.zip").write_bytes(package)
    wine("InsFix.exe", "update", "--bundle", bundle.name)
    if (game / "InsFix.exe").read_bytes() != recovery:
        raise SystemExit("the installed Windows helper failed to upgrade itself again")
    if receipt.read_bytes() != len(msg).to_bytes(4, "little") + msg + sig + package:
        raise SystemExit("Windows offline recovery did not commit the expected receipt")
    for name in publish.FILES:
        if (game / name).read_bytes() != recovered[name]:
            raise SystemExit(f"Windows offline recovery failed for {name}")
    wine("InsFix.exe", "verify")

    (game / publish.CLIENT).unlink()
    wine("InsFix.exe", "repair")
    if (game / publish.CLIENT).read_bytes() != expected[publish.CLIENT]:
        raise SystemExit("Windows repair did not restore the client")
    wine("InsFix.exe", "uninstall")
    for name in publish.DLLS:
        if (game / name).read_bytes() != (pristine / name).read_bytes():
            raise SystemExit(f"Wine uninstall failed for {name}")
    print("Win32 launch, wait, helper and receipt replacement, rollback, outgoing offline upgrade, repair and uninstall passed.")


if __name__ == "__main__":
    # Exercise just the Windows updater without a game build or stock assets.
    from pathlib import Path
    import tempfile
    import notices
    import selftest

    with tempfile.TemporaryDirectory(prefix="insfix-windows-") as tmp:
        root = Path(tmp)
        pristine = root / "stock"
        files = {name: name.encode() for name in publish.LOOSE}
        files["LICENSE"] = (common.ROOT / "LICENSE").read_bytes()
        files[notices.NAME] = notices.checked()
        for i, name in enumerate(publish.DLLS):
            path = pristine / name
            path.parent.mkdir(parents=True, exist_ok=True)
            original = bytes([i]) * 4096
            path.write_bytes(original)
            files[name] = original[:-5] + b"patch"
        check(root, selftest.test_signers(), pristine, files)
