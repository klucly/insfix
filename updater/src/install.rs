//! Stock is immutable across upgrades. A separate journal covers both game
//! files and the signed receipt, including files absent before a transaction.
use crate::{
    bundle::{PATHS, Release, read},
    delta,
};
use anyhow::{Context, Result, ensure};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{ErrorKind, Write},
    path::{Path, PathBuf},
};

const RECEIPT: &str = ".insfix/installed";
const LIMIT: usize = 32 << 20;
type Snapshot = Vec<Option<Vec<u8>>>;

pub struct Game {
    root: PathBuf,
    state: PathBuf,
    _lock: File,
}

fn paths() -> impl Iterator<Item = &'static str> {
    PATHS.lines().chain([RECEIPT])
}

fn check_path(root: &Path, relative: &str) -> Result<PathBuf> {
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

fn store(path: &Path, data: &[u8]) -> Result<()> {
    let mut file = File::create_new(path)?;
    file.write_all(data)?;
    file.sync_all()?;
    Ok(())
}

fn digest(file: &Option<Vec<u8>>) -> Option<String> {
    file.as_ref()
        .map(|bytes| format!("{:x}", Sha256::digest(bytes)))
}

fn clear(path: &Path) -> Result<()> {
    if path.try_exists()? {
        fs::remove_dir_all(path)?;
    }
    Ok(())
}

impl Game {
    pub fn open(root: &Path) -> Result<Self> {
        let root = root.canonicalize()?;
        ensure!(
            root.join("insurgency.exe").is_file() && root.join("insurgency/bin").is_dir(),
            "place InsFix.exe beside insurgency.exe"
        );
        let state = check_path(&root, ".insfix")?;
        fs::create_dir_all(&state)?;
        let lock = File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(check_path(&state, "lock")?)?;
        lock.try_lock().context("another updater is running")?;
        for path in ["stock", "prepare", "pending", "previous", "replace.tmp"] {
            check_path(&state, path)?;
        }
        let game = Self {
            root,
            state,
            _lock: lock,
        };
        // Never discard the rollback journal if restoring any file fails.
        let pending = game.state.join("pending");
        if pending.try_exists()? {
            let saved = game.load("pending")?;
            game.apply(&saved)
                .context("close the game to finish recovery")?;
            game.discard_pending()?;
        }
        Ok(game)
    }

    fn current(&self) -> Result<Snapshot> {
        paths()
            .map(|name| {
                let path = check_path(&self.root, name)?;
                Ok(if path.try_exists()? {
                    Some(read(&path, LIMIT)?)
                } else {
                    None
                })
            })
            .collect()
    }

    fn save(&self, name: &str, files: &Snapshot) -> Result<()> {
        let temp = self.state.join("prepare");
        clear(&temp)?;
        fs::create_dir(&temp)?;
        for (i, item) in files.iter().enumerate() {
            if let Some(data) = item {
                store(&temp.join(i.to_string()), data)?;
            }
        }
        let sums: Vec<_> = files.iter().map(digest).collect();
        store(&temp.join("hashes.json"), &serde_json::to_vec(&sums)?)?;
        fs::rename(temp, self.state.join(name))?;
        Ok(())
    }

    fn load(&self, name: &str) -> Result<Snapshot> {
        let dir = self.state.join(name);
        let sums: Vec<Option<String>> =
            serde_json::from_slice(&read(&check_path(&dir, "hashes.json")?, 4096)?)?;
        ensure!(sums.len() == paths().count(), "incomplete {name} backup");
        sums.into_iter()
            .enumerate()
            .map(|(i, hash)| {
                let data = if hash.is_some() {
                    Some(read(&check_path(&dir, &i.to_string())?, LIMIT)?)
                } else {
                    None
                };
                ensure!(digest(&data) == hash, "damaged {name} backup");
                Ok(data)
            })
            .collect()
    }

    fn apply(&self, files: &Snapshot) -> Result<()> {
        // Only replace changed files, important when undoing a failed rename
        // of a file still mapped by the OS.
        let before = self.current()?;
        let temp = self.state.join("replace.tmp");
        for ((name, old), new) in paths().zip(before).zip(files) {
            if old.as_ref() == new.as_ref() {
                continue;
            }
            let path = check_path(&self.root, name)?;
            if let Some(bytes) = new {
                fs::create_dir_all(path.parent().unwrap())?;
                if temp.try_exists()? {
                    fs::remove_file(&temp)?;
                }
                store(&temp, bytes)?;
                fs::rename(&temp, &path).with_context(|| format!("replacing {name}"))?;
            } else {
                fs::remove_file(&path)?;
            }
        }
        ensure!(
            self.current()? == *files,
            "installed files differ from intended result"
        );
        Ok(())
    }

    fn discard_pending(&self) -> Result<()> {
        let temp = self.state.join("prepare");
        clear(&temp)?;
        fs::rename(self.state.join("pending"), temp)?;
        Ok(())
    }

    fn commit(&self, current: &Snapshot, new: &Snapshot) -> Result<()> {
        self.save("pending", current)?;
        let result = self.apply(new).and_then(|()| {
            clear(&self.state.join("previous"))?;
            fs::rename(self.state.join("pending"), self.state.join("previous"))?;
            Ok(())
        });
        if let Err(err) = result {
            self.apply(current).with_context(|| {
                format!("{err:#}. Close the game and rerun InsFix to finish recovery")
            })?;
            self.discard_pending()?;
            return Err(err.context("installation rolled back"));
        }
        Ok(())
    }

    pub fn run(&self, action: &str, offer: Option<Release>) -> Result<String> {
        let current = self.current()?;
        let saved = self.state.join("stock").try_exists()?;
        let installed = current.last().unwrap().as_ref();
        ensure!(saved || installed.is_none(), "missing original backup");
        let stock = if saved {
            self.load("stock")?
        } else {
            current.clone()
        };
        ensure!(stock.last() == Some(&None), "invalid stock receipt");
        if action == "rollback" {
            let previous = self.load("previous")?;
            self.commit(&current, &previous)?;
            return Ok("Previous files restored.".into());
        }
        if action == "uninstall" {
            ensure!(saved && installed.is_some(), "no installation to remove");
            self.commit(&current, &stock)?;
            return Ok("Original files restored.".into());
        }
        let prior = installed
            .cloned()
            .map(Release::parse)
            .transpose()
            .context("invalid saved release")?;
        let release = if let Some(new) = &offer {
            if let Some(old) = &prior {
                ensure!(
                    new.manifest.version >= old.manifest.version,
                    "refusing a downgrade"
                );
                if new.manifest.version == old.manifest.version {
                    ensure!(new.payload == old.payload, "conflicting release version");
                    return self.run("verify", None);
                }
            }
            new
        } else {
            prior.as_ref().context("no release installed")?
        };
        let mut target = Vec::new();
        for (i, (name, data)) in PATHS.lines().zip(&release.payload).enumerate() {
            let bytes = if name.ends_with(".dll") {
                let base = stock[i].as_deref().context("missing original DLL")?;
                let patched = delta::apply(base, data)
                    .with_context(|| format!("{name} needs the supported original from Steam"))?;
                if action != "repair"
                    && current[i] != stock[i]
                    && current[i].as_ref() != Some(&patched)
                {
                    let known = prior
                        .as_ref()
                        .map(|old| delta::apply(base, &old.payload[i]))
                        .transpose()?;
                    ensure!(
                        known.is_some() && current[i] == known,
                        "{name} changed outside InsFix. Check the Steam version before continuing"
                    );
                }
                patched
            } else {
                data.clone()
            };
            if action == "verify" {
                ensure!(
                    current[i].as_ref() == Some(&bytes),
                    "{name} differs. Run repair to restore this release"
                );
            }
            target.push(Some(bytes));
        }
        let label = &release.manifest.label;
        if action == "verify" {
            return Ok(format!("Verified InsFix {label}."));
        }
        target.push(Some(release.receipt.clone()));
        if !saved {
            self.save("stock", &stock)?;
        }
        if current != target {
            self.commit(&current, &target)?;
        }
        Ok(format!(
            "InsFix {label} installed. Start the game through Steam."
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn setup() -> tempfile::TempDir {
        let temp = tempfile::tempdir().unwrap();
        fs::create_dir_all(temp.path().join("insurgency/bin")).unwrap();
        fs::write(temp.path().join("insurgency.exe"), []).unwrap();
        temp
    }

    #[test]
    fn interrupted_transaction() {
        let dir = setup();
        let root = dir.path();
        let file = root.join("insurgency/bin/client.dll");
        fs::write(&file, b"old").unwrap();
        let game = Game::open(root).unwrap();
        assert!(Game::open(root).is_err());
        let old = game.current().unwrap();
        game.save("pending", &old).unwrap();
        fs::write(&file, b"partial").unwrap();
        fs::write(root.join(RECEIPT), b"partial").unwrap();
        drop(game);
        let game = Game::open(root).unwrap();
        assert_eq!(game.current().unwrap(), old);
        assert!(!game.state.join("pending").exists());
    }

    #[test]
    fn commit_failure_restores_original_and_absent_paths() {
        let dir = setup();
        let root = dir.path();
        fs::write(root.join("insurgency/bin/client.dll"), b"old").unwrap();
        let game = Game::open(root).unwrap();
        let before = game.current().unwrap();
        let after = vec![Some(b"new".to_vec()); before.len()];
        // Fail the final rotation, after writing every game file and receipt.
        fs::write(game.state.join("previous"), []).unwrap();
        let err = game.commit(&before, &after).unwrap_err();
        assert!(err.to_string().contains("rolled back"));
        assert_eq!(game.current().unwrap(), before);
        assert!(!game.state.join("pending").exists());
    }

    #[test]
    fn corrupt_rollback_preserved() {
        let dir = setup();
        let root = dir.path();
        let file = root.join("insurgency/bin/client.dll");
        fs::write(&file, b"old").unwrap();
        let game = Game::open(root).unwrap();
        game.save("pending", &game.current().unwrap()).unwrap();
        fs::write(game.state.join("pending/0"), b"changed").unwrap();
        drop(game);
        assert!(Game::open(root).is_err());
        assert_eq!(fs::read(file).unwrap(), b"old");
        assert!(root.join(".insfix/pending").exists());
    }
}
