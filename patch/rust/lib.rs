//! Freestanding client logic. The game owns all storage and calls synchronously.
#![no_std]
#![deny(unsafe_op_in_unsafe_fn)]

mod bindings;
mod buffer;
mod cache;
mod filter;
mod home;
mod menu;
mod pool;
mod scheduler;
mod server;
mod ui;
mod update;

use core::mem::{offset_of, size_of};

// The x86 game and the other freestanding objects promise only four-byte stack
// alignment. Copy the cdecl arguments into a 16-byte aligned outgoing frame.
// Each wrapper has its own section so replay can discard unused services.
core::arch::global_asm!(
    r#"
    .macro aligned name, argc
    .section .text.\name,"ax",@progbits
    .globl \name
    .type \name, @function
\name:
    push ebp
    mov ebp, esp
    and esp, -16
    sub esp, (-(4 * \argc)) & 15
    .set arg, 4 + 4 * \argc
    .rept \argc
    push dword ptr [ebp + arg]
    .set arg, arg - 4
    .endr
    call rust_\name
    leave
    ret
    .size \name, . - \name
    .endm
    aligned widget_get, 2
    aligned widget_set, 4
    aligned widget_clear, 2
    aligned widget_forget, 1
    aligned widgets_reset, 3
    aligned widget_find, 4
    aligned entry_find, 3
    aligned pool_compact, 4
    aligned server_tags, 2
    aligned server_peek, 3
    aligned server_stats, 2
    aligned server_refresh, 2
    aligned server_arrive, 3
    aligned server_restore, 2
    aligned menu_line, 4
    aligned menu_command, 2
    aligned menu_filters_fill, 3
    aligned menu_rule, 3
    aligned upd_split_url, 5
    aligned upd_beacon, 4
    aligned upd_parent_game, 4
    aligned upd_run, 3
    aligned news_run, 2
    aligned spam_boot, 3
    aligned res_boot, 1
    aligned spam_parse, 4
    aligned spam_publish, 3
    aligned spam_hit, 2
    aligned page_match, 2
    aligned row_reject, 3
    aligned request_due, 1
    aligned ping_due, 2
    aligned request_choice, 3
    aligned request_begin, 1
    aligned request_result, 2
    aligned request_end, 2
    aligned ping_ready, 2
    aligned ping_next, 2
    aligned rebuild_choice, 9
    aligned pump_begin, 1
    aligned rules_ready, 1
    aligned take_sort, 1
    aligned save_due, 1
    aligned voice_path, 2
    aligned option_command, 1
    aligned profile_totals, 5
    aligned module_path, 4
    aligned version_label, 2
    aligned browser_matches, 3
    aligned browser_humans, 2
    aligned browser_flag_rejects, 2
    aligned browser_decode, 3
    aligned browser_encode, 2
    aligned pool_find, 4
    aligned pool_claim, 4
    aligned pool_has_tags, 2
    aligned rules_push, 4
    aligned rules_rebuild, 4
    aligned rules_pop, 3
    aligned home_index, 4
    aligned home_favorite, 4
    aligned home_seed, 5
    aligned home_prune, 4
    aligned home_kept, 4
    aligned home_compact, 2
    aligned home_arrival, 9
    aligned home_edit, 7
"#
);

const PLAYLIST: u32 = 1;
const QUEUED: u32 = 2;
const FLYING: u32 = 4;
const SEEN: u32 = 16;
const MAX: usize = 512;
type Pool = [Row; MAX];
type Home = [Row; 128];
type Favorites = [Favorite; 64];

#[repr(C)]
struct Favorite {
    ip: u32,
    port: u16,
    query: u16,
    app: u32,
}

// Same layout as cave32/base.s and the independent C replay in browser_row.h.
// Store opaque game addresses as 32-bit values. Never follow them here.
#[derive(Clone, Copy)]
#[repr(C)]
struct Row {
    ip: u32,
    port: u16,
    query: u16,
    flags: u32,
    entry: u32,
    handle: u32,
    panel: u32,
    ping: i32,
    players: i32,
    max: i32,
    bots: i32,
    password: u8,
    official: u8,
    modified: u8,
    unused: u8,
    name: [u8; 64],
    map: [u8; 32],
    playlist: [u8; 64],
    mode: [u8; 32],
    handle2: u32,
    panel2: u32,
    entry2: u32,
    tail: [u8; 4],
}

// All fields are integers or arrays of integers, with no implicit padding.
const EMPTY: Row = unsafe { core::mem::zeroed() };
const _: () = {
    assert!(size_of::<Favorite>() == 12 && size_of::<Row>() == 252);
    assert!(offset_of!(Row, flags) == 8 && offset_of!(Row, entry) == 12);
    assert!(offset_of!(Row, ping) == 24 && offset_of!(Row, players) == 28);
    assert!(offset_of!(Row, modified) == 42 && offset_of!(Row, name) == 44);
    assert!(offset_of!(Row, mode) == 204 && offset_of!(Row, entry2) == 244);
};

fn append<'a>(rows: &'a mut [Row], count: &mut usize) -> Option<&'a mut Row> {
    let slot = rows.get_mut(*count)?;
    *slot = EMPTY;
    *count = count.wrapping_add(1);
    Some(slot)
}
