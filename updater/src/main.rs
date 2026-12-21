mod bundle;
mod delta;
mod install;
#[cfg(windows)]
mod windows;

use anyhow::{Context, Result, bail, ensure};
use bundle::{REQUEST, Release, Source};
use std::{env, fs, path::PathBuf};

const HELP: &str = "InsFix [install|update|verify|repair|rollback|uninstall] [--game DIR] [--bundle DIR]\nPlace InsFix.exe beside insurgency.exe. With no options, install or update from GitHub.";

fn run() -> Result<String> {
    let mut args = env::args_os().skip(1);
    let action = args.next().unwrap_or_else(|| "install".into());
    let action = action.to_str().context(HELP)?;
    match action {
        "-h" | "--help" => return Ok(HELP.to_owned()),
        "install" | "update" | "verify" | "repair" | "rollback" | "uninstall" => {}
        _ => bail!(HELP),
    }
    let mut game = env::current_exe()?
        .parent()
        .context("missing game directory")?
        .to_owned();
    let mut dir = None;
    let mut request = false;
    let mut pid = None;
    while let Some(flag) = args.next() {
        match flag.to_str() {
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
    #[cfg(windows)]
    {
        if env::args_os().len() == 1 && !windows::confirm() {
            return Ok(String::new());
        }
        windows::wait_for_exit(pid)?;
    }
    #[cfg(not(windows))]
    ensure!(pid.is_none(), "--wait requires the Windows build");
    let install = install::Game::open(&game)?;
    let release = if online {
        let source = if request {
            Source::Request(&game)
        } else if let Some(dir) = &dir {
            Source::Directory(dir)
        } else {
            Source::Github
        };
        Some(Release::load(source)?)
    } else {
        None
    };
    #[cfg(windows)]
    windows::wait_for_exit(None)?;
    let result = install.run(action, release)?;
    if request {
        for name in REQUEST {
            let _ = fs::remove_file(game.join(name));
        }
    }
    Ok(result)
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
            if env::args_os().len() == 1 || env::args_os().any(|arg| arg == "--wait") {
                windows::show_error(&message);
            }
            std::process::exit(1);
        }
    }
}
