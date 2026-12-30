//! Only embedded menu repair installs game files here. The external updater
//! checks the signed request again and applies it once the game exits.
use super::{Host, STATUS, package::Manifest, status, upd_digest, upd_resource};

struct File {
    name: &'static [u8],
    temp: &'static [u8],
}

fn resource(which: usize) -> File {
    match which {
        0 => File {
            name: br"\custom\insfix\resource\ui\gameui\basemodpanel.res",
            temp: br"\custom\insfix\resource\ui\gameui\basemodpanel.res.new",
        },
        1 => File {
            name: br"\custom\insfix\resource\ui\gameui\options.res",
            temp: br"\custom\insfix\resource\ui\gameui\options.res.new",
        },
        _ => File {
            name: br"\custom\insfix\resource\ui\gameui\gamesettings.res",
            temp: br"\custom\insfix\resource\ui\gameui\gamesettings.res.new",
        },
    }
}

impl File {
    // Inline to keep the pair of path slices out of the static data section.
    #[inline(always)]
    fn install(self, host: &Host, data: &[u8]) -> Option<()> {
        host.write(self.temp, data)?;
        if host.rename(self.temp, self.name).is_none() {
            let _ = host.delete(self.temp);
            host.write(self.name, data)?;
        }
        Some(())
    }

    fn matches(&self, host: &Host, data: &[u8]) -> Option<bool> {
        if !host.can_read() {
            return None;
        }
        let mut buf = host.allocate(data.len().checked_add(1)?)?;
        Some(host.read(self.name, buf.bytes())? == data)
    }
}

pub(super) fn cancel(host: &Host) {
    let _ = host.delete(br"\insfix-request.json");
    let _ = host.delete(br"\insfix-request.json.insig");
    let _ = host.delete(br"\insfix-request.zip");
}

pub(super) fn download(host: &Host, manifest: &Manifest, signed: &[u8]) -> Option<()> {
    // Keep small downloads in the existing WinHTTP worker. Large signed
    // offers go directly to the disk-streaming helper after the game exits.
    if manifest.size <= 12 * 1024 * 1024 {
        let mut buf = host.allocate(manifest.size)?;
        let bytes = host.fetch(manifest.url()?, buf.bytes())?;
        if bytes.len() != manifest.size {
            return None;
        }
        // The C digest helper consumes the complete download and 64 hex bytes.
        if unsafe { upd_digest(bytes.as_ptr(), bytes.len(), manifest.sha.as_ptr()) } != 0 {
            return None;
        }
        host.write(br"\insfix-request.zip", bytes)?;
    } else {
        let _ = host.delete(br"\insfix-request.zip");
    }
    host.write(
        br"\insfix-request.json.insig",
        signed.get(4096..4096 + 153)?,
    )?;
    host.write(
        br"\insfix-request.json",
        signed.get(..manifest.message_len)?,
    )
}

#[unsafe(no_mangle)]
extern "C" fn rust_res_boot(host: Option<&Host>) {
    let Some(host) = host.filter(|h| h.can_write()) else {
        return;
    };
    let mut wrote = false;
    for i in 0..3 {
        let file = resource(i);
        let mut len = 0;
        // Each pointer and size come from the same embedded C byte array.
        let bytes = unsafe {
            let data = upd_resource(i as u32, &mut len);
            core::slice::from_raw_parts(data, len)
        };
        if file.matches(host, bytes) != Some(true) {
            if file.install(host, bytes).is_none() {
                return;
            }
            wrote = true;
        }
    }
    let key = b"window.UPDATE_STATE=\"same\"";
    if wrote
        && let Some(data) = host.read(STATUS, &mut [0; 256])
        && data.windows(key.len()).any(|win| win == key)
    {
        let _ = status(host, b"ready", None);
    }
}
