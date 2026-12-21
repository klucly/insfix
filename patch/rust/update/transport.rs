//! Convert URLs for WinHTTP and read the address field of a discovery reply.
//! Source selection and manifest policy stay in the caller.
use core::ffi::{CStr, c_char};
use core::mem::MaybeUninit;

fn wide(out: &mut [MaybeUninit<u16>], text: &[u8]) -> Option<()> {
    let mut dst = out.iter_mut();
    for &byte in text {
        if !byte.is_ascii_graphic() {
            return None;
        }
        dst.next()?.write(byte.into());
    }
    dst.next()?.write(0);
    Some(())
}

fn split(
    url: &[u8],
    host: &mut [MaybeUninit<u16>],
    path: &mut [MaybeUninit<u16>],
) -> Option<(u16, bool)> {
    let (rest, secure) = if let Some(rest) = url.strip_prefix(b"https://") {
        (rest, true)
    } else {
        (url.strip_prefix(b"http://")?, false)
    };
    let slash = rest.iter().position(|&c| c == b'/')?;
    let (authority, resource) = rest.split_at_checked(slash)?;
    let mut parts = authority.splitn(2, |&c| c == b':');
    let name = parts.next()?;
    if name.is_empty() || name.iter().any(|&byte| byte == b'@') {
        return None;
    }
    let mut port = if secure { 443 } else { 80 };
    if let Some(digits) = parts.next() {
        // Unlike manifest numbers, explicit ports allow leading zeros.
        port = 0u16;
        for &byte in digits {
            if !byte.is_ascii_digit() {
                return None;
            }
            port = port.checked_mul(10)?.checked_add((byte - b'0').into())?;
        }
        if port == 0 {
            return None;
        }
    }
    wide(host, name)?;
    wide(path, resource)?;
    Some((port, secure))
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_upd_split_url(
    url: *const c_char,
    host: &mut [MaybeUninit<u16>; 128],
    path: &mut [MaybeUninit<u16>; 200],
    port: &mut u32,
    secure: &mut i32,
) -> i32 {
    // w_fetch supplies a terminated URL and two independent stack buffers.
    let bytes = unsafe { CStr::from_ptr(url) }.to_bytes();
    let Some((number, tls)) = split(bytes, host, path) else {
        return -1;
    };
    *port = number.into();
    *secure = tls.into();
    0
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_upd_beacon(data: *const u8, len: usize, dst: *mut u8, cap: usize) -> i32 {
    // w_discover passes the exact byte count returned by recvfrom and a
    // separate output region. A reply need not have a terminating NUL.
    let packet = unsafe { core::slice::from_raw_parts(data, len) };
    let Some(rest) = packet.strip_prefix(b"INSFIX ") else {
        return 1;
    };
    let n = rest.iter().take_while(|c| c.is_ascii_graphic()).count();
    if !rest.starts_with(b"http://") || n < 12 || n >= cap {
        return 1;
    }
    unsafe {
        core::ptr::copy_nonoverlapping(rest.as_ptr(), dst, n);
        dst.add(n).write(0);
    }
    0
}
