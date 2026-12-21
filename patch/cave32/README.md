# Play state ownership

The x86 files assemble together. Keep the physical layout in data.s stable. A saved server and a visible panel have different lifetimes.

| State | Owner | Rule |
|---|---|---|
| Server identity and rows | [rust/pool.rs](../rust/pool.rs), [server.rs](../rust/server.rs), pool.s, responses.s, completion.s | Look up IP and query port together. F_SEEN tracks master coverage. Pool compaction invalidates queued indices. |
| Page and widget slots | [bindings.rs](../rust/bindings.rs) and bindings.s | Use bind_get with the owning panel. Child zero is valid. Clear only that panel on invalidation. Forget both bindings on eviction without dereferencing stale handles. |
| Requests, pings and rules | [scheduler.rs](../rust/scheduler.rs), scheduler.s and [rust/pool.rs](../rust/pool.rs) | Keep F_AWAIT separate from F_SEEN. Rebuild queued indices after compaction. Master completion preserves inflight, while ping completion recounts active entry handles. |
| Visibility | [filter.rs](../rust/filter.rs), [scheduler.rs](../rust/scheduler.rs), visibility.s and rows.s | Snapshot playlist presence once per walk. Pass the decision to should_show. Only the page owning the active ping pass hides awaiting rows. |
| Cache | cache.s and [rust/cache.rs](../rust/cache.rs) | Assembly owns file handles, header, trailer and record width. Rust maps each record to the [shared row layout](../browser_row.h). Restore row data without widget pointers. Skip saves of an empty pool. |
| Home | [rust/home.rs](../rust/home.rs), [menu.rs](../rust/menu.rs), home_requests.s and favorites.s | Match IP and connection port. Rust manages favorites, arrivals and refresh compaction. Rust decodes items, prepares filters, parses local commands and formats list rows. Assembly calls Steam, restores snapshots and writes files. |

The master guard in_list stays at vars + 11. Only prepare, response, completion and the first post-reply hide pass change it. Run [browser replay](../replay/README.md) after changes to any of these boundaries.

Playlist visibility and eviction share [browser_matches](../rust/filter.rs). Rust normalizes the live page, applies the missing-tag rules and reads KeyValues in game order through cdecl adapters. Construction omits the flags populated by the widget. Only a player failure marks the page-specific hide bit. Completion uses the saved request name.

The scheduler owns the synchronous transitions for request start and completion, pump entry, ping eligibility, timeouts, sorting, saving and visible-vector decisions. Assembly performs the game callbacks between decisions. Rust emits `rust_offset_*` symbols for every field in the shared state prefix. The builder checks these offsets against the assembled labels. The symbols occupy no DLL space.

## Client layout and size checks

The linker places executable code in `.sbc`, C and Rust constants, embedded menu resources and the resolved global offset table in read-only `.sbr`, and writable state in `.sbd`. Assembly strings interleaved with state stay in `.sbd` to preserve offsets from `vars`. Only the first section has a fixed preferred address. The later addresses follow the linked sizes on 4 KiB boundaries. File offsets use 512-byte alignment.

The client section report in [BYTELOG.md](../../BYTELOG.md) measures code by assembly include and linked object. Keep a `part_<name>` label before each new code include in [cave32.s](../cave32.s). Shared constants, padding and embedded resources are reported separately. Free space before the next page describes alignment slack. Crossing that boundary moves later sections automatically.

Run `python3 -B -m unittest patch.test_client_layout` to check growth, relative references and invalid layouts. The client builder checks input relocations before linking, then verifies the final PE section headers, bytes, checksum and native hook relocation behavior.
