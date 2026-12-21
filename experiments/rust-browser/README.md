# Rust browser policy pilot

The pilot replaces all three functions in [browser.c](../../patch/browser.c) with [browser.rs](browser.rs) in a temporary 32-bit build. The checkout, installed game and normal release path continue to use C.

## Reproduce

Use the [client build prerequisites](../../README.md), including a pristine 32-bit client, the local public enrollment records, GCC multilib, GNU binutils and a Linux host that can run i386 binaries. Install the Rust target once and run from the repository root.

```sh
rustup target add i586-unknown-linux-gnu
python3 -B experiments/rust-browser/run.py
```

[The runner](run.py) uses separate temporary copies for each build. In the Rust copy it changes only the compiler invocation for browser.c in the builder and replay harness. It leaves the linker, relocation checks, C callers, game adapters and test assertions intact. No DLL is retained. No game, signing or release operation is started.

## Measurements

Reference commit ecfcf54. AMD Ryzen 5 5600H, CPU 0, GCC 16.2.1 with the project's 32-bit size flags, rustc 1.92.0 targeting i586 Linux with size optimization, PIC, panic abort and overflow checks enabled. The Linux target supplies an ELF object to the existing PE builder. The object requires only the comparator and linker GOT. No heap or Rust standard library runtime is linked.

| Metric | C | Rust pilot |
|---|---:|---:|
| Browser replay tests passed | 10/10 | 10/10 |
| Linked browser.o bytes | 465 | 549 |
| Total executable section bytes | 49,998 | 50,088 |
| Read-only section bytes | 20,876 | 20,876 |
| Writable section bytes | 218,188 | 218,188 |
| DLL bytes on disk | 8,026,624 | 8,026,624 |

The 90-byte total growth includes 84 bytes attributed to browser.o, four more bytes attributed to browser_pool.o and two bytes of alignment. The Rust module includes 69 bytes of assembly to realign the stack at its three entry points. The temporary DLL hashes started with `54da3e033296` (C, matching the checkout ledger) and `f716b9db518b` (Rust, reproduced in four builds).

[Direct comparison](compare.c) found no differences over 4,693 playlist combinations and 100,064 input pairs for each numeric helper. The playlist grid includes case variants, prefixes, unknown values and missing modes. The numeric inputs include the 32-bit subtraction boundaries. Each link order repeated the same cases.

| Workload | First linked | C median ns | Rust median ns | Median paired change |
|---|---|---:|---:|---:|
| Playlist decision | C | 42.908 | 37.483 | −12.0% |
| Playlist decision | Rust | 42.094 | 37.806 | −10.0% |
| Both numeric calls together | C | 4.173 | 6.481 | +55.6% |
| Both numeric calls together | Rust | 4.421 | 6.514 | +47.3% |

A second two-order run measured paired changes of −13.0% and −11.5% for matching, and +54.7% and +47.5% for the numeric pair.

Each row uses 20 pairs after two warmups with alternating execution order. The harness times batches of 1,024,000 playlist decisions or 10,240,000 numeric pairs. Times include input selection, calls, alignment adapters and accumulation. Playlist calls use the same host strcasecmp implementation as the replay. The benchmark uses synthetic ASCII inputs. A nanosecond difference here does not establish an in-game performance change.

## Decision

Keep C as the default for now. The port establishes feasibility at modest code cost. The Rust policy uses borrowed C strings and explicit wrapping arithmetic. Its small size and lack of ownership or allocation logic limit what this experiment demonstrates about memory safety. Native callers must still supply readable, immutable, NUL-terminated strings valid for the call. The comparator and stack adapters remain trusted. The pilot has no live Proton or game-comparator validation. A module operating on length-delimited data, such as the cache codec, would exercise more of Rust's bounds checking.
