//! The UI reads one bank while the worker prepares and publishes the other.
//! All words have the same size and alignment as the original dword layout.
use super::{host::Host, package::decimal};
use core::mem::{MaybeUninit, offset_of, size_of};
use core::sync::atomic::{
    AtomicU32,
    Ordering::{Acquire, Relaxed, Release},
};

const CAP: usize = 256;
const BODY: usize = 65536;
const CACHE: &[u8] = br"\cfg\insfix_spam.list";

#[repr(C)]
pub(crate) struct State {
    current: AtomicU32,
    counts: [AtomicU32; 2],
    banks: [[AtomicU32; CAP]; 2],
    enabled: AtomicU32,
}

const _: () = {
    assert!(size_of::<State>() == 2064 && offset_of!(State, enabled) == 2060);
};

fn ipv4(line: &[u8]) -> Option<u32> {
    let mut parts = line.split(|&c| c == b'.');
    let mut ip = 0u32;
    for _ in 0..4 {
        let octet = decimal(parts.next()?)?;
        if octet > 255 {
            return None;
        }
        ip = (ip << 8) | octet;
    }
    parts.next().is_none().then_some(ip)
}

fn trim(mut line: &[u8]) -> &[u8] {
    while let [b' ' | b'\t', rest @ ..] = line {
        line = rest;
    }
    while let [rest @ .., b' ' | b'\t'] = line {
        line = rest;
    }
    line
}

// Preserve the first cap distinct nonzero addresses, in ascending order.
// Only the initialized prefix of the caller's output buffer is read.
fn parse<'a>(out: &'a mut [MaybeUninit<u32>], text: &[u8]) -> Option<&'a [u32]> {
    let mut count = 0;
    let mut bad = false;
    for line in text.split(|&c| matches!(c, b'\r' | b'\n')) {
        let line = trim(line);
        if line.is_empty() || line.first() == Some(&b'#') {
            continue;
        }
        let Some(ip) = ipv4(line) else {
            bad = true;
            continue;
        };
        if ip == 0 || count >= out.len() {
            continue;
        }
        let mut value = ip;
        for slot in out.get_mut(..count)? {
            // All count preceding slots were written by the append below.
            let old = unsafe { slot.assume_init_mut() };
            if *old == value {
                value = 0;
                break;
            }
            if *old > value {
                core::mem::swap(old, &mut value);
            }
        }
        if value != 0 {
            out.get_mut(count)?.write(value);
            count = count.wrapping_add(1);
        }
    }
    if bad && count == 0 {
        return None;
    }
    // The initialized prefix contains exactly count dwords.
    Some(unsafe { core::slice::from_raw_parts(out.as_ptr().cast(), count) })
}

impl State {
    pub(crate) fn hit(&self, ip: u32) -> bool {
        if ip == 0 || self.enabled.load(Relaxed) == 0 {
            return false;
        }
        let bank = self.current.load(Acquire) as usize;
        let Some(count) = self.counts.get(bank) else {
            return false;
        };
        let n = count.load(Relaxed) as usize;
        let Some(rows) = self.banks.get(bank).and_then(|v| v.get(..n)) else {
            return false;
        };
        rows.binary_search_by_key(&ip, |v| v.load(Relaxed)).is_ok()
    }

    fn publish(&self, body: &[u8]) -> Option<usize> {
        let mut tmp = [MaybeUninit::uninit(); CAP];
        let addresses = parse(&mut tmp, body)?;
        let bank = ((self.current.load(Relaxed) ^ 1) & 1) as usize;
        for (dst, &ip) in self.banks[bank].iter().zip(addresses) {
            dst.store(ip, Relaxed);
        }
        self.counts[bank].store(addresses.len() as u32, Relaxed);
        self.current.store(bank as u32, Release);
        Some(addresses.len())
    }

    fn refresh(&self, host: &Host, cached: bool) -> Option<()> {
        let mut buf = host.allocate(BODY)?;
        let bytes = if cached {
            host.read(CACHE, buf.bytes()).filter(|b| !b.is_empty())?
        } else {
            host.fetch(
                c"https://content.hl2dm.org/spamfilter/RogueIPs.txt",
                buf.bytes(),
            )?
        };
        self.publish(bytes)?;
        if !cached {
            let _ = host.write(CACHE, bytes);
        }
        Some(())
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_spam_boot(host: Option<&Host>, state: Option<&State>, boot: i32) {
    let (Some(host), Some(state)) = (host, state) else {
        return;
    };
    if !host.can_fetch() {
        return;
    }
    if boot != 0 {
        let off = host
            .read(br"\cfg\insfix_spam.cfg", &mut [0; 8])
            .is_some_and(|b| b.first() == Some(&b'0'));
        state.enabled.store(u32::from(!off), Relaxed);
        if off {
            return;
        }
        if host.can_read() {
            let _ = state.refresh(host, true);
        }
    }
    if state.refresh(host, false).is_some() || boot != 0 {
        return;
    }
    let bank = state.current.load(Acquire) as usize;
    if host.can_read() && state.counts.get(bank).is_some_and(|v| v.load(Relaxed) == 0) {
        let _ = state.refresh(host, true);
    }
}

#[unsafe(no_mangle)]
extern "C" fn rust_spam_hit(ip: u32, state: Option<&State>) -> i32 {
    state.is_some_and(|s| s.hit(ip)) as i32
}

// C supplies a body readable for n bytes, or a null pointer for an empty body.
unsafe fn input<'a>(body: *const u8, n: usize) -> Option<&'a [u8]> {
    if n == 0 {
        return Some(&[]);
    }
    if body.is_null() || n > isize::MAX as usize {
        return None;
    }
    Some(unsafe { core::slice::from_raw_parts(body, n) })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_spam_parse(
    dst: *mut MaybeUninit<u32>,
    cap: usize,
    body: *const u8,
    n: usize,
) -> i32 {
    if dst.is_null() || cap == 0 || cap > isize::MAX as usize / 4 {
        return -1;
    }
    let Some(bytes) = (unsafe { input(body, n) }) else {
        return -1;
    };
    // Caller supplies cap writable dwords separate from the input body.
    let out = unsafe { core::slice::from_raw_parts_mut(dst, cap) };
    parse(out, bytes).map_or(-1, |v| v.len() as i32)
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_spam_publish(state: Option<&State>, body: *const u8, n: usize) -> i32 {
    let (Some(state), Some(bytes)) = (state, unsafe { input(body, n) }) else {
        return -1;
    };
    state.publish(bytes).map_or(-1, |count| count as i32)
}
