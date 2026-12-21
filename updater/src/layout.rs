//! Both signed inventory entries and saved journal paths use this grammar.
//! Windows aliases and user configuration never become extraction destinations.
use anyhow::{Result, ensure};
use serde::Deserialize;
use std::collections::BTreeSet;

pub const LEGACY: &str = include_str!("../legacy-paths.txt");
pub const RECEIPT: &str = ".insfix/installed";
pub const INDEX: &str = "insfix.json";
pub const MAX_FILES: usize = 4096;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Layout {
    format: u32,
    files: Vec<String>,
}

pub fn validate_path(name: &str) -> Result<()> {
    ensure!(name.len() <= 200, "oversize game path");
    for part in name.split('/') {
        let stem = part.split('.').next().unwrap_or_default();
        let device = matches!(stem, "con" | "prn" | "aux" | "nul")
            || (stem.len() == 4
                && (stem.starts_with("com") || stem.starts_with("lpt"))
                && stem.as_bytes()[3].is_ascii_digit());
        ensure!(
            !stem.is_empty()
                && !device
                && !part.ends_with('.')
                && part
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"_.-".contains(&b)),
            "unsupported path {name}"
        );
    }
    let (parent, file) = name
        .rsplit_once('/')
        .ok_or_else(|| anyhow::anyhow!("missing directory"))?;
    if file.ends_with(".dll") {
        ensure!(
            matches!(parent, "bin" | "insurgency/bin"),
            "invalid DLL destination"
        );
    } else {
        let area = parent
            .strip_prefix("insurgency/")
            .and_then(|s| s.split('/').next());
        ensure!(
            matches!(
                area,
                Some("custom" | "html" | "scripts" | "resource" | "materials" | "models" | "sound")
            ),
            "unsupported game directory {parent}"
        );
        let ext = file.rsplit_once('.').map(|(_, ext)| ext);
        ensure!(
            matches!(
                ext,
                Some(
                    "res"
                        | "playlist"
                        | "html"
                        | "css"
                        | "js"
                        | "json"
                        | "txt"
                        | "png"
                        | "jpg"
                        | "jpeg"
                        | "svg"
                        | "webp"
                        | "gif"
                        | "woff"
                        | "woff2"
                        | "ttf"
                        | "vtf"
                        | "vmt"
                        | "wav"
                        | "mp3"
                        | "mdl"
                        | "vvd"
                        | "vtx"
                        | "phy"
                )
            ),
            "unsupported asset {name}"
        );
    }
    Ok(())
}

pub fn parse(data: &[u8]) -> Result<Vec<String>> {
    let layout: Layout = serde_json::from_slice(data)?;
    ensure!(
        layout.format == 2 && (1..=MAX_FILES).contains(&layout.files.len()),
        "unsupported package layout"
    );
    let paths: BTreeSet<_> = layout.files.iter().map(String::as_str).collect();
    ensure!(
        paths.len() == layout.files.len() && paths.contains("insurgency/bin/client.dll"),
        "duplicate path or missing client"
    );
    for path in &paths {
        validate_path(path)?;
        for (pos, _) in path.match_indices('/') {
            ensure!(!paths.contains(&path[..pos]), "file also used as directory");
        }
    }
    Ok(layout.files)
}

pub fn member(path: &str, legacy: bool) -> String {
    if let Some(stem) = path.strip_suffix(".dll") {
        let stem = if legacy {
            stem.rsplit('/').next().unwrap()
        } else {
            stem
        };
        format!("patches/{stem}.ifd")
    } else {
        path.to_owned()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_aliases_and_unmanaged_locations() {
        for name in [
            "../escape.txt",
            "bin/game.exe",
            "insurgency/cfg/autoexec.cfg",
            "insurgency/custom/../menu.txt",
            "insurgency/html/a:stream.txt",
            "insurgency/html/aux.txt",
            "insurgency/html/CON.txt",
            "insurgency/custom/x.dll",
            "insurgency/custom/.hidden/a.txt",
            "insurgency/html/x./a.txt",
            "insurgency/html/x\\a.txt",
            "insurgency/html//a.txt",
            RECEIPT,
        ] {
            assert!(validate_path(name).is_err(), "{name}");
        }
        for path in LEGACY.lines().chain([
            "insurgency/materials/insfix/test.vmt",
            "insurgency/html/news/1.png",
        ]) {
            validate_path(path).unwrap();
        }
    }
}
