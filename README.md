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

## Install InsFix

1. Close the game. In Steam, open **Insurgency → Properties → Installed Files → Browse**. The folder containing `insurgency.exe` is the game root.
2. Back up any mods and `insurgency/cfg/` outside the game folder. Start with the supported original DLLs. If you used a manual build or version 43 or earlier, restore the pre-InsFix files first. Move any old `client.dll.new` and `client.dll.old` files aside. Use [Steam’s file verification](https://help.steampowered.com/en/faqs/view/0C48-FCBD-DA71-93EB) if needed, then check custom files separately.
3. Get `InsFix.exe` from the [official release](https://github.com/klucly/insfix/releases/latest) and place it beside `insurgency.exe`. Run it and confirm the download. On Linux, run the Windows helper through Wine or Proton with access to the game folder.
4. Wait for the installer to close, then launch the **32-bit** game through Steam. Leave `InsFix.exe` and the `.insfix` folder in place for updates and recovery.

The package contains patches for four DLLs and seven menu and playlist files. Each signed release lists its own files. InsFix rebuilds the DLLs locally using your originals. It checks the signed release and the original and resulting DLL hashes. If the game version is unsupported, stop and check compatibility. The installer saves the following files and records which ones were absent.

| Paths relative to the game root | Files and purpose |
| --- | --- |
| `insurgency/bin/client.dll` and `insurgency/html/news_home.html` | Client and Home page |
| `bin/engine.dll`, `bin/datacache.dll`, `bin/vaudio_celt.dll` | Engine, model and audio fixes |
| `insurgency/scripts/playlists/nwi/` | `all_default_coop.playlist` and `all_pvp.playlist` |
| `insurgency/custom/menu_stats/resource/ui/gameui/lobby.res` | Profile layout |
| `insurgency/custom/insfix/resource/ui/gameui/` | `basemodpanel.res`, `gamesettings.res` and `options.res`. The client also repairs these at startup. |

## Updates and server lists

Open **Home → Announcements** for signed project news. Posts can arrive independently of a game update. The game refreshes them at startup and during update checks. If a download or signature check fails, Home keeps the last verified posts.

At startup InsFix checks for signed updates and announcements, trying the local network first and GitHub second. Choose **Update**. When the button says **Exit game to update**, quit normally. Leave Steam open and stay online until the update finishes. Large packages download after the game closes. The helper verifies the package, updates itself when needed and installs the game files. Successful updates finish silently. The next launch shows the new version. If the update fails, the helper displays an error. **Check InsFix.exe** means the helper could not start. Check its name and location, then retry.

**Moving from dev builds 44–46** requires replacing `InsFix.exe` once with the new helper from the official release. Close the game, keep `.insfix` in place, and run the new helper to update. The old helper cannot read the new inventory. From build 47 onward the helper can install its signed successor.

You can skip compatible releases. When a release retires an asset, InsFix restores your original or removes the copy it added. If you edited a retired file, back up your changes before repairing and retrying. Running `InsFix.exe` directly checks GitHub.

From build 47, some upgrades may install an intermediate release first. Leave the game closed and stay online while InsFix completes the remaining steps. If a later step fails, the last successful build stays installed. Check for updates again to continue. Rollback restores one step.

Play can show the last saved list when Steam returns no servers. The first successful request creates `insurgency/cfg/serverbrowser_cache.txt`. A refresh within 30 seconds of a full request can ping known servers instead. If the list is empty, check your filters and try again later. Home has a separate list and can show favorites that the current Play filters exclude.

## Verify, repair or remove InsFix

Close the game and run these commands from the game folder in PowerShell. They work offline.

| Command | Result |
| --- | --- |
| `.\InsFix.exe verify` | Check the files listed by the saved signed release. |
| `.\InsFix.exe repair` | Rebuild the installed release from the saved originals. This replaces edits to managed menu files and other assets. |
| `.\InsFix.exe rollback` | Restore the files from immediately before the last installation, repair or removal. Only one previous state is kept. The upgraded helper stays in place. |
| `.\InsFix.exe uninstall` | Restore the original files and remove managed files that were absent before installation. |

If a managed DLL matches neither the saved original nor the installed patch, `verify` identifies it and both `repair` and `uninstall` stop before changing game files. Back up the DLL and check whether Steam or another mod changed it. If Steam updated the game, confirm compatibility before proceeding. Both commands can restore a missing DLL.

An interrupted installation is recovered the next time you run InsFix. Run `verify` before playing. Keep `.insfix` until you have verified the restoration and no longer need rollback. After uninstalling you can remove that folder and `InsFix.exe`. If the backup is lost, use Steam verification and restore any custom files from your own backup. Restoring files cannot reverse a ban.

## Build from a fresh clone

Build on Linux with the [source tree](patch/) and your own supported game files. Ordinary builds use the public verification keys and credential IDs already in [upd_embed.h](patch/upd_embed.h). They need no enrollment directories or hardware keys. Only official release preparation and signing require the maintainer's enrollment records.

The build uses Python 3 with `cryptography`, GNU binutils, GCC multilib and Rust with the `i586-unknown-linux-gnu` target. The tested Rust version is 1.92.0. Building the [standalone updater](updater/) also requires Cargo, the `i686-pc-windows-gnu` target and a 32-bit MinGW-w64 toolchain. Players using a built package need none of these tools.

Copy the original files into `pristine/` using the paths below, or pass `--pristine DIR` to the build driver. Check the four original hashes in [SHA256SUMS.txt](SHA256SUMS.txt). The model directory is the inner `insurgency/` folder containing the stock VPKs.

    pristine/bin/engine.dll
    pristine/bin/datacache.dll
    pristine/bin/vaudio_celt.dll
    pristine/insurgency/bin/client.dll

```sh
rustup target add i586-unknown-linux-gnu i686-pc-windows-gnu
(cd updater && cargo test --locked && cargo build --release --locked --target i686-pc-windows-gnu)
python3 -B -m unittest discover -s patch
python3 -B patch/build_all.py --models /path/to/insurgency2/insurgency --out ./insfix-build
```

Use a new output directory. The build leaves the installed game alone. Compare the four DLL hashes in the output ledger with the checked-in ledger for this revision. For just the client and menu files, replace `--models DIR` with `--client-only`. Keep full build outputs private.

The [offline tests](update/RELEASES.md#offline-checks) use disposable signers. They work without enrollment files. See the [Rust runtime guide](patch/rust/README.md), [native hooks and state layout](patch/cave32/README.md), [client byte log](BYTELOG.md), and [release and recovery guide](update/RELEASES.md).

## License and forks

InsFix’s original code and documentation are available under the [BSD 3-Clause License](LICENSE). You can copy, modify and redistribute that original work under the license terms. Game content and third-party dependencies have separate terms.

- **Source distributions** must retain the copyright notice, conditions and disclaimer. Keep `LICENSE` in your fork.
- **Binary distributions** must reproduce the same text in accompanying documentation or materials. The update ZIP includes `LICENSE` as a file and in its comment. Include the license and [third-party notices](THIRD_PARTY_NOTICES.txt) when distributing extracted binaries. Run `InsFix.exe --licenses` to display both documents.
- **Promotion** of a fork using the copyright holder’s or contributors’ names requires their prior written permission.

The [distribution review](DISTRIBUTION.md) identifies game-derived layouts and open permission questions. The mod distribution incorporates [New World Interactive’s supplemental agreement](https://store.steampowered.com/eula/447820_eula_0) by reference for the included game content. Its noncommercial mod grant excludes game software code. Check the [Steam Subscriber Agreement](https://store.steampowered.com/subscriber_agreement/) and any additional permissions before distributing game-related material.
