//! Short, synchronous state transitions. No borrow of State or Pool crosses
//! a Steam request, game widget call or file operation.
use crate::{FLYING, Pool, Row, SEEN};
use core::mem::{offset_of, size_of};
use core::ptr::null_mut;

const AWAIT: u32 = 128;

// Prefix of vars through saved_list in data.s. Pointer fields are opaque
// tokens. The builder checks the native offsets used here at every link.
// Emit absolute *offsets* into the ELF symbol table, never addresses in
// client data. build.py compares them with the assembly labels after linking.
macro_rules! state_layout {
    ($($field:ident: $kind:ty),+ $(,)?) => {
        #[repr(C)]
        struct State { $($field: $kind),+ }
        $(core::arch::global_asm!(
            concat!(".globl rust_offset_", stringify!($field), "\n",
                    ".set rust_offset_", stringify!($field), ", {offset}"),
            offset = const offset_of!(State, $field)
        );)+
    };
}

#[repr(C, align(4))]
struct Playlist([u8; 64]);

state_layout! {
    state: u8,
    loaded: u8,
    spawned: u8,
    dropped: u8,
    logged: u8,
    in_pump: u8,
    in_spawn: u8,
    cb_depth: u8,
    did_hide: u8,
    saw_row: u8,
    saw_rules: u8,
    in_list: u8,
    inflight: i32,
    responded: i32,
    count: usize,
    qhead: usize,
    qtail: usize,
    mm: u32,
    list: u32,
    held1: u32,
    held2: u32,
    refreshing: u32,
    need_paint: u8,
    want_auto: u8,
    in_req: u8,
    ping_gate: u8,
    need_sort: u8,
    sort_force: u8,
    arrival_kept: u8,
    did_save: u8,
    no_lay: u8,
    saw_tick: u8,
    seen_time: f32,
    lay_time: f32,
    lay_gap: f32,
    full_time: f32,
    full_gap: f32,
    ping_lim: f32,
    full_ok: u8,
    req_scoped: u8,
    req_pl: Playlist,
    ping_at: i32,
    ping_ent: u32,
    pass_list: u32,
    ping_t0: f32,
    pass_t0: f32,
    settled: u32,
    settle_try: u32,
    reply_swap: u8,
    need_list: u8,
    no_sort: u8,
    saved_mm: u32,
    saved_list: u32,
}

const _: () = {
    assert!(size_of::<State>() == 196 && offset_of!(State, count) == 20);
    assert!(offset_of!(State, ping_gate) == 55 && offset_of!(State, full_time) == 76);
    assert!(offset_of!(State, req_pl) == 92 && offset_of!(State, ping_at) == 156);
    assert!(offset_of!(State, reply_swap) == 184);
};

unsafe extern "C" {
    fn browser_time() -> *const f32;
}

// Keep the game's scalar single-precision subtraction and unordered comparison.
// The existing client hooks already require SSE.
#[target_feature(enable = "sse")]
unsafe fn elapsed(now: f32, start: f32, gap: f32) -> bool {
    !(now >= start) || now - start >= gap
}

fn due(start: f32, gap: f32) -> bool {
    // The game clock is read once, synchronously. Absence expires the timer.
    let clock = unsafe { browser_time() };
    clock.is_null() || unsafe { elapsed(*clock, start, gap) }
}

#[unsafe(no_mangle)]
extern "C" fn rust_request_due(s: &State) -> i32 {
    (s.full_ok == 0 || due(s.full_time, s.full_gap)) as i32
}

#[unsafe(no_mangle)]
extern "C" fn rust_ping_due(s: &State, start: f32) -> i32 {
    due(start, s.ping_lim) as i32
}

// Return 0 for full request, 1 for a soft ping, 2 for local page handling.
// Filter/playlist edits never restart a running or completed master request.
#[unsafe(no_mangle)]
extern "C" fn rust_request_choice(s: &State, list: u32, edit: i32) -> i32 {
    if edit != 0 && s.state != 0 {
        return 2;
    }
    if s.state == 1 {
        return if list == s.refreshing { 1 } else { 2 };
    }
    (s.count != 0 && rust_request_due(s) == 0) as i32
}

#[unsafe(no_mangle)]
extern "C" fn rust_request_begin(s: &mut State) {
    s.state = 1;
    s.responded = 0;
    s.settled = 0;
    s.settle_try = 0;
    s.sort_force = 0;
    s.spawned = 0;
    s.dropped = 0;
    s.did_hide = 0;
    s.saw_row = 0;
    s.saw_rules = 0;
    s.did_save = 0;
    s.lay_time = 0.0;
    s.need_list = 0;
    s.reply_swap = 0;
    s.in_list = 0;
    s.ping_gate = 0;
    s.pass_list = 0;
}

// 0 leaves the pool for the user's ping pass. Only a reply with at least
// one retained row (1) can replace the cache. Otherwise restore it (2).
#[unsafe(no_mangle)]
extern "C" fn rust_request_result(s: &mut State, rows: &Pool) -> i32 {
    s.in_list = 0;
    if s.ping_gate != 0 {
        return 0;
    }
    if s.responded > 0 && rows.iter().take(s.count).any(|row| row.flags & SEEN != 0) {
        1
    } else {
        2
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_request_end(s: &mut State, result: i32) -> i32 {
    if result == 2 && s.count == 0 {
        s.state = 0;
    } else {
        s.state = 2;
        s.want_auto = 0;
        if result == 1 {
            s.logged = 0;
        }
        s.need_paint = u8::from(result == 2);
    }
    s.did_save = 1;
    s.cb_depth = s.cb_depth.wrapping_sub(1);
    if s.in_req != 0 || s.need_paint == 0 {
        return 0;
    }
    if s.ping_gate != 0 && s.list == s.pass_list {
        s.need_paint = 0;
        return 0;
    }
    1
}

// Rules and pings share Steam's reply buffer. Let outstanding rules finish
// before walking saved rows. A timed out handle must not block future passes.
#[unsafe(no_mangle)]
extern "C" fn rust_ping_ready(s: &mut State, rows: &mut Pool) -> i32 {
    if s.ping_gate == 0 || s.ping_at == -1 || s.state == 1 {
        return 0;
    }
    if s.inflight != 0 {
        if !due(s.pass_t0, s.ping_lim) {
            return 0;
        }
        s.inflight = 0;
        for row in rows.iter_mut().take(s.count) {
            row.flags &= !FLYING;
        }
    }
    1
}

#[unsafe(no_mangle)]
extern "C" fn rust_ping_next(s: &mut State, rows: &mut Pool) -> *mut Row {
    for row in rows.iter_mut().take(s.count).skip(s.ping_at as usize) {
        s.ping_at = s.ping_at.wrapping_add(1);
        if row.flags & AWAIT != 0 {
            return row;
        }
    }
    null_mut()
}

// The visibility scan counts rows with usable widgets separately from rows
// that should be shown. Preserve a live vector while Steam is still filling it.
#[unsafe(no_mangle)]
extern "C" fn rust_rebuild_choice(
    s: &State,
    list: u32,
    length: i32,
    bound: i32,
    other: i32,
    retried: i32,
    ready: i32,
    wanted: i32,
    preserve: i32,
) -> i32 {
    const FILL: i32 = 0;
    const LEAVE: i32 = 1;
    const SPAWN: i32 = 2;
    const SORT: i32 = 3;
    const CLEAR: i32 = 4;
    if s.ping_gate != 0 && list == s.pass_list {
        return FILL;
    }
    if bound == 0 && other != 0 {
        if retried != 0
            || s.cb_depth != 0
            || s.count == 0
            || (s.state == 1 && list == s.refreshing && s.responded > 0 && length > 0)
        {
            return LEAVE;
        }
        return SPAWN;
    }
    if s.state == 1 && wanted != ready && length > 0 {
        return LEAVE;
    }
    if ready > 0 {
        return FILL;
    }
    if wanted > 0 || preserve != 0 {
        SORT
    } else {
        CLEAR
    }
}

// A Steam callback or nested tick cannot start a second pump. Repainting the
// saved table on the current ping page would undo its intentional blank.
#[unsafe(no_mangle)]
extern "C" fn rust_pump_begin(s: &mut State) -> i32 {
    if s.cb_depth != 0 || s.in_pump != 0 {
        return 0;
    }
    s.in_pump = 1;
    if s.ping_gate != 0 && s.list == s.pass_list {
        s.need_paint = 0;
    }
    if s.need_paint != 0 { 2 } else { 1 }
}

#[unsafe(no_mangle)]
extern "C" fn rust_rules_ready(s: &State) -> i32 {
    (s.ping_gate == 0 && s.inflight < 1 && s.qhead != s.qtail) as i32
}

// Clear before returning the list. An arrival during the native sort can
// request another sort without losing the request.
#[unsafe(no_mangle)]
extern "C" fn rust_take_sort(s: &mut State) -> u32 {
    if s.need_sort == 0 || s.in_list != 0 || s.state == 1 {
        return 0;
    }
    s.need_sort = 0;
    s.list
}

#[unsafe(no_mangle)]
extern "C" fn rust_save_due(s: &State) -> i32 {
    (s.inflight == 0 && s.qhead == s.qtail && s.state == 2 && s.did_save == 0) as i32
}
