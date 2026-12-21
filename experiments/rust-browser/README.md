# Rust browser comparison

The [runner](run.py) compiles the current [client runtime](../../patch/rust/lib.rs) with production flags. It retrieves the four former C modules from Git revision 8512e95 and renames their symbols for a same-process comparison. This test needs that revision locally, GCC multilib, GNU binutils, Rust with the i586 Linux target, and a host that runs 32-bit binaries.

```sh
python3 -B experiments/rust-browser/run.py --check
```

Omit `--check` for the original two-order policy benchmark. [Table tests](tables.c) compare cache records, queue indices, rows, flags, favorites and returned slots after 2,048 deterministic sequences. Run [browser replay](../../patch/replay/README.md) separately for the calling adapters and fake game.

## Historical filter-only measurements

The original temporary-build pilot was superseded when Rust became part of the production client.

Reference commit c04c5ce. AMD Ryzen 5 5600H, CPU 0, GCC 16.2.1 with the project's 32-bit size flags, rustc 1.92.0 targeting i586 Linux with size optimization, PIC, panic abort and overflow checks enabled. The Linux target supplies an ELF object to the existing PE builder. The object requires only the comparator and linker GOT. No heap or Rust standard library runtime is linked.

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
