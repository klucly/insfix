# Play browser replay

Run `python3 patch/test_browser.py -v` from the checkout root. This requires GNU as, GCC with 32-bit libc and an environment that can execute i386 binaries. The test uses synthetic inputs and needs no game installation, Steam, signing metadata or network.

[adapter.s](adapter.s) includes the production assembly and exposes selected routines to [scenarios.c](scenarios.c). In temporary files the runner redirects the game clock, ASCII case comparison and panel visibility calls. If a binding changes, review the adapter before updating its address. An unexpected call into the updater or spam service traps.

[expected.txt](expected.txt) records behavior from commit ef9b220. Two fresh processes must agree with each other and the baseline. Review the first differing event before changing expectations. Preserve the trace during mechanical refactoring.

- Playlist snapshots report each synthetic row as `id=[playlist,mode,flags]=>match`. A match is one filter decision. Other filters can still hide the row.
- Visibility events record `call(panel,child,show)` and the two mock panels' visibility after each event. The fixture supplies the waiting flag and panel handles directly.
- Timing events show the ping timeout and full refresh decisions at simulated game times in milliseconds. The fixture supplies the previous request stamp.

This suite does not run Steam callbacks, the full scheduler, cache I/O, sorting, selection or real UI rendering. Keep integration and performance testing separate.
