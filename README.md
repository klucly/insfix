# Insurgency fix

The Play menu asks Steam for a server list every time the playlist changes. Steam now allows only a few of those requests, so the list goes empty before a server can be picked. This drop-in is the 32-bit `client.dll` plus one loose playlist file. After that, opening the browser sends one request. Changing playlist filters that list on your machine.

## Install

Close Insurgency. In the game folder (the folder that contains `insurgency.exe`), copy this package's `insurgency` folder over the game's `insurgency` folder. That writes two paths:

`insurgency/bin/client.dll`

`insurgency/scripts/playlists/nwi/all_default_coop.playlist`

`insurgency/scripts/playlists/nwi/all_pvp.playlist`

Keep the original `client.dll` somewhere else. Steam's **Verify integrity of game files** puts the original DLL back. The playlist file is not in the game's archives, so verify leaves it in place until you delete it.

Do not copy the `patch` folder into the game. Nothing else has to be installed. Python is not required. Launch options stay as they are.

This file matches the public 32-bit client whose sha256 is:

`10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80`

The patched file's sha256 is:

`510a7b229716fa4a67483d2c762cb03de04396c4f9f3d7d4b379b5877de04366`

`insurgency_x64.exe` loads `insurgency/bin/x64/client.dll`. That file is not in this package. The 64-bit game is unchanged.

## What changes

The first time a playlist is opened, the game asks Steam for public Insurgency servers once. Dedicated, secure, and version filters stay. The playlist is not part of that request. A player minimum is not part of it either, so servers with nobody in them still arrive and the slider hides them until the minimum includes them.

Each server already carries its playlist and mode in the tags Steam returns with the list (`p:nwi/coop`, `g:push`, and the same for the other playlists). Conquer shows only `p:nwi/conquer`, Coop only `p:nwi/coop`, and the other tabs use their own `nwi/...` value. The added tab All default coop shows the union of `nwi/conquer`, `nwi/coop`, `nwi/coop_hardcore`, and `nwi/coop_elite`. All of pvp shows the union of `nwi/pvp_sustained`, `nwi/pvp_tactical`, `nwi/comp`, and `custom`. A remembered tab still opens. Each of those union tabs sorts first only when that page has no remembered tab. `p:custom` is the custom tab. A server with no playlist tag stays visible until one server in the list has a tag, and is hidden after that. While servers are arriving, each new batch is already limited to the open playlist, the gamemode checkboxes, the player range, the password setting, Official Servers, and Mod Support, and it is already in the current column order. The pass at the end of the reply does not move that list. The player minimum and maximum, the gamemode checkboxes, the password setting, Official Servers, and Mod Support apply on both pages, and a server comes back when those checks pass. Official and mod support follow the game's rule: a missing value, or a value at or below -1, leaves that check off; 0 shows only the servers that fail the check; any other value shows only the servers that pass it. Column order on either page follows the ping, name, player count, mode, and map drawn on each row. A fallback ping updates the number in place and does not move the row. When those pings finish, the open page is ordered once, without changing the column or the direction. A playlist change rebuilds the list the same way. The mode column is the `g:` tag, so a restored row keeps the mode it had when it was saved.

Changing playlist, gamemode, or the soft filters does not ask Steam again. The player minimum and maximum are applied to the servers already on screen, including when the slider moves between zero and one. Rows are ordered by latency as they arrive, lowest ping at the top. A column click keeps that column across playlist tabs until the next Refresh. The Refresh button asks once more and returns the list to latency order. A second refresh while that request is still running does nothing.

The coop page and the multiplayer page read one saved list. Opening either page builds that page's own rows from it, so the other page does not need its own Refresh. Refreshing one page does not clear the other. A reply that contains servers keeps every server already saved, including the other page's. Changing playlist still does not ask Steam again. Leaving a match and opening the browser asks once. Until that reply arrives, and if the reply has no servers, the page keeps the last list. Opening the other page after an empty refresh builds that page from the saved pool and does not start another request. Counts on a page that was not just refreshed can lag until its servers are pinged.

A selected server is taller than the other rows and its layout file puts it at the top of its parent. When a tab change drops that server from the list, the row is deselected before it is hidden, so it does not stay painted over the first servers. A server that remains on the new tab stays selected.

If a refresh comes back with no servers, the saved servers are put back on the page that was just cleared. That empty reply does not replace the save. Those saved servers are then pinged one at a time, and another Refresh cancels a ping that is still in flight. The console prints:

`Server list is the saved copy (master server did not answer)`

The save is `insurgency/cfg/serverbrowser_cache.txt`, next to the game's other config files. The first session has no save. If Steam is already refusing requests, that first list is empty. After one successful open, later refusals still show the servers from that open.

Quick play is separate and can still spend one request. At most 512 servers are tracked. Any beyond that are hidden while a named playlist is selected.

Workshop and other mods are left alone. This does not replace their files. The replaced binary is `client.dll`. The playlist file is an extra script next to the game's other playlist files.

## For review

Run `python3 patch/test_browser.py -v` to replay synthetic browser events against the x86 assembly. See the [replay guide](patch/replay/README.md) for dependencies and coverage.

[patch/cave32.s](patch/cave32.s) lists the client assembly files in link order. The files under [patch/cave32/](patch/cave32/) share labels and macros in one assembly unit. The builder generates the updater import stores from [upd_imports.inc](patch/upd_imports.inc), which also defines the Windows adapter’s pointer layout.

To build all four x86 DLLs in isolation, run `python3 patch/build_all.py --models MODEL_DIRECTORY --out NEW_DIRECTORY`. Supply the original DLLs under `pristine/` in game layout or use `--pristine DIRECTORY`. The build needs the public enrollment metadata, 32-bit build tools and a model directory containing loose models or VPKs. The output includes DLLs, generated headers and build logs. Installation and release preparation are separate steps.

The [client runtime](patch/rust/README.md) builds with Rust 1.92.0 (install the target with `rustup target add i586-unknown-linux-gnu`), GNU binutils and GCC multilib. The builder links a freestanding 32-bit object. Players need no Rust installation. See [replay](patch/replay/README.md) and the [C comparison](experiments/rust-browser/README.md) for validation.

`patch/build.py` rebuilds the DLL from an original `client.dll` and refuses to write it if any overwritten byte is not the expected original. `BYTELOG.md` lists every changed site, the original bytes, and the patched bytes.

The client has three added sections, `.sbc` (executable), `.sbr` (read-only) and `.sbd` (writable, not executable). Calls into the game are relative. The original Authenticode directory is cleared because a modified image cannot match that signature. The refresh-finished hook replaces a `push` of an absolute address. That address had one base relocation, which `build.py` turns into padding. Left in place, loading the DLL away from its preferred address rewrites the jump. A server with no `p:` tag is still asked for `sv_playlist` through the game's own rules query, one server at a time, after the list has finished loading, and not from inside a server-list or rules callback. That query waits while the selected row's own query is still running. An empty master reply puts the saved servers back on the cleared page, pings them one at a time, and does not write an empty save. A reply that contains servers keeps servers the reply did not include. It does not use the game's selected-row helper, and rules replies do not update row text unless that row is the one selected in the list. The save file is version `SBX1` (no mode) or `SBX2` (mode included). An older save still loads. Official and mod support are two bytes in the existing padding of an SBX2 record, so the file magic does not change. An empty reply still does not write the save.

While a list is opening, the last stage reached is written to `insurgency/cfg/serverbrowser_trace.txt` as one word: `request`, `row`, `complete`, `hide`, or `rules`.
