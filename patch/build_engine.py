#!/usr/bin/env python3
"""Rebuild the 32-bit engine.dll from the pristine image.

The cave holds the entity-index checks, an alternate exact-file hash, and a .theater consistency log.
The output is bin/engine.dll in this package. A Steam install is never written.
"""

import hashlib
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATCH = Path(__file__).resolve().parent
PRISTINE = ROOT / "pristine" / "bin" / "engine.dll"
LIVE = Path.home() / ".local/share/Steam/steamapps/common/insurgency2/bin/engine.dll"
OUT = ROOT / "bin" / "engine.dll"
WORK = Path("/tmp/sbx-engine")

PRISTINE_SHA = "0fe713dc561bf20b2c2e331db32510b4dbced3bafd4e82665d47f573c3e945aa"
IMAGE_BASE = 0x10000000
CAVE_VA = 0x10735000

# n is the original bytes replaced. A jmp is padded with nop.
SITES = [
    ("reject existing entity index", 0x100A1450, "558bec53568b7508", "ent_existing", 8),
    ("reject packet entity index", 0x100A1A00, "558bec8b0d68fd4c10", "ent_lookup", 9),
    ("exact-file CRC by a direct read", 0x100B6C2C, "84c00f8520020000", "crc_retry", 8),
]


def run(cmd):
    subprocess.run(cmd, check=True)


def pe_checksum(data, checksum_off):
    total = 0
    length = len(data)
    even = length & ~1
    for i in range(0, even, 2):
        if i == checksum_off or i == checksum_off + 2:
            word = 0
        else:
            word = data[i] | (data[i + 1] << 8)
        total += word
        total = (total & 0xFFFF) + (total >> 16)
    if length & 1:
        total += data[-1]
        total = (total & 0xFFFF) + (total >> 16)
    total = (total & 0xFFFF) + (total >> 16)
    total = (total + length) & 0xFFFFFFFF
    return total


def parse_pe(data):
    if data[:2] != b"MZ":
        raise SystemExit("not a PE file")
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if data[e_lfanew : e_lfanew + 4] != b"PE\0\0":
        raise SystemExit("missing PE signature")
    coff = e_lfanew + 4
    machine, nsec, _, _, _, optsz, _ = struct.unpack_from("<HHIIIHH", data, coff)
    opt = coff + 20
    magic = struct.unpack_from("<H", data, opt)[0]
    if magic != 0x10B or machine != 0x14C:
        raise SystemExit("not a 32-bit PE")
    image = struct.unpack_from("<I", data, opt + 28)[0]
    sect_align = struct.unpack_from("<I", data, opt + 32)[0]
    file_align = struct.unpack_from("<I", data, opt + 36)[0]
    size_image = struct.unpack_from("<I", data, opt + 56)[0]
    size_headers = struct.unpack_from("<I", data, opt + 60)[0]
    checksum = struct.unpack_from("<I", data, opt + 64)[0]
    ndd = struct.unpack_from("<I", data, opt + 92)[0]
    return {
        "coff": coff,
        "opt": opt,
        "nsec": nsec,
        "sec": opt + optsz,
        "image": image,
        "sect_align": sect_align,
        "file_align": file_align,
        "size_image": size_image,
        "size_headers": size_headers,
        "checksum": checksum,
        "checksum_off": opt + 64,
        "sec_dir": opt + 96 + 4 * 8,
        "reloc_dir": opt + 96 + 5 * 8,
        "ndd": ndd,
    }


def rva_to_off(data, pe, rva):
    for i in range(pe["nsec"]):
        o = pe["sec"] + i * 40
        vsize, va, rawsize, rawptr = struct.unpack_from("<IIII", data, o + 8)
        span = max(vsize, rawsize)
        if va <= rva < va + span:
            return rawptr + (rva - va)
    raise SystemExit(f"RVA {rva:#x} is not in a section")


def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)


def assemble():
    WORK.mkdir(exist_ok=True)
    obj = WORK / "engine.o"
    elf = WORK / "engine.elf"
    run(["as", "--32", "-o", str(obj), str(PATCH / "engine.s")])
    run(["ld", "-m", "elf_i386", "-T", str(PATCH / "engine.ld"), "-o", str(elf), str(obj)])
    reloc = subprocess.run(["objdump", "-r", str(elf)], check=True, capture_output=True, text=True)
    if "R_" in reloc.stdout:
        raise SystemExit("engine cave still has relocations:\n" + reloc.stdout)
    sym = {}
    text = subprocess.run(["nm", str(elf)], check=True, capture_output=True, text=True).stdout
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 3:
            sym[parts[2]] = int(parts[0], 16)
    subprocess.run(
        ["objcopy", "-O", "binary", "-j", ".text", str(elf), str(WORK / "code.bin")],
        check=True,
    )
    code = (WORK / "code.bin").read_bytes()
    if not code or sym.get("ent_existing") != CAVE_VA:
        raise SystemExit(f"engine cave did not link at {CAVE_VA:#x}")
    check_ip_relative(elf, sym)
    return sym, code


def check_ip_relative(elf, sym):
    """The cave may contain a relative displacement. It must not contain a
    game VA as an absolute immediate."""
    dis = subprocess.run(
        ["objdump", "-d", "-M", "intel", str(elf)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    banned = (0x101A3D80, 0x100A1458, 0x100A1A09, 0x104CFD68)
    for line in dis.splitlines():
        if ":" not in line or not line.strip()[0].isdigit():
            continue
        # objdump prints the instruction bytes after the address.
        head, _, rest = line.partition(":")
        first = head.strip().split()[0]
        if not all(c in "0123456789abcdefABCDEF" for c in first):
            continue
        addr = int(first, 16)
        hexbytes = []
        for tok in rest.split():
            if len(tok) == 2 and all(c in "0123456789abcdef" for c in tok):
                hexbytes.append(int(tok, 16))
            else:
                break
        blob = bytes(hexbytes)
        for va in banned:
            if struct.pack("<I", va) in blob:
                raise SystemExit(f"absolute VA {va:#x} is an immediate at {addr:#x}")
    # call/pop/add of the entity list and the message land on those addresses.
    code = (WORK / "code.bin").read_bytes()
    resolved = []
    i = 0
    while True:
        i = code.find(bytes.fromhex("e800000000"), i)
        if i < 0 or i + 6 >= len(code):
            break
        pop = code[i + 5]
        if 0x58 <= pop <= 0x5F:
            pop_at = CAVE_VA + i + 5
            if code[i + 6] == 0x05 and pop == 0x58 and i + 11 <= len(code):
                imm = struct.unpack_from("<i", code, i + 7)[0]
                resolved.append(pop_at + imm)
            elif code[i + 6] == 0x81 and i + 12 <= len(code) and code[i + 7] == 0xC0 + (pop - 0x58):
                imm = struct.unpack_from("<i", code, i + 8)[0]
                resolved.append(pop_at + imm)
        i += 1
    for name, target in (("ent_msg", sym["ent_msg"]), ("entity list", 0x104CFD68)):
        if target not in resolved:
            raise SystemExit(f"lea_va for {name} does not resolve to {target:#x}, got {resolved!r}")


def clear_overlapped_relocs(body, pe, spans):
    reloc_rva, reloc_size = struct.unpack_from("<II", body, pe["reloc_dir"])
    if reloc_rva == 0 or reloc_size == 0:
        raise SystemExit("engine.dll has no relocation directory")
    pos = rva_to_off(body, pe, reloc_rva)
    end = pos + reloc_size
    cleared = []
    while pos + 8 <= end:
        page, size = struct.unpack_from("<II", body, pos)
        if size < 8:
            break
        count = (size - 8) // 2
        for i in range(count):
            slot = pos + 8 + i * 2
            ent = struct.unpack_from("<H", body, slot)[0]
            kind = ent >> 12
            target = page + (ent & 0xFFF)
            if kind == 0:
                continue
            for begin, stop, name in spans:
                if begin <= target < stop:
                    struct.pack_into("<H", body, slot, ent & 0xFFF)
                    cleared.append((target, kind, name))
        pos += size
    return cleared


def build():
    if not PRISTINE.is_file():
        raise SystemExit(f"missing pristine engine {PRISTINE}")
    original = PRISTINE.read_bytes()
    digest = hashlib.sha256(original).hexdigest()
    if digest != PRISTINE_SHA:
        raise SystemExit(f"pristine engine hash is {digest}")
    pe = parse_pe(original)
    if pe["image"] != IMAGE_BASE:
        raise SystemExit("unexpected image base")
    if pe["sect_align"] != 0x1000 or pe["file_align"] != 0x200:
        raise SystemExit("unexpected section or file alignment")
    if pe["nsec"] != 5:
        raise SystemExit("expected five sections")
    if pe["size_headers"] < pe["sec"] + (pe["nsec"] + 1) * 40:
        raise SystemExit("no room for one section header")
    if pe_checksum(original, pe["checksum_off"]) != pe["checksum"]:
        raise SystemExit("checksum algorithm does not match the original DLL")

    # The security directory is empty. A WIN_CERTIFICATE overlay is still
    # appended and cannot match a patched image. Drop it.
    last = pe["sec"] + (pe["nsec"] - 1) * 40
    rawsize, rawptr = struct.unpack_from("<II", original, last + 16)
    raw_end = rawptr + rawsize
    if raw_end > len(original):
        raise SystemExit("last section runs past the file")
    overlay = original[raw_end:]
    if len(overlay) < 8:
        raise SystemExit("expected the orphaned certificate overlay")
    dw_len, revision, cert_type = struct.unpack_from("<IHH", overlay, 0)
    if dw_len != len(overlay) or revision != 0x0200 or cert_type != 0x0002:
        raise SystemExit("trailing bytes are not a WIN_CERTIFICATE")
    body = bytearray(original[:raw_end])

    sym, code = assemble()
    for _name, va, raw, symbol, n in SITES:
        if symbol not in sym:
            raise SystemExit(f"missing symbol {symbol}")
        off = rva_to_off(original, pe, va - pe["image"])
        got = original[off : off + n]
        if got.hex() != raw:
            raise SystemExit(f"bytes at {va:#x} are {got.hex()}, expected {raw}")

    file_align = pe["file_align"]
    code_raw = align(len(code), file_align)
    code_ptr = align(len(body), file_align)
    if code_ptr != len(body):
        raise SystemExit("section raw pointer would need a gap before the cave")
    body += code + b"\0" * (code_raw - len(code))

    code_rva = CAVE_VA - pe["image"]
    # .reloc already occupies the image through this RVA.
    if code_rva != pe["size_image"]:
        raise SystemExit(f"cave RVA {code_rva:#x} is not SizeOfImage {pe['size_image']:#x}")

    o = pe["sec"] + pe["nsec"] * 40
    blob = b".ebc".ljust(8, b"\0")
    blob += struct.pack("<IIIIIIHHI", len(code), code_rva, code_raw, code_ptr, 0, 0, 0, 0, 0x60000020)
    body[o : o + 40] = blob
    struct.pack_into("<H", body, pe["coff"] + 2, pe["nsec"] + 1)
    size_image = align(code_rva + len(code), pe["sect_align"])
    struct.pack_into("<I", body, pe["opt"] + 56, size_image)

    log = []
    for name, va, raw, symbol, n in SITES:
        dest = sym[symbol]
        rel = (dest - (va + 5)) & 0xFFFFFFFF
        new = bytes([0xE9]) + struct.pack("<I", rel) + b"\x90" * (n - 5)
        if len(new) != n:
            raise SystemExit(f"patch length mismatch at {va:#x}")
        off = rva_to_off(original, pe, va - pe["image"])
        body[off : off + n] = new
        log.append(f"- `{va:#x}` {name} -> {symbol} {dest:#x} `{new.hex()}`")

    spans = [(va - pe["image"], va - pe["image"] + n, name) for name, va, _r, _s, n in SITES]
    cleared = clear_overlapped_relocs(body, pe, spans)
    if not any(target == 0xA1A05 for target, _k, _n in cleared):
        raise SystemExit("the entity-list load relocation was not cleared")
    for target, kind, name in cleared:
        log.append(f"- relocation RVA `{target:#x}` type `{kind}` under `{name}` is now padding")
        print(f"cleared reloc {target:#x} type {kind} under {name}")

    struct.pack_into("<I", body, pe["checksum_off"], 0)
    new_sum = pe_checksum(body, pe["checksum_off"])
    struct.pack_into("<I", body, pe["checksum_off"], new_sum)
    if pe_checksum(body, pe["checksum_off"]) != new_sum:
        raise SystemExit("recomputed checksum does not stick")

    if OUT.resolve() == LIVE.resolve():
        raise SystemExit("refusing to write the installed engine.dll")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    before = hashlib.sha256(LIVE.read_bytes()).hexdigest() if LIVE.is_file() else ""
    OUT.write_bytes(body)
    if LIVE.is_file() and hashlib.sha256(LIVE.read_bytes()).hexdigest() != before:
        raise SystemExit("the installed engine.dll changed")

    new_hash = hashlib.sha256(body).hexdigest()
    print(f"wrote {OUT}")
    print(f"original {digest}")
    print(f"patched  {new_hash}")
    append_notes(digest, new_hash, len(original), len(body), size_image, new_sum, log)
    return new_hash


def append_notes(orig, new, old_size, new_size, size_image, checksum, log):
    bytelog = ROOT / "BYTELOG.md"
    text = bytelog.read_text() if bytelog.exists() else "# client.dll byte log\n"
    block = "\n".join(
        [
            "<!-- engine -->",
            "",
            "# engine.dll byte log",
            "",
            "32-bit `bin/engine.dll`. The 64-bit DLL is not in this package.",
            "",
            f"- Original sha256 `{orig}`",
            f"- Patched sha256 `{new}`",
            f"- Original size `{old_size}` patched size `{new_size}`",
            f"- Code section `.ebc` VA `{CAVE_VA:#x}`",
            f"- SizeOfImage `{size_image:#x}` checksum `{checksum:#x}`",
            "- Orphaned Authenticode overlay dropped. The security directory was already empty.",
            "",
            *log,
            "",
            "<!-- /engine -->",
        ]
    )
    start = text.find("<!-- engine -->")
    end = text.find("<!-- /engine -->")
    if start >= 0 and end > start:
        text = text[:start] + block + text[end + len("<!-- /engine -->") :]
    else:
        if "<!-- bounds -->" not in text:
            text = text.rstrip() + "\n\n<!-- bounds -->\n"
        text = text.rstrip() + "\n" + block + "\n"
    bytelog.write_text(text)

    sums = ROOT / "SHA256SUMS.txt"
    old = sums.read_text() if sums.exists() else ""
    kept = [line for line in old.splitlines() if line.strip() and "engine.dll" not in line]
    sums.write_text("\n".join(kept + [f"{orig}  original-bin/engine.dll", f"{new}  bin/engine.dll"]) + "\n")


if __name__ == "__main__":
    build()
