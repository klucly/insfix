use std::{env, fs, path::PathBuf};

fn main() {
    println!("cargo:rerun-if-env-changed=INSFIX_KEY_HEADER");
    let header = env::var_os("INSFIX_KEY_HEADER")
        .map(PathBuf::from)
        .unwrap_or_else(|| "../patch/upd_embed.h".into());
    println!("cargo:rerun-if-changed={}", header.display());
    let source = fs::read_to_string(&header).expect("missing public key header");
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    for (name, size) in [("UPD_PKS", 64), ("UPD_IDS", 96)] {
        let contents = source
            .split_once(&format!(" {name}["))
            .unwrap()
            .1
            .split_once('{')
            .unwrap()
            .1
            .split_once('}')
            .unwrap()
            .0;
        let bytes: Vec<u8> = contents
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| u8::from_str_radix(s.strip_prefix("0x").unwrap(), 16).unwrap())
            .collect();
        assert_eq!(bytes.len(), size);
        fs::write(out.join(name), bytes).unwrap();
    }
    let version: u32 = source
        .lines()
        .find_map(|line| line.strip_prefix("#define UPD_VERSION "))
        .unwrap()
        .parse()
        .unwrap();
    println!("cargo:rustc-env=INSFIX_BUILD={version}");
    let channel: u32 = source
        .lines()
        .find_map(|line| line.strip_prefix("#define UPD_CHANNEL "))
        .unwrap()
        .parse()
        .unwrap();
    // Historical keys never enter the ordinary offer or handoff key set.
    let mut history = Vec::new();
    let mut previous = 0;
    for line in source
        .lines()
        .filter_map(|s| s.strip_prefix("// UPD_BEFORE "))
    {
        let mut fields = line.split_whitespace();
        let end: u32 = fields.next().unwrap().parse().unwrap();
        assert!(end > previous && end <= version);
        previous = end;
        history.extend(end.to_le_bytes());
        for _ in 0..2 {
            let pair = fields.next().unwrap();
            assert_eq!(pair.len(), 160);
            for i in (0..pair.len()).step_by(2) {
                history.push(u8::from_str_radix(&pair[i..i + 2], 16).unwrap());
            }
        }
        assert!(fields.next().is_none());
    }
    assert_eq!(previous, channel);
    fs::write(out.join("history"), history).unwrap();
    println!("cargo:rustc-env=INSFIX_CHANNEL={channel}");
    let url = source
        .lines()
        .find_map(|line| line.strip_prefix("#define UPD_GITHUB_MANIFEST "))
        .unwrap()
        .trim_matches('"');
    assert!(url.starts_with("https://github.com/"));
    let releases = url
        .strip_suffix(&format!("/latest/download/g{channel}-manifest.json"))
        .expect("expected a GitHub latest release manifest URL");
    let repo = releases
        .strip_prefix("https://github.com/")
        .and_then(|path| path.strip_suffix("/releases"))
        .expect("expected a GitHub repository");
    println!(
        "cargo:rustc-env=INSFIX_PREVIEW=https://raw.githubusercontent.com/{repo}/refs/heads/insfix-prerelease/g{channel}-manifest.json"
    );
    println!("cargo:rustc-env=INSFIX_MANIFEST={url}");
    println!("cargo:rustc-env=INSFIX_RELEASES={releases}");
}
