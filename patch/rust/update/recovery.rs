//! Only recover after a launch failure. Authenticate this game's entire
//! receipt before interpreting the narrow ZIP format written by publish.py.
use super::{Feed, Host, Manifest, upd_digest, upd_version, verified};

fn word(data: &[u8]) -> Option<usize> {
    Some(u32::from_le_bytes(data.get(..4)?.try_into().ok()?) as usize)
}

fn member(mut zip: &[u8]) -> Option<&[u8]> {
    // Only stored entries, with no flags, descriptors, or ZIP64 extras.
    // The helper is the last local entry in every supported archive.
    for _ in 0..4100 {
        let (header, rest) = zip.split_at_checked(30)?;
        if !header.starts_with(b"PK\x03\x04")
            || word(header.get(6..)?)? != 0
            || header.get(28..)? != [0, 0]
        {
            return None;
        }
        let size = word(header.get(18..)?)?;
        if size != word(header.get(22..)?)? {
            return None;
        }
        let len = u16::from_le_bytes(header.get(26..28)?.try_into().ok()?) as usize;
        let (name, rest) = rest.split_at_checked(len)?;
        let (image, rest) = rest.split_at_checked(size)?;
        if name == b"InsFix.exe" {
            return (image.starts_with(b"MZ")
                && size <= 32 << 20
                && rest.starts_with(b"PK\x01\x02"))
            .then_some(image);
        }
        zip = rest;
    }
    None
}

fn image(receipt: &[u8]) -> Option<&[u8]> {
    let n = word(receipt)?;
    if n > 4096 {
        return None;
    }
    let (msg, rest) = receipt.get(4..)?.split_at_checked(n)?;
    let (sig, zip) = rest.split_at_checked(153)?;
    if !verified(msg, sig) {
        return None;
    }
    // An opt-out does not invalidate a previously installed prerelease.
    let man = Manifest::parse(msg, Feed::Lan).or_else(|| Manifest::parse(msg, Feed::Preview))?;
    if man.version != unsafe { upd_version() }
        || zip.len() != man.size
        || unsafe { upd_digest(zip.as_ptr(), zip.len(), man.sha.as_ptr()) } != 0
    {
        return None;
    }
    member(zip)
}

pub(super) fn launch(host: &Host, enabled: bool, revision: u32) -> Option<()> {
    match host.launch(&[])? {
        0 => return Some(()),
        1 => (),
        _ => return None,
    }
    // Keep a hard limit on the 32-bit client's exceptional recovery path.
    // Larger releases can still be restored with the streaming offline tool.
    let mut buf = host.allocate(64 << 20)?;
    let exe = image(host.state(true, buf.bytes())?)?;
    if revision != host.revision() || enabled != host.previews() {
        return None;
    }
    (host.launch(exe)? == 0).then_some(())
}
