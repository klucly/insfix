use anyhow::{Result, bail, ensure};
use std::ptr::null_mut;
use windows_sys::Win32::{
    Foundation::*,
    System::{Diagnostics::ToolHelp::*, Threading::*},
    UI::WindowsAndMessaging::*,
};

fn dialog(message: &str, flags: u32) -> i32 {
    let wide: Vec<_> = message.encode_utf16().chain([0]).collect();
    // The title is static and wide lives until the modal call returns.
    unsafe {
        MessageBoxW(
            null_mut(),
            wide.as_ptr(),
            windows_sys::core::w!("InsFix"),
            flags,
        )
    }
}
pub fn inform(message: &str) {
    dialog(message, MB_OK | MB_ICONINFORMATION);
}

pub fn confirm(preview: bool) -> bool {
    let track = if preview {
        "release or experimental prerelease"
    } else {
        "release"
    };
    dialog(
        &format!(
            "Download the latest signed InsFix {track} from GitHub and apply it to this game? Originals will be saved in .insfix. Close Insurgency first."
        ),
        MB_OKCANCEL | MB_ICONQUESTION,
    ) == IDOK
}

pub fn show_error(message: &str) {
    dialog(message, MB_ICONERROR);
}

pub fn wait_for_exit(pid: Option<u32>) -> Result<()> {
    // A game that already exited may no longer have a PID. Check for
    // another running copy as well before opening a transaction.
    unsafe {
        if let Some(pid) = pid {
            let handle = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
            if handle.is_null() {
                ensure!(
                    GetLastError() == ERROR_INVALID_PARAMETER,
                    "cannot wait for the game"
                );
            } else {
                let status = WaitForSingleObject(handle, INFINITE);
                CloseHandle(handle);
                ensure!(status == WAIT_OBJECT_0, "failed to wait for the game");
            }
        }
        let list = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        ensure!(
            list != INVALID_HANDLE_VALUE,
            "cannot check running processes"
        );
        let mut entry: PROCESSENTRY32W = std::mem::zeroed();
        entry.dwSize = size_of::<PROCESSENTRY32W>() as u32;
        let mut found = Process32FirstW(list, &mut entry);
        while found != 0 {
            let name = entry
                .szExeFile
                .split(|&c| c == 0)
                .next()
                .unwrap_or_default();
            if String::from_utf16_lossy(name).eq_ignore_ascii_case("insurgency.exe") {
                CloseHandle(list);
                bail!("Close Insurgency and run InsFix again.");
            }
            found = Process32NextW(list, &mut entry);
        }
        let code = GetLastError();
        CloseHandle(list);
        ensure!(code == ERROR_NO_MORE_FILES, "cannot check game state");
    }
    Ok(())
}

use crate::{
    bundle::{Envelope, read},
    install::{Game, check_path},
};
use anyhow::Context;
use std::{
    env, fs,
    io::Write,
    os::windows::{fs::OpenOptionsExt, process::CommandExt},
    path::Path,
    process::Command,
};

fn build_version() -> u32 {
    env!("INSFIX_BUILD").parse().expect("numeric build version")
}

pub fn upgrade(
    game: &Game,
    offer: &Envelope,
    stage: &Path,
    request: bool,
    offline: bool,
) -> Result<bool> {
    game.authorize(offer)?;
    if offer.manifest.preview() {
        game.require_root_helper()?;
    }
    // A rollback or an older offline bundle must never downgrade the helper.
    if offer.manifest.version <= build_version()
        || game
            .installed()?
            .is_some_and(|old| offer.manifest.version <= old.manifest.version)
    {
        return Ok(false);
    }
    let image = offer.helper()?;
    if image == read(&env::current_exe()?, 32 << 20)? {
        return Ok(false);
    }
    let exe = stage.join("InsFix.exe");
    let mut out = fs::File::create_new(&exe)?;
    out.write_all(&image)?;
    out.sync_all()?;
    drop(out);
    // Deny writes and renames until Windows has opened this exact image.
    let locked = fs::File::options().read(true).share_mode(1).open(&exe)?;
    ensure!(read(&exe, 32 << 20)? == image, "staged updater differs");
    let mut child = Command::new(&exe);
    child
        .arg("--handoff")
        .arg(std::process::id().to_string())
        .current_dir(stage)
        .creation_flags(0x08000000);
    if request {
        child.arg("--request");
    } else if offline {
        child.arg("--offline");
    }
    child.spawn().context("starting the signed updater")?;
    drop(locked);
    Ok(true)
}

pub fn resume(mut args: impl Iterator<Item = std::ffi::OsString>) -> Result<String> {
    let pid = args
        .next()
        .context("missing parent")?
        .to_string_lossy()
        .parse()?;
    let (request, offline) = match args.next() {
        None => (false, false),
        Some(arg) if arg == "--request" => (true, false),
        Some(arg) if arg == "--offline" => (false, true),
        _ => bail!("unexpected handoff arguments"),
    };
    ensure!(args.next().is_none(), "extra handoff arguments");
    let exe = env::current_exe()?.canonicalize()?;
    let stage = exe.parent().context("missing stage")?;
    let state = stage.parent().context("missing state directory")?;
    ensure!(
        state.ends_with(".insfix")
            && stage
                .file_name()
                .is_some_and(|n| n.to_string_lossy().starts_with("update-")),
        "invalid handoff directory"
    );
    let root = state.parent().context("missing installation root")?;
    wait_for_exit(Some(pid))?;
    let game = Game::open(root)?;
    let file = check_path(stage, "release")?;
    // The signed receipt can be large. Drop it even when installation fails.
    struct Finished<'a>(&'a Path);
    impl Drop for Finished<'_> {
        fn drop(&mut self) {
            let _ = fs::remove_file(self.0.join("release"));
            let _ = fs::File::create_new(self.0.join("complete"));
        }
    }
    let _finished = Finished(stage);
    let offer = Envelope::open(&file)?;
    game.authorize(&offer)?;
    ensure!(
        offer.manifest.version == build_version()
            && game
                .installed()?
                .is_none_or(|old| offer.manifest.version > old.manifest.version),
        "stale or mismatched updater handoff"
    );
    ensure!(
        offer.helper()? == read(&exe, 32 << 20)?,
        "updater does not match signed package"
    );
    wait_for_exit(None)?;
    crate::apply_offer(&game, root, &offer, Some(&exe), request, offline)
}

// A previous generation may still be mapped. Only remove a completed
// handoff's own files. Unknown contents are never removed recursively.
pub fn cleanup(state: &Path) {
    let Ok(entries) = fs::read_dir(state) else {
        return;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(name) = name.to_str().filter(|n| n.starts_with("update-")) else {
            continue;
        };
        let Ok(dir) = check_path(state, name) else {
            continue;
        };
        if !dir.join("complete").is_file() {
            continue;
        }
        let Ok(exe) = check_path(&dir, "InsFix.exe") else {
            continue;
        };
        if exe.exists() && fs::remove_file(exe).is_err() {
            continue;
        }
        let _ = fs::remove_file(dir.join("complete"));
        let _ = fs::remove_dir(dir);
    }
}
