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

// Game KeyValues calls are synchronous reads. The wrappers translate cdecl
// to thiscall and resolve the current page/list again on each lookup.
unsafe extern "C" {
    fn browser_page() -> *const [u8; 64];
    fn browser_keys() -> u32;
    fn browser_modes(keys: u32) -> u32;
    fn browser_int(keys: u32, name: *const c_char, fallback: i32) -> i32;
}

fn page_name() -> Option<[u8; 64]> {
    // The adopted page has an inline playlist field. Do not retain the page.
    let page = unsafe { browser_page().as_ref() }?;
    if page[0] == 0 {
        return None;
    }
    let mut name = [0; 64];
    for (out, &c) in name[..63].iter_mut().zip(page) {
        if c == 0 || c == b'#' {
            break;
        }
        *out = c;
    }
    Some(name)
}

fn accepts(page: &[u8; 64], playlist: &CStr, mode: Option<&CStr>) -> bool {
    !playlist.is_empty() && matches(crate::buffer::cstring(page).unwrap_or(c""), playlist, mode)
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_page_match(playlist: *const c_char, mode: *const c_char) -> i32 {
    let Some(page) = page_name() else { return 1 };
    // The adapter supplies terminated strings from a server record or tag
    // scratch space. Some callers deliberately omit the mode.
    let playlist = unsafe { CStr::from_ptr(playlist) };
    let mode = (!mode.is_null())
        .then(|| unsafe { CStr::from_ptr(mode) })
        .filter(|m| !m.is_empty());
    accepts(&page, playlist, mode) as i32
}

#[derive(Clone, Copy)]
struct Keys(u32);

impl Keys {
    fn current() -> Option<Self> {
        let keys = unsafe { browser_keys() };
        (keys != 0).then_some(Self(keys))
    }

    fn get(self, key: &CStr, fallback: i32) -> i32 {
        // The game only borrows the key name during the lookup.
        unsafe { browser_int(self.0, key.as_ptr(), fallback) }
    }

    fn rejects(self, mode: &CStr) -> bool {
        let modes = unsafe { browser_modes(self.0) };
        if modes == 0 {
            return false;
        }
        let exclusive = self.get(c"modes_filter_exclusive", 0);
        Keys(modes).get(mode, i32::from(exclusive == 0)) == 0
    }
}

// phase 0 checks visibility, 1 runs before widget construction, 2 rechecks
// a native hide. Only a player-count failure can set the page-specific bit.
// Return 0 to show, 1 to hide or 2 to hide and mark the player-count bit.
#[unsafe(no_mangle)]
extern "C" fn rust_row_reject(row: &crate::Row, phase: u32, hide_unknown: i32) -> i32 {
    let tagged = row.flags & crate::PLAYLIST != 0;
    if phase == 1 && !tagged {
        return 0;
    }
    let mode = crate::buffer::cstring(&row.mode).filter(|m| !m.is_empty());
    if phase != 2
        && let Some(page) = page_name()
    {
        if tagged {
            let playlist = crate::buffer::cstring(&row.playlist).unwrap_or(c"");
            if !accepts(&page, playlist, mode) {
                return 1;
            }
        } else if hide_unknown != 0 {
            return 1;
        }
    }
    if let Some(mode) = mode
        && Keys::current().is_some_and(|k| k.rejects(mode))
    {
        return 1;
    }
    if Keys::current().is_some_and(|k| k.get(c"show_passworded_servers", 0) == 0)
        && row.password != 0
    {
        return 1;
    }
    // The widget populates official and mod_support after construction.
    if phase != 1
        && let Some(k) = Keys::current()
        && (rust_browser_flag_rejects(k.get(c"official", -1), row.official.into()) != 0
            || rust_browser_flag_rejects(k.get(c"mod_support", -1), row.modified.into()) != 0)
    {
        return 1;
    }
    let Some(k) = Keys::current() else { return 0 };
    let humans = rust_browser_humans(row.players as u32, row.bots as u32);
    if humans < k.get(c"minplayers", 0)
        || Keys::current().is_some_and(|k| humans > k.get(c"maxplayers", 49))
    {
        return 2;
    }
    0
}
