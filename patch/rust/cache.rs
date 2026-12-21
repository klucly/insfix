use crate::{EMPTY, PLAYLIST, Row};

// The file adapter supplies the same scratch buffer for both versions.
// Never read beyond byte 191 of SBX1 or persist widget addresses and flags.
type Record = [u8; 224];

fn field(dst: &mut [u8], src: &[u8]) {
    let n = dst.len().saturating_sub(1);
    for (out, &byte) in dst.iter_mut().take(n).zip(src) {
        if byte == 0 {
            break;
        }
        *out = byte;
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_browser_decode(row: &mut Row, record: &Record, width: usize) {
    let word =
        |i: usize| i32::from_le_bytes([record[i], record[i + 1], record[i + 2], record[i + 3]]);
    *row = EMPTY;
    row.ip = word(0) as u32;
    row.port = u16::from_le_bytes([record[4], record[5]]);
    row.query = u16::from_le_bytes([record[6], record[7]]);
    row.ping = word(8);
    row.players = word(12);
    row.max = word(16);
    row.bots = word(20);
    row.password = record[24];
    row.official = record[25];
    row.modified = record[26];
    field(&mut row.name, &record[28..92]);
    field(&mut row.map, &record[92..124]);
    field(&mut row.playlist, &record[124..188]);
    if width == 224 {
        field(&mut row.mode, &record[192..224]);
    }
    if row.playlist[0] != 0 {
        row.flags = PLAYLIST;
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_browser_encode(record: &mut Record, row: &Row) {
    record.fill(0);
    record[..4].copy_from_slice(&row.ip.to_le_bytes());
    record[4..6].copy_from_slice(&row.port.to_le_bytes());
    record[6..8].copy_from_slice(&row.query.to_le_bytes());
    record[8..12].copy_from_slice(&row.ping.to_le_bytes());
    record[12..16].copy_from_slice(&row.players.to_le_bytes());
    record[16..20].copy_from_slice(&row.max.to_le_bytes());
    record[20..24].copy_from_slice(&row.bots.to_le_bytes());
    record[24] = row.password;
    record[25] = row.official;
    record[26] = row.modified;
    field(&mut record[28..92], &row.name);
    field(&mut record[92..124], &row.map);
    field(&mut record[124..188], &row.playlist);
    field(&mut record[192..224], &row.mode);
}
