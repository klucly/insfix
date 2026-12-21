//! Install in the same order as the legacy updater. Keep a staged DLL when
//! Windows cannot rename the mapped image and retry that swap on next boot.
use super::{
    Host, STATUS,
    package::{Manifest, Package},
    status, upd_digest, upd_resource,
};

const DLL: &[u8] = br"\bin\client.dll";
const NEW: &[u8] = br"\bin\client.dll.new";
const OLD: &[u8] = br"\bin\client.dll.old";

struct File {
    name: &'static [u8],
    temp: &'static [u8],
}

const HOME: File = File {
    name: br"\html\news_home.html",
    temp: br"\html\news_home.html.new",
};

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

pub(super) fn swap(host: &Host) -> Option<i32> {
    if !host.exists(NEW)? {
        return Some(0);
    }
    let current = host.exists(DLL)?;
    if current && host.rename(DLL, OLD).is_none() {
        return Some(2);
    }
    if host.rename(NEW, DLL).is_some() {
        return Some(1);
    }
    if current {
        let _ = host.rename(OLD, DLL);
    }
    Some(2)
}

pub(super) fn cleanup(host: &Host, wrote_dll: bool) {
    if wrote_dll {
        let _ = host.delete(NEW);
    }
    let _ = host.delete(HOME.temp);
    for i in 0..3 {
        let _ = host.delete(resource(i).temp);
    }
}

pub(super) fn download(host: &Host, manifest: &Manifest, wrote_dll: &mut bool) -> Option<i32> {
    let mut buf = host.allocate(manifest.size)?;
    let bytes = host.fetch(manifest.url()?, buf.bytes())?;
    if bytes.len() != manifest.size {
        return None;
    }
    // The C digest helper consumes the complete download and 64 hex bytes.
    if unsafe { upd_digest(bytes.as_ptr(), bytes.len(), manifest.sha.as_ptr()) } != 0 {
        return None;
    }
    let package = Package::parse(bytes)?;
    host.write(NEW, package.dll)?;
    *wrote_dll = true;
    HOME.install(host, package.html)?;
    for (i, item) in package.resources.iter().enumerate() {
        if let Some(data) = item {
            resource(i).install(host, data)?;
        }
    }
    swap(host)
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
