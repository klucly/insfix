//! C boundary shared by the Windows adapter and the offline file host.
//! Each worker owns its Host. Callbacks complete synchronously and retain
//! neither arguments nor borrowed slices. See upd.h for the matching layout.
use core::ffi::{CStr, c_char, c_void};
use core::mem::{offset_of, size_of};
use core::ptr::NonNull;
use core::sync::atomic::{AtomicU32, Ordering};

type Context = *mut c_void;
type Path = [u16; 520];
type Release = unsafe extern "C" fn(Context, *mut u8);
type Fetch = unsafe extern "C" fn(Context, *const c_char, *mut u8, usize, *mut usize) -> i32;
type Read = unsafe extern "C" fn(Context, *const u16, *mut u8, usize, *mut usize) -> i32;
type Write = unsafe extern "C" fn(Context, *const u16, *const u8, usize) -> i32;
type Move = unsafe extern "C" fn(Context, *const u16, *const u16) -> i32;
type FileOp = unsafe extern "C" fn(Context, *const u16) -> i32;

#[repr(C)]
pub(super) struct Host {
    alloc: Option<unsafe extern "C" fn(Context, usize) -> *mut u8>,
    release: Option<Release>,
    fetch: Option<Fetch>,
    write_file: Option<Write>,
    move_file: Option<Move>,
    delete_file: Option<FileOp>,
    launch: Option<unsafe extern "C" fn(Context, *const u8, usize) -> i32>,
    discover: Option<unsafe extern "C" fn(Context, *mut u8, usize) -> i32>,
    ctx: Context,
    game: *const u16,
    read_file: Option<Read>,
    read_state: Option<unsafe extern "C" fn(Context, i32, *mut u8, usize, *mut usize) -> i32>,
    track_revision: *const [AtomicU32; 2],
}

const _: () = {
    assert!(
        size_of::<Host>() == 52
            && offset_of!(Host, track_revision) == 48
            && offset_of!(Host, read_state) == 44
    );
    assert!(offset_of!(Host, ctx) == 32 && offset_of!(Host, read_file) == 40);
};

pub(super) struct Buffer<'a> {
    host: &'a Host,
    release: Release,
    ptr: NonNull<u8>,
    len: usize,
}

impl Buffer<'_> {
    pub fn bytes(&mut self) -> &mut [u8] {
        // Both hosts return a fresh zero-filled allocation. The only mutable
        // view is tied to this guard, which performs the matching release.
        unsafe { core::slice::from_raw_parts_mut(self.ptr.as_ptr(), self.len) }
    }
}

impl Drop for Buffer<'_> {
    fn drop(&mut self) {
        unsafe { (self.release)(self.host.ctx, self.ptr.as_ptr()) }
    }
}

fn success(code: i32) -> Option<()> {
    (code == 0).then_some(())
}

impl Host {
    pub fn ready(&self) -> bool {
        !self.game.is_null()
            && self.can_fetch()
            && self.write_file.is_some()
            && self.move_file.is_some()
            && self.delete_file.is_some()
    }

    pub fn can_fetch(&self) -> bool {
        self.alloc.is_some() && self.release.is_some() && self.fetch.is_some()
    }

    pub fn state<'a>(&self, receipt: bool, buf: &'a mut [u8]) -> Option<&'a [u8]> {
        let mut n = 0;
        success(unsafe {
            (self.read_state?)(
                self.ctx,
                receipt.into(),
                buf.as_mut_ptr(),
                buf.len(),
                &mut n,
            )
        })?;
        buf.get(..n)
    }

    pub fn revision(&self) -> u32 {
        self.start_revision(false)
    }

    pub fn start_revision(&self, click: bool) -> u32 {
        // The menu stores the click snapshot before starting the sole worker.
        // Both game-lifetime words are aligned and read atomically.
        unsafe { self.track_revision.as_ref() }
            .map_or(0, |r| r[usize::from(click)].load(Ordering::Acquire))
    }

    pub fn previews(&self) -> bool {
        self.state(false, &mut [0; 16]) == Some(b"prerelease\n")
    }

    pub fn can_read(&self) -> bool {
        self.read_file.is_some()
    }
    pub fn can_write(&self) -> bool {
        self.write_file.is_some()
    }

    pub fn allocate(&self, len: usize) -> Option<Buffer<'_>> {
        if len == 0 || len > isize::MAX as usize {
            return None;
        }
        let release = self.release?;
        let ptr = NonNull::new(unsafe { (self.alloc?)(self.ctx, len) })?;
        Some(Buffer {
            host: self,
            release,
            ptr,
            len,
        })
    }

    pub fn discover<'a>(&self, out: &'a mut [u8]) -> Option<&'a [u8]> {
        success(unsafe { (self.discover?)(self.ctx, out.as_mut_ptr(), out.len()) })?;
        let base = super::terminated(out)?;
        let host = base.strip_prefix(b"http://")?;
        (host.len() > 1
            && host
                .iter()
                .all(|&c| c.is_ascii_graphic() && c != b'"' && c != b'\\'))
        .then_some(base)
    }

    pub fn fetch<'a>(&self, url: &CStr, buf: &'a mut [u8]) -> Option<&'a [u8]> {
        self.fetch_status(url, buf).ok()
    }

    pub fn fetch_status<'a>(&self, url: &CStr, buf: &'a mut [u8]) -> Result<&'a [u8], i32> {
        let mut n = 0;
        let code = unsafe {
            (self.fetch.ok_or(-1)?)(self.ctx, url.as_ptr(), buf.as_mut_ptr(), buf.len(), &mut n)
        };
        if code != 0 {
            return Err(code);
        }
        buf.get(..n).filter(|body| !body.is_empty()).ok_or(-1)
    }

    // Keep the wide path arrays out of the caller's stack frame. The game
    // directory is a terminated UTF-16 string supplied by upd_go.
    fn path(&self, out: &mut Path, rel: &[u8]) -> Option<()> {
        if self.game.is_null() {
            return None;
        }
        let len = out.len();
        let mut dest = out.iter_mut();
        for i in 0..len {
            let unit = unsafe { *self.game.add(i) };
            if unit == 0 {
                if i == 0 {
                    return None;
                }
                for &byte in rel {
                    *dest.next()? = u16::from(byte);
                }
                *dest.next()? = 0;
                return Some(());
            }
            *dest.next()? = unit;
        }
        None
    }

    #[inline(never)]
    pub fn read<'a>(&self, rel: &[u8], buf: &'a mut [u8]) -> Option<&'a [u8]> {
        let mut path = [0; 520];
        self.path(&mut path, rel)?;
        let mut n = 0;
        success(unsafe {
            (self.read_file?)(self.ctx, path.as_ptr(), buf.as_mut_ptr(), buf.len(), &mut n)
        })?;
        buf.get(..n)
    }

    #[inline(never)]
    pub fn write(&self, rel: &[u8], bytes: &[u8]) -> Option<()> {
        let mut path = [0; 520];
        self.path(&mut path, rel)?;
        success(unsafe { (self.write_file?)(self.ctx, path.as_ptr(), bytes.as_ptr(), bytes.len()) })
    }

    #[inline(never)]
    pub fn delete(&self, rel: &[u8]) -> Option<()> {
        let mut path = [0; 520];
        self.path(&mut path, rel)?;
        success(unsafe { (self.delete_file?)(self.ctx, path.as_ptr()) })
    }

    #[inline(never)]
    pub fn launch(&self, image: &[u8]) -> Option<i32> {
        Some(unsafe { (self.launch?)(self.ctx, image.as_ptr(), image.len()) })
    }

    #[inline(never)]
    pub fn rename(&self, from: &[u8], to: &[u8]) -> Option<()> {
        let (mut a, mut b) = ([0; 520], [0; 520]);
        self.path(&mut a, from)?;
        self.path(&mut b, to)?;
        success(unsafe { (self.move_file?)(self.ctx, a.as_ptr(), b.as_ptr()) })
    }
}

#[unsafe(no_mangle)]
unsafe extern "C" fn rust_upd_parent_game(
    dst: *mut u16,
    cap: usize,
    module: *const u16,
    n: usize,
) -> i32 {
    const TAIL: &[u8] = br"\bin\client.dll";
    if dst.is_null() || module.is_null() || n <= TAIL.len() || n > isize::MAX as usize / 2 {
        return -1;
    }
    let len = n - TAIL.len();
    if len >= cap {
        return -1;
    }
    // The caller provides n UTF-16 code units, and cap writable units.
    let tail = unsafe { core::slice::from_raw_parts(module.add(len), TAIL.len()) };
    for (&unit, &want) in tail.iter().zip(TAIL) {
        if unit > 127
            || !((unit as u8).eq_ignore_ascii_case(&want)
                || (want == b'\\' && unit == u16::from(b'/')))
        {
            return -1;
        }
    }
    unsafe {
        core::ptr::copy(module, dst, len);
        *dst.add(len) = 0;
    }
    0
}
