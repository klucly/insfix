# What an InsFix release contains

The [BSD 3-Clause license](LICENSE) covers original InsFix work. It does not grant rights in game content. For the included Insurgency game content, the mod distribution incorporates [New World Interactive’s supplemental agreement](https://store.steampowered.com/eula/447820_eula_0) by reference. That agreement expressly names Insurgency. Its mod grant covers certain noncommercial uses of game content and excludes software code. It also restricts reverse engineering, subject to applicable law. See [the Steam Subscriber Agreement, especially section 2.G](https://store.steampowered.com/subscriber_agreement/).

## Open questions before publication

- Confirm that the noncommercial mod terms cover distributing these four menu layouts in source form, as loose files in a GitHub release, and where applicable inside the client patch. Check any additional credit or permission requirements. If coverage is unclear, seek written permission or replace those copies with local reconstruction.
- Review the DLL edits and distribution of stock-relative differences separately. The installer requires the player's original game files. That technical design alone does not establish permission to create or distribute the patches.
- Confirm the origin of the Home page and both playlists, including any reused markup or game data. An absent filename in a stock archive does not establish ownership.

No separate written clearance is recorded here. These questions remain open for the publisher. A fork that reuses game material needs to account for the applicable terms, even if it uses a different license for its own contributions.

## Loose files in build 47

The paths in [the release inventory](update/files.txt) are relative to the game root. A read-only comparison used the installed `insurgency/insurgency_misc_dir.vpk`. The four stock entries are under `resource/ui/gameui/`. The hashes below are the first 16 hexadecimal digits of the SHA-256 of each **stock** entry, including original line endings.

| Released file | Stock hash prefix | Finding |
| --- | --- | --- |
| [options.res](insurgency/custom/insfix/resource/ui/gameui/options.res) | `1e3dae167c86fff4` | Identical to the 2,384-byte stock file. |
| [basemodpanel.res](insurgency/custom/insfix/resource/ui/gameui/basemodpanel.res) | `a081ca6a37e3aec5` | Edited stock menu navigation and news controls. |
| [gamesettings.res](insurgency/custom/insfix/resource/ui/gameui/gamesettings.res) | `2bb82e5714bf4d08` | Edited stock layout with the spam filter option. |
| [lobby.res](insurgency/custom/menu_stats/resource/ui/gameui/lobby.res) | `792c19e7b918634e` | Edited stock lobby and profile layout. |
| [news_home.html](insurgency/html/news_home.html) | No matching name | InsFix menu page. References the game's local stylesheet and fonts. The release includes no font files or stylesheet. |
| [all_default_coop.playlist](insurgency/scripts/playlists/nwi/all_default_coop.playlist) | No matching name | Combined co-op list with game map and mode names. |
| [all_pvp.playlist](insurgency/scripts/playlists/nwi/all_pvp.playlist) | No matching name | Combined PvP list. |

The first three layouts are also embedded in the patched client for menu repair. Removing them from the inventory alone would still leave those copies in the client delta. The lobby layout is separate. All seven loose files are preserved in this revision. Review this table whenever the inventory or supported game build changes.

## Code and notices

- The four DLLs are rebuilt from the player's originals. Release archives contain IFD1 deltas, the listed loose files, an inventory, the installer, the project license and third-party notices. Keep full local build directories private.
- [TweetNaCl](patch/vendor/tweetnacl.c) carries a public-domain notice. The [third-party notices](THIRD_PARTY_NOTICES.txt) also include the Windows updater dependencies, the Rust standard library and the MinGW-w64 runtime. The generator includes build tools and optional crates from Cargo's Windows metadata, so inclusion alone does not establish that a crate is linked.
- The Windows updater exposes the project license and notices with `InsFix.exe --licenses`. The signed ZIP contains both documents. A separate copy of the notices accompanies the release. Keep these materials with redistributed binaries. See [the release guide](update/RELEASES.md#distribution-notices) for regeneration and checks.
