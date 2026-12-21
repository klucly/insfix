//! Steam server records are byte-aligned. Only the documented fields below
//! are copied. The game retains ownership of the item throughout the call.
use crate::{PLAYLIST, Row, SEEN};
use core::mem::{MaybeUninit, offset_of, size_of};

#[repr(C)]
struct Item {
    port: [u8; 2],
    query: [u8; 2],
    ip: [u8; 4],
    ping: [u8; 4],
    responded: u8,
    reserved: MaybeUninit<u8>,
    game: [u8; 32],
    map: [u8; 32],
    description: [MaybeUninit<u8>; 70],
    players: [u8; 4],
    max: [u8; 4],
    bots: [u8; 4],
    password: u8,
    metadata: [MaybeUninit<u8>; 11],
    name: [u8; 64],
    tags: [u8; 128],
}

const _: () = {
    assert!(offset_of!(Item, map) == 0x2e);
    assert!(offset_of!(Item, players) == 0x94);
    assert!(offset_of!(Item, name) == 0xac);
    assert!(offset_of!(Item, tags) == 0xec && size_of::<Item>() == 0x16c);
};

pub(super) fn copy(dst: &mut [u8], bytes: &[u8]) {
    let mut input = bytes.iter().copied();
    if let Some((end, field)) = dst.split_last_mut() {
        for out in field {
            *out = input.next().unwrap_or(0);
            if *out == 0 {
                return;
            }
        }
        *end = 0;
    }
}

// Peeking before construction and Home use the first mode and first nonempty
// playlist. Play updates process every token, keeping a saved playlist when
// no p: was supplied. An entirely empty tag block leaves both fields alone.
fn tags(src: &[u8; 128], playlist: &mut [u8; 64], mode: &mut [u8; 32], update: bool) -> bool {
    if update && src[0] == 0 {
        return false;
    }
    let mut seen_mode = false;
    let mut seen_playlist = false;
    let mut input = &src[..];
    while let [a, b, _, ..] = input {
        let mut n = 0usize;
        for &byte in input {
            if byte == 0 || byte == b',' {
                break;
            }
            n = n.wrapping_add(1);
        }
        let Some((token, rest)) = input.split_at_checked(n) else {
            break;
        };
        let mut clipped = false;
        if *b == b':'
            && let Some(value) = token.get(2..)
        {
            match *a {
                b'g' if update || !seen_mode => {
                    copy(mode, value);
                    seen_mode = true;
                    clipped = value.len() >= mode.len();
                }
                b'p' if update || !seen_playlist => {
                    copy(playlist, value);
                    seen_playlist |= playlist[0] != 0;
                    clipped = value.len() >= playlist.len();
                }
                _ => {}
            }
        }
        let Some((&b',', tail)) = rest.split_first() else {
            break;
        };
        // The Play scanner advances once more after skipping a clipped token.
        input = if update && clipped && tail.first().is_some_and(|&c| c != 0) {
            tail.get(1..).unwrap_or_default()
        } else {
            tail
        };
    }
    if !seen_mode {
        mode[0] = 0;
    }
    seen_playlist
}

#[unsafe(no_mangle)]
extern "C" fn rust_server_tags(row: &mut Row, item: &Item) {
    if tags(&item.tags, &mut row.playlist, &mut row.mode, true) {
        row.flags |= PLAYLIST;
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_server_peek(
    item: &Item,
    playlist: &mut MaybeUninit<[u8; 64]>,
    mode: &mut MaybeUninit<[u8; 32]>,
) -> i32 {
    tags(
        &item.tags,
        playlist.write([0; 64]),
        mode.write([0; 32]),
        false,
    ) as i32
}

fn stats(row: &mut Row, item: &Item) {
    row.ping = i32::from_le_bytes(item.ping);
    row.players = i32::from_le_bytes(item.players);
    row.max = i32::from_le_bytes(item.max);
    row.bots = i32::from_le_bytes(item.bots);
    row.password = item.password;
    copy(&mut row.name, &item.name);
    copy(&mut row.map, &item.map);
}

// Ping mirrors the item into the other widget before updating the tags.
#[unsafe(no_mangle)]
extern "C" fn rust_server_stats(row: &mut Row, item: &Item) {
    stats(row, item);
}

#[unsafe(no_mangle)]
extern "C" fn rust_server_arrive(row: &mut Row, item: &Item, home: i32) {
    row.port = u16::from_le_bytes(item.port);
    row.query = u16::from_le_bytes(item.query);
    row.ip = u32::from_le_bytes(item.ip);
    stats(row, item);
    if home != 0 {
        tags(&item.tags, &mut [0; 64], &mut row.mode, false);
    } else {
        rust_server_tags(row, item);
    }
    row.flags |= SEEN;
}

// The post-constructor path takes its endpoint from the widget.
#[unsafe(no_mangle)]
extern "C" fn rust_server_refresh(row: &mut Row, item: &Item) {
    stats(row, item);
    rust_server_tags(row, item);
}

#[unsafe(no_mangle)]
extern "C" fn rust_server_restore(item: &mut Item, row: &Row) {
    item.port = row.port.to_le_bytes();
    item.query = row.query.to_le_bytes();
    item.ip = row.ip.to_le_bytes();
    item.ping = row.ping.to_le_bytes();
    item.responded = 1;
    item.players = row.players.to_le_bytes();
    item.max = row.max.to_le_bytes();
    item.bots = row.bots.to_le_bytes();
    item.password = row.password;
    copy(&mut item.game, b"insurgency");
    copy(&mut item.map, &row.map);
    copy(&mut item.name, &row.name);

    let mut out = item.tags.iter_mut();
    let mut comma = false;
    let mut add = |prefix: &[u8], data: &[u8]| {
        if comma && let Some(c) = out.next() {
            *c = b',';
        }
        comma = true;
        for &byte in prefix.iter().chain(data).take_while(|&&c| c != 0) {
            if let Some(c) = out.next() {
                *c = byte;
            }
        }
    };
    if row.mode[0] != 0 {
        add(b"g:", &row.mode[..31]);
    }
    if row.playlist[0] != 0 {
        add(b"p:", &row.playlist[..63]);
    }
    if row.modified != 0 {
        add(b"pure:0", &[]);
    }
    if let Some(c) = out.next() {
        *c = 0;
    }
}
