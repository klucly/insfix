# InsFix

InsFix is an unofficial community patch for the **32-bit Windows version of Insurgency (2014)**. It restores server browsing when Steam limits repeated requests, brings live servers and player stats back to the main menu, and extends scoreboard mute to chat and radio. It also runs under Proton.

> [!WARNING]
> **Installing InsFix changes game DLLs. Use it at your own risk.**
>
> Playing online with a modified client can result in a ban.
>
> Before playing online, review [Valve’s VAC guidance](https://help.steampowered.com/en/faqs/view/571A-97DA-70E9-FF74), the [Steam Subscriber Agreement](https://store.steampowered.com/subscriber_agreement/), and your server’s rules.

InsFix is independent of Valve and New World Interactive.

## What changes

- **Play** shares up to 512 servers between Cooperative and Multiplayer. Switching playlists or changing filters works locally. The combined playlists are **All default coop** and **All of PvP**.
- **Home** shows active servers, Steam favorites, announcements, and update status. The profile uses Steam totals for kills and captured objectives.
- **Scoreboard mute** also hides a muted player’s chat and command subtitles and silences their spoken radio lines. Footsteps and weapon sounds remain audible.
- **Settings → Game → Hide Spam Servers** filters known addresses. The client caches the list locally and can refresh it from [RogueIPs](https://content.hl2dm.org/spamfilter/RogueIPs.txt).
- **Game fixes** include checks for caption length, entity indices, model headers, and voice codec settings, plus a file-read fallback during server joins.

## Before installing

InsFix is provided **as is, without warranty**. Modified files or a failed update can cause crashes, prevent startup or server connections, conflict with other mods, or cause data loss. The authors and contributors disclaim liability for resulting harm, including bans and loss of access, to the extent permitted by law. The [license](LICENSE) contains the full terms.

Use a licensed copy of Insurgency. The patch targets `insurgency.exe`. The 64-bit executable `insurgency_x64.exe` uses different DLLs. A game update can change compatibility. Check the original DLL hashes against the `original-` entries in [SHA256SUMS.txt](SHA256SUMS.txt) for the matching revision. If they differ, stop and check the game version before replacing anything.

## Install a full build

1. Close the game. In Steam, open **Insurgency → Properties → Installed Files → Browse**. The folder containing `insurgency.exe` is the game root.
2. Back up the files below **outside the game folder**. Record which paths were absent. Save any existing `insurgency/bin/client.dll.old` and your `insurgency/cfg/` settings too.
3. Use a trusted full build for your game version. Copy the files below into the game root, keeping the directory structure. The source checkout omits the DLLs. The in-game update ZIP only updates an existing installation.
4. Launch the 32-bit game. Check for the InsFix version on the main menu. If the settings row is missing after a new custom folder was created, restart once.

| Paths relative to the game root | Files and purpose |
| --- | --- |
| `insurgency/bin/client.dll` and `insurgency/html/news_home.html` | Client and Home page |
| `bin/engine.dll`, `bin/datacache.dll`, `bin/vaudio_celt.dll` | Engine, model and audio fixes |
| `insurgency/scripts/playlists/nwi/` | `all_default_coop.playlist` and `all_pvp.playlist` |
| `insurgency/custom/menu_stats/resource/ui/gameui/lobby.res` | Profile layout |
| `insurgency/custom/insfix/resource/ui/gameui/` | `basemodpanel.res`, `gamesettings.res` and `options.res`. The client also repairs these at startup. |

## Updates and server lists

At startup the client checks for signed updates and announcements. It tries local network discovery first, then GitHub. Choose **Update** to download a newer client and Home page. A previously requested update can finish on the next launch. Update the other DLLs, playlists and profile layout separately when a release changes them.

Play can show the last saved list when Steam returns no servers. The first successful request creates `insurgency/cfg/serverbrowser_cache.txt`. A refresh within 30 seconds of a full request can ping known servers instead. If the list is empty, check your filters and try again later. Home has a separate list and can show favorites that the current Play filters exclude.

## Roll back or uninstall

1. Close the game. Move any pending `client.dll.new`, `news_home.html.new` and InsFix `.res.new` files out of the affected folders so a pending update cannot replace your restored files.
2. Restore the backed-up files, putting `client.dll` back last. Remove only the InsFix files that were absent before installation. Keep unrelated mods and settings intact.
3. To return to the stock game without a backup, use [Steam’s file verification](https://help.steampowered.com/en/faqs/view/0C48-FCBD-DA71-93EB). Check for leftover custom resources and playlists separately. Restoring files cannot reverse an account or server ban.

## Build and test

The build uses Python 3 with `cryptography`, GNU binutils, GCC multilib and Rust with the `i586-unknown-linux-gnu` target. The tested Rust version is 1.92.0. Players using a built package need none of these tools.

Supply original DLLs under `pristine/` in game layout and a directory containing the game’s models or VPKs. The client builder also needs the two public enrollment records read by [`load_fido_keys`](update/common.py). Those records are excluded from Git. A fresh clone can run the [offline browser tests](patch/replay/README.md) without them.

```sh
rustup target add i586-unknown-linux-gnu
python3 -B -m unittest discover -s patch
python3 -B patch/build_all.py --models /path/to/insurgency2/insurgency --out ./insfix-build
```

Choose a new output directory. The build leaves the installed game alone. See the [Rust runtime guide](patch/rust/README.md), [native hooks and state layout](patch/cave32/README.md), [client byte log](BYTELOG.md), and [release and recovery guide](update/RELEASES.md).

## License and forks

InsFix’s original code and documentation are available under the [BSD 3-Clause License](LICENSE). You can copy, modify, sell and redistribute them. You may choose different terms for your own additions.

- **Source distributions** must retain the copyright notice, conditions and disclaimer. Keep `LICENSE` in your fork.
- **Binary distributions** must reproduce the same text in accompanying documentation or materials. Include `LICENSE` with full packages. InsFix’s two-file update ZIP carries it in the archive comment. If you distribute extracted files, include the license again.
- **Promotion** of a fork using the copyright holder’s or contributors’ names requires their prior written permission.

The license covers only rights the InsFix authors can grant. It gives no permission to redistribute Insurgency or Valve binaries, assets, or other third-party material. Check [Section 2.G of the Steam Subscriber Agreement](https://store.steampowered.com/subscriber_agreement/#2), game-specific terms, and any permissions you have before distributing modified game files. The bundled [TweetNaCl source](patch/vendor/tweetnacl.c) carries its own public-domain notice.
