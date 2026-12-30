//! The standalone recovery tool and installer share path and replacement checks.
use crate::bundle::read;
use anyhow::{Context, Result, ensure};
use std::{
    io::{ErrorKind, Write},
    path::{Path, PathBuf},
};
use tempfile::NamedTempFile;

pub fn check_path(root: &Path, relative: &str) -> Result<PathBuf> {
    let mut path = root.to_owned();
    for component in Path::new(relative).components() {
        path.push(component);
        match path.symlink_metadata() {
            Ok(meta) => {
                ensure!(!meta.is_symlink(), "linked path {}", path.display());
                #[cfg(windows)]
                {
                    use std::os::windows::fs::MetadataExt;
                    ensure!(
                        meta.file_attributes() & 0x400 == 0,
                        "reparse point {}",
                        path.display()
                    );
                }
            }
            Err(e) if e.kind() == ErrorKind::NotFound => break,
            Err(e) => return Err(e.into()),
        }
    }
    Ok(root.join(relative))
}

// Only promote bytes that the next launch can recover from its installed
// receipt. Verify the temporary copy before touching the working executable.
pub fn promote_helper(image: &[u8], dst: &Path, dir: &Path, replace: bool) -> Result<()> {
    let mut file = NamedTempFile::new_in(dir)?;
    file.write_all(image)?;
    file.as_file().sync_all()?;
    ensure!(
        read(file.path(), 32 << 20)? == image,
        "updater copy differs from the signed image"
    );
    if replace {
        file.persist(dst)
    } else {
        file.persist_noclobber(dst)
    }
    .with_context(|| format!("replacing {}", dst.display()))?;
    Ok(())
}
