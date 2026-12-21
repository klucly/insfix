use crate::{FLYING, MAX, PLAYLIST, Pool, QUEUED, Row, append};
use core::ptr::{from_mut, null_mut};

// Play keys on query port. Preserve both page bindings on a repeat arrival.
#[unsafe(no_mangle)]
extern "C" fn rust_pool_find(rows: &mut Pool, count: usize, ip: u32, query: u16) -> *mut Row {
    rows.iter_mut()
        .take(count)
        .find(|r| r.ip == ip && r.query == query)
        .map_or(null_mut(), from_mut)
}

#[unsafe(no_mangle)]
extern "C" fn rust_pool_claim(rows: &mut Pool, count: &mut usize, ip: u32, query: u16) -> *mut Row {
    let found = rust_pool_find(rows, *count, ip, query);
    if !found.is_null() {
        return found;
    }
    append(rows, count).map_or(null_mut(), from_mut)
}

#[unsafe(no_mangle)]
extern "C" fn rust_pool_has_tags(rows: &Pool, count: usize) -> i32 {
    rows.iter().take(count).any(|r| r.flags & PLAYLIST != 0) as i32
}

#[repr(C)]
struct Cursors {
    head: usize,
    tail: usize,
}
type Queue = [usize; MAX];

fn advance(index: usize) -> usize {
    index.wrapping_add(1) % MAX
}

// Leave one slot empty to distinguish a full queue from an empty one.
#[unsafe(no_mangle)]
extern "C" fn rust_rules_push(q: &mut Cursors, indices: &mut Queue, row: &mut Row, index: usize) {
    if row.flags & (PLAYLIST | QUEUED | FLYING) != 0 || (row.entry == 0 && row.entry2 == 0) {
        return;
    }
    let next = advance(q.tail);
    if next != q.head
        && let Some(slot) = indices.get_mut(q.tail)
    {
        *slot = index;
        q.tail = next;
        row.flags |= QUEUED;
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_rules_rebuild(
    q: &mut Cursors,
    indices: &mut Queue,
    rows: &mut Pool,
    count: usize,
) {
    q.head = 0;
    q.tail = 0;
    for (i, row) in rows.iter_mut().take(count).enumerate() {
        row.flags &= !QUEUED;
        rust_rules_push(q, indices, row, i);
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_rules_pop(q: &mut Cursors, indices: &Queue, rows: &mut Pool) -> *mut Row {
    if q.head == q.tail {
        return null_mut();
    }
    let index = indices.get(q.head);
    q.head = advance(q.head);
    let Some(row) = index.and_then(|&i| rows.get_mut(i)) else {
        return null_mut();
    };
    row.flags &= !QUEUED;
    row
}
