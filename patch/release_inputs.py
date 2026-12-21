"""Identify the local sources used for an isolated release build."""
import hashlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLIENT = "insurgency/bin/client.dll"
HOME = "insurgency/html/news_home.html"
GENERATED = ("upd_embed.h", "upd_label.inc", "res_embed.h")
RESOURCES = tuple("insurgency/custom/insfix/resource/ui/gameui/" + name + ".res"
                  for name in ("basemodpanel", "options", "gamesettings"))
BUILD_ASSETS = ("LICENSE", "THIRD_PARTY_NOTICES.txt", HOME, *RESOURCES)
OUTER = ("bin/engine.dll", "bin/datacache.dll", "bin/vaudio_celt.dll")
ASSET_DIRS = ("custom", "html", "scripts", "resource", "materials", "models", "sound")
ASSET_TYPES = {"res", "playlist", "html", "css", "js", "json", "txt", "png", "jpg",
               "jpeg", "svg", "webp", "gif", "woff", "woff2", "ttf", "vtf", "vmt",
               "wav", "mp3", "mdl", "vvd", "vtx", "phy"}


def validate_names(names):
    if not 1 <= len(names) <= 4096 or len(names) != len(set(names)) or CLIENT not in names:
        raise SystemExit("invalid release inventory or missing client")
    paths = set(names)
    for name in names:
        parts = name.split("/")
        if len(name) > 200 or any(not re.fullmatch(r"[a-z0-9_-][a-z0-9_.-]*", part)
                                  or part.endswith(".") or re.fullmatch(
                                      r"con|prn|aux|nul|com[0-9]|lpt[0-9]", part.split(".")[0])
                                  for part in parts):
            raise SystemExit(f"unsafe game path: {name}")
        if name.endswith(".dll"):
            if "/".join(parts[:-1]) not in ("bin", "insurgency/bin"):
                raise SystemExit(f"invalid patch target: {name}")
        elif (len(parts) < 3 or parts[0] != "insurgency" or parts[1] not in ASSET_DIRS
              or Path(name).suffix[1:] not in ASSET_TYPES):
            raise SystemExit(f"unsupported game asset: {name}")
        if any("/".join(parts[:i]) in paths for i in range(1, len(parts))):
            raise SystemExit(f"file also used as a directory: {name}")


FILES = tuple((ROOT / "update/files.txt").read_text().splitlines())
validate_names(FILES)
DLLS = tuple(n for n in FILES if n.endswith(".dll"))
LOOSE = tuple(n for n in FILES if n not in DLLS)
if not set(DLLS) <= {CLIENT, *OUTER}:
    raise SystemExit("add a verified builder for the new DLL before packaging")
MANUAL = tuple(n for n in LOOSE if n not in BUILD_ASSETS)


def fingerprint(root=ROOT):
    """Bind local build inputs independently of Git or any generated headers."""
    files = [root / name for name in (*BUILD_ASSETS, *MANUAL, "update/files.txt", "update/VERSION",
                                       "patch/upd_embed.h", "update/common.py", "update/embed.py")]
    for path in (root / "patch").rglob("*"):
        if (path.suffix in {".s", ".inc", ".ld", ".rs", ".c", ".h", ".py"}
                and path.name not in GENERATED and path.is_file()):
            files.append(path)
    digest = hashlib.sha256()
    for path in sorted(files):
        digest.update(path.relative_to(root).as_posix().encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()
