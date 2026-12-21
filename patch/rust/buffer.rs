//! Bounded byte writer shared by Home and the update workers.
use core::ffi::CStr;

pub(crate) fn cstring(bytes: &[u8]) -> Option<&CStr> {
    for &byte in bytes {
        if byte == 0 {
            // A terminator exists inside this borrowed field.
            return Some(unsafe { CStr::from_ptr(bytes.as_ptr().cast()) });
        }
    }
    None
}

pub(crate) struct Writer<'a> {
    pub bytes: &'a mut [u8],
    pub n: usize,
}

impl Writer<'_> {
    pub fn put(&mut self, c: u8) -> Option<()> {
        *self.bytes.get_mut(self.n)? = c;
        self.n = self.n.wrapping_add(1);
        Some(())
    }

    pub fn number(&mut self, value: u32) -> Option<()> {
        if value >= 10 {
            self.number(value / 10)?;
        }
        self.put(b'0' + (value % 10) as u8)
    }

    pub fn extend(&mut self, bytes: &[u8]) -> Option<()> {
        let end = self.n.checked_add(bytes.len())?;
        self.bytes.get_mut(self.n..end)?.copy_from_slice(bytes);
        self.n = end;
        Some(())
    }

    pub fn written(&self) -> Option<&[u8]> {
        self.bytes.get(..self.n)
    }
}
