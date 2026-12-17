#!/usr/bin/env python3
"""Sign update/dev/manifest.json with one enrolled Security Key.

Plug in key A or key B. Run this in your own terminal. A star is printed
for each PIN character. The PIN is not a command argument.

    fido2-token -L
    python3 update/sign_manifest.py /dev/hidrawN

Writes update/dev/manifest.json.insig beside the manifest. Does not
change the manifest. Sign again only after those bytes change.
"""

import base64
import hashlib
import os
import subprocess
import sys
import tempfile
import termios
from pathlib import Path

import common

MANIFEST = common.UPDATE / "dev" / "manifest.json"
OUT = common.UPDATE / "dev" / "manifest.json.insig"
# Group order L. A signature whose S is not below L is rejected by the client.
_ORDER = bytes([
    0xED, 0xD3, 0xF5, 0x5C, 0x1A, 0x63, 0x12, 0x58,
    0xD6, 0x9C, 0xF7, 0xA2, 0xDE, 0xF9, 0xDE, 0x14,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10,
])


def _b64decode(text):
    raw = "".join(text.split())
    pad = (-len(raw)) % 4
    try:
        return base64.b64decode(raw + ("=" * pad), validate=True)
    except Exception:
        return base64.urlsafe_b64decode(raw + ("=" * pad))


def _cbor_bstr(blob):
    """libfido2 prints authenticatorData as a definite CBOR byte string."""
    if len(blob) == common.AUTH_LEN:
        return blob
    if not blob or (blob[0] >> 5) != 2:
        raise SystemExit("authenticator data is not a 37-byte CBOR byte string")
    extra = blob[0] & 0x1F
    if extra < 24:
        start, length = 1, extra
    elif extra == 24:
        if len(blob) < 2:
            raise SystemExit("authenticator data CBOR is truncated")
        start, length = 2, blob[1]
    elif extra == 25:
        if len(blob) < 3:
            raise SystemExit("authenticator data CBOR is truncated")
        start, length = 3, int.from_bytes(blob[1:3], "big")
    else:
        raise SystemExit("authenticator data CBOR length is unexpected")
    raw = blob[start:start + length]
    if len(raw) != length or start + length != len(blob):
        raise SystemExit("authenticator data CBOR has trailing bytes")
    return raw


def _scalar_below_order(scalar):
    if len(scalar) != 32:
        return False
    for got, limit in zip(reversed(scalar), reversed(_ORDER)):
        if got < limit:
            return True
        if got > limit:
            return False
    return False


def _enrolled():
    found = []
    for name, cred in zip(("fido-a", "fido-b"), common.load_fido_keys()):
        folder = common.KEYS / name
        user = (folder / "user-id").read_bytes()
        label = (folder / "user-name").read_text().strip()
        if not user or not label:
            raise SystemExit(f"{name} is missing its user id")
        found.append({"user": user, "cred": cred[1], "label": label})
    return found


def _read_pin(fd):
    """Read one PIN from a terminal. Stars are shown. The PIN is not."""
    prompt = b"FIDO PIN (each key prints *; backspace works) then Enter: "
    old = termios.tcgetattr(fd)
    new = termios.tcgetattr(fd)
    new[3] = new[3] & ~(termios.ICANON | termios.ECHO | termios.ECHONL)
    new[3] = new[3] | termios.ISIG
    new[6][termios.VMIN] = 1
    new[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, new)
    pin = bytearray()
    try:
        os.write(fd, prompt)
        while True:
            ch = os.read(fd, 1)
            if not ch or ch in (b"\n", b"\r"):
                break
            if ch == b"\x03":
                raise KeyboardInterrupt
            if ch in (b"\x7f", b"\x08"):
                if pin:
                    pin[-1] = 0
                    del pin[-1]
                    os.write(fd, b"\b \b")
                continue
            if ch == b"\x15":
                while pin:
                    pin[-1] = 0
                    del pin[-1]
                    os.write(fd, b"\b \b")
                continue
            if ch[0] < 0x20 or len(pin) >= 63:
                continue
            pin.append(ch[0])
            os.write(fd, b"*")
    finally:
        termios.tcsetattr(fd, termios.TCSANOW, old)
    os.write(fd, b"\n")
    return pin


def _prompt_pin():
    try:
        fd = os.open("/dev/tty", os.O_RDWR | os.O_NOCTTY)
    except OSError:
        raise SystemExit("run this in a terminal so the PIN prompt has a keyboard")
    try:
        os.write(
            fd,
            b"Type the FIDO PIN and press Enter. Stars appear; the PIN does not.\n"
            b"After Enter the key blinks red once, then green.\n"
            b"Hold a fingertip on the gold Y for about a second once the green blink has started.\n",
        )
        pin = _read_pin(fd)
    finally:
        os.close(fd)
    if len(pin) < 4:
        pin[:] = b"\0" * len(pin)
        raise SystemExit("That PIN was not sent to the key. It needs 4 to 63 bytes.")
    return pin


def _device(arg):
    path = Path(arg)
    if not arg.startswith("/dev/hidraw") or not path.exists():
        raise SystemExit(f"{arg} is not a hidraw device. Run: fido2-token -L")
    return arg


def _assertion_lines(text):
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    if len(lines) != 5:
        raise SystemExit(
            f"expected one assertion (5 lines), got {len(lines)}. "
            "Plug in one enrolled key and run this once."
        )
    return lines


def main():
    if len(sys.argv) != 2:
        sys.stderr.write("usage: python3 update/sign_manifest.py /dev/hidrawN\n")
        subprocess.run(["fido2-token", "-L"])
        raise SystemExit(1)
    device = _device(sys.argv[1])
    if not MANIFEST.is_file():
        raise SystemExit(f"{MANIFEST} is missing")
    message = MANIFEST.read_bytes()
    if not message.endswith(b"\n"):
        raise SystemExit("manifest has no trailing newline; refuse to sign a partial file")
    client_hash = hashlib.sha256(common.client_data_json(message)).digest()
    enrolled = _enrolled()
    with tempfile.TemporaryDirectory(prefix="insfix-assert-") as tmp:
        folder = Path(tmp)
        params = folder / "assert-param"
        result = folder / "assert-out"
        params.write_text(
            base64.b64encode(client_hash).decode("ascii") + "\n" + common.RP_ID + "\n"
        )
        # fido2-assert reads a PIN from /dev/tty whenever the process has a
        # controlling terminal, and that prompt accepts no visible input here.
        # A new session has no terminal, so the tool reads one line from stdin.
        pin = _prompt_pin()
        try:
            proc = subprocess.run(
                [
                    "setsid", "-w", "fido2-assert", "-G", "-r", "-p", "-t", "pin=true",
                    "-i", str(params), "-o", str(result), device,
                ],
                input=bytes(pin) + b"\n",
                stderr=subprocess.PIPE,
            )
        finally:
            pin[:] = b"\0" * len(pin)
        if proc.stderr:
            err = proc.stderr.replace(b"Enter PIN for " + device.encode() + b": ", b"")
            if err.strip():
                sys.stderr.buffer.write(err)
                if not err.endswith(b"\n"):
                    sys.stderr.buffer.write(b"\n")
        if proc.returncode != 0 or not result.is_file():
            raise SystemExit("the key did not produce an assertion. manifest.json.insig was not written")
        lines = _assertion_lines(result.read_text())
    got_hash = _b64decode(lines[0])
    if got_hash != client_hash or lines[1] != common.RP_ID:
        raise SystemExit("the assertion is not for this manifest and relying party")
    auth = _cbor_bstr(_b64decode(lines[2]))
    sig = _b64decode(lines[3])
    user = _b64decode(lines[4])
    if len(auth) != common.AUTH_LEN or len(sig) != 64:
        raise SystemExit("authenticator data or signature has the wrong length")
    flags = auth[32]
    if (flags & 0x05) != 0x05 or (flags & 0xE2) != 0:
        raise SystemExit(
            f"authenticator flags are 0x{flags:02x}. "
            "The client requires user presence and PIN verification, with no extension bit."
        )
    rp_hash = hashlib.sha256(common.RP_ID.encode("ascii")).digest()
    if auth[:32] != rp_hash:
        raise SystemExit("authenticator data is not for update.insfix.dev")
    if not _scalar_below_order(sig[32:]):
        raise SystemExit("the signature scalar is not below the group order")
    match = next((item for item in enrolled if item["user"] == user), None)
    if match is None:
        raise SystemExit("this credential is not an enrolled update key")
    blob = common.pack_assertion(match["cred"], auth, sig)
    if len(blob) != 153:
        raise SystemExit("packed assertion is not 153 bytes")
    tmp_out = OUT.with_suffix(".insig.new")
    tmp_out.write_bytes(blob)
    tmp_out.replace(OUT)
    print(f"wrote {OUT} with {match['label']}")
    print("Leave the manifest bytes as they are. Start the game after this file is in place.")


if __name__ == "__main__":
    main()
