#!/usr/bin/env python3
"""Bounds-check studiohdr counts and offsets in the 32-bit datacache.dll.

The input is the pristine DLL. The output is bin/datacache.dll in this
package. A Steam install is never written. Strides come from the datadescs
in that DLL. Stock models must pass, and a header whose bone count runs
past the buffer must fail.
"""

import hashlib
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATCH = Path(__file__).resolve().parent
PRISTINE = ROOT / "pristine" / "bin" / "datacache.dll"
LIVE = Path.home() / ".local/share/Steam/steamapps/common/insurgency2/bin/datacache.dll"
GAME = Path.home() / ".local/share/Steam/steamapps/common/insurgency2"
OUT = ROOT / "bin" / "datacache.dll"
WORK = Path("/tmp/sbx-datacache")

PRISTINE_SHA = "9ced0fa315cbd5df0a52874d3a5748bca1406386fc1c85a24b8c0e023be5cb0e"
IMAGE_BASE = 0x10000000
CAVE_VA = 0x1004D000

SITES = [
    ("bound studio header", 0x1000C3AC, "8b45080fb7c089443930", "mdl_hook", 10),
]

# desc VA, field count, stride, first field name. The stride is the
# datadesc's last byte, rounded up to 4. cdtexture values and the bone-name
# table are not structs; the node graph is numlocalnodes squared.
STRUCTS = [
    (0x100391DC, 18, 0xD8, "sznameindex"),
    (0x1003B1A4, 7, 0x38, "bone"),
    (0x1003B4EC, 3, 0x0C, "sznameindex"),
    (0x1003BBFC, 22, 0x64, "baseptr"),
    (0x1003CDDC, 41, 0xD4, "baseptr"),
    (0x1003FC64, 7, 0x40, "sznameindex"),
    (0x1003DC64, 4, 0x10, "sznameindex"),
    (0x1003B384, 5, 0x5C, "sznameindex"),
    (0x1003E20C, 1, 4, "szFACSindex"),
    (0x1003E284, 5, 0x14, "sztypeindex"),
    (0x1003E5CC, 3, 0x0C, "flex"),
    (0x1003E774, 4, 0x10, "sznameindex"),
    (0x1003E994, 3, 0x14, "bone"),
    (0x1003EA84, 5, 0x14, "sznameindex"),
    (0x1003DAFC, 5, 0x20, "chain"),
    (0x1003FAF4, 2, 8, "szlabelindex"),
    (0x1003FBAC, 2, 8, "datastart"),
    (0x1003E3EC, 7, 0x14, "sznameindex"),
    (0x1003B5DC, 3, 0x64, "sznameindex"),
    (0x10039654, 11, 0x40, "numbones"),
    (0x10039A54, 4, 0x18, "m_nBoneIndex"),
]

# Same order as mdl_tab in datacache.s. The last column is the STRUCTS index
# or None when the element is not a child struct.
TABLE = [
    (0x9C, 0xA0, 0xD8, 0),
    (0xA4, 0xA8, 0x38, 1),
    (0xAC, 0xB0, 0x0C, 2),
    (0xB4, 0xB8, 0x64, 3),
    (0xBC, 0xC0, 0xD4, 4),
    (0xCC, 0xD0, 0x40, 5),
    (0xD4, 0xD8, 4, None),
    (0xE8, 0xEC, 0x10, 6),
    (0xF0, 0xF4, 0x5C, 7),
    (0x104, 0x108, 4, 8),
    (0x10C, 0x110, 0x14, 9),
    (0x114, 0x118, 0x0C, 10),
    (0x11C, 0x120, 0x10, 11),
    (0x124, 0x128, 0x14, 12),
    (0x12C, 0x130, 0x14, 13),
    (0x140, 0x144, 0x20, 14),
    (0x150, 0x154, 8, 15),
    (0x160, 0x164, 8, 16),
    (0x9C, 0x16C, 1, None),
    (0x180, 0x184, 0x14, 17),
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
    }


def sections_of(data, pe):
    out = []
    for i in range(pe["nsec"]):
        o = pe["sec"] + i * 40
        vsize, va, rawsize, rawptr = struct.unpack_from("<IIII", data, o + 8)
        out.append((va, max(vsize, rawsize), rawptr))
    return out


def rva_to_off(data, pe, rva):
    for va, span, rawptr in sections_of(data, pe):
        if va <= rva < va + span:
            return rawptr + (rva - va)
    raise SystemExit(f"RVA {rva:#x} is not in a section")


def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)


def cstr(data, pe, va):
    off = rva_to_off(data, pe, va - IMAGE_BASE)
    end = data.find(b"\0", off, off + 96)
    if end < 0:
        raise SystemExit(f"unterminated string at {va:#x}")
    return data[off:end].decode("ascii")


def struct_end(data, pe, desc, count, first):
    off = rva_to_off(data, pe, desc - IMAGE_BASE)
    end = 0
    name0 = None
    for i in range(count):
        _ftype, name, field_off = struct.unpack_from("<III", data, off)
        nbytes = struct.unpack_from("<I", data, off + 0x20)[0]
        if i == 0:
            name0 = cstr(data, pe, name)
        end = max(end, field_off + nbytes)
        off += 0x3C
    if name0 != first:
        raise SystemExit(f"{desc:#x} starts at {name0!r}, expected {first!r}")
    return (end + 3) & ~3


def assert_datadesc(data, pe):
    for desc, count, stride, first in STRUCTS:
        got = struct_end(data, pe, desc, count, first)
        if got != stride:
            raise SystemExit(f"{desc:#x} {first} ends at {got:#x}, table says {stride:#x}")
    text = (PATCH / "datacache.s").read_text()
    start = text.index("mdl_tab:")
    rows = []
    for line in text[start:].splitlines()[1:]:
        line = line.split("#", 1)[0].strip()
        if not line.startswith(".long"):
            if rows:
                break
            continue
        parts = line.split(None, 1)[1].split(",")
        rows.append(tuple(int(p.strip(), 0) for p in parts))
    expect = [(a, b, c) for a, b, c, _s in TABLE] + [(-1, 0, 0)]
    if rows != expect:
        raise SystemExit(f"mdl_tab does not match TABLE:\n{rows}\n{expect}")


def assemble():
    WORK.mkdir(exist_ok=True)
    obj = WORK / "datacache.o"
    elf = WORK / "datacache.elf"
    run(["as", "--32", "-o", str(obj), str(PATCH / "datacache.s")])
    run(
        [
            "ld",
            "-m",
            "elf_i386",
            "-T",
            str(PATCH / "datacache.ld"),
            "-o",
            str(elf),
            str(obj),
        ]
    )
    reloc = subprocess.run(["objdump", "-r", str(elf)], check=True, capture_output=True, text=True)
    if "R_" in reloc.stdout:
        raise SystemExit("datacache cave still has relocations:\n" + reloc.stdout)
    sym = {}
    for line in subprocess.run(["nm", str(elf)], check=True, capture_output=True, text=True).stdout.splitlines():
        parts = line.split()
        if len(parts) >= 3:
            sym[parts[2]] = int(parts[0], 16)
    subprocess.run(
        ["objcopy", "-O", "binary", "-j", ".text", str(elf), str(WORK / "code.bin")],
        check=True,
    )
    code = (WORK / "code.bin").read_bytes()
    if sym.get("mdl_hook") != CAVE_VA:
        raise SystemExit(f"datacache cave did not link at {CAVE_VA:#x}")
    dis = subprocess.run(
        ["objdump", "-d", "-M", "intel", str(elf)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    for va in (0x1000C3B6, 0x1000C35B):
        packed = struct.pack("<I", va)
        for line in dis.splitlines():
            if ":" not in line or not line.strip()[:1].isdigit():
                continue
            head, _, rest = line.partition(":")
            hexbytes = []
            for tok in rest.split():
                if len(tok) == 2 and all(c in "0123456789abcdef" for c in tok):
                    hexbytes.append(int(tok, 16))
                else:
                    break
            if packed in bytes(hexbytes):
                first = head.strip().split()[0]
                addr = int(first, 16) if all(c in "0123456789abcdefABCDEF" for c in first) else 0
                raise SystemExit(f"absolute VA {va:#x} is an immediate at {addr:#x}")
    return sym, code, obj


def clear_overlapped_relocs(body, pe, spans):
    reloc_rva, reloc_size = struct.unpack_from("<II", body, pe["reloc_dir"])
    if reloc_rva == 0 or reloc_size == 0:
        return []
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


HARNESS = r"""
.intel_syntax noprefix
.bss
.lcomm buf, 0x2000000
.text
.globl _start
_start:
    pop ecx
    pop eax
    dec ecx
    test ecx, ecx
    jz harness_ok
harness_loop:
    pop ebx
    push ecx
    call check_one
    pop ecx
    cmp eax, 1
    jne harness_bad
    dec ecx
    jnz harness_loop
harness_ok:
    mov eax, 1
    xor ebx, ebx
    int 0x80
harness_bad:
    mov eax, 1
    mov ebx, 1
    int 0x80

check_one:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    mov eax, 5
    xor ecx, ecx
    int 0x80
    cmp eax, 0
    jl check_fail
    mov ebx, eax
    mov eax, 3
    mov ecx, offset buf
    mov edx, 0x2000000
    int 0x80
    mov esi, eax
    mov eax, 6
    int 0x80
    cmp esi, 0x198
    jb check_fail
    cmp esi, 0x2000000
    je check_fail
    push esi
    push offset buf
    call mdl_ok
    add esp, 8
    jmp check_out
check_fail:
    xor eax, eax
check_out:
    pop esi
    pop ebx
    pop ebp
    ret
"""


def explain(blob):
    """Say which check would fail. Mirrors mdl_ok so a stock miss is readable."""
    if len(blob) < 0x198:
        return "shorter than 0x198"
    length = struct.unpack_from("<i", blob, 0x4C)[0]
    if length < 0x198 or length > len(blob):
        return f"length {length:#x} outside the buffer"
    trusted = length

    def span(count, index, stride, where):
        if count < 0:
            return f"{where} count {count}"
        if count == 0:
            return None
        if index < 0 or stride <= 0:
            return f"{where} index {index:#x} stride {stride:#x}"
        if count > 0xFFFFFFFF // stride:
            return f"{where} product overflow"
        nbytes = count * stride
        if nbytes > trusted or index > trusted - nbytes:
            return f"{where} {index:#x}+{count}*{stride:#x} past {trusted:#x}"
        return None

    def fit(index, nbytes, where):
        if index < 0:
            return f"{where} index {index:#x}"
        if nbytes > trusted or index > trusted - nbytes:
            return f"{where} {index:#x}+{nbytes:#x} past {trusted:#x}"
        return None

    def string_at(off, where):
        if off == 0:
            return None
        if off < 0 or off >= trusted:
            return f"{where} string {off:#x}"
        if blob.find(b"\0", off, trusted) < 0:
            return f"{where} string has no NUL"
        return None

    for count_off, index_off, stride, _s in TABLE:
        count = struct.unpack_from("<i", blob, count_off)[0]
        index = struct.unpack_from("<i", blob, index_off)[0]
        reason = span(count, index, stride, f"off {count_off:#x}")
        if reason:
            return reason
    ref = struct.unpack_from("<i", blob, 0xDC)[0]
    fam = struct.unpack_from("<i", blob, 0xE0)[0]
    if ref < 0 or fam < 0:
        return "skin count"
    if ref and fam:
        if ref > 0xFFFFFFFF // fam:
            return "skin product"
        nbytes = ref * fam
        if nbytes > 0x7FFFFFFF:
            return "skin bytes"
        reason = fit(struct.unpack_from("<i", blob, 0xE4)[0], nbytes * 2, "skins")
        if reason:
            return reason
    nodes = struct.unpack_from("<i", blob, 0xF8)[0]
    if nodes < 0:
        return "node count"
    if nodes:
        if nodes > 0xFFFF:
            return "node square"
        reason = fit(struct.unpack_from("<i", blob, 0xFC)[0], nodes * nodes, "nodes")
        if reason:
            return reason
        reason = fit(struct.unpack_from("<i", blob, 0x100)[0], nodes * 4, "node names")
        if reason:
            return reason
    for off, name in ((0x134, "surfaceprop"), (0x15C, "animblock name")):
        reason = string_at(struct.unpack_from("<i", blob, off)[0], name)
        if reason:
            return reason
    ksize = struct.unpack_from("<i", blob, 0x13C)[0]
    if ksize < 0:
        return "keyvalue size"
    if ksize:
        reason = fit(struct.unpack_from("<i", blob, 0x138)[0], ksize, "keyvalue")
        if reason:
            return reason
    base = struct.unpack_from("<i", blob, 0x190)[0]
    if base <= 0 or base > trusted or trusted - base < 0x34:
        return f"studiohdr2 {base:#x}"
    count = struct.unpack_from("<i", blob, base)[0]
    rel = struct.unpack_from("<i", blob, base + 4)[0]
    if count < 0 or (count and rel < 0):
        return "srcbonetransform"
    if count:
        reason = span(count, base + rel, 0x64, "srcbonetransform")
        if reason:
            return reason
    rel = struct.unpack_from("<i", blob, base + 0x10)[0]
    if rel < 0:
        return "linearbone"
    if rel:
        reason = fit(base + rel, 0x40, "linearbone")
        if reason:
            return reason
    rel = struct.unpack_from("<i", blob, base + 0x14)[0]
    if rel < 0:
        return "hdr2 name"
    if rel:
        reason = string_at(base + rel, "hdr2 name")
        if reason:
            return reason
    count = struct.unpack_from("<i", blob, base + 0x18)[0]
    rel = struct.unpack_from("<i", blob, base + 0x1C)[0]
    if count < 0 or (count and rel < 0):
        return "boneflex"
    if count:
        reason = span(count, base + rel, 0x18, "boneflex")
        if reason:
            return reason
    return None


def iter_vpk_mdl(dir_path):
    data = dir_path.read_bytes()
    if len(data) < 12 or struct.unpack_from("<I", data, 0)[0] != 0x55AA1234:
        raise SystemExit(f"{dir_path} is not a VPK")
    version, tree_size = struct.unpack_from("<II", data, 4)
    if version == 1:
        header = 12
    elif version == 2:
        header = 28
    else:
        raise SystemExit(f"{dir_path} version {version}")
    pos = header
    tree_end = header + tree_size
    archives = {}

    def cstr_at(p):
        end = data.index(b"\0", p)
        return data[p:end].decode("latin1"), end + 1

    while pos < tree_end:
        ext, pos = cstr_at(pos)
        if ext == "":
            break
        while True:
            path, pos = cstr_at(pos)
            if path == "":
                break
            while True:
                name, pos = cstr_at(pos)
                if name == "":
                    break
                _crc, preload, archive, offset, length = struct.unpack_from("<IHHII", data, pos)
                pos += 16
                term = struct.unpack_from("<H", data, pos)[0]
                pos += 2
                if term != 0xFFFF:
                    raise SystemExit(f"bad VPK terminator in {dir_path}")
                preload_data = data[pos : pos + preload]
                pos += preload
                if ext.lower() != "mdl":
                    continue
                folder = "" if path == " " else path + "/"
                rel = f"{folder}{name}.{ext}"
                if archive == 0x7FFF:
                    start = tree_end + offset
                    blob = data[start : start + length]
                else:
                    if archive not in archives:
                        archives[archive] = (dir_path.parent / f"{dir_path.name[:-8]}_{archive:03d}.vpk").open("rb")
                    fh = archives[archive]
                    fh.seek(offset)
                    blob = fh.read(length)
                if preload_data:
                    blob = preload_data + blob
                yield rel, blob
    for fh in archives.values():
        fh.close()


def iter_models():
    loose = list(GAME.rglob("*.mdl"))
    for path in loose:
        blob = path.read_bytes()
        if blob[:4] == b"IDST":
            yield str(path), blob
    for dir_vpk in GAME.rglob("*_dir.vpk"):
        # Model bytes live in the models packs. Other packs are not this check.
        if "models" not in dir_vpk.name and "misc" not in dir_vpk.name:
            continue
        for rel, blob in iter_vpk_mdl(dir_vpk):
            if blob[:4] == b"IDST":
                yield f"{dir_vpk.name}:{rel}", blob


def synthetic():
    blob = bytearray(0x1CC)
    blob[0:4] = b"IDST"
    struct.pack_into("<i", blob, 0x4C, 0x1CC)
    struct.pack_into("<i", blob, 0x190, 0x198)
    cases = [("minimal", bytes(blob), True)]
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x9C, -1)
    cases.append(("negative bones", bytes(bad), False))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x9C, 0x100000)
    struct.pack_into("<i", bad, 0xA0, 0)
    cases.append(("huge bone count", bytes(bad), False))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x9C, 1)
    struct.pack_into("<i", bad, 0xA0, 0x1CC)
    cases.append(("bone index at end", bytes(bad), False))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x9C, 0)
    struct.pack_into("<i", bad, 0xA0, 0x7FFFFFFF)
    cases.append(("zero count ignores index", bytes(bad), True))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x190, 0x1CC - 0x33)
    cases.append(("hdr2 write past end", bytes(bad), False))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x134, 0x1CC)
    cases.append(("string past end", bytes(bad), False))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0x13C, 0)
    struct.pack_into("<i", bad, 0x138, 0x7FFFFFFF)
    cases.append(("empty keyvalue", bytes(bad), True))
    bad = bytearray(blob)
    struct.pack_into("<i", bad, 0xDC, 0x10000)
    struct.pack_into("<i", bad, 0xE0, 0x10000)
    cases.append(("skin product", bytes(bad), False))
    return cases


def sweep(obj):
    harness_s = WORK / "harness.s"
    harness_s.write_text(HARNESS)
    harness_o = WORK / "harness.o"
    harness = WORK / "mdl_ok"
    run(["as", "--32", "-o", str(harness_o), str(harness_s)])
    run(["ld", "-m", "elf_i386", "-e", "_start", "-o", str(harness), str(harness_o), str(obj)])
    failed = []
    for name, blob, ok in synthetic():
        path = WORK / "case.mdl"
        path.write_bytes(blob)
        result = subprocess.run([str(harness), str(path)], check=False)
        got = result.returncode == 0
        if got != ok:
            failed.append(f"synthetic {name}: exit {result.returncode}, explain {explain(blob)}")
    if failed:
        raise SystemExit("validator self-test failed:\n" + "\n".join(failed))
    print("synthetic headers matched")
    seen = 0
    skipped = 0
    batch = []

    def flush():
        if not batch:
            return
        result = subprocess.run([str(harness), *[p for p, _b in batch]], check=False)
        if result.returncode != 0:
            for path, blob in batch:
                one = subprocess.run([str(harness), path], check=False)
                if one.returncode != 0:
                    raise SystemExit(f"stock model failed: {path} ({explain(blob)})")
            raise SystemExit("a stock batch failed without a single-file failure")
        batch.clear()

    for label, blob in iter_models():
        if len(blob) >= 0x2000000:
            raise SystemExit(f"{label} is larger than the checker buffer")
        # Version 44 props leave studiohdr2index at 0. The loader logs and
        # returns before the hooked write, so that index never reaches mdl_ok.
        if len(blob) < 0x194 or struct.unpack_from("<i", blob, 0x190)[0] == 0:
            skipped += 1
            continue
        path = WORK / f"m{seen}.mdl"
        path.write_bytes(blob)
        reason = explain(blob)
        if reason:
            raise SystemExit(f"stock model {label} would fail: {reason}")
        batch.append((str(path), blob))
        seen += 1
        if len(batch) == 200:
            flush()
    flush()
    if seen == 0:
        raise SystemExit("no stock IDST models were found")
    print(f"stock models passed: {seen}; loader already rejects {skipped}")


def append_notes(orig, new, old_size, new_size, size_image, checksum, log):
    bytelog = ROOT / "BYTELOG.md"
    text = bytelog.read_text() if bytelog.exists() else ""
    block = "\n".join(
        [
            "<!-- datacache -->",
            "",
            "# datacache.dll byte log",
            "",
            "32-bit `bin/datacache.dll`. The 64-bit DLL is not in this package.",
            "",
            f"- Original sha256 `{orig}`",
            f"- Patched sha256 `{new}`",
            f"- Original size `{old_size}` patched size `{new_size}`",
            f"- Code section `.dbc` VA `{CAVE_VA:#x}`",
            f"- SizeOfImage `{size_image:#x}` checksum `{checksum:#x}`",
            "- Authenticode directory cleared.",
            "",
            *log,
            "",
            "<!-- /datacache -->",
        ]
    )
    start = text.find("<!-- datacache -->")
    end = text.find("<!-- /datacache -->")
    if start >= 0 and end > start:
        text = text[:start] + block + text[end + len("<!-- /datacache -->") :]
    else:
        text = text.rstrip() + "\n" + block + "\n"
    bytelog.write_text(text)
    sums = ROOT / "SHA256SUMS.txt"
    old = sums.read_text() if sums.exists() else ""
    kept = [line for line in old.splitlines() if line.strip() and "datacache.dll" not in line]
    sums.write_text(
        "\n".join(
            kept
            + [
                f"{orig}  original-bin/datacache.dll",
                f"{new}  bin/datacache.dll",
            ]
        )
        + "\n"
    )


def build():
    original = PRISTINE.read_bytes()
    digest = hashlib.sha256(original).hexdigest()
    if digest != PRISTINE_SHA:
        raise SystemExit(f"pristine datacache hash is {digest}")
    pe = parse_pe(original)
    if pe["image"] != IMAGE_BASE or pe["nsec"] != 4:
        raise SystemExit("unexpected datacache image")
    if pe["size_headers"] < pe["sec"] + (pe["nsec"] + 1) * 40:
        raise SystemExit("no room for one section header")
    if pe_checksum(original, pe["checksum_off"]) != pe["checksum"]:
        raise SystemExit("checksum algorithm does not match the original DLL")
    assert_datadesc(original, pe)

    cert_off, cert_size = struct.unpack_from("<II", original, pe["sec_dir"])
    if cert_off + cert_size != len(original):
        raise SystemExit("certificate is not a trailing overlay")
    body = bytearray(original[:cert_off])
    struct.pack_into("<II", body, pe["sec_dir"], 0, 0)

    sym, code, obj = assemble()
    for _name, va, raw, symbol, n in SITES:
        off = rva_to_off(original, pe, va - pe["image"])
        got = original[off : off + n]
        if got.hex() != raw:
            raise SystemExit(f"bytes at {va:#x} are {got.hex()}, expected {raw}")
        if symbol not in sym:
            raise SystemExit(f"missing {symbol}")

    file_align = pe["file_align"]
    code_raw = align(len(code), file_align)
    code_ptr = align(len(body), file_align)
    if code_ptr != len(body):
        raise SystemExit("section raw pointer would need a gap before the cave")
    body += code + b"\0" * (code_raw - len(code))
    code_rva = CAVE_VA - pe["image"]
    if code_rva != pe["size_image"]:
        raise SystemExit(f"cave RVA {code_rva:#x} is not SizeOfImage {pe['size_image']:#x}")
    o = pe["sec"] + pe["nsec"] * 40
    blob = b".dbc".ljust(8, b"\0")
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
        off = rva_to_off(original, pe, va - pe["image"])
        body[off : off + n] = new
        log.append(f"- `{va:#x}` {name} -> {symbol} {dest:#x} `{new.hex()}`")
    spans = [(va - pe["image"], va - pe["image"] + n, name) for name, va, _r, _s, n in SITES]
    for target, kind, name in clear_overlapped_relocs(body, pe, spans):
        log.append(f"- relocation RVA `{target:#x}` type `{kind}` under `{name}` is now padding")

    struct.pack_into("<I", body, pe["checksum_off"], 0)
    new_sum = pe_checksum(body, pe["checksum_off"])
    struct.pack_into("<I", body, pe["checksum_off"], new_sum)

    sweep(obj)

    if OUT.resolve() == LIVE.resolve():
        raise SystemExit("refusing to write the installed datacache.dll")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    before = hashlib.sha256(LIVE.read_bytes()).hexdigest() if LIVE.is_file() else ""
    OUT.write_bytes(body)
    if LIVE.is_file() and hashlib.sha256(LIVE.read_bytes()).hexdigest() != before:
        raise SystemExit("the installed datacache.dll changed")
    new_hash = hashlib.sha256(body).hexdigest()
    print(f"wrote {OUT}")
    print(f"original {digest}")
    print(f"patched  {new_hash}")
    append_notes(digest, new_hash, len(original), len(body), size_image, new_sum, log)


if __name__ == "__main__":
    sys.exit(build() or 0)
