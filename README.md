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

## Optional experimental builds

Build 48 and earlier do not have this feature. On a track-aware build, open **Settings → Game → InsFix → Update track**. **Release** is the default. Choose **Prerelease** for experimental builds. Home checks again after a change. Click **Update** to queue an eligible build, then exit the game. A newer stable fix takes priority over an older experimental build.

The installer and game share this setting for each installation. To use the installer directly, close the game and run the following commands in PowerShell beside `insurgency.exe`.

| Command | Effect |
| --- | --- |
| `.\InsFix.exe track` | Show your selection and the installed build. |
| `.\InsFix.exe track prerelease` | Opt this installation into experimental builds. |
| `.\InsFix.exe update` | Install the newest eligible signed build, including newer stable fixes. |
| `.\InsFix.exe track release` | Return to stable updates. This is the default. |
| `.\InsFix.exe recover` | Check only the stable feed once, without changing your selection. |

Changing track in the game cancels the queued update. Your installed version stays in place. If you switch to Release while ahead of stable, Home shows **Awaiting release** until a higher release arrives. You can also use rollback if the previous snapshot is suitable. Keep the updated helper in place. Older installers cannot read prerelease receipts.

A signed LAN offer still takes priority in the game. The standalone installer checks GitHub directly. If the experimental feed is unavailable, both can still offer a newer verified stable build. **No prereleases available** means the optional feed has no manifest for your build generation. **Retry prerelease** means the check failed. In either case Home shows your installed version unless a newer stable update is available.

## Verify, repair or remove InsFix

Close the game and run these commands from the game folder in PowerShell. They work offline.

| Command | Result |
| --- | --- |
| `.\InsFix.exe verify` | Check the files listed by the saved signed release. |
| `.\InsFix.exe repair` | Rebuild the installed release from the saved originals. This replaces edits to managed menu files and other assets. |
| `.\InsFix.exe rollback` | Restore the files from immediately before the last installation, repair or removal. Only one previous state is kept. The upgraded helper stays in place. |
| `.\InsFix.exe uninstall` | Restore the original files and remove managed files that were absent before installation. |

If a managed DLL matches neither the saved original nor the installed patch, `verify` identifies it and both `repair` and `uninstall` stop before changing game files. Back up the DLL and check whether Steam or another mod changed it. If Steam updated the game, confirm compatibility before proceeding. Both commands can restore a missing DLL.

### If InsFix.exe fails to start

When you click **Update**, a track-aware client can restore a missing or invalid helper from the signed copy saved with the running game build. It retries the launch after repair. If **Check InsFix.exe** remains, close the game and keep `.insfix` intact.

If available, download `InsFixRecovery.exe` from the [official stable release](https://github.com/klucly/insfix/releases/latest), place it beside `insurgency.exe` and run `.\InsFixRecovery.exe --restore` in PowerShell. Add `--replace` only to overwrite a broken existing helper. This offline tool restores the installed build’s helper, which can be older after a rollback. It leaves game files and backups alone.

If that saved helper has a bug, get a fresh compatible `InsFix.exe` from the official stable release instead. A replacement executable cannot recreate lost originals or a damaged receipt.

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
