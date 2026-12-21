use core::ffi::{CStr, c_char};

unsafe extern "C" {
    fn browser_compare(a: *const c_char, b: *const c_char) -> i32;
}

// Use the same comparator and argument order as the native client.
fn is(a: &CStr, b: &CStr) -> bool {
    // SAFETY: The comparator reads the two live C strings synchronously.
    unsafe { browser_compare(a.as_ptr(), b.as_ptr()) == 0 }
}

fn coop(mode: &CStr) -> bool {
    is(c"checkpoint", mode)
        || is(c"hunt", mode)
        || is(c"survival", mode)
        || is(c"outpost", mode)
        || is(c"conquer", mode)
}

pub(super) fn matches(page: &CStr, playlist: &CStr, mode: Option<&CStr>) -> bool {
    if is(c"nwi/all_default_coop", page) {
        is(c"nwi/conquer", playlist)
            || is(c"nwi/coop", playlist)
            || is(c"nwi/coop_hardcore", playlist)
            || is(c"nwi/coop_elite", playlist)
    } else if is(c"nwi/all_pvp", page) {
        is(c"nwi/pvp_sustained", playlist)
            || is(c"nwi/pvp_tactical", playlist)
            || is(c"nwi/comp", playlist)
            || (is(c"custom", playlist) && !mode.is_some_and(coop))
    } else {
        is(page, playlist)
    }
}

/// # Safety
/// Page and playlist must point to readable, NUL-terminated strings until
/// return. Mode has the same requirement unless it is null. The comparator
/// must use cdecl and must neither modify nor retain the strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn rust_browser_matches(
    page: *const c_char,
    playlist: *const c_char,
    mode: *const c_char,
) -> i32 {
    // SAFETY: The calling adapters guarantee the string lifetimes above.
    unsafe {
        matches(
            CStr::from_ptr(page),
            CStr::from_ptr(playlist),
            if mode.is_null() || *mode == 0 {
                None
            } else {
                Some(CStr::from_ptr(mode))
            },
        ) as i32
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn rust_browser_humans(players: u32, bots: u32) -> i32 {
    (players.wrapping_sub(bots) as i32).max(0)
}

#[unsafe(no_mangle)]
pub extern "C" fn rust_browser_flag_rejects(filter: i32, value: u32) -> i32 {
    (filter >= 0 && value != u32::from(filter != 0)) as i32
}
