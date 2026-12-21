//! Home page wire format and menu commands. Leave Steam and file I/O to x86.
use crate::{Favorites, Row, home};
use core::ffi::{CStr, c_char};

struct Writer<'a> {
    bytes: &'a mut [u8],
    n: usize,
}

impl Writer<'_> {
    fn put(&mut self, c: u8) -> Option<()> {
        *self.bytes.get_mut(self.n)? = c;
        self.n = self.n.wrapping_add(1);
        Some(())
    }

    fn number(&mut self, value: u32) -> Option<()> {
        if value >= 10 {
            self.number(value / 10)?;
        }
        self.put(b'0' + (value % 10) as u8)
    }

    fn quoted(&mut self, text: &[u8]) -> Option<()> {
        self.put(b'"')?;
        for &c in text {
            match c {
                0 => break,
                1..=31 => continue,
                b'"' | b'\\' => self.put(b'\\')?,
                _ => {}
            }
            self.put(c)?;
        }
        self.put(b'"')
    }

    fn line(&mut self, row: &Row, fav: bool) -> Option<()> {
        self.put(b'[')?;
        self.put(b'"')?;
        let [a, b, c, d] = row.ip.to_be_bytes();
        for octet in [a, b, c] {
            self.number(octet.into())?;
            self.put(b'.')?;
        }
        self.number(d.into())?;
        self.put(b'"')?;
        for value in [
            u32::from(row.port),
            row.players as u32,
            row.max as u32,
            row.ping as u32,
            u32::from(row.modified & 1),
        ] {
            self.put(b',')?;
            self.number(value)?;
        }
        for text in [&row.name[..], &row.map[..], &row.mode[..]] {
            self.put(b',')?;
            self.quoted(text)?;
        }
        self.put(b',')?;
        self.number(fav as u32)?;
        self.put(b']')?;
        self.put(b',')?;
        self.put(b'\n')?;
        self.put(0)
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_menu_line(
    row: &Row,
    favorites: &Favorites,
    n: usize,
    out: &mut [u8; 640],
) -> i32 {
    if row.ip == 0 || row.port == 0 {
        return 0;
    }
    let fav = home::favorite(favorites, n, row.ip, row.port).is_some();
    if row.players <= 0 && !fav {
        return 0;
    }
    Writer { bytes: out, n: 0 }.line(row, fav).is_some() as i32
}

#[unsafe(no_mangle)]
extern "C" fn rust_menu_filters_fill(
    out: &mut [u8; 2048],
    has_version: i32,
    version: u32,
) -> usize {
    out.fill(0);
    out[..9].copy_from_slice(b"dedicated");
    out[256] = b'1';
    out[512..518].copy_from_slice(b"secure");
    out[768] = b'1';
    out[1024..1035].copy_from_slice(b"gametagsnor");
    out[1280..1289].copy_from_slice(b"mm:ignore");
    if has_version == 0 {
        return 3;
    }
    out[1536..1547].copy_from_slice(b"gametagsand");
    out[1792..1794].copy_from_slice(b"v:");
    let _ = Writer {
        bytes: out,
        n: 1794,
    }
    .number(version);
    4
}

// The original URL handler accepts empty octets as zero and leading zeroes.
// Keep that grammar separate from the spam-list format.
fn address(mut text: &[u8]) -> Option<(u32, u32)> {
    let mut ip = 0;
    for separator in b"...:" {
        let mut part = 0u32;
        loop {
            let (&c, rest) = text.split_first()?;
            text = rest;
            if c == *separator {
                break;
            }
            if !c.is_ascii_digit() {
                return None;
            }
            part = part.wrapping_mul(10).wrapping_add(u32::from(c - b'0'));
            if part > 255 {
                return None;
            }
        }
        ip = (ip << 8) | part;
    }
    let mut port = 0u32;
    for &c in text {
        if !c.is_ascii_digit() {
            return None;
        }
        port = port.wrapping_mul(10).wrapping_add(u32::from(c - b'0'));
        if port > 65535 {
            return None;
        }
    }
    (port != 0).then_some((ip, port))
}

// Return 0 to delegate to the game, 1 to consume an invalid local command.
// The x86 dispatcher supplies scratch space for the two favorite arguments.
#[unsafe(no_mangle)]
unsafe extern "C" fn rust_menu_command(
    url: *const c_char,
    endpoint: &mut core::mem::MaybeUninit<[u32; 2]>,
) -> i32 {
    // hook_url supplies a live, non-null C string only for the duration of this call.
    let url = unsafe { CStr::from_ptr(url) }.to_bytes();
    let (cmd, text) = if let Some(text) = url.strip_prefix(b"unfav://") {
        (2, text)
    } else if let Some(text) = url.strip_prefix(b"fav://") {
        (3, text)
    } else if url.starts_with(b"restart://") {
        return 4;
    } else if url.starts_with(b"update://") {
        return 5;
    } else if url.starts_with(b"favs://") {
        return 6;
    } else if url.starts_with(b"reload://") {
        return 7;
    } else if let Some(mode) = url.strip_prefix(b"filt://") {
        return match mode {
            b"coop" => 8,
            b"pvp" => 9,
            b"both" => 10,
            _ => 1,
        };
    } else {
        return 0;
    };
    let Some((ip, port)) = address(text) else {
        return 1;
    };
    endpoint.write([ip, port]);
    cmd
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_menu_rule(row: &mut Row, key: *const c_char, value: *const c_char) {
    // Both strings are borrowed for the duration of Steam's RulesResponded.
    let (key, value) = unsafe {
        (
            CStr::from_ptr(key).to_bytes(),
            CStr::from_ptr(value).to_bytes(),
        )
    };
    match key {
        b"mod_support" => {
            let mut number = 0u32;
            for &c in value {
                if !c.is_ascii_digit() {
                    break;
                }
                number = number.wrapping_mul(10).wrapping_add(u32::from(c - b'0'));
            }
            row.modified = (number != 0) as u8;
        }
        b"gamemode" if row.mode[0] == 0 => crate::server::copy(&mut row.mode, value),
        _ => {}
    }
}
