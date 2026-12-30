#!/usr/bin/env python3
"""Build the 32-bit Insurgency client.dll drop-in.

This is the reviewable patcher. A player does not run it. The file it writes
is insurgency/bin/client.dll inside this package. It never touches a Steam
install.

The cave is assembled with GNU as, linked at the virtual addresses the new
PE sections will occupy, and copied in with no leftover relocations. Every
hook is a relative call or jump, so a rebase of client.dll stays valid.
"""

import argparse
import hashlib
import os
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

if __package__:
    from .pe import align, parse_pe, pe_checksum, read_pristine, rva_to_off
    from .build_paths import INPUTS, ROOT, PATCH, write_dll
else:
    from pe import align, parse_pe, pe_checksum, read_pristine, rva_to_off
    from build_paths import INPUTS, ROOT, PATCH, write_dll

PRISTINE = Path(os.environ.get("SBX_ORIGINAL", INPUTS / "insurgency/bin/client.dll"))
PRISTINE_SHA = "10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80"
OUT = ROOT / "insurgency/bin/client.dll"
_scratch = tempfile.TemporaryDirectory(prefix="insfix-")
WORK = Path(_scratch.name)

IMAGE_BASE = 0x10000000
CODE_VA = 0x108A3000
# ELF section, PE section, permissions and content flags.
CLIENT_SECTIONS = (
    (".text", ".sbc", 0x60000020),
    (".rodata", ".sbr", 0x40000040),
    (".data", ".sbd", 0xC0000040),
)

# kind is nop, call, or jmp. n is the number of original bytes replaced.
# A jmp shorter than n is padded with nop. The rel32 is always from site+5.
SITES = [
    ("nop hasplayers master key", 0x102245B2, "e869c9ffff", "nop", 5, None),
    ("nop custom master key or", 0x102245F2, "e829c9ffff", "nop", 5, None),
    ("nop custom master key nor", 0x10224602, "e819c9ffff", "nop", 5, None),
    ("nop custom master key and", 0x10224612, "e809c9ffff", "nop", 5, None),
    ("nop named playlist master key", 0x10224670, "e8abc8ffff", "nop", 5, None),
    ("refresh is one request", 0x102214F7, "8b8ee8030000", "jmp", 6, "hook_refresh"),
    ("filter change stays local", 0x102229C3, "8b8fe8030000", "jmp", 6, "hook_filter"),
    ("playlist command stays local", 0x10223C0B, "8b8fe8030000", "jmp", 6, "hook_playlist"),
    ("page show shares the server list", 0x1020C338, "ff9060040000", "jmp", 6, "hook_show"),
    ("all default coop sorts first", 0x1020177A, "5f5e8bc35b8be55dc21000", "jmp", 11, "hook_rank"),
    ("refresh finished", 0x1023F630, "566830ba5810", "jmp", 6, "hook_complete"),
    ("playlist row click", 0x102224CE, "e81df0ffff", "call", 5, "hook_click"),
    ("refresh master call", 0x1022153F, "e8acf30100", "call", 5, "hook_req"),
    ("filter master call", 0x10222A0B, "e8e0de0100", "call", 5, "hook_req"),
    ("playlist master call", 0x10223C53, "e898cc0100", "call", 5, "hook_req"),
    ("gamemode click refilters", 0x102224DD, "e8fe210000", "call", 5, "hook_refilter"),
    ("soft filter refilters", 0x10222A1A, "e8c11c0000", "call", 5, "hook_refilter"),
    ("row visibility follows playlist", 0x1024030A, "84c0884609", "jmp", 5, "hook_vis"),
    ("record a live row", 0x10240326, "e8550b0000", "call", 5, "hook_sr"),
    # Replaces the status function. The body counts item hide bytes, and
    # writing those bytes while the page is built takes the list down.
    # The cave does not return into the original.
    ("status count matches visible rows", 0x10240E80, "558bec81ec34010000", "jmp", 9, "hook_post"),
    # Before malloc(0x218). A filtered tagged server never reaches the
    # constructor. The original push is replayed on the build path.
    ("skip a filtered row constructor", 0x10240280, "6818020000", "jmp", 5, "hook_alloc"),
    ("read sv_playlist", 0x1023FE40, "558bec81ec28020000", "jmp", 9, "hook_rules"),
    ("rules reply returns", 0x1024002F, "8be55dc20800", "jmp", 6, "hook_rules_epi"),
    ("rules failure skips row text", 0x1023FD00, "558bec81ec10010000", "jmp", 9, "hook_fail_head"),
    ("rules query failed", 0x1023FDF8, "5f5e5b8be55dc3", "jmp", 7, "hook_fail"),
    ("rules query finished", 0x1023FE30, "5ec3cccccc", "jmp", 5, "hook_done"),
    ("entry tick starts one rules query", 0x1023F130, "558bec51568bf1", "jmp", 7, "hook_think"),
    # HudUpdate calls this getter on the host frame. The getter ignores the
    # double left on the stack and returns with ret. The cave jumps to it
    # and must not pop that double. This is the pass while rows are hidden.
    ("client frame runs the ping pass", 0x100E346F, "e8ac2a1000", "call", 5, "hook_frame"),
    # Backup. The page Think is a 5-byte tail jump to Panel::Think. The cave
    # jumps to Panel::Think itself. The client frame is the pass.
    ("page tick runs the ping pass", 0x1023BD20, "e92b011c00", "jmp", 5, "hook_page_think"),
    ("sort keeps playlist rows", 0x1023DDE7, "e834280000", "call", 5, "hook_sort"),
    ("sort header keeps playlist rows", 0x1023EC20, "e8fb190000", "call", 5, "hook_sort"),
    ("sort header toggle keeps playlist rows", 0x1023EC3E, "e8dd190000", "call", 5, "hook_sort"),
    ("new row sort keeps playlist rows", 0x10240340, "e8db020000", "call", 5, "hook_sort"),
    ("ping reply updates the saved row", 0x10240350, "558bec5156", "jmp", 5, "hook_ping"),
    # Caption copies. The three inlined loops keep their own compare and
    # float parse. Only the unbounded wchar store is a call. The shared
    # splitter is replaced from its entry because both of its stores use
    # the caller's buffer pointers.
    ("bound caption splitter", 0x101416F0, "558bec538b5d08", "jmp", 7, "cc_split"),
    ("bound len cmd", 0x1013E258, "66890e83c602", "call", 6, "cc_store_hi"),
    ("bound len args", 0x1013E28C, "66890a83c202", "call", 6, "cc_store_lo"),
    ("bound norepeat cmd", 0x1013E408, "66890e83c602", "call", 6, "cc_store_hi"),
    ("bound norepeat args", 0x1013E43C, "66890a83c202", "call", 6, "cc_store_lo"),
    ("bound name cmd", 0x10141871, "66890e83c602", "call", 6, "cc_store_hi"),
    # Menu stats. Replaces the "wait for the NWI record" test, the lookup,
    # and the one-shot flag. The tail at 0x10226c6c still draws the labels.
    # Its rank-image store is a separate detour so a zero tier cannot hide
    # the menu character.
    (
        "menu stats read steam",
        0x10226C21,
        "80beb1010000000f84b402000080beb0010000000f85a7020000a1f06164108d55e457528b48048b01ff50088d45e4b9e865731050e8253305008bf8c686b00100000185ff0f8475020000",
        "jmp",
        0x4B,
        "hook_menu",
    ),
    (
        "menu stats keep the model",
        0x10226E9A,
        "8b96a8010000",
        "jmp",
        6,
        "hook_model",
    ),
    # After "2.4.2.4" and the optional " CL%i" are in the 64-byte label
    # buffer. The next instruction loads the localizer; the cave replays it.
    (
        "menu version includes the patch",
        0x1020A67D,
        "8b0d58bd7510",
        "jmp",
        6,
        "hook_version",
    ),
    # HTML panel link. fav:// and unfav:// change the Steam favorite list.
    # Every other URL keeps the original prologue.
    (
        "menu favorite link",
        0x10232790,
        "558bec81ec0c010000",
        "jmp",
        9,
        "hook_url",
    ),
    # require_maxplayers_max. The players filter uses this when the playlist
    # does not set its own max. Push stores 32, so a 48-slot server is left
    # out. An explicit 32 becomes 48. Competitive 10, tactical 24, and a
    # missing key (49) stay. The string push has a HIGHLOW relocation.
    (
        "pvp playlist max 48",
        0x10201850,
        "8b899c02000085c975048d4131c36a31681cb45610e816fd1d00c3",
        "jmp",
        27,
        "hook_maxplayers",
    ),
    # ChatPrintf. Say, team say, and voice-command lines (the "area hostile"
    # subtitle) pass the sender as the second argument. A locally muted
    # sender returns before the line is built. The eight bytes are the
    # prologue through mov eax, 0x10e0. No relocation sits under them.
    (
        "muted player chat",
        0x101382E0,
        "558becb8e0100000",
        "jmp",
        8,
        "hook_chat",
    ),
    # Options::OnCommand. The InsFix tab hides the five settings pages
    # through IVPanel::SetVisible (0x103fe870) and does not fall through.
    # 0x103fe600 only flips an internal flag. Other commands show those
    # pages, then the original runs.
    (
        "settings InsFix tab",
        0x10225B80,
        "558bec568bf1",
        "jmp",
        6,
        "hook_opt",
    ),
    # DialogListButton click. The next instruction is push ebx. An empty
    # choice list divides by zero, which is what the InsFix row did.
    (
        "empty settings row does not crash",
        0x102157C0,
        "558bec33c0394508",
        "jmp",
        8,
        "hook_cycle",
    ),
    # GameSettings::OnCommand. The stolen bytes are push ebp, mov ebp,
    # sub esp, 0x10. The next instruction is push edi.
    (
        "game settings spam choice",
        0x10211140,
        "558bec83ec10",
        "jmp",
        6,
        "hook_gs_cmd",
    ),
    # GameSettings::ApplySchemeSettings, the call that loads the footer.
    # esi is still the page here. The footer result overwrites it, and the
    # epilogue only restores the caller's esi.
    (
        "game settings spam highlight",
        0x10211079,
        "e8329bffff",
        "jmp",
        5,
        "hook_gs_sync",
    ),
]

# In-place bytes. These are not jumps into the cave.
BYTES = [
    # sv_cheats == 0 jumps to the upload. An unconditional jump skips the
    # ins_achievement_allow_cheats test. The stats-ready byte stays.
    ("steam upload ignores sv_cheats", 0x1027BCFE, "7415", "eb15"),
    # Drop the deaths argument. The following add-esp shrinks to match.
    ("pvp kills drop deaths", 0x10226CD1, "ff773c", "909090"),
    ("pvp kills one argument", 0x10226CEE, "83c410", "83c40c"),
    ("coop kills drop deaths", 0x10226D6D, "ff771c", "909090"),
    ("coop kills one argument", 0x10226D8A, "83c410", "83c40c"),
]

# Same as BYTES, but a HIGHLOW reloc covers the immediate and must stay.
# Rebase then fixes the new address. Clearing it would point at unmapped memory.
KEEP_RELOC = [
    # "%i / %i" becomes "%i". The string is the one the objectives line uses.
    ("pvp kills format", 0x10226CDD, "6840fc5710", "68a4035110"),
    ("coop kills format", 0x10226D79, "6840fc5710", "68a4035110"),
]

# Bytes that must survive, so a nop cannot eat the stack cleanup after it.
KEEP = [
    (0x10224617, "83c424"),
    (0x10224675, "83c418"),
]

IAT = {
    0x10497004: "VirtualFree",
    0x10497008: "VirtualAlloc",
    0x10497030: "CreateFileW",
    0x10497054: "GetModuleFileNameW",
    0x10497058: "WriteFile",
    0x104970F4: "GetModuleHandleExW",
    0x10497104: "ReadFile",
    0x1049713C: "LoadLibraryExA",
    0x10497148: "GetProcAddress",
    0x10497154: "CloseHandle",
    0x10497290: "?DevMsg@@YAXPBDZZ",
}


def run(cmd):
    subprocess.run(cmd, check=True)


def neutralize_overlapped_relocs(body, pe, spans):
    """Turn a base relocation into padding when it covers a patched instruction.

    RefreshComplete begins with `push imm32`. That immediate has a HIGHLOW
    relocation. Replacing those bytes with a relative jump leaves the
    relocation in place, and a rebased load adds the image delta into the
    jump displacement. The list callback then jumps into steamclient and the
    process dies. Type 0 is IMAGE_REL_BASED_ABSOLUTE, which the loader skips.
    """
    if pe["ndd"] < 6:
        raise SystemExit("no base relocation directory")
    reloc_rva, reloc_size = struct.unpack_from("<II", body, pe["opt"] + 96 + 5 * 8)
    off = rva_to_off(pe, reloc_rva)
    end = off + reloc_size
    p = off
    notes = []
    while p + 8 <= end:
        page, block = struct.unpack_from("<II", body, p)
        if block < 8 or p + block > end:
            raise SystemExit(f"truncated relocation block at {p:#x}")
        count = (block - 8) // 2
        for i in range(count):
            ent_off = p + 8 + i * 2
            ent = struct.unpack_from("<H", body, ent_off)[0]
            kind = ent >> 12
            slot = page + (ent & 0xFFF)
            if kind == 0:
                continue
            width = 4 if kind == 3 else 2 if kind in (1, 2) else 4
            for lo, hi, name in spans:
                if slot + width <= lo or slot >= hi:
                    continue
                struct.pack_into("<H", body, ent_off, ent & 0xFFF)
                notes.append((slot, kind, name))
                break
        p += block
    if p != end:
        raise SystemExit(f"relocation walk ended at {p:#x}, directory ends at {end:#x}")
    return notes


def assert_rebase_keeps_hooks(body, pe, sym):
    """A rebased load must not change a relative hook, and must still fix the vtable."""
    reloc_rva, reloc_size = struct.unpack_from("<II", body, pe["opt"] + 96 + 5 * 8)
    off = rva_to_off(pe, reloc_rva)
    blob = body[off : off + reloc_size]
    overlapped = []
    p = 0
    while p + 8 <= len(blob):
        page, block = struct.unpack_from("<II", blob, p)
        if block < 8 or p + block > len(blob):
            raise SystemExit("reloc check saw a truncated block")
        for i in range((block - 8) // 2):
            ent = struct.unpack_from("<H", blob, p + 8 + i * 2)[0]
            kind = ent >> 12
            slot = page + (ent & 0xFFF)
            if kind == 0:
                continue
            width = 4 if kind == 3 else 2
            for name, va, _raw, _kind, n, _symbol in SITES:
                lo = va - pe["image"]
                if not (slot + width <= lo or slot >= lo + n):
                    overlapped.append((name, slot, kind))
        p += block
    if overlapped:
        raise SystemExit(f"patched bytes still have relocations: {overlapped}")
    # The slot the loader fixes, and the jump the loader must leave alone.
    slot_rva = 0x58B49C
    slot = struct.unpack_from("<I", body, rva_to_off(pe, slot_rva))[0]
    if slot != 0x1023F630:
        raise SystemExit(f"RefreshComplete slot is {slot:#x}")
    site = rva_to_off(pe, 0x23F630)
    insn = bytes(body[site : site + 6])
    if insn[0] != 0xE9:
        raise SystemExit(f"refresh hook is not a jump: {insn.hex()}")
    rel = struct.unpack_from("<i", insn, 1)[0]
    target = (0x1023F635 + rel) & 0xFFFFFFFF
    if target != sym["hook_complete"]:
        raise SystemExit(f"jump target {target:#x} is not hook_complete")
    # Same delta as the 17:30 run. The reloc sits one byte into the rel32, on
    # the last three displacement bytes and the nop. Delta 0x657D0000 therefore
    # adds 0x7D to the top byte of the displacement. On that run the jump went
    # to steamclient 0xF3073B14. The low bits follow hook_complete; the miss
    # stays 0x7D000000 above the rebased hook while the top displacement byte
    # is still 0.
    delta = 0x657D0000
    poisoned = bytearray(insn)
    dw = struct.unpack_from("<I", poisoned, 2)[0]
    struct.pack_into("<I", poisoned, 2, (dw + delta) & 0xFFFFFFFF)
    bad = (0x757D0000 + 0x23F635 + struct.unpack_from("<i", poisoned, 1)[0]) & 0xFFFFFFFF
    fixed = (0x757D0000 + 0x23F635 + rel) & 0xFFFFFFFF
    expect = (sym["hook_complete"] + delta) & 0xFFFFFFFF
    if rel >> 24:
        raise SystemExit(f"hook displacement {rel:#x} is outside the reloc check")
    missed = (fixed + 0x7D000000) & 0xFFFFFFFF
    if bad != missed:
        raise SystemExit(f"the crash arithmetic moved: poisoned target {bad:#x}, expected {missed:#x}")
    if fixed != expect:
        raise SystemExit(f"rebased jump lands at {fixed:#x}, hook is {expect:#x}")
    print(f"rebase keeps hook_complete at {fixed:#x}; old reloc would land at {bad:#x}")


def read_imports(data, pe):
    if pe["ndd"] < 2:
        raise SystemExit("no import directory")
    imp_rva, _ = struct.unpack_from("<II", data, pe["opt"] + 96 + 8)
    off = rva_to_off(pe, imp_rva)
    found = {}
    while True:
        ilt, _td, _fc, name_rva, iat = struct.unpack_from("<IIIII", data, off)
        if name_rva == 0 and iat == 0:
            break
        thunk = ilt or iat
        to = rva_to_off(pe, thunk)
        idx = 0
        while True:
            val = struct.unpack_from("<I", data, to)[0]
            if val == 0:
                break
            slot = pe["image"] + iat + idx * 4
            if slot in IAT:
                if val & 0x80000000:
                    nm = f"ord{val & 0xFFFF}"
                else:
                    no = rva_to_off(pe, val & 0x7FFFFFFF)
                    end = data.index(b"\0", no + 2)
                    nm = data[no + 2 : end].decode("ascii")
                found[slot] = nm
            to += 4
            idx += 1
        off += 20
    return found


def compile_rust(obj):
    """Compile the same freestanding, position-independent object for replay and release."""
    run(["rustc", "--edition=2024", "--crate-type=lib", "--emit=obj",
         "--target", "i586-unknown-linux-gnu", "-Copt-level=s", "-Cpanic=abort",
         "-Crelocation-model=pic", "-Coverflow-checks=yes", "-Dwarnings",
         str(PATCH / "rust/lib.rs"), "-o", str(obj)])
    check_relocations([obj])


CC = [
    "gcc", "-m32", "-Os", "-fPIC",
    "-ffunction-sections", "-fdata-sections",
    "-fno-stack-protector", "-fno-asynchronous-unwind-tables", "-fno-unwind-tables",
    "-fno-ident",
    "-mno-sse", "-mno-sse2", "-mpreferred-stack-boundary=2",
    "-ffreestanding", "-fno-builtin", "-fno-common",
    "-I", str(PATCH),
    "-I", str(PATCH / "vendor"),
]


def write_import_stores():
    """Share struct upd_imp with C and check the linked IAT addresses by name."""
    slots = {}
    stores = []
    for line in (PATCH / "upd_imports.inc").read_text().splitlines():
        match = re.fullmatch(r"UPD_IMPORT\((\w+),\s*(IAT_\w+),\s*(\d+)\)", line)
        if not match:
            raise SystemExit(f"invalid updater import: {line}")
        name, slot, offset = match.groups()
        if slot in slots or int(offset) != 4 * len(slots):
            raise SystemExit(f"unexpected updater import layout: {line}")
        slots[slot] = name
        stores.extend([f"lea_va eax, {slot}", "mov eax, [eax]", f"mov [esp + {16 + int(offset)}], eax"])
    (WORK / "upd_stores.inc").write_text("\n".join(stores) + "\n")
    return slots


def size_report(sym, link_map, sections, page_size):
    """Report final linked offsets, including only retained C and Rust functions."""
    code_size = len(sections[".text"][1])
    ro_va, ro = sections[".rodata"]
    resource_size = sym["__resources_end"] - ro_va
    parts = sorted((addr, name[5:]) for name, addr in sym.items() if name.startswith("part_"))
    if parts[0][0] != CODE_VA or parts[-1][1] != "end":
        raise SystemExit("assembly size markers do not cover the code")
    sizes = [(name + ".s", end - start)
             for (start, name), (end, _) in zip(parts, parts[1:])]
    # GNU ld wraps long input section names onto a separate line.
    objects = {}
    for addr, size, obj in re.findall(
            r"^ \.text(?:\.\S+)?\s+(0x[\da-f]+)\s+(0x[\da-f]+) (.+\.o)$", link_map, re.M):
        if parts[-1][0] <= int(addr, 16) < sym["__text_end"] and int(size, 16):
            name = Path(obj).name
            objects[name] = objects.get(name, 0) + int(size, 16)
    sizes.extend(objects.items())
    padding = sym["__text_end"] - CODE_VA - sum(n for _, n in sizes)
    if not objects or padding < 0:
        raise SystemExit("inconsistent linked size accounting")
    if padding:
        sizes.append(("linker padding", padding))
    if sym["__text_end"] != CODE_VA + code_size or not 0 < resource_size < len(ro):
        raise SystemExit("incorrect text or resource boundaries")
    return [
        f"- Code uses `{code_size}` bytes, `{align(code_size, page_size) - code_size}` bytes free "
        "before the next page. Sections grow automatically.",
        f"- Read-only data includes `{resource_size}` bytes of embedded resources with alignment "
        f"and `{len(ro) - resource_size}` bytes of other constants, GOT and padding.",
        "", "### Linked client code contributions", "",
        "| Assembly module or linked object | Bytes |", "|---|---:|",
        *(f"| `{name}` | {size} |" for name, size in sizes),
        f"| Total | {sum(n for _, n in sizes)} |",
    ]


def check_relocations(objects):
    # The final ELF link resolves absolute pointers too, hiding them from
    # objdump -r. The PE loader has no fixups for newly appended sections.
    listing = subprocess.check_output(["objdump", "-r", *objects], text=True)
    supported = {"R_386_PC32", "R_386_PLT32", "R_386_GOTPC", "R_386_GOTOFF"}
    for line in listing.splitlines():
        fields = line.split()
        if len(fields) >= 2 and fields[1].startswith("R_") and fields[1] not in supported:
            raise SystemExit(f"unsupported client relocation before linking: {line}")


def check_client_instructions(elf):
    """Reject Linux i386 interrupts in the code that will ship in client.dll."""
    listing = subprocess.check_output(
        ["objdump", "-d", "-M", "intel", "--no-show-raw-insn", "-j", ".text", elf], text=True)
    for line in listing.splitlines():
        if re.search(r"\bint\s+0x80\b", line):
            raise SystemExit(f"Linux syscall in Windows client: {line.strip()}")


def check_scheduler_layout(sym):
    """Compare the compiler's field offsets with actual native state labels."""
    fields = {k.removeprefix("rust_offset_"): v for k, v in sym.items()
              if k.startswith("rust_offset_")}
    if not fields or sym["queue"] - sym["vars"] != 196:
        raise SystemExit("missing or resized Rust scheduler layout")
    for name, offset in fields.items():
        if sym.get(name) != sym["vars"] + offset:
            raise SystemExit(f"Rust scheduler offset mismatch at {name}")


def assemble(source_root):
    subprocess.run([sys.executable, str(source_root / "update" / "embed.py"), str(PATCH)], check=True)
    tweet = WORK / "tweetnacl.o"
    run(CC + ["-c", "-o", str(tweet), str(PATCH / "vendor" / "tweetnacl.c")])
    ed = WORK / "ed25519.o"
    # Keep only Ed25519 verify. The rest of TweetNaCl is not referenced.
    run([
        "ld", "-m", "elf_i386", "-r", "--gc-sections",
        "-u", "crypto_sign_ed25519_tweet_open",
        "-o", str(ed), str(tweet),
    ])
    rust = WORK / "runtime.o"
    compile_rust(rust)
    objs = [str(rust)]
    for name in ("sha256.c", "upd_mem.c", "upd.c", "upd_win.c"):
        obj = WORK / name.replace(".c", ".o")
        run(CC + ["-c", "-o", str(obj), str(PATCH / name)])
        objs.append(str(obj))
    obj = WORK / "cave32.o"
    elf = WORK / "cave32.elf"
    slots = write_import_stores()
    subprocess.run(["as", "--32", "-I", str(PATCH), "-o", str(obj), str(PATCH / "cave32.s")],
                   cwd=WORK, check=True)
    objects = [str(obj), *objs, str(ed)]
    check_relocations(objects)
    run([
        "ld", "-m", "elf_i386",
        "-T", str(PATCH / "cave32.ld"), "-Map", str(WORK / "client.map"),
        "-o", str(elf), *objects,
    ])
    reloc = subprocess.run(["objdump", "-r", str(elf)], check=True, capture_output=True, text=True)
    if "R_" in reloc.stdout:
        raise SystemExit("cave still has relocations:\n" + reloc.stdout)
    check_client_instructions(elf)
    sym = {}
    text = subprocess.run(["nm", str(elf)], check=True, capture_output=True, text=True).stdout
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 3:
            sym[parts[2]] = int(parts[0], 16)
    for slot, name in slots.items():
        if IAT.get(sym.get(slot)) != name:
            raise SystemExit(f"{slot} does not address {name}")
    sections = read_sections(elf)
    for name in ("RES_MENU", "RES_GAME", "RES_OPT"):
        if not sections[".rodata"][0] <= sym[name] < sym["__resources_end"]:
            raise SystemExit(f"embedded resource outside read-only section: {name}")
    if b"sv_playlist\0" not in sections[".data"][1]:
        raise SystemExit("cave data is missing sv_playlist")
    data_va = sections[".data"][0]
    if sym.get("base") != CODE_VA or sym.get("vars") != data_va:
        raise SystemExit("linked base or vars moved within its section")
    if sym.get("in_list") != data_va + 11:
        raise SystemExit("master callback guard moved")
    check_scheduler_layout(sym)
    # browser_row.h and the SBX codec rely on these native row offsets.
    for field, offset in {
        "MMAX": 128, "FMAX": 64, "FSIZE": 12, "F_SEEN": 16,
        "MAXN": 512, "ESIZE": 252, "F_PL": 1, "O_IP": 0, "O_CPORT": 4, "O_QPORT": 6,
        "F_QUEUED": 2, "F_FLY": 4, "F_AWAIT": 128, "MAXFLY": 1, "O_ENTRY": 12, "O_ENTRY2": 244,
        "O_HANDLE": 16, "O_PANEL": 20, "O_HANDLE2": 236, "O_PANEL2": 240,
        "O_FLAGS": 8, "O_PING": 24, "O_PLAYERS": 28, "O_MAXP": 32,
        "O_BOTS": 36, "O_PASS": 40, "O_OFFICIAL": 41, "O_MOD": 42,
        "O_NAME": 44, "O_MAP": 108, "O_PL": 140, "O_MODE": 204,
    }.items():
        if sym.get(field) != offset:
            raise SystemExit(f"browser row layout changed at {field}")
    for table in ("count", "tab", "mcount", "mtab", "mstage", "ftab", "rowtmp", "qhead", "queue"):
        if sym[table] % 4:
            raise SystemExit(f"misaligned Rust input: {table}")
    if sym["qtail"] != sym["qhead"] + 4 or sym["tab"] - sym["queue"] != 512 * 4:
        raise SystemExit("rules queue layout changed")
    if sym.get("NEWS_SIZE") != 440 or sym["news_active"] - sym["news_pending"] != 440:
        raise SystemExit("news worker snapshot layout changed")
    if sym.get("spam_state_end", 0) - sym.get("spam_state", 0) != 2064:
        raise SystemExit("spam_state size drifted from struct spam_state")
    if sym.get("spam_on", 0) - sym.get("spam_state", 0) != 2060:
        raise SystemExit("spam_on is not the last field of spam_state")
    return sym, sections


def read_sections(elf):
    """Read actual ELF addresses and bytes, including alignment within sections."""
    listing = subprocess.check_output(["objdump", "-h", elf], text=True).splitlines()
    sections = {}
    for line, flags in zip(listing, listing[1:]):
        fields = line.split()
        if not fields or not fields[0].isdigit() or "ALLOC" not in flags:
            continue
        name, size, va = fields[1], int(fields[2], 16), int(fields[3], 16)
        if not size:
            continue
        if name not in {section[0] for section in CLIENT_SECTIONS}:
            raise SystemExit(f"unexpected allocated section {name}")
        dest = elf.parent / (name + ".bin")
        run(["objcopy", "-O", "binary", "-j", name, str(elf), str(dest)])
        blob = dest.read_bytes()
        if len(blob) != size:
            raise SystemExit(f"incomplete section {name}")
        sections[name] = (va, blob)
    if len(sections) != len(CLIENT_SECTIONS):
        raise SystemExit("missing linked client section")
    return sections


def append_sections(body, pe, sections):
    """Match the linker layout against PE virtual and file alignment separately."""
    count = pe["nsec"] + len(CLIENT_SECTIONS)
    if pe["size_headers"] < pe["sec"] + count * 40:
        raise SystemExit("no room for client section headers")
    if len(body) % pe["file_align"]:
        raise SystemExit("unaligned end of original sections")
    image_size = pe["size_image"]
    expected = []
    for index, (source, name, flags) in enumerate(CLIENT_SECTIONS, pe["nsec"]):
        va, blob = sections[source]
        if not blob or va != pe["image"] + image_size:
            raise SystemExit(f"unexpected address or empty section for {name}")
        size = len(blob)
        raw_size = align(size, pe["file_align"])
        offset = len(body)
        struct.pack_into("<8sIIIIIIHHI", body, pe["sec"] + index * 40,
                         name.encode("ascii"), size, image_size, raw_size, offset, 0, 0, 0, 0, flags)
        expected.append(dict(name=name, vsize=size, va=image_size, rawsize=raw_size,
                             rawptr=offset, chars=flags))
        body.extend(blob)
        body.extend(bytes(raw_size - size))
        field = pe["opt"] + (4 if flags & 0x20 else 8)
        total = struct.unpack_from("<I", body, field)[0]
        struct.pack_into("<I", body, field, total + raw_size)
        image_size = align(image_size + size, pe["sect_align"])
    struct.pack_into("<H", body, pe["coff"] + 2, count)
    struct.pack_into("<I", body, pe["opt"] + 56, image_size)
    return expected, image_size


def build(source_root=ROOT):
    original, pe, orig_hash = read_pristine(PRISTINE, PRISTINE_SHA, IMAGE_BASE)
    if pe["sect_align"] != 0x1000 or pe["file_align"] != 0x200:
        raise SystemExit("unexpected section alignment")
    if pe["nsec"] != 5:
        raise SystemExit("expected the original five sections")
    if pe["dllch"] & 0x80:
        raise SystemExit("FORCE_INTEGRITY is set; this patch would not load")
    imports = read_imports(original, pe)
    for slot, name in IAT.items():
        if imports.get(slot) != name:
            raise SystemExit(f"IAT {slot:#x} is {imports.get(slot)!r}, expected {name}")

    sym, sections = assemble(source_root)
    for _name, va, raw, _kind, n, symbol in SITES:
        if symbol and symbol not in sym:
            raise SystemExit(f"missing symbol {symbol}")
        rva = va - pe["image"]
        off = rva_to_off(pe, rva)
        got = original[off : off + n]
        if got.hex() != raw:
            raise SystemExit(f"bytes at {va:#x} are {got.hex()}, expected {raw}")
    for va, raw in KEEP:
        off = rva_to_off(pe, va - pe["image"])
        got = original[off : off + len(raw) // 2]
        if got.hex() != raw:
            raise SystemExit(f"cleanup at {va:#x} changed")
    for name, va, raw, _new in BYTES + KEEP_RELOC:
        off = rva_to_off(pe, va - pe["image"])
        got = original[off : off + len(raw) // 2]
        if got.hex() != raw:
            raise SystemExit(f"{name} at {va:#x} is {got.hex()}, expected {raw}")

    # The certificate sits immediately after the last section. Drop it and
    # clear the security directory. The patched bytes cannot match that signature.
    sec_dir = pe["opt"] + 96 + 4 * 8
    cert_off, cert_size = struct.unpack_from("<II", original, sec_dir)
    if cert_off + cert_size != len(original):
        raise SystemExit("certificate is not a trailing overlay")
    body = bytearray(original[:cert_off])
    struct.pack_into("<II", body, sec_dir, 0, 0)

    expected, size_image = append_sections(body, pe, sections)

    log_lines = []
    for name, va, raw, kind, n, symbol in SITES:
        rva = va - pe["image"]
        off = rva_to_off(pe, rva)
        if kind == "nop":
            new = b"\x90" * n
            target = ""
        else:
            dest = sym[symbol]
            rel = (dest - (va + 5)) & 0xFFFFFFFF
            opcode = 0xE8 if kind == "call" else 0xE9
            new = bytes([opcode]) + struct.pack("<I", rel) + b"\x90" * (n - 5)
            target = f" -> {symbol} {dest:#x}"
        if len(new) != n:
            raise SystemExit(f"patch length mismatch at {va:#x}")
        body[off : off + n] = new
        log_lines.append(
            f"- `{va:#x}` {name}{target}\n"
            f"  - original `{raw}`\n"
            f"  - patched `{new.hex()}`"
        )

    for name, va, raw, new in BYTES + KEEP_RELOC:
        off = rva_to_off(pe, va - pe["image"])
        blob = bytes.fromhex(new)
        if len(blob) != len(raw) // 2:
            raise SystemExit(f"byte patch length mismatch at {va:#x}")
        body[off : off + len(blob)] = blob
        log_lines.append(
            f"- `{va:#x}` {name}\n"
            f"  - original `{raw}`\n"
            f"  - patched `{blob.hex()}`"
        )

    spans = [(va - pe["image"], va - pe["image"] + n, name) for name, va, _raw, _kind, n, _symbol in SITES]
    spans += [
        (va - pe["image"], va - pe["image"] + len(raw) // 2, name)
        for name, va, raw, _new in BYTES
    ]
    cleared = neutralize_overlapped_relocs(body, pe, spans)
    if not cleared:
        raise SystemExit("expected the RefreshComplete relocation to overlap the hook")
    for slot, kind, name in cleared:
        log_lines.append(
            f"- relocation RVA `{slot:#x}` type `{kind}` overlapped `{name}` "
            "and is now padding (type 0)"
        )
        print(f"cleared reloc {slot:#x} type {kind} under {name}")

    struct.pack_into("<I", body, pe["checksum_off"], 0)
    new_sum = pe_checksum(body, pe["checksum_off"])
    struct.pack_into("<I", body, pe["checksum_off"], new_sum)
    if pe_checksum(body, pe["checksum_off"]) != new_sum:
        raise SystemExit("recomputed checksum does not stick")

    patched = parse_pe(bytes(body))
    if patched["nsec"] != pe["nsec"] + len(expected) or patched["size_image"] != size_image:
        raise SystemExit("patched headers did not stick")
    section_log = []
    for header, actual, (source, name, _) in zip(expected, patched["sections"][pe["nsec"]:], CLIENT_SECTIONS):
        va, blob = sections[source]
        if any(actual[key] != value for key, value in header.items()):
            raise SystemExit(f"incorrect section header for {name}")
        ptr = actual["rawptr"]
        if body[ptr:ptr + len(blob)] != blob:
            raise SystemExit(f"incorrect section bytes for {name}")
        section_log.append(f"- Section `{name}` VA `{va:#x}` file `{ptr:#x}` bytes `{len(blob)}`")
    # The security directory must stay cleared.
    if struct.unpack_from("<II", body, sec_dir) != (0, 0):
        raise SystemExit("security directory was not cleared")
    assert_rebase_keeps_hooks(body, pe, sym)

    report = size_report(sym, (WORK / "client.map").read_text(), sections, pe["sect_align"])
    write_dll(OUT, PRISTINE, body)
    print(report[0])
    new_hash = hashlib.sha256(body).hexdigest()
    bytelog = ROOT / "BYTELOG.md"
    marker = "\n<!-- bounds -->\n"
    previous = bytelog.read_text() if bytelog.exists() else ""
    extra = marker + previous.split(marker, 1)[1] if marker in previous else ""
    bytelog.write_text(
        "\n".join(
            [
                "# client.dll byte log",
                "",
                "32-bit `insurgency/bin/client.dll`. The 64-bit DLL is not in this package.",
                "Caption command copies are bounded in this same cave.",
                "",
                f"- Original sha256 `{orig_hash}`",
                f"- Patched sha256 `{new_hash}`",
                f"- Original size `{len(original)}` patched size `{len(body)}`",
                *section_log,
                f"- SizeOfImage `{size_image:#x}` checksum `{patched['checksum']:#x}`",
                "- Authenticode directory cleared. The original signature cannot cover a patched image.",
                "",
                *report,
                "", "### Hook changes", "",
                "Hooks are relative. `rel32 = target - (site + 5)`. Shorter jumps are padded with `90`.",
                "",
                *log_lines,
                "",
            ]
        )
        + extra
    )
    sums_path = ROOT / "SHA256SUMS.txt"
    old_sums = sums_path.read_text() if sums_path.exists() else ""
    kept = [
        line
        for line in old_sums.splitlines()
        if line.strip() and "client.dll" not in line
    ]
    sums_path.write_text(
        f"{orig_hash}  original-insurgency/bin/client.dll\n"
        f"{new_hash}  insurgency/bin/client.dll\n"
        + (("\n".join(kept) + "\n") if kept else "")
    )
    print(f"wrote {OUT}")
    print(f"original {orig_hash}")
    print(f"patched  {new_hash}")
    return OUT


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, default=ROOT, help="checkout providing update resources")
    build(parser.parse_args().source_root)
