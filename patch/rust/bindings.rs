//! Saved child indices are scoped to their panel. Index zero is valid.
//! These operations only compare opaque addresses and never follow them.
use crate::{PLAYLIST, Pool, Row, SEEN, filter};
use core::ffi::CStr;
use core::ptr::{from_mut, null_mut};

#[unsafe(no_mangle)]
extern "C" fn rust_widget_get(row: &Row, panel: u32) -> u64 {
    let (id, entry) = if panel == 0 {
        return 0;
    } else if row.panel == panel {
        (row.handle, row.entry)
    } else if row.panel2 == panel {
        (row.handle2, row.entry2)
    } else {
        return 0;
    };
    (u64::from(entry) << 32) | u64::from(id)
}

#[unsafe(no_mangle)]
extern "C" fn rust_widget_set(row: &mut Row, panel: u32, id: u32, entry: u32) {
    if panel == 0 {
        return;
    }
    if row.panel == 0 || row.panel == panel {
        (row.panel, row.handle, row.entry) = (panel, id, entry);
    } else {
        (row.panel2, row.handle2, row.entry2) = (panel, id, entry);
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_widget_clear(row: &mut Row, panel: u32) {
    if panel == 0 {
        return;
    }
    if row.panel == panel {
        (row.panel, row.handle, row.entry) = (0, 0, 0);
    } else if row.panel2 == panel {
        (row.panel2, row.handle2, row.entry2) = (0, 0, 0);
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_widget_forget(row: &mut Row) {
    (row.panel, row.handle, row.entry) = (0, 0, 0);
    (row.panel2, row.handle2, row.entry2) = (0, 0, 0);
}

#[unsafe(no_mangle)]
extern "C" fn rust_widgets_reset(rows: &mut Pool, count: usize, panel: u32) {
    for row in rows.iter_mut().take(count) {
        if panel == 0 {
            rust_widget_forget(row);
            row.flags &= PLAYLIST;
        } else {
            rust_widget_clear(row, panel);
        }
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_widget_find(rows: &mut Pool, count: usize, panel: u32, id: u32) -> *mut Row {
    if panel == 0 {
        return null_mut();
    }
    rows.iter_mut()
        .take(count)
        .find(|r| (r.panel == panel && r.handle == id) || (r.panel2 == panel && r.handle2 == id))
        .map_or(null_mut(), from_mut)
}

#[unsafe(no_mangle)]
extern "C" fn rust_entry_find(rows: &mut Pool, count: usize, entry: u32) -> *mut Row {
    if entry == 0 {
        return null_mut();
    }
    rows.iter_mut()
        .take(count)
        .find(|r| r.entry == entry || r.entry2 == entry)
        .map_or(null_mut(), from_mut)
}

fn text(bytes: &[u8]) -> &CStr {
    for &byte in bytes {
        if byte == 0 {
            // The current byte terminates this borrowed field within its capacity.
            return unsafe { CStr::from_ptr(bytes.as_ptr().cast()) };
        }
    }
    c""
}

// A completed scoped request cannot evict rows belonging to other playlists.
// The caller rebuilds queue indices after packing the retained rows in order.
#[unsafe(no_mangle)]
extern "C" fn rust_pool_compact(
    rows: &mut Pool,
    count: usize,
    page: &[u8; 64],
    scoped: i32,
) -> usize {
    let page = text(page);
    let mut kept = 0;
    for i in 0..count.min(rows.len()) {
        let row = &rows[i];
        let keep = row.flags & SEEN != 0
            || (scoped != 0
                && row.playlist[0] != 0
                && !filter::matches(
                    page,
                    text(&row.playlist),
                    (row.mode[0] != 0).then(|| text(&row.mode)),
                ));
        if keep {
            if kept != i {
                let moved = rows[i];
                if let Some(dst) = rows.get_mut(kept) {
                    *dst = moved;
                }
            }
            kept = kept.wrapping_add(1);
        } else {
            rust_widget_forget(&mut rows[i]);
        }
    }
    kept
}
