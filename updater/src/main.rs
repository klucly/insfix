mod bundle;
mod delta;
mod helper;
mod install;
mod layout;
#[cfg(windows)]
mod process;
#[cfg(windows)]
mod windows;

use anyhow::{Context, Result, bail, ensure};
use bundle::{Envelope, REQUEST, Source};
use std::{
    env, fs,
    path::{Path, PathBuf},
};

const LICENSES: &str = concat!(
    include_str!("../../LICENSE"),
    "\n",
    include_str!("../../THIRD_PARTY_NOTICES.txt")
);

const HELP: &str = "InsFix [install|update|verify|repair|rollback|uninstall] [--game DIR] [--bundle DIR]\nInsFix track [release|prerelease] [--game DIR]\nInsFix recover [--game DIR]\nInsFix --licenses\nPlace InsFix.exe beside insurgency.exe. With no options, install or update from GitHub.";

fn run() -> Result<String> {
    let mut args = env::args_os().skip(1);
    let action = args.next().unwrap_or_else(|| "install".into());
    let action = action.to_str().context(HELP)?;
    match action {
        #[cfg(windows)]
        "--handoff" => return windows::resume(args),
        "--licenses" => return Ok(LICENSES.to_owned()),
        "-h" | "--help" => return Ok(HELP.to_owned()),
        "install" | "update" | "verify" | "repair" | "rollback" | "uninstall" | "track"
        | "recover" => {}
        _ => bail!(HELP),
    }
    let mut game = env::current_exe()?
        .parent()
        .context("missing game directory")?
        .to_owned();
    let mut selection = None;
    let mut dir = None;
    let mut request = false;
    let mut pid = None;
    while let Some(flag) = args.next() {
        match flag.to_str() {
            Some(value @ ("release" | "prerelease"))
                if action == "track" && selection.is_none() =>
            {
                selection = Some(value == "prerelease");
            }
            Some("--game") => game = PathBuf::from(args.next().context(HELP)?),
            Some("--bundle") => dir = Some(PathBuf::from(args.next().context(HELP)?)),
            Some("--request") => request = true,
            Some("--wait") => {
                pid = Some(
                    args.next()
                        .context(HELP)?
                        .to_str()
                        .context(HELP)?
                        .parse::<u32>()?,
                )
            }
            _ => bail!(HELP),
        }
    }
    let online = matches!(action, "install" | "update");
    ensure!(online || (!request && dir.is_none()), HELP);
    ensure!(!request || (dir.is_none() && action == "update"), HELP);
    ensure!(pid.is_none() || request, HELP);
    ensure!(
        game.join("insurgency.exe").is_file(),
        "Place InsFix.exe beside insurgency.exe, then run it again."
    );
    // Track switches can cancel and requeue before the game exits. One
    // waiter consumes whichever request is still present at that point.
    #[cfg(windows)]
    let _waiter = if pid.is_some() {
        let state = install::check_path(&game, ".insfix")?;
        fs::create_dir_all(&state)?;
        let path = install::check_path(&state, "waiter.lock")?;
        let file = fs::File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(path)?;
        match file.try_lock() {
            Ok(()) => Some(file),
            Err(fs::TryLockError::WouldBlock) => return Ok(String::new()),
            Err(e) => return Err(e.into()),
        }
    } else {
        None
    };
    #[cfg(windows)]
    {
        windows::wait_for_exit(pid)?;
    }
    #[cfg(not(windows))]
    ensure!(pid.is_none(), "--wait requires the Windows build");
    let install = install::Game::open(&game)?;
    // A track switch may cancel an already queued request while this
    // process is waiting for the game. Never turn that into an online update.
    if pid.is_some() && !game.join(REQUEST[0]).try_exists()? {
        return Ok(String::new());
    }
    if action == "track" {
        if let Some(preview) = selection {
            install.set_track(preview)?;
        }
        let installed = install.installed()?.map_or_else(
            || "none".to_owned(),
            |e| {
                format!(
                    "{} build {} ({})",
                    if e.manifest.preview() {
                        "prerelease"
                    } else {
                        "release"
                    },
                    e.manifest.version,
                    e.manifest.label
                )
            },
        );
        return Ok(format!(
            "Selected {}. Installed {installed}.",
            if install.previews() {
                "prerelease"
            } else {
                "release"
            }
        ));
    }
    let recovery = action == "recover";
    if !online && !recovery {
        return install.run(action, None, None);
    }
    let enabled = !recovery && install.previews();
    #[cfg(windows)]
    if env::args_os().len() == 1 && !windows::confirm(enabled) {
        return Ok(String::new());
    }
    let scratch = install.scratch()?;
    let offer = {
        let source = if request {
            Source::Request(&game)
        } else if let Some(dir) = &dir {
            Source::Directory(dir)
        } else {
            Source::Github
        };
        let previous = install.installed()?;
        let Some(next) = Envelope::download(
            source,
            &scratch.path().join("release"),
            enabled,
            previous.as_ref().map(|e| &e.manifest),
        )?
        else {
            let old = previous.context("missing installed release")?;
            let message = format!(
                "Installed build {} ({}) is ahead of the selected feed. No downgrade applied.",
                old.manifest.version, old.manifest.label
            );
            #[cfg(windows)]
            if env::args_os().len() == 1 {
                windows::inform(&message);
            }
            return Ok(message);
        };
        next
    };
    // Stable-only recovery stops at the first bridge, like an explicit bundle.
    let single = dir.is_some() || recovery;
    #[cfg(windows)]
    {
        windows::wait_for_exit(None)?;
        if windows::upgrade(&install, &offer, scratch.path(), request, single)? {
            let _ = scratch.keep();
            return Ok(String::new());
        }
    }
    apply_offer(&install, &game, &offer, None, request, single)
}

fn apply_offer(
    install: &install::Game,
    game: &Path,
    offer: &Envelope,
    helper: Option<&Path>,
    request: bool,
    offline: bool,
) -> Result<String> {
    let result = install.run("update", Some(offer), helper)?;
    if request {
        for name in REQUEST {
            let _ = fs::remove_file(game.join(name));
        }
    }
    // Every transition is a complete installation. If the next connection
    // fails, the game can still start and check its new channel next time.
    if !offline && offer.manifest.version == env!("INSFIX_CHANNEL").parse::<u32>()? {
        continue_update(install, offer).with_context(|| {
            format!(
                "Build {} installed. Check for updates again to finish the transition",
                offer.manifest.version
            )
        })
    } else {
        Ok(result)
    }
}

fn continue_update(install: &install::Game, offer: &Envelope) -> Result<String> {
    let scratch = install.scratch()?;
    let Some(next) = offer.successor(&scratch.path().join("release"), install.previews())? else {
        return Ok("Transition release is current.".into());
    };
    #[cfg(windows)]
    {
        windows::wait_for_exit(None)?;
        if windows::upgrade(install, &next, scratch.path(), false, false)? {
            let _ = scratch.keep();
            return Ok(String::new());
        }
    }
    install.run("update", Some(&next), None)
}

fn main() {
    // The i686 build uses rustls with ring. ureq's provider-free feature
    // requires us to select the provider before the first HTTPS request.
    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();
    match run() {
        Ok(message) => {
            if !message.is_empty() {
                println!("{message}");
            }
        }
        Err(err) => {
            let message = format!("InsFix could not finish.\n\n{err:#}");
            eprintln!("{message}");
            #[cfg(windows)]
            if env::args_os().len() == 1
                || env::args_os().any(|arg| arg == "--wait" || arg == "--handoff")
            {
                windows::show_error(&message);
            }
            std::process::exit(1);
        }
    }
}
