//! Parsing of the signed manifest and stored ZIP members. The caller verifies
//! the signature before parsing and the complete archive digest before use.
use core::ffi::CStr;

const ZIP_CAP: usize = 12 * 1024 * 1024;
pub(super) struct Manifest {
    pub version: u32,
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
    pub fn parse(bytes: &[u8]) -> Option<Self> {
        if bytes.len() > 4096 {
            return None;
        }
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
        if size == 0 || size > ZIP_CAP {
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
        if input != b"}"
            || address.len() >= url.len()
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

pub(super) struct Package<'a> {
    pub dll: &'a [u8],
    pub html: &'a [u8],
    pub resources: [Option<&'a [u8]>; 3],
}

fn take<'a>(bytes: &mut &'a [u8], n: usize) -> Option<&'a [u8]> {
    let (size, rest) = bytes.split_at_checked(n)?;
    *bytes = rest;
    Some(size)
}

impl<'a> Package<'a> {
    pub fn parse(mut bytes: &'a [u8]) -> Option<Self> {
        let (mut dll, mut html, mut resources) = (None, None, [None; 3]);
        while bytes.len() >= 4 {
            let sig = u32::from_le_bytes(take(&mut bytes, 4)?.try_into().ok()?);
            match sig {
                0x02014b50 | 0x06054b50 => break,
                0x04034b50 => {}
                _ => return None,
            }
            let h: &[u8; 26] = take(&mut bytes, 26)?.try_into().ok()?;
            let flags = u16::from_le_bytes([h[2], h[3]]);
            let method = u16::from_le_bytes([h[4], h[5]]);
            let size = u32::from_le_bytes([h[14], h[15], h[16], h[17]]) as usize;
            let unpacked = u32::from_le_bytes([h[18], h[19], h[20], h[21]]) as usize;
            let name_len = u16::from_le_bytes([h[22], h[23]]) as usize;
            let extra_len = u16::from_le_bytes([h[24], h[25]]) as usize;
            if flags & !0x800 != 0
                || method != 0
                || size != unpacked
                || !(1..=128).contains(&name_len)
            {
                return None;
            }
            // Exact names also exclude separators, control characters and
            // parent components outside the five supported relative paths.
            let name = take(&mut bytes, name_len)?;
            take(&mut bytes, extra_len)?;
            let data = take(&mut bytes, size)?;
            let (slot, cap) = match name {
                b"bin/client.dll" => (&mut dll, ZIP_CAP),
                b"html/news_home.html" => (&mut html, 256 * 1024),
                b"custom/insfix/resource/ui/gameui/basemodpanel.res" => (&mut resources[0], 16384),
                b"custom/insfix/resource/ui/gameui/options.res" => (&mut resources[1], 16384),
                b"custom/insfix/resource/ui/gameui/gamesettings.res" => (&mut resources[2], 16384),
                _ => return None,
            };
            if size > cap || slot.replace(data).is_some() {
                return None;
            }
        }
        Some(Self {
            dll: dll?,
            html: html?,
            resources,
        })
    }
}
