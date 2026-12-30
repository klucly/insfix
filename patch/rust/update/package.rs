//! Signed release metadata for the in-game offer and download.
use core::ffi::CStr;

#[derive(Clone, Copy)]
pub(super) enum Feed {
    Lan,
    Release,
    Preview,
}

pub(super) struct Manifest {
    pub version: u32,
    pub message_len: usize,
    pub size: usize,
    pub sha: [u8; 64],
    pub label: [u8; 49],
    url: [u8; 180],
}

pub(super) fn decimal(bytes: &[u8]) -> Option<u32> {
    if bytes.is_empty() || bytes.len() > 10 || matches!(bytes, [b'0', _, ..]) {
        return None;
    }
    let mut value = 0u32;
    for &c in bytes {
        if !c.is_ascii_digit() {
            return None;
        }
        value = value.checked_mul(10)?.checked_add((c - b'0').into())?;
    }
    Some(value)
}

fn field<'a>(input: &mut &'a [u8], delim: u8) -> Option<&'a [u8]> {
    let mut rest = *input;
    while let Some((&byte, tail)) = rest.split_first() {
        if byte == delim {
            let part = input.get(..input.len().checked_sub(rest.len())?)?;
            *input = tail;
            return Some(part);
        }
        rest = tail;
    }
    None
}

fn url_ok(url: &[u8]) -> bool {
    if let Some(tail) = url.strip_prefix(b"http://") {
        return tail.first().is_some_and(|&c| c != b'/');
    }
    let Some(mut tail) = url.strip_prefix(b"https://") else {
        return false;
    };
    let Some(authority) = field(&mut tail, b'/') else {
        return false;
    };
    let host = authority.split(|&c| c == b':').next().unwrap_or_default();
    if host.is_empty() || host.iter().any(|&c| c == b'@') {
        return false;
    }
    let suffix = b".githubusercontent.com";
    host.eq_ignore_ascii_case(b"github.com")
        || (host.len() > suffix.len()
            && host
                .get(host.len().wrapping_sub(suffix.len())..)
                .is_some_and(|s| s.eq_ignore_ascii_case(suffix)))
}

impl Manifest {
    pub fn parse(bytes: &[u8], feed: Feed) -> Option<Self> {
        if bytes.len() > 4096 {
            return None;
        }
        let message_len = bytes.len();
        let bytes = bytes.strip_suffix(b"\n").unwrap_or(bytes);
        let mut input = bytes.strip_prefix(b"{\"version\":")?;
        let version = decimal(field(&mut input, b',')?)?;
        input = input.strip_prefix(b"\"label\":\"")?;
        let label = field(&mut input, b'"')?;
        if label.is_empty() || label.len() > 48 || label.iter().any(|&c| c < 32 || c == b'\\') {
            return None;
        }
        input = input.strip_prefix(b",\"size\":")?;
        let size = decimal(field(&mut input, b',')?)? as usize;
        if size == 0 {
            return None;
        }
        input = input.strip_prefix(b"\"sha256\":\"")?;
        let sha: &[u8; 64] = field(&mut input, b'"')?.try_into().ok()?;
        if !sha.iter().all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'f')) {
            return None;
        }
        input = input.strip_prefix(b",\"url\":\"")?;
        let address = field(&mut input, b'"')?;
        let mut url = [0; 180];
        let channel = decimal(super::embedded(9).to_bytes())?;
        if version < channel {
            return None;
        }
        if matches!(feed, Feed::Preview) {
            let generation = decimal(
                input
                    .strip_prefix(b",\"track\":\"prerelease\",\"generation\":")?
                    .strip_suffix(b"}")?,
            )?;
            if generation != channel || version <= generation {
                return None;
            }
        } else if input != b"}" {
            return None;
        }
        if !matches!(feed, Feed::Lan) {
            let mut expected = crate::buffer::Writer {
                bytes: &mut url,
                n: 0,
            };
            expected.extend(super::embedded(10).to_bytes())?;
            expected.number(version)?;
            expected.put(b'/')?;
            expected.number(version)?;
            expected.extend(b".zip")?;
            if expected.written()? != address {
                return None;
            }
        }
        if address.len() >= url.len()
            || address.iter().any(|&c| c < 33 || c == b'\\')
            || !url_ok(address)
        {
            return None;
        }
        url.get_mut(..address.len())?.copy_from_slice(address);
        let mut title = [0; 49];
        title.get_mut(..label.len())?.copy_from_slice(label);
        Some(Self {
            version,
            message_len,
            size,
            sha: *sha,
            label: title,
            url,
        })
    }

    pub fn url(&self) -> Option<&CStr> {
        super::cstring(&self.url)
    }
}
