"""Common PE32 input checks and file-backed section mapping for the four builders."""
import hashlib
import struct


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
    if len(data) < 64 or data[:2] != b"MZ":
        raise SystemExit("not a PE file")
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if data[e_lfanew : e_lfanew + 4] != b"PE\0\0":
        raise SystemExit("missing PE signature")
    coff = e_lfanew + 4
    if coff + 20 > len(data):
        raise SystemExit("truncated COFF header")
    machine, nsec, _, _, _, optsz, _ = struct.unpack_from("<HHIIIHH", data, coff)
    opt = coff + 20
    if optsz < 96 or opt + optsz + 40 * nsec > len(data):
        raise SystemExit("invalid optional header or section table")
    magic = struct.unpack_from("<H", data, opt)[0]
    if magic != 0x10B or machine != 0x14C:
        raise SystemExit("expected a 32-bit PE")
    image = struct.unpack_from("<I", data, opt + 28)[0]
    sect_align = struct.unpack_from("<I", data, opt + 32)[0]
    file_align = struct.unpack_from("<I", data, opt + 36)[0]
    size_image = struct.unpack_from("<I", data, opt + 56)[0]
    size_headers = struct.unpack_from("<I", data, opt + 60)[0]
    checksum = struct.unpack_from("<I", data, opt + 64)[0]
    dllch = struct.unpack_from("<H", data, opt + 70)[0]
    ndd = struct.unpack_from("<I", data, opt + 92)[0]
    if ndd > (optsz - 96) // 8:
        raise SystemExit("truncated data directories")
    sections = []
    sec = opt + optsz
    for i in range(nsec):
        o = sec + i * 40
        name = data[o : o + 8].split(b"\0", 1)[0].decode("ascii", "replace")
        vsize, va, rawsize, rawptr = struct.unpack_from("<IIII", data, o + 8)
        if rawsize and rawptr + rawsize > len(data):
            raise SystemExit(f"section {name} extends past the file")
        chars = struct.unpack_from("<I", data, o + 36)[0]
        sections.append(
            {
                "name": name,
                "vsize": vsize,
                "va": va,
                "rawsize": rawsize,
                "rawptr": rawptr,
                "chars": chars,
                "off": o,
            }
        )
    return {
        "e_lfanew": e_lfanew,
        "coff": coff,
        "opt": opt,
        "optsz": optsz,
        "nsec": nsec,
        "image": image,
        "sect_align": sect_align,
        "file_align": file_align,
        "size_image": size_image,
        "size_headers": size_headers,
        "checksum": checksum,
        "checksum_off": opt + 64,
        "dllch": dllch,
        "ndd": ndd,
        "sec": sec,
        "sec_dir": opt + 96 + 4 * 8,
        "reloc_dir": opt + 96 + 5 * 8,
        "sections": sections,
    }


def rva_to_off(pe, rva):
    for s in pe["sections"]:
        if s["va"] <= rva < s["va"] + s["rawsize"]:
            return s["rawptr"] + (rva - s["va"])
    raise SystemExit(f"RVA {rva:#x} is not in a file-backed section")


def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)


def read_pristine(path, expected, image_base):
    if not path.is_file():
        raise SystemExit(f"missing pristine DLL: {path}")
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    if digest != expected:
        raise SystemExit(f"unexpected pristine {path.name} hash: {digest}")
    pe = parse_pe(data)
    if pe["image"] != image_base:
        raise SystemExit("unexpected image base")
    if pe_checksum(data, pe["checksum_off"]) != pe["checksum"]:
        raise SystemExit("checksum algorithm does not match the original DLL")
    return data, pe, digest
