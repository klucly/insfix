# Client runtime

[build.py](../build.py) compiles [lib.rs](lib.rs) directly with Rust 2024 and the i586 Linux target. The build uses a freestanding, position-independent 32-bit object with overflow checks enabled. The linker combines it with the x86 and C objects before the builder writes the Windows DLL. Players need no Rust toolchain or extra runtime library.

The separate [Rust installer](../../updater/) uses the standard library. The game checks the signed offer and downloads small packages. The installer waits for game exit, streams larger packages, verifies the release and can hand installation to a signed successor. See [release checks](../../update/RELEASES.md#offline-checks).

## Where to make a change

| Behavior | Rust implementation | Native boundary |
|---|---|---|
| Play list and refresh | [scheduler](scheduler.rs), [pool](pool.rs), [bindings](bindings.rs) | x86 controls the order of Steam calls, game callbacks and widget operations |
| Server data and visibility | [server](server.rs), [filter](filter.rs), [cache](cache.rs) | The game supplies Steam items and KeyValues. Assembly owns the cache file and its framing |
| Home | [home](home.rs), [menu](menu.rs) | x86 calls Steam and writes scripts. [The page](../../insurgency/html/news_home.html) renders them |
| Profiles, settings and mute | [ui](ui.rs) | Hooks retrieve player data, pass commands to the game and resume native paint or playback |
| Update, news and repair | [worker](update/mod.rs), [package](update/package.rs), [files](update/files.rs), [host](update/host.rs) | [upd.c](../upd.c) supplies the signature verifier, digest checks and embedded data |
| Discovery, HTTP and spam filtering | [transport](update/transport.rs), [spam](update/spam.rs) | [upd_win.c](../upd_win.c) supplies sockets, WinHTTP, filesystem operations and restart support |

## Crossing the native boundary

- Enter via the cdecl wrappers in [lib.rs](lib.rs). The second argument to each `aligned` directive counts 32-bit argument slots. The wrapper realigns the game stack before calling Rust. A direct call to a `rust_*` symbol bypasses that step.
- Keep shared fields compatible with [browser_row.h](../browser_row.h), [data.s](../cave32/data.s) and [upd.h](../upd.h). The builder checks the scheduler offsets at link time. Preserve the distinction between the two page bindings and between query and connection ports.
- End a borrow of game state before a call that can reenter the game. Each worker gets synchronous callbacks and owns its temporary buffers. The host allocator supplies zeroed bytes and a matching release callback. Use `MaybeUninit` for caller storage with an unwritten tail.
- Keep failure paths explicit. The DLL has no Rust standard library, unwinder or general allocator. Check the final link for compiler-generated helpers and the [byte log](../../BYTELOG.md) for section growth. The `runtime.o` size includes the entry wrappers.

## Checking a change

From the repository root, with the [build dependencies](../../README.md) installed, run the relevant checks once.

```sh
rustfmt --edition 2024 --check patch/rust/lib.rs
python3 -B -m unittest discover -s patch
python3 -B experiments/rust-browser/run.py --check
python3 -B update/selftest.py
python3 -B update/test_release.py
```

[Replay](../replay/README.md) runs the production Rust object with x86 hooks and simulated game calls. The [C comparison](../../experiments/rust-browser/README.md) needs the historical revision locally and covers the original browser policy and tables. The updater tests link the Rust workers to an offline host. For final artifact checks, run `python3 -B update/check_builds.py --models /path/to/insurgency2/insurgency`. Live Steam behavior, audio playback and actual WinHTTP transfers require separate validation.
