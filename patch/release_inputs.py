"""Identify the local sources used for an isolated release build."""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLIENT = "insurgency/bin/client.dll"
HOME = "insurgency/html/news_home.html"
GENERATED = ("upd_embed.h", "upd_label.inc", "res_embed.h")
RESOURCES = tuple("insurgency/custom/insfix/resource/ui/gameui/" + name + ".res"
                  for name in ("basemodpanel", "options", "gamesettings"))
BUILD_ASSETS = ("LICENSE", HOME, *RESOURCES)
MANUAL = ("insurgency/custom/menu_stats/resource/ui/gameui/lobby.res",
          "insurgency/scripts/playlists/nwi/all_default_coop.playlist",
          "insurgency/scripts/playlists/nwi/all_pvp.playlist")


def fingerprint(root=ROOT):
    """Bind local build inputs independently of Git or any generated headers."""
    files = [root / name for name in (*BUILD_ASSETS, "update/VERSION",
                                       "update/common.py", "update/embed.py")]
    for path in (root / "patch").rglob("*"):
        if (path.suffix in {".s", ".inc", ".ld", ".rs", ".c", ".h", ".py"}
                and path.name not in GENERATED and path.is_file()):
            files.append(path)
    digest = hashlib.sha256()
    for path in sorted(files):
        digest.update(path.relative_to(root).as_posix().encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()
