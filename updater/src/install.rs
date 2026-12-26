//! Journal only the union of the old and new inventories. Snapshots live on
//! disk so neither an archive nor all installed files need to fit in memory.
use crate::{
    bundle::{Envelope, Release, hash, read},
    delta,
    layout::{self, RECEIPT},
};
use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File},
    io::{self, ErrorKind, Write},
    path::{Path, PathBuf},
};
use tempfile::{NamedTempFile, TempDir};

type Snapshot = BTreeMap<String, Option<PathBuf>>;
type Index = BTreeMap<String, Option<String>>;

pub struct Game {
    root: PathBuf,
    state: PathBuf,
    _lock: File,
}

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

fn store(path: &Path, data: &[u8]) -> Result<()> {
    let mut file = File::create_new(path)?;
    file.write_all(data)?;
    file.sync_all()?;
    Ok(())
}

fn digest(path: &Option<PathBuf>) -> Result<Option<String>> {
    path.as_deref().map(hash).transpose()
}

fn clear(path: &Path) -> Result<()> {
    if path.try_exists()? {
        fs::remove_dir_all(path)?;
    }
    Ok(())
}

fn replace(src: &Path, dst: &Path, dir: &Path) -> Result<()> {
    let mut file = NamedTempFile::new_in(dir)?;
    io::copy(&mut File::open(src)?, &mut file)?;
    file.as_file().sync_all()?;
    file.persist(dst)
        .with_context(|| format!("replacing {}", dst.display()))?;
    Ok(())
}

// Only promote bytes that the next launch can recover from its installed
// receipt. Verify the temporary copy before touching the working executable.
fn promote_helper(image: &[u8], dst: &Path, dir: &Path) -> Result<()> {
    let mut file = NamedTempFile::new_in(dir)?;
    file.write_all(image)?;
    file.as_file().sync_all()?;
    ensure!(
        read(file.path(), 32 << 20)? == image,
        "updater copy differs from the signed image"
    );
    file.persist(dst)
        .with_context(|| format!("replacing {}", dst.display()))?;
    Ok(())
}

fn rebuild(stock: &Option<PathBuf>, patch: &Path) -> Result<Vec<u8>> {
    let base = stock.as_deref().context("missing original DLL")?;
    delta::apply(&read(base, 32 << 20)?, &read(patch, 8 << 20)?)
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
        for path in [
            "stock",
            "stock.old",
            "stock.next",
            "prepare",
            "pending",
            "previous",
            "previous.old",
            "installed",
        ] {
            check_path(&state, path)?;
        }
        let game = Self {
            root,
            state,
            _lock: lock,
        };
        #[cfg(windows)]
        crate::windows::cleanup(&game.state);
        for name in ["stock", "previous"] {
            let dest = game.state.join(name);
            let old = game.state.join(format!("{name}.old"));
            if old.try_exists()? && !dest.try_exists()? {
                fs::rename(&old, &dest)?;
            }
        }
        // Never discard a rollback journal until every file has been restored.
        if game.state.join("pending").try_exists()? {
            let saved = game.load("pending")?;
            game.apply(&saved)
                .context("close the game to finish recovery")?;
            game.discard_pending()?;
        }
        clear(&game.state.join("stock.next"))?;
        Ok(game)
    }

    pub fn scratch(&self) -> Result<TempDir> {
        Ok(tempfile::Builder::new()
            .prefix("update-")
            .tempdir_in(&self.state)?)
    }

    pub fn previews(&self) -> bool {
        let load = || -> Result<bool> {
            let path = check_path(&self.state, "track")?;
            if !path.try_exists()? {
                return Ok(false);
            }
            match read(&path, 16)?.as_slice() {
                b"prerelease\n" => Ok(true),
                b"release\n" => Ok(false),
                _ => anyhow::bail!("invalid track setting"),
            }
        };
        load().unwrap_or_else(|error| {
            eprintln!("Using release: {error:#}");
            false
        })
    }

    pub fn set_track(&self, preview: bool) -> Result<()> {
        let path = check_path(&self.state, "track")?;
        let mut file = NamedTempFile::new_in(&self.state)?;
        file.write_all(if preview {
            b"prerelease\n"
        } else {
            b"release\n"
        })?;
        file.as_file().sync_all()?;
        file.persist(path)?;
        Ok(())
    }

    #[cfg(windows)]
    pub fn require_root_helper(&self) -> Result<()> {
        // A running bridge can be in the staging directory after promoting
        // its exact image to the game root. Compare bytes, not path spelling.
        let root = check_path(&self.root, "InsFix.exe")?;
        ensure!(
            read(&std::env::current_exe()?, 32 << 20)?
                == read(&root, 32 << 20)
                    .context("Place the prerelease-capable InsFix.exe beside insurgency.exe")?,
            "Run the prerelease-capable InsFix.exe beside insurgency.exe"
        );
        Ok(())
    }

    pub fn authorize(&self, offer: &Envelope) -> Result<()> {
        if offer.manifest.preview() {
            ensure!(self.previews(), "prerelease requires explicit opt-in");
        }
        Ok(())
    }

    pub fn installed(&self) -> Result<Option<Envelope>> {
        let path = self.state.join("installed");
        if path.try_exists()? {
            Ok(Some(
                Envelope::installed(&path).context("invalid saved release")?,
            ))
        } else {
            Ok(None)
        }
    }

    fn current<'a>(&self, names: impl Iterator<Item = &'a String>) -> Result<Snapshot> {
        let mut files = Snapshot::new();
        for name in names {
            let path = check_path(&self.root, name)?;
            let exists = path.try_exists()?;
            ensure!(!exists || path.is_file(), "unexpected directory at {name}");
            files.insert(name.clone(), exists.then_some(path));
        }
        Ok(files)
    }

    fn save(&self, name: &str, files: &Snapshot) -> Result<()> {
        let temp = self.state.join("prepare");
        clear(&temp)?;
        fs::create_dir(&temp)?;
        let mut sums = Index::new();
        for (i, (path, src)) in files.iter().enumerate() {
            let before = digest(src)?;
            if let Some(src) = src {
                let dst = temp.join(i.to_string());
                let mut file = File::create_new(&dst)?;
                io::copy(&mut File::open(src)?, &mut file)?;
                file.sync_all()?;
                ensure!(Some(hash(&dst)?) == before, "backup mismatch for {path}");
            }
            sums.insert(path.clone(), before);
        }
        store(&temp.join("hashes.json"), &serde_json::to_vec(&sums)?)?;
        fs::rename(temp, self.state.join(name))?;
        Ok(())
    }

    // Keep the old snapshot until the replacement is complete. If interrupted
    // between the two renames, open() restores the old directory first.
    fn rotate(&self, src: &Path, name: &str) -> Result<()> {
        let dest = self.state.join(name);
        let old = self.state.join(format!("{name}.old"));
        clear(&old)?;
        let existed = dest.try_exists()?;
        if existed {
            fs::rename(&dest, &old)?;
        }
        if let Err(err) = fs::rename(src, &dest) {
            if existed {
                fs::rename(old, dest)?;
            }
            return Err(err.into());
        }
        Ok(())
    }

    fn load(&self, name: &str) -> Result<Snapshot> {
        #[derive(Deserialize)]
        #[serde(untagged)]
        enum Backup {
            Named(Index),
            Legacy(Vec<Option<String>>),
        }
        let dir = self.state.join(name);
        let index = read(&check_path(&dir, "hashes.json")?, 8 << 20)?;
        let pairs: Vec<_> = match serde_json::from_slice(&index)? {
            Backup::Named(map) => map.into_iter().collect(),
            Backup::Legacy(sums) => {
                let paths = layout::LEGACY.lines().chain([RECEIPT]);
                ensure!(
                    sums.len() == paths.clone().count(),
                    "incomplete legacy backup"
                );
                paths.map(str::to_owned).zip(sums).collect()
            }
        };
        let mut files = Snapshot::new();
        for (i, (key, sum)) in pairs.into_iter().enumerate() {
            if key != RECEIPT {
                layout::validate_path(&key)?;
            }
            let src = if sum.is_some() {
                Some(check_path(&dir, &i.to_string())?)
            } else {
                None
            };
            ensure!(digest(&src)? == sum, "damaged {name} backup for {key}");
            files.insert(key, src);
        }
        ensure!(
            files.contains_key(RECEIPT),
            "missing receipt slot in {name}"
        );
        Ok(files)
    }

    fn apply(&self, files: &Snapshot) -> Result<()> {
        let before = self.current(files.keys())?;
        // Leave the old receipt in place until all game files are complete.
        for name in files
            .keys()
            .filter(|n| n.as_str() != RECEIPT)
            .map(String::as_str)
            .chain([RECEIPT])
        {
            let target = &files[name];
            if digest(&before[name])? == digest(target)? {
                continue;
            }
            let path = check_path(&self.root, name)?;
            if let Some(src) = target {
                fs::create_dir_all(path.parent().unwrap())?;
                replace(src, &path, &self.state)?;
                ensure!(
                    hash(&path)? == hash(src)?,
                    "installed file differs for {name}"
                );
            } else {
                fs::remove_file(path)?;
            }
        }
        Ok(())
    }

    fn discard_pending(&self) -> Result<()> {
        // A failed update may have reintroduced a retired asset whose
        // original is still needed by the previous release's rollback.
        let old = self.state.join("stock.old");
        if old.try_exists()? {
            clear(&self.state.join("stock"))?;
            fs::rename(old, self.state.join("stock"))?;
        }
        let temp = self.state.join("prepare");
        clear(&temp)?;
        fs::rename(self.state.join("pending"), temp)?;
        Ok(())
    }

    fn commit(
        &self,
        target: &Snapshot,
        helper: Option<&Path>,
        stock: Option<&Snapshot>,
    ) -> Result<()> {
        let current = self.current(target.keys())?;
        clear(&self.state.join("stock.old"))?;
        let next = self.state.join("stock.next");
        if let Some(stock) = stock {
            clear(&next)?;
            self.save("stock.next", stock)?;
        }
        self.save("pending", &current)?;
        let result = self.apply(target).and_then(|()| {
            if stock.is_some() {
                self.rotate(&next, "stock")?;
            }
            // Only a reverified successor, running from a separate directory,
            // promotes itself. Keep the newer helper across game rollbacks.
            if let Some(exe) = helper {
                // Reopen under the receipt policy used on the next launch.
                // Drop the receipt handle before promotion or journal recovery.
                let image = self
                    .installed()?
                    .context("missing installed receipt")?
                    .helper()?;
                ensure!(
                    image == read(exe, 32 << 20)?,
                    "installed release differs from the running updater"
                );
                promote_helper(&image, &check_path(&self.root, "InsFix.exe")?, &self.state)?;
            }
            self.rotate(&self.state.join("pending"), "previous")
        });
        if let Err(err) = result {
            self.apply(&self.load("pending")?).with_context(|| {
                format!("{err:#}. Close the game and rerun InsFix to finish recovery")
            })?;
            self.discard_pending()?;
            return Err(err.context("installation rolled back"));
        }
        // Cleanup cannot turn a committed rename into a failed transaction.
        let _ = clear(&self.state.join("stock.old"));
        let _ = clear(&self.state.join("previous.old"));
        Ok(())
    }

    pub fn run(
        &self,
        action: &str,
        offer: Option<&Envelope>,
        helper: Option<&Path>,
    ) -> Result<String> {
        if action == "rollback" {
            self.commit(&self.load("previous")?, None, None)?;
            return Ok("Previous files restored.".into());
        }
        let scratch = self.scratch()?;
        let prior = self.installed()?;
        let installed = prior
            .as_ref()
            .map(|e| e.unpack(&scratch.path().join("previous")))
            .transpose()?;
        let saved = self.state.join("stock").try_exists()?;
        ensure!(saved || installed.is_none(), "missing originals");
        let mut stock = if saved {
            self.load("stock")?
        } else {
            Snapshot::new()
        };
        if saved {
            ensure!(stock.get(RECEIPT) == Some(&None), "invalid stock receipt");
        }
        let mut active = BTreeSet::from([RECEIPT.to_owned()]);
        if let Some(old) = &installed {
            for name in old.files.keys() {
                ensure!(
                    stock.contains_key(name),
                    "missing original record for {name}"
                );
                active.insert(name.clone());
            }
        }
        let uninstall = action == "uninstall";
        if uninstall {
            ensure!(installed.is_some(), "no installation to remove");
        }
        let envelope = offer.or(prior.as_ref()).context("no release installed")?;
        let incoming = offer
            .map(|e| e.unpack(&scratch.path().join("new")))
            .transpose()?;
        let release = incoming
            .as_ref()
            .or(installed.as_ref())
            .context("no payload")?;
        let mut verify = action == "verify";
        if let (Some(old), Some(new)) = (&prior, offer) {
            ensure!(
                new.manifest.version >= old.manifest.version,
                "refusing a downgrade"
            );
            if new.manifest.version == old.manifest.version {
                new.manifest.consistent_with(&old.manifest)?;
                verify = true;
            }
        }
        let names: BTreeSet<_> = active.iter().chain(release.files.keys()).cloned().collect();
        let current = self.current(names.iter())?;
        let mut added = !saved;
        stock.insert(RECEIPT.to_owned(), None);
        for name in names.difference(&active) {
            stock.insert(name.clone(), current[name].clone());
            added = true;
        }
        let mut first_difference = None;
        let mut target = Snapshot::new();
        for (i, name) in names.iter().filter(|n| n.as_str() != RECEIPT).enumerate() {
            let orig = &stock[name];
            let now = &current[name];
            // Plan uninstall through the same preflight as an upgrade. Every
            // managed DLL must be accounted for before any file is replaced.
            let desired = if let Some(data) = release.files.get(name).filter(|_| !uninstall) {
                if name.ends_with(".dll") {
                    let out = rebuild(orig, data).with_context(|| {
                        format!("{name} needs the supported original from Steam")
                    })?;
                    let dst = scratch.path().join(format!("dll-{i}"));
                    store(&dst, &out)?;
                    Some(dst)
                } else {
                    Some(data.clone())
                }
            } else {
                orig.clone()
            };
            let current_hash = digest(now)?;
            let same = current_hash == digest(&desired)?;
            if !same {
                first_difference.get_or_insert(name);
            }
            // Recovery can recreate a missing DLL, but an existing unknown
            // DLL could belong to a new Steam build or another mod.
            let allow_missing = now.is_none() && (verify || uninstall || action == "repair");
            if !same
                && !allow_missing
                && (name.ends_with(".dll") || !release.files.contains_key(name))
                && current_hash != digest(orig)?
            {
                ensure!(
                    matches_old(name, now, orig, installed.as_ref())?,
                    "{name} changed outside InsFix. Back it up and check game compatibility before continuing"
                );
            }
            target.insert(name.clone(), desired);
        }
        let label = envelope.manifest.label.clone();
        if verify {
            // Only recommend repair after ruling out unrelated DLLs.
            if let Some(name) = first_difference {
                anyhow::bail!("{name} differs. Run repair to restore this release");
            }
            return Ok(format!("Verified InsFix {label}."));
        }
        // The union is sufficient for a rollback. Older retired assets
        // can be dropped when the transaction commits.
        stock.retain(|path, _| names.contains(path));
        target.insert(
            RECEIPT.to_owned(),
            (!uninstall).then(|| envelope.path.clone()),
        );
        // Proton can refuse to replace or remove an open receipt.
        drop(prior);
        if action != "repair" || first_difference.is_some() {
            if let Some(incoming) = offer {
                self.authorize(incoming)?;
            }
            if uninstall && self.state.join("track").try_exists()? {
                self.set_track(false)?;
            }
            self.commit(&target, helper, added.then_some(&stock))?;
        }
        if uninstall {
            return Ok("Original files restored.".into());
        }
        Ok(format!(
            "InsFix {label} installed. Start the game through Steam."
        ))
    }
}

fn matches_old(
    name: &str,
    current: &Option<PathBuf>,
    base: &Option<PathBuf>,
    prior: Option<&Release>,
) -> Result<bool> {
    let Some(data) = prior.and_then(|r| r.files.get(name)) else {
        return Ok(false);
    };
    if name.ends_with(".dll") {
        let Some(file) = current else {
            return Ok(false);
        };
        Ok(read(file, 32 << 20)? == rebuild(base, data)?)
    } else {
        Ok(digest(current)? == Some(hash(data)?))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const DLL: &str = "insurgency/bin/client.dll";
    const EXTRA: &str = "insurgency/custom/insfix/resource/new.res";

    fn setup() -> TempDir {
        let tmp = tempfile::tempdir().unwrap();
        fs::create_dir_all(tmp.path().join("insurgency/bin")).unwrap();
        fs::write(tmp.path().join("insurgency.exe"), []).unwrap();
        fs::write(tmp.path().join(DLL), b"old").unwrap();
        tmp
    }

    fn changes(dir: &Path) -> Snapshot {
        let file = dir.join("new");
        fs::write(&file, b"new").unwrap();
        [DLL, EXTRA, RECEIPT]
            .iter()
            .map(|s| (s.to_string(), Some(file.clone())))
            .collect()
    }

    #[test]
    fn track_requires_exact_consent() {
        let dir = setup();
        let game = Game::open(dir.path()).unwrap();
        assert!(!game.previews());
        game.set_track(true).unwrap();
        drop(game);
        let game = Game::open(dir.path()).unwrap();
        assert!(game.previews());
        for data in [
            "prerelease",
            "prerelease\nextra",
            "prerelease\r\n",
            "invalid",
            "",
        ] {
            fs::write(game.state.join("track"), data).unwrap();
            assert!(!game.previews());
        }
        game.set_track(false).unwrap();
        assert!(!game.previews());
    }

    #[test]
    fn interrupted_transaction() {
        let dir = setup();
        let root = dir.path();
        let game = Game::open(root).unwrap();
        assert!(Game::open(root).is_err());
        let new = changes(root);
        game.save("pending", &game.current(new.keys()).unwrap())
            .unwrap();
        game.apply(&new).unwrap();
        drop(game);
        let game = Game::open(root).unwrap();
        assert_eq!(fs::read(root.join(DLL)).unwrap(), b"old");
        assert!(!root.join(EXTRA).exists() && !root.join(RECEIPT).exists());
        assert!(!game.state.join("pending").exists());
    }

    #[test]
    fn helper_replacement_error_preserves_destination() {
        let dir = setup();
        let dst = dir.path().join("InsFix.exe");
        fs::create_dir(&dst).unwrap();
        assert!(promote_helper(b"image", &dst, dir.path()).is_err());
        assert!(dst.is_dir());
    }

    #[test]
    fn unreadable_new_receipt_preserves_helper_and_restores_whole_game() {
        let dir = setup();
        let root = dir.path();
        let game = Game::open(root).unwrap();
        fs::write(root.join("InsFix.exe"), b"working").unwrap();
        let new = changes(root);
        game.save("previous", &game.current(new.keys()).unwrap())
            .unwrap();
        fs::write(root.join(DLL), b"current").unwrap();
        game.save("stock", &game.load("previous").unwrap()).unwrap();
        let err = game
            .commit(&new, new[DLL].as_deref(), Some(&new))
            .unwrap_err();
        assert!(err.to_string().contains("rolled back"));
        assert!(format!("{err:#}").contains("invalid saved release"));
        assert_eq!(fs::read(root.join("InsFix.exe")).unwrap(), b"working");
        assert_eq!(fs::read(root.join(DLL)).unwrap(), b"current");
        assert!(!root.join(EXTRA).exists() && !root.join(RECEIPT).exists());
        assert!(!game.state.join("pending").exists());
        assert_eq!(
            fs::read(game.load("stock").unwrap()[DLL].as_ref().unwrap()).unwrap(),
            b"old"
        );
        game.run("rollback", None, None).unwrap();
        assert_eq!(fs::read(root.join(DLL)).unwrap(), b"old");
    }

    #[test]
    fn corrupt_rollback_preserved() {
        let dir = setup();
        let root = dir.path();
        let game = Game::open(root).unwrap();
        let new = changes(root);
        game.save("pending", &game.current(new.keys()).unwrap())
            .unwrap();
        fs::write(game.state.join("pending/1"), b"changed").unwrap();
        drop(game);
        assert!(Game::open(root).is_err());
        assert_eq!(fs::read(root.join(DLL)).unwrap(), b"old");
        assert!(root.join(".insfix/pending").exists());
    }

    #[test]
    fn legacy_slots_and_interrupted_stock_expansion() {
        let dir = setup();
        let game = Game::open(dir.path()).unwrap();
        let old = game.state.join("stock.old");
        fs::create_dir(&old).unwrap();
        fs::write(old.join("0"), b"old").unwrap();
        let mut hashes = vec![None; layout::LEGACY.lines().count() + 1];
        hashes[0] = Some(hash(&old.join("0")).unwrap());
        fs::write(
            old.join("hashes.json"),
            serde_json::to_vec(&hashes).unwrap(),
        )
        .unwrap();
        drop(game);
        let game = Game::open(dir.path()).unwrap();
        let mut files = game.load("stock").unwrap();
        files.insert(EXTRA.to_string(), None);
        game.save("stock.next", &files).unwrap();
        game.rotate(&game.state.join("stock.next"), "stock")
            .unwrap();
        let upgraded = game.load("stock").unwrap();
        assert_eq!(fs::read(upgraded[DLL].as_ref().unwrap()).unwrap(), b"old");
        assert!(upgraded[EXTRA].is_none());
    }
}
