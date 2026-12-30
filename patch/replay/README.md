# Play browser replay

Run `python3 patch/test_browser.py -v` from the checkout root. This requires GNU as, Rust with the i586-unknown-linux-gnu target, GCC with 32-bit libc and an environment that can execute i386 binaries. The test uses synthetic inputs and needs no game installation, Steam, signing metadata or network.

The [runner](../test_browser.py) builds [adapter.s](adapter.s) with the production assembly and freestanding Rust object. It redirects game addresses and continuations in temporary source copies. The [fixture layouts](browser.h) model the fields touched by each scenario. Each scenario runs in two fresh processes. Their ordered outputs must agree with each other and the reviewed reference trace. Review the first differing event before changing expectations. Preserve the traces during mechanical refactoring.

## Scenarios

- [Filters](scenarios.c) use [expected.txt](expected.txt) from ac6af44. A playlist snapshot records each row as `id=[playlist,mode,flags]=>match`. A match is one filter decision. The two-page case supplies the waiting flag directly and records panel visibility calls. Additional assertions compare request coverage to visibility for 96 combinations and check numeric filter boundaries. Timing cases check the three-second ping and thirty-second refresh boundaries.
- [Cache](cache.c) uses [cache.txt](cache.txt) from the runtime at 3d27e90. In-memory Win32 operations exercise the real file paths, reader and writer. Independent byte fixtures verify SBX1 conversion to SBX2 and both 512-row SBX2 outputs. The test checks missing, malformed and truncated files, count limits, single-load behavior, unterminated fields, padding, discarded widget bindings and skipped empty saves.
- [Refresh](refresh.c) uses [refresh.txt](refresh.txt) from the same runtime. It drives the refresh, request, completion, frame, ping and rules hooks. Cases include a refresh during master arrival, immediate and delayed replies, reentrant ticks, a pending rules query, cancellation, compaction, zero answers and cache recovery after an empty master reply. Run just this scenario with `python3 patch/test_browser.py BrowserReplay.test_refresh`.

The refresh trace records elapsed milliseconds, browser state, ping gate, pending handle, rows as `[synthetic ID,flags,ping]`, visible child indices in order and two visibility bits. The first row starts selected. The panel records deselection and disposal. A mock ascending ping comparator sorts the keys prepared by the assembly.

## Limits

The host seeds master arrival flags and initial widgets. The test exercises callback handling with simulated Steam dispatch, a synthetic clock, simplified panels and in-memory files. It stops at deferred paint after cache recovery. Native widget creation, real network timing, the stock comparator, disk failures, rendered layout and gameplay still require separate testing.

[Arrival replay](arrival.c) drives the allocation and response hooks, page bindings, saved widget creation and filter combinations. Two mock panels share a pool during a ping pass. The fixture also tests the Home favorite seed, actual spam-list publication and a blocked Play arrival. Home script writes are declined by the simulated filesystem. The empty favorite must survive an arrival with updated ping and query port. Matching only the IP or only the connection port is insufficient. A spam listing takes precedence. The refresh scenario still seeds master arrivals independently.

[Performance baseline and sampling instructions](PERFORMANCE.md)

## Menu services and Home

The services scenario uses simulated Win32 thread creation and a manually drained queue. It runs the menu hook, late profile transition and update gates without any network access. It checks that the four Steam totals replace only their fields in a real profile.

With Node, Playwright and its Firefox runtime installed, run `node patch/replay/home.js`. Set FIREFOX to the executable path of a compatible Firefox runtime to override the default. With FIREFOX set, the script also works with just the playwright-core package on the Node module path. The test runs the real page with controlled script delivery and counts mutation records under the app, excluding transport script tags. Each cycle delivers all four polls synchronously. It checks the news revision marker, loading older caches, retrying failed reads and displaying a large post without repeated full reads. Elapsed time excludes disk access and the 500 ms waits.

The replay also checks Home at ten widths from 320 to 1280 pixels. It checks both content offsets, update messages, button boundaries and the full offered version in the tooltip. It uses fallback fonts. Check the shipped fonts in the game separately.

## Scoreboard mute

Run `python3 patch/test_browser.py BrowserReplay.test_mute` to exercise the production chat and sound hooks with a simulated voice object and block list. [The fixture](mute.c) counts calls through to the game before, during and after a mute. It checks both path separators, case-sensitive matching, truncation at the end of the 260-byte name buffer, other players, server messages, footsteps, gunfire and unavailable voice state. This replay does not install the engine hook, render a scoreboard or play audio.

[Table tests](tables.c) exercise the Play pool, rules queue and Home refresh through the assembly entry points. They pin the behavior at 7e47ac6, including distinct port keys, reuse at capacity, preservation of widget bindings, queue wraparound and saturation, compaction order and empty replies. Run `python3 patch/test_browser.py BrowserReplay.test_tables`.

The table scenario also supplies Steam favorites methods to the real edit command. It checks add and remove, the fallback query port, retained populated rows, deferred deletion during refresh and the 128-row Home limit. It never writes to a Steam account.

Run `python3 patch/test_browser.py BrowserReplay.test_host` to exercise sound initialization and the legacy restart handler. [The host fixture](host.c) supplies a synthetic engine entry and Windows imports. It checks both four-argument VirtualProtect calls, the original protection flags, cache flush and error paths. It stops before launching a process. Verify real startup and mute behavior on native Windows and Proton separately.

## Home refresh

Run `python3 patch/test_browser.py BrowserReplay.test_home` for [nine independent scenarios](home.c). The fake Steam API calls the registered handlers, including callbacks from an old request and callbacks after cancellation. The tests check the table through a partial reply, a refused or empty refresh, offline Steam, unavailable favorites, changes from the stock browser and a spam-list update. The test supplies no version interface and does not write Home files. The Firefox replay checks the separate transition from placeholder to responding favorite and removal of a selected empty favorite.

Run `python3 patch/test_browser.py BrowserReplay.test_home_cycles` to alternate 1,000 full, partial, cancelled, empty and refused refreshes in one process. The scenario changes Steam favorites, delivers late callbacks, checks prior ping restoration and verifies every accepted request is released. This tests state transitions with simulated replies. It does not measure real Steam timing or memory usage.

Run `python3 patch/test_browser.py BrowserReplay.test_runtime` for the [32-bit runtime contracts](runtime.c). These cover URL commands, Steam filters with and without a version, rule values, Home output bytes, item restoration, first and repeated tags, both panel slots, refresh actions, pump reentry, sort and cache gates, and visible-list decisions. The UI cases check command dispatch, version text truncation and UTF-16 cache and marker paths.
