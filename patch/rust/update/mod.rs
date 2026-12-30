//! Portable updater. Only verified messages supply update metadata or news.
//! Each entry is synchronous on the worker selected by upd_win.c.
mod files;
mod host;
mod package;
mod recovery;
pub(crate) mod spam;
mod transport;

use crate::buffer::{Writer, cstring};
use core::ffi::{CStr, c_char};
use host::Host;
use package::{Feed, Manifest};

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
    MissingPreview,
    Offline,
    Rejected,
}

fn try_source(
    host: &Host,
    scratch: &mut [u8],
    url: &CStr,
    sig: &CStr,
    feed: Feed,
) -> Result<Manifest, Failure> {
    let (data, assertion) = scratch
        .split_at_mut_checked(4096)
        .ok_or(Failure::Rejected)?;
    // Only an absent optional manifest can mean no prerelease. An absent
    // signature for a manifest we received is still a failed check.
    let msg = host
        .fetch_status(url, data)
        .map_err(|code| match (feed, code) {
            (Feed::Preview, 404) => Failure::MissingPreview,
            _ => Failure::Offline,
        })?;
    let signature = host.fetch(sig, assertion).ok_or(Failure::Offline)?;
    if !verified(msg, signature) {
        return Err(Failure::Rejected);
    }
    Manifest::parse(msg, feed).ok_or(Failure::Rejected)
}

enum Check {
    Complete,
    NoPreview,
    Limited,
}

// A valid LAN offer always wins, including a version already installed.
// Otherwise check the separately signed GitHub feed even without a release.
fn load_manifest(
    host: &Host,
    scratch: &mut [u8],
    news: &mut News,
    enabled: bool,
) -> Result<(Manifest, Check), Failure> {
    let mut failure = Failure::Offline;
    let (mut address, mut a, mut b) = ([0; 180], [0; 220], [0; 220]);
    if let Some(base) = host.discover(&mut address)
        && let Some(url) = join(&mut a, base, embedded(5).to_bytes())
        && let Some(sig) = join(&mut b, base, embedded(6).to_bytes())
    {
        match try_source(host, scratch, url, sig, Feed::Lan) {
            Ok(man) => {
                let _ = join(&mut news.url, base, b"/news.json");
                let _ = join(&mut news.sig, base, b"/news.json.insig");
                return Ok((man, Check::Complete));
            }
            Err(reason) => failure = reason,
        }
    }
    let _ = join(&mut news.url, b"", embedded(3).to_bytes());
    let _ = join(&mut news.sig, b"", embedded(4).to_bytes());
    let stable = try_source(host, scratch, embedded(1), embedded(2), Feed::Release).map_err(
        |e| match e {
            Failure::Offline => failure,
            _ => e,
        },
    )?;
    // Preserve both signed stable documents while trying the optional feed.
    if !enabled {
        return Ok((stable, Check::Complete));
    }
    let Some(mut other) = host.allocate(scratch.len()) else {
        return Ok((stable, Check::Limited));
    };
    let mut fallback = Check::NoPreview;
    for _ in 0..2 {
        match try_source(host, other.bytes(), embedded(7), embedded(8), Feed::Preview) {
            Ok(preview) => {
                if preview.version == stable.version {
                    return Err(Failure::Rejected);
                }
                if preview.version > stable.version {
                    for (dest, src) in scratch.iter_mut().zip(other.bytes()) {
                        *dest = *src;
                    }
                    return Ok((preview, Check::Complete));
                }
                return Ok((stable, Check::Complete));
            }
            Err(Failure::MissingPreview) => (),
            Err(_) => fallback = Check::Limited,
        }
    }
    Ok((stable, fallback))
}

fn store_news(host: &Host, path: &[u8], bytes: &[u8]) -> Option<()> {
    // Never expose a partial script to the running Home page.
    let tmp = br"\html\announcements.tmp";
    host.write(tmp, bytes)?;
    host.rename(tmp, path).or_else(|| {
        let _ = host.delete(tmp);
        None
    })
}

fn pull_news(host: &Host, source: &News) -> Option<()> {
    let url = cstring(&source.url)?;
    let sig = cstring(&source.sig)?;
    if url.is_empty() || sig.is_empty() {
        return None;
    }
    // Older feeds are signed directly. For larger ones, authenticate the
    // length before allocating anything proportional to the response.
    let mut signed = [0; 73 + 153];
    let signature = host.fetch(sig, &mut signed)?;
    let (size, digest) = if signature.len() == 153 {
        (32 * 1024, None)
    } else {
        let (header, assertion) = signature.split_at_checked(73)?;
        let header = header.strip_suffix(b"\n")?;
        let fields = header.strip_prefix(b"IFN1")?;
        if !verified(signature.get(..73)?, assertion) {
            return None;
        }
        let (length, hash) = fields.split_at_checked(4)?;
        (
            u32::from_le_bytes(length.try_into().ok()?) as usize,
            Some(hash),
        )
    };
    let out_size = size.checked_mul(2)?.checked_add(80)?;
    let mut buf = host.allocate(size)?;
    let body = host.fetch(url, buf.bytes())?;
    if body.len() < 10 || !body.starts_with(b"{\"posts\":") {
        return None;
    }
    if let Some(hash) = digest {
        // The signed header has exactly 64 bytes after the length field.
        if body.len() != size || unsafe { upd_digest(body.as_ptr(), size, hash.as_ptr()) } != 0 {
            return None;
        }
    } else if !verified(body, signature) {
        return None;
    }
    let mut output = host.allocate(out_size)?;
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
    store_news(host, br"\html\announcements.js", w.written()?)?;

    // Home polls a short revision token, never the entire history.
    w.n = 0;
    w.extend(b"window.ANNOUNCEMENTS_REV=\"")?;
    for &byte in signature.iter().rev().take(12) {
        w.put(b'a' + (byte >> 4))?;
        w.put(b'a' + (byte & 15))?;
    }
    w.extend(b"\";\n")?;
    store_news(host, br"\html\announcements_rev.js", w.written()?)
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
    w.extend(b"\";\nwindow.UPDATE_TRACK=\"")?;
    w.extend(if host.previews() {
        b"Prerelease"
    } else {
        b"Release"
    })?;
    w.extend(b"\";\nwindow.INSTALLED_LABEL=\"")?;
    w.extend(embedded(0).to_bytes())?;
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
    let revision = host.start_revision(full != 0);
    if revision != host.revision() {
        let _ = status(host, b"idle", None);
        return 0;
    }
    if full != 0 {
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
    let enabled = host.previews();
    let result = load_manifest(host, buf.bytes(), &mut source, enabled);
    if revision != host.revision() || enabled != host.previews() {
        let _ = status(host, b"idle", None);
        return 0;
    }
    if let Some(pending) = pending {
        pending.write(source);
    }
    let (man, check) = match result {
        Ok(man) => man,
        Err(Failure::Offline | Failure::MissingPreview) => {
            let _ = status(host, b"down", None);
            return 0;
        }
        Err(Failure::Rejected) => {
            let _ = status(host, b"fail", None);
            return -1;
        }
    };
    if man.version <= unsafe { upd_version() } {
        // A table of three string pointers would need absolute relocations.
        let _ = match check {
            Check::Complete => status(host, b"same", None),
            Check::NoPreview => status(host, b"no_preview", None),
            Check::Limited => status(host, b"limited", None),
        };
        return 0;
    }
    let offered = terminated(&man.label);
    if full == 0 {
        let _ = status(host, b"idle", offered);
        return 0;
    }
    let _ = status(host, b"busy", offered);
    if files::download(host, &man, buf.bytes()).is_none() {
        let _ = status(host, b"fail", offered);
        return -1;
    }
    if revision != host.revision() || enabled != host.previews() {
        files::cancel(host);
        let _ = status(host, b"idle", None);
        return 0;
    }
    if recovery::launch(host, enabled, revision).is_none() {
        files::cancel(host);
        let _ = status(host, b"helper", offered);
        return -1;
    }
    let _ = status(host, b"queued", offered);
    1
}
