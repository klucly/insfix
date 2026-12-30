//! Synchronous UI helpers. No widget, sound or command pointer is retained.
use core::ffi::{CStr, c_char};
use core::mem::MaybeUninit;

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_option_command(text: *const c_char) -> i32 {
    // Both page hooks supply the game's non-null, terminated command.
    match unsafe { CStr::from_ptr(text) }.to_bytes() {
        b"SpamOff" => 1,
        b"SpamOn" => 2,
        b"SpamToggle" => 3,
        b"BtnInsFix" => 4,
        b"InsFixRelease" => 5,
        b"InsFixPrerelease" => 6,
        _ => 0,
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_voice_path(path: *const u8, capacity: usize) -> i32 {
    // The game either returns its own terminated name or writes the 260-byte
    // caller buffer. The old scanner considered starts at offsets 0..=254.
    let mut len = 0;
    for i in 0..capacity.min(266) {
        if unsafe { *path.add(i) } == 0 {
            break;
        }
        len = i + 1;
    }
    // Only the prefix inspected above is initialized.
    let bytes = unsafe { core::slice::from_raw_parts(path, len) };
    bytes
        .windows(12)
        .any(|p| p == b"player/voice" || p == b"player\\voice") as i32
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_version_label(text: &mut [MaybeUninit<u8>; 64], suffix: *const c_char) {
    // The original frame holds up to 63 initialized bytes or a shorter
    // terminated version string. The rest of the buffer may be unwritten.
    let mut appending = false;
    let mut tag = unsafe { CStr::from_ptr(suffix) }.to_bytes().iter();
    for dst in &mut text[..63] {
        if !appending && unsafe { dst.assume_init() } != 0 {
            continue;
        }
        appending = true;
        let Some(&c) = tag.next() else {
            dst.write(0);
            return;
        };
        dst.write(c);
    }
    text[63].write(0);
}

// Populate only the fields used by the native paint tail. Keep a real
// summary's rank, tier and all other service fields intact.
#[unsafe(no_mangle)]
extern "C" fn rust_profile_totals(
    out: &mut [MaybeUninit<[u8; 4]>; 13],
    pvp_kills: u32,
    coop_kills: u32,
    pvp_captures: u32,
    coop_captures: u32,
) {
    out[0x30 / 4].write(pvp_kills.to_le_bytes());
    out[0x10 / 4].write(coop_kills.to_le_bytes());
    out[0x2c / 4].write(pvp_captures.to_le_bytes());
    out[0x0c / 4].write(coop_captures.to_le_bytes());
}

// Assembly strings can be at odd offsets. Treat UTF-16 units as byte pairs
// to avoid alignment assumptions. Only the OS-reported prefix is initialized.
type Unit = [u8; 2];

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_module_path(
    path: *mut MaybeUninit<Unit>,
    n: usize,
    suffix: *const Unit,
    marker: i32,
) -> i32 {
    let (capacity, limit, maximum) = if marker != 0 {
        (520, 489, 40)
    } else {
        (512, 290, 80)
    };
    if n == 0 || n >= limit {
        return 0;
    }
    // Caller passes pathbuf or the options stack buffer and an inline suffix.
    let path = unsafe { core::slice::from_raw_parts_mut(path, capacity) };
    let Some(prefix) = path.get(..n) else {
        return 0;
    };
    let mut start = 1;
    for (index, word) in prefix.iter().enumerate() {
        if matches!(unsafe { word.assume_init() }, [b'\\' | b'/', 0]) {
            start = index.wrapping_add(1);
        }
    }
    let Some(tail) = path.get_mut(start..) else {
        return 0;
    };
    for (i, dst) in tail.iter_mut().enumerate() {
        let word = if i == maximum {
            [0; 2]
        } else {
            unsafe { *suffix.add(i) }
        };
        dst.write(word);
        if word == [0; 2] {
            return 1;
        }
    }
    0
}
