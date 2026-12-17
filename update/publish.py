#!/usr/bin/env python3
"""Write a signed manifest for one update source.

    python3 update/publish.py dev        dev server
    python3 update/publish.py github     files for a GitHub release
    python3 update/publish.py dev --unsigned
        Write the zip and manifest.json and do not sign. The client
        installs only after manifest.json.insig is written separately.

update/pipeline.py builds the client and then calls this. The zip ships
insurgency/html/news_home.html unchanged. The menu resources are not
members: a client that does not know those names rejects the whole zip.
The new client writes them on startup. Announcement text is not written here.

TEMPORARY TEST KEY. The signature uses update/keys/patch.key.
"""

import hashlib
import re
import struct
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common


REQUIRED = [b"bin/client.dll", b"html/news_home.html"]
OPTIONAL = [
    b"custom/insfix/resource/ui/gameui/basemodpanel.res",
    b"custom/insfix/resource/ui/gameui/options.res",
    b"custom/insfix/resource/ui/gameui/gamesettings.res",
]


def _check_stored(blob):
    off = 0
    names = []
    while off + 4 <= len(blob):
        sig = struct.unpack_from("<I", blob, off)[0]
        if sig in (0x02014B50, 0x06054B50):
            break
        if sig != 0x04034B50:
            raise SystemExit(f"zip signature {sig:#x} at {off}")
        flag, method = struct.unpack_from("<HH", blob, off + 6)
        comp, un = struct.unpack_from("<II", blob, off + 18)
        nl, el = struct.unpack_from("<HH", blob, off + 26)
        if flag & ~0x800 or method != 0 or comp != un:
            raise SystemExit("zip is not a stored archive the client will accept")
        name = blob[off + 30 : off + 30 + nl]
        names.append(name)
        off += 30 + nl + el + comp
    if names[: len(REQUIRED)] != REQUIRED:
        raise SystemExit(f"zip names are {names!r}")
    extra = names[len(REQUIRED) :]
    if len(extra) != len(set(extra)) or any(name not in OPTIONAL for name in extra):
        raise SystemExit(f"zip names are {names!r}")


def _require_this_build(version, label, dll):
    header = (common.ROOT / "patch" / "upd_embed.h").read_text()
    inc = (common.ROOT / "patch" / "upd_label.inc").read_text()
    ver = re.search(r"(?m)^#define UPD_VERSION (\d+)\s*$", header)
    lab = re.search(r'(?m)^#define UPD_LABEL "([^"]*)"\s*$', header)
    if not ver or int(ver.group(1)) != version or not lab or lab.group(1) != label:
        raise SystemExit(
            "patch/upd_embed.h does not match update/VERSION. Rebuild before publishing."
        )
    if '.asciz " insfix %s"' % label not in inc:
        raise SystemExit(
            "patch/upd_label.inc does not match update/VERSION. Rebuild before publishing."
        )
    if (" insfix " + label).encode() not in dll.read_bytes():
        raise SystemExit(
            "client.dll does not contain this version. "
            "Rebuild it after changing update/VERSION, then publish."
        )


def target_dest(target):
    if target == "dev":
        return common.UPDATE / "dev", common.DEV_BASE
    if target == "github":
        return common.UPDATE / "github", common.GITHUB_RELEASE_BASE
    raise SystemExit("usage: python3 update/publish.py dev|github")


def publish_target(target, sign=True):
    version, label = common.read_version()
    if sign:
        common.load_key()
    dll = common.ROOT / "insurgency" / "bin" / "client.dll"
    html = common.ROOT / "insurgency" / "html" / "news_home.html"
    if not dll.exists() or not html.exists():
        raise SystemExit("build the client and the page before publishing")
    _require_this_build(version, label, dll)
    out_dir, base = target_dest(target)
    out_dir.mkdir(parents=True, exist_ok=True)
    zip_name = f"{version}.zip"
    zip_url = f"{base}/{zip_name}"
    if len(zip_url) >= 180:
        raise SystemExit("zip URL does not fit in the client manifest")
    zip_path = out_dir / zip_name
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_STORED) as zf:
        zf.write(dll, "bin/client.dll")
        zf.write(html, "html/news_home.html")
    blob = zip_path.read_bytes()
    _check_stored(blob)
    digest = hashlib.sha256(blob).hexdigest()
    manifest = common.canonical_manifest(version, label, len(blob), digest, zip_url)
    (out_dir / "manifest.json").write_bytes(manifest)
    sig_path = out_dir / "manifest.json.minisig"
    if sign:
        sig = common.sign_bytes(manifest, legacy=True, trusted=f"version:{version}")
        sig_path.write_bytes(sig)
    elif sig_path.exists():
        sig_path.unlink()
    print(f"published version {version} ({label}) to {target}")
    print(f"zip {zip_path} {len(blob)} bytes")
    print(base + "/manifest.json")
    return {
        "version": version,
        "label": label,
        "out_dir": out_dir,
        "zip_name": zip_name,
        "zip_path": zip_path,
    }


def main():
    args = sys.argv[1:]
    sign = True
    if "--unsigned" in args:
        sign = False
        args.remove("--unsigned")
    if len(args) != 1:
        raise SystemExit("usage: python3 update/publish.py dev|github [--unsigned]")
    publish_target(args[0], sign=sign)


if __name__ == "__main__":
    main()
