use crate::{Favorite, Favorites, Home, MAX, Row, SEEN, append};
use core::ptr::{from_mut, from_ref, null, null_mut};

unsafe extern "C" {
    fn spam_hit(ip: u32, spam: *const u32) -> i32;
}

// Steam favorites and Home key on the connection port, unlike Play.
fn index(rows: &[Row], count: usize, ip: u32, port: u16) -> Option<usize> {
    rows.get(..count)
        .unwrap_or(rows)
        .iter()
        .position(|r| r.ip == ip && r.port == port)
}

pub(super) fn favorite(favorites: &Favorites, n: usize, ip: u32, port: u16) -> Option<&Favorite> {
    favorites
        .iter()
        .take(n)
        .find(|f| f.ip == ip && f.port == port)
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_home_index(rows: *const Row, count: usize, ip: u32, port: u16) -> i32 {
    // The adapter passes the live prefix of either tab (512) or mtab (128).
    let rows = unsafe { core::slice::from_raw_parts(rows, count.min(MAX)) };
    index(rows, count, ip, port).map_or(-1, |i| i as i32)
}

#[unsafe(no_mangle)]
extern "C" fn rust_home_favorite(
    favorites: &Favorites,
    n: usize,
    ip: u32,
    port: u16,
) -> *const Favorite {
    favorite(favorites, n, ip, port).map_or(null(), from_ref)
}

fn insert(rows: &mut Home, count: &mut usize, f: &Favorite) {
    if let Some(row) = append(rows, count) {
        row.ip = f.ip;
        row.port = f.port;
        row.query = f.query;
    }
}

fn remove(rows: &mut Home, count: &mut usize, i: usize) {
    let last = count.saturating_sub(1);
    if let Some(&value) = rows.get(last)
        && let Some(slot) = rows.get_mut(i)
    {
        if last != i {
            *slot = value;
        }
        *count = last;
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_home_seed(
    rows: &mut Home,
    count: &mut usize,
    favorites: &Favorites,
    n: usize,
    spam: *const u32,
) {
    for f in favorites.iter().take(n) {
        if *count >= rows.len() {
            break;
        }
        // The game owns the shared spam banks. Never borrow them across publication.
        if unsafe { spam_hit(f.ip, spam) } == 0 && index(rows, *count, f.ip, f.port).is_none() {
            insert(rows, count, f);
        }
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_home_prune(rows: &mut Home, count: &mut usize, favorites: &Favorites, n: usize) {
    // A row moved into a gap has already passed the test.
    for i in (0..(*count).min(rows.len())).rev() {
        let row = &rows[i];
        if row.players <= 0 && favorite(favorites, n, row.ip, row.port).is_none() {
            remove(rows, count, i);
        }
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_home_kept(rows: &Home, count: usize, saved: &Home, n: usize) -> i32 {
    saved.iter().take(n).any(|r| {
        index(rows, count, r.ip, r.port)
            .and_then(|i| rows.get(i))
            .is_some_and(|live| live.flags & SEEN != 0)
    }) as i32
}

#[unsafe(no_mangle)]
extern "C" fn rust_home_compact(rows: &mut Home, count: usize) -> usize {
    let mut kept = 0;
    for i in 0..count.min(rows.len()) {
        if rows[i].flags & SEEN == 0 {
            continue;
        }
        let row = rows[i];
        if let Some(out) = rows.get_mut(kept) {
            *out = row;
            out.flags &= !SEEN;
            kept += 1;
        }
    }
    if kept == 0 { count } else { kept }
}

#[unsafe(no_mangle)]
extern "C" fn rust_home_arrival(
    rows: &mut Home,
    count: &mut usize,
    favorites: &Favorites,
    n: usize,
    ip: u32,
    port: u16,
    players: i32,
    blocked: i32,
    refreshing: i32,
) -> *mut Row {
    let found = index(rows, *count, ip, port);
    if blocked != 0 || (players <= 0 && favorite(favorites, n, ip, port).is_none()) {
        if refreshing == 0
            && let Some(i) = found
        {
            remove(rows, count, i);
        }
        return null_mut();
    }
    match found {
        Some(i) => rows.get_mut(i),
        None => append(rows, count),
    }
    .map_or(null_mut(), from_mut)
}

#[unsafe(no_mangle)]
extern "C" fn rust_home_edit(
    rows: &mut Home,
    count: &mut usize,
    favorites: &Favorites,
    n: usize,
    ip: u32,
    port: u16,
    adding: i32,
) {
    match index(rows, *count, ip, port) {
        None if adding != 0 => {
            if let Some(f) = favorite(favorites, n, ip, port) {
                insert(rows, count, f);
            }
        }
        Some(i) if adding == 0 && rows.get(i).is_some_and(|r| r.players <= 0) => {
            remove(rows, count, i)
        }
        _ => {}
    }
}
