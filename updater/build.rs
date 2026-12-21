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
    let url = source
        .lines()
        .find_map(|line| line.strip_prefix("#define UPD_GITHUB_MANIFEST "))
        .unwrap()
        .trim_matches('"');
    assert!(url.starts_with("https://github.com/") && url.ends_with("/manifest.json"));
    println!("cargo:rustc-env=INSFIX_MANIFEST={url}");
}
