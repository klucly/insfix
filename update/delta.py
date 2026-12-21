"""IFD1 stores only differing bytes at their final offsets, relative to stock."""
from hashlib import sha256
import struct

HEADER = struct.Struct("<4sII32s32s")
RUN = struct.Struct("<II")


def encode(stock, target):
    if not stock or not target or max(len(stock), len(target)) > 32 << 20:
        raise SystemExit("invalid DLL size")
    result = bytearray(HEADER.pack(b"IFD1", len(stock), len(target),
                                   sha256(stock).digest(), sha256(target).digest()))
    source = stock[:len(target)].ljust(len(target), b"\0")
    start = None
    for block in range(0, len(target), 4096):
        end = block + 4096
        if start is None and target[block:end] == source[block:end]:
            continue
        for i in range(block, min(end, len(target))):
            if target[i] != source[i]:
                if start is None:
                    start = i
            elif start is not None:
                result.extend(RUN.pack(start, i - start))
                result.extend(target[start:i])
                start = None
    if start is not None:
        result.extend(RUN.pack(start, len(target) - start))
        result.extend(target[start:])
    if len(result) * 4 >= len(stock):
        raise SystemExit("refusing to distribute a large replacement as a delta")
    return bytes(result)
