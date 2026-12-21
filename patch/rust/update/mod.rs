//! Portable updater. Only verified messages supply update metadata or news.
//! Each entry is synchronous on the worker selected by upd_win.c.
mod files;
mod host;
mod package;
pub(crate) mod spam;
mod transport;

use crate::buffer::{Writer, cstring};
use core::ffi::{CStr, c_char};
use host::Host;
use package::Manifest;

unsafe extern "C" {
    fn upd_version() -> u32;
    fn upd_string(which: u32) -> *const c_char;
    fn upd_verify(msg: *const u8, n: usize, signature: *const u8, len: usize) -> i32;
    fn upd_digest(data: *const u8, n: usize, hex: *const u8) -> i32;
    fn upd_resource(which: u32, size: *mut usize) -> *const u8;
}

fn embedded(which: u32) -> &'static CStr {
    // upd.c returns a generated, static C string for every selector.
    unsafe { CStr::from_ptr(upd_string(which)) }
}

fn terminated(bytes: &[u8]) -> Option<&[u8]> {
    cstring(bytes).map(CStr::to_bytes)
}

fn verified(msg: &[u8], signature: &[u8]) -> bool {
    // The original verifier reads exactly the two borrowed byte ranges.
    unsafe { upd_verify(msg.as_ptr(), msg.len(), signature.as_ptr(), signature.len()) == 0 }
}

#[repr(C)]
struct News {
    url: [u8; 220],
    sig: [u8; 220],
}
const _: () = assert!(size_of::<News>() == 440);

fn join<'a>(out: &'a mut [u8], mut base: &[u8], name: &[u8]) -> Option<&'a CStr> {
    while let [rest @ .., b'/'] = base {
        base = rest;
    }
    let mut w = Writer { bytes: out, n: 0 };
    w.extend(base)?;
    w.extend(name)?;
    w.put(0)?;
    cstring(out)
}

#[derive(Clone, Copy)]
enum Failure {
    Offline,
    Rejected,
}

fn try_source(
    host: &Host,
    scratch: &mut [u8],
    url: &CStr,
    sig: &CStr,
) -> Result<Manifest, Failure> {
    let (data, assertion) = scratch
        .split_at_mut_checked(4096)
        .ok_or(Failure::Rejected)?;
    let msg = host.fetch(url, data).ok_or(Failure::Offline)?;
    let signature = host.fetch(sig, assertion).ok_or(Failure::Offline)?;
    if !verified(msg, signature) {
        return Err(Failure::Rejected);
    }
    Manifest::parse(msg).ok_or(Failure::Rejected)
}

// A valid LAN offer always wins, including a version already installed.
// Only the successful source can publish its associated news endpoints.
fn load_manifest(host: &Host, scratch: &mut [u8], news: &mut News) -> Result<Manifest, Failure> {
    let mut failure = Failure::Offline;
    let (mut address, mut a, mut b) = ([0; 180], [0; 220], [0; 220]);
    if let Some(base) = host.discover(&mut address)
        && let Some(url) = join(&mut a, base, b"/manifest.json")
        && let Some(sig) = join(&mut b, base, b"/manifest.json.insig")
    {
        match try_source(host, scratch, url, sig) {
            Ok(man) => {
                let _ = join(&mut news.url, base, b"/news.json");
                let _ = join(&mut news.sig, base, b"/news.json.insig");
                return Ok(man);
            }
            Err(reason) => failure = reason,
        }
    }
    let man = try_source(host, scratch, embedded(1), embedded(2)).map_err(|e| match e {
        Failure::Offline => failure,
        _ => e,
    })?;
    let _ = join(&mut news.url, b"", embedded(3).to_bytes());
    let _ = join(&mut news.sig, b"", embedded(4).to_bytes());
    Ok(man)
}

fn pull_news(host: &Host, source: &News) -> Option<()> {
    let url = cstring(&source.url)?;
    let sig = cstring(&source.sig)?;
    if url.is_empty() || sig.is_empty() {
        return None;
    }
    let mut buf = host.allocate(32768 + 2048)?;
    let (data, assertion) = buf.bytes().split_at_mut_checked(32768)?;
    let body = host.fetch(url, data)?;
    if body.len() < 10 || !body.starts_with(b"{\"posts\":") {
        return None;
    }
    let signature = host.fetch(sig, assertion)?;
    if !verified(body, signature) {
        return None;
    }
    let mut output = host.allocate(body.len().checked_mul(2)?.checked_add(80)?)?;
    let mut w = Writer {
        bytes: output.bytes(),
        n: 0,
    };
    w.extend(b"window.ANNOUNCEMENTS_RAW=\"")?;
    for &c in body {
        match c {
            b'"' | b'\\' => {
                w.put(b'\\')?;
                w.put(c)?;
            }
            b'\n' => w.extend(b"\\n")?,
            b'\r' => w.extend(b"\\r")?,
            32..=126 => w.put(c)?,
            _ => return None,
        }
    }
    w.extend(b"\";\n")?;
    host.write(br"\html\announcements.js", w.written()?)
}

#[unsafe(no_mangle)]
extern "C" fn rust_news_run(host: &Host, source: Option<&News>) {
    if let Some(source) = source {
        let _ = pull_news(host, source);
    }
}

const STATUS: &[u8] = br"\html\update_status.js";

fn status(host: &Host, state: &[u8], label: Option<&[u8]>) -> Option<()> {
    let mut bytes = [0; 256];
    let mut w = Writer {
        bytes: &mut bytes,
        n: 0,
    };
    w.extend(b"window.PATCH_VER=")?;
    w.number(unsafe { upd_version() })?;
    w.extend(b";\nwindow.PATCH_LABEL=\"")?;
    w.extend(label.unwrap_or_else(|| embedded(0).to_bytes()))?;
    w.extend(b"\";\nwindow.UPDATE_STATE=\"")?;
    w.extend(state)?;
    w.extend(b"\";\n")?;
    host.write(STATUS, w.written()?)
}

#[unsafe(no_mangle)]
extern "C" fn rust_upd_run(
    host: Option<&Host>,
    full: i32,
    pending: Option<&mut core::mem::MaybeUninit<News>>,
) -> i32 {
    let Some(host) = host.filter(|h| h.ready()) else {
        return -1;
    };
    if full == 0 {
        match files::swap(host) {
            Some(0) => {}
            Some(rc) => {
                let _ = status(host, b"ready", None);
                return rc;
            }
            None => {
                let _ = status(host, b"fail", None);
                return -1;
            }
        }
    } else {
        let _ = status(host, b"busy", None);
    }
    let Some(mut buf) = host.allocate(4096 + 2048) else {
        let _ = status(host, b"fail", None);
        return -1;
    };
    let mut source = News {
        url: [0; 220],
        sig: [0; 220],
    };
    let result = load_manifest(host, buf.bytes(), &mut source);
    drop(buf);
    let man = match result {
        Ok(man) => man,
        Err(Failure::Offline) => {
            let _ = status(host, b"down", None);
            return 0;
        }
        Err(Failure::Rejected) => {
            let _ = status(host, b"fail", None);
            if full != 0 {
                files::cleanup(host, false);
            }
            return -1;
        }
    };
    if let Some(pending) = pending {
        pending.write(source);
    }
    if man.version <= unsafe { upd_version() } {
        let _ = status(host, b"same", None);
        return 0;
    }
    let offered = terminated(&man.label);
    if full == 0 {
        let _ = status(host, b"idle", offered);
        return 0;
    }
    let _ = status(host, b"busy", offered);
    let mut wrote_dll = false;
    match files::download(host, &man, &mut wrote_dll) {
        Some(rc @ (1 | 2)) => {
            let _ = status(host, b"ready", offered);
            rc
        }
        _ => {
            let _ = status(host, b"fail", offered);
            files::cleanup(host, wrote_dll);
            -1
        }
    }
}
