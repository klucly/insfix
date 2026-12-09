#!/usr/bin/env python3
"""Turn VoiceEncoder_Celt::Init's signed quality check into an unsigned one.

The input is pristine/bin/vaudio_celt.dll. The output is bin/vaudio_celt.dll.
A Steam install is never written. The 64-bit DLL is not patched.
"""

import hashlib
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRISTINE = ROOT / "pristine" / "bin" / "vaudio_celt.dll"
LIVE = Path.home() / ".local/share/Steam/steamapps/common/insurgency2/bin/vaudio_celt.dll"
OUT = ROOT / "bin" / "vaudio_celt.dll"

PRISTINE_SHA = "8352e702627ffd035348047182961e2357bc00d3ba7695055632b0dd7cd090ea"
IMAGE_BASE = 0x10000000
CMP_VA = 0x10001819
SITE_VA = 0x1000181C
CMP_BYTES = bytes.fromhex("83f804")
SITE_BYTES = bytes.fromhex("0f8d97000000")
PATCHED_BYTES = bytes.fromhex("0f8397000000")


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
    checksum = struct.unpack_from("<I", data, opt + 64)[0]
    ndd = struct.unpack_from("<I", data, opt + 92)[0]
    return {
        "coff": coff,
        "opt": opt,
        "nsec": nsec,
        "sec": opt + optsz,
        "image": image,
        "checksum": checksum,
        "checksum_off": opt + 64,
        "sec_dir": opt + 96 + 4 * 8,
        "ndd": ndd,
    }


def rva_to_off(data, pe, rva):
    for i in range(pe["nsec"]):
        o = pe["sec"] + i * 40
        _vsize, va, rawsize, rawptr = struct.unpack_from("<IIII", data, o + 8)
        if rawsize and va <= rva < va + rawsize:
            return rawptr + (rva - va)
    raise SystemExit(f"RVA {rva:#x} is not in a section")


def assert_no_reloc(data, pe, rva, length):
    if pe["ndd"] < 6:
        return
    reloc_rva, reloc_size = struct.unpack_from("<II", data, pe["opt"] + 96 + 5 * 8)
    if reloc_rva == 0 or reloc_size == 0:
        return
    pos = rva_to_off(data, pe, reloc_rva)
    end = pos + reloc_size
    if end > len(data):
        raise SystemExit("relocation directory runs past the file")
    while pos + 8 <= end:
        page, size = struct.unpack_from("<II", data, pos)
        if size < 8:
            break
        count = (size - 8) // 2
        for i in range(count):
            ent = struct.unpack_from("<H", data, pos + 8 + i * 2)[0]
            kind = ent >> 12
            if kind == 0:
                continue
            target = page + (ent & 0xFFF)
            if rva <= target < rva + length:
                raise SystemExit(f"relocation at RVA {target:#x} covers the quality check")
        pos += size


def write_notes(orig, new, old_size, new_size):
    bytelog = ROOT / "BYTELOG.md"
    text = bytelog.read_text() if bytelog.exists() else ""
    block = "\n".join(
        [
            "<!-- vaudio -->",
            "",
            "# vaudio_celt.dll byte log",
            "",
            "32-bit `bin/vaudio_celt.dll`. The 64-bit DLL is not patched.",
            "",
            f"- Original sha256 `{orig}`",
            f"- Patched sha256 `{new}`",
            f"- Original size `{old_size}` patched size `{new_size}`",
            "- Authenticode directory cleared.",
            "",
            "- `0x1000181c` original `0f8d97000000` patched `0f8397000000`",
            "",
            "<!-- /vaudio -->",
        ]
    )
    start = text.find("<!-- vaudio -->")
    end = text.find("<!-- /vaudio -->")
    if start >= 0 and end > start:
        end += len("<!-- /vaudio -->")
        if end < len(text) and text[end] == "\n":
            end += 1
        text = text[:start] + text[end:]
    marker = "<!-- bounds -->"
    at = text.find(marker)
    if at >= 0:
        line_end = text.find("\n", at)
        if line_end < 0:
            text = text + "\n" + block + "\n"
        else:
            text = text[: line_end + 1] + block + "\n" + text[line_end + 1 :]
    else:
        text = text.rstrip() + "\n" + block + "\n"
    if marker in text and text.find("<!-- vaudio -->") < text.find(marker):
        raise SystemExit("vaudio byte log is not after the bounds marker")
    bytelog.write_text(text)

    sums = ROOT / "SHA256SUMS.txt"
    old = sums.read_text() if sums.exists() else ""
    kept = [line for line in old.splitlines() if "vaudio_celt.dll" not in line]
    sums.write_text(
        "\n".join(
            kept
            + [
                f"{orig}  original-bin/vaudio_celt.dll",
                f"{new}  bin/vaudio_celt.dll",
            ]
        )
        + "\n"
    )


def build():
    if not PRISTINE.is_file():
        raise SystemExit(f"missing pristine vaudio {PRISTINE}")
    original = PRISTINE.read_bytes()
    digest = hashlib.sha256(original).hexdigest()
    if digest != PRISTINE_SHA:
        raise SystemExit(f"pristine vaudio hash is {digest}")
    pe = parse_pe(original)
    if pe["image"] != IMAGE_BASE:
        raise SystemExit("unexpected image base")
    if pe["ndd"] < 5:
        raise SystemExit("no security directory")
    if pe_checksum(original, pe["checksum_off"]) != pe["checksum"]:
        raise SystemExit("checksum algorithm does not match the original DLL")

    cert_off, cert_size = struct.unpack_from("<II", original, pe["sec_dir"])
    if cert_off + cert_size != len(original):
        raise SystemExit("certificate is not a trailing overlay")
    last = pe["sec"] + (pe["nsec"] - 1) * 40
    rawsize, rawptr = struct.unpack_from("<II", original, last + 16)
    if cert_off < rawptr + rawsize:
        raise SystemExit("certificate overlaps a section")
    overlay = original[cert_off:]
    if len(overlay) < 8:
        raise SystemExit("certificate overlay is truncated")
    dw_len, revision, cert_type = struct.unpack_from("<IHH", overlay, 0)
    if dw_len != len(overlay) or revision != 0x0200 or cert_type != 0x0002:
        raise SystemExit("trailing bytes are not a WIN_CERTIFICATE")

    cmp_rva = CMP_VA - pe["image"]
    site_rva = SITE_VA - pe["image"]
    cmp_off = rva_to_off(original, pe, cmp_rva)
    site = rva_to_off(original, pe, site_rva)
    if cmp_off + 3 > cert_off or site + 6 > cert_off:
        raise SystemExit("quality check is inside the certificate overlay")
    if original[cmp_off : cmp_off + 3] != CMP_BYTES:
        raise SystemExit(f"bytes at {CMP_VA:#x} are {original[cmp_off:cmp_off + 3].hex()}")
    if original[site : site + 6] != SITE_BYTES:
        raise SystemExit(f"bytes at {SITE_VA:#x} are {original[site:site + 6].hex()}")
    assert_no_reloc(original, pe, site_rva, 6)

    body = bytearray(original[:cert_off])
    struct.pack_into("<II", body, pe["sec_dir"], 0, 0)
    body[site : site + 6] = PATCHED_BYTES

    struct.pack_into("<I", body, pe["checksum_off"], 0)
    new_sum = pe_checksum(body, pe["checksum_off"])
    struct.pack_into("<I", body, pe["checksum_off"], new_sum)
    if pe_checksum(body, pe["checksum_off"]) != new_sum:
        raise SystemExit("recomputed checksum does not stick")

    allowed = set(range(pe["checksum_off"], pe["checksum_off"] + 4))
    allowed.update(range(pe["sec_dir"], pe["sec_dir"] + 8))
    allowed.add(site + 1)
    for i, (old, new) in enumerate(zip(original[:cert_off], body)):
        if old != new and i not in allowed:
            raise SystemExit(f"unexpected byte changed at file offset {i:#x}")
    if body[site : site + 6] != PATCHED_BYTES or body[cmp_off : cmp_off + 3] != CMP_BYTES:
        raise SystemExit("quality check was not patched")
    if struct.unpack_from("<II", body, pe["sec_dir"]) != (0, 0):
        raise SystemExit("security directory was not cleared")

    if OUT.resolve() == LIVE.resolve():
        raise SystemExit("refusing to write the installed vaudio_celt.dll")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    before = hashlib.sha256(LIVE.read_bytes()).hexdigest() if LIVE.is_file() else ""
    OUT.write_bytes(body)
    if LIVE.is_file() and hashlib.sha256(LIVE.read_bytes()).hexdigest() != before:
        raise SystemExit("the installed vaudio_celt.dll changed")

    new_hash = hashlib.sha256(body).hexdigest()
    print(f"wrote {OUT}")
    print(f"original {digest}")
    print(f"patched  {new_hash}")
    write_notes(digest, new_hash, len(original), len(body))
    return new_hash


if __name__ == "__main__":
    build()
