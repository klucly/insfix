//! A separate, offline bootstrap for a missing or unstartable InsFix.exe.
//! Never run the damaged helper, extract game files or replay its journal.
#[allow(dead_code)]
#[path = "../bundle.rs"]
mod bundle;
#[path = "../helper.rs"]
mod helper;
#[allow(dead_code)]
#[path = "../layout.rs"]
mod layout;
#[cfg(windows)]
#[path = "../process.rs"]
mod process;

use anyhow::{Context, Result, ensure};
use bundle::Envelope;
use helper::{check_path, promote_helper};
use std::{env, fs::File};

const HELP: &str = "Close Insurgency. Place InsFixRecovery.exe beside insurgency.exe and run InsFixRecovery.exe --restore. To replace a damaged existing helper, append --replace. This restores the helper from the installed build, including after a rollback.";

fn run() -> Result<()> {
    let mut args = env::args().skip(1);
    let mode = args.next();
    if mode.as_deref() == Some("--licenses") {
        println!(
            "{}\n{}",
            include_str!("../../../LICENSE"),
            include_str!("../../../THIRD_PARTY_NOTICES.txt")
        );
        return Ok(());
    }
    ensure!(mode.as_deref() == Some("--restore"), HELP);
    let flag = args.next();
    ensure!(
        matches!(flag.as_deref(), None | Some("--replace")) && args.next().is_none(),
        HELP
    );
    let exe = env::current_exe()?.canonicalize()?;
    let root = exe.parent().context(HELP)?;
    ensure!(root.join("insurgency.exe").is_file(), HELP);
    let state = check_path(root, ".insfix")?;
    let lock = File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(check_path(&state, "lock")?)?;
    lock.try_lock().context("another updater is running")?;
    ensure!(
        !check_path(&state, "pending")?.try_exists()?,
        "unfinished update, obtain a fresh InsFix.exe from the official stable release"
    );
    let dst = check_path(root, "InsFix.exe")?;
    ensure!(flag.is_some() || !dst.try_exists()?, HELP);
    // Do not turn a retired receipt key into an executable signing key.
    let release = Envelope::open(&check_path(&state, "installed")?)
        .context("cannot verify installed release with active keys")?;
    let image = release.helper()?;
    #[cfg(windows)]
    process::wait_for_exit(None)?;
    promote_helper(&image, &dst, &state, flag.is_some())?;
    println!(
        "Restored InsFix.exe from signed build {}.",
        release.manifest.version
    );
    Ok(())
}

fn main() -> Result<()> {
    run()
}
