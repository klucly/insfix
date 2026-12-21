//! The same detached FIDO assertion and exact manifest bytes as the game.
use crate::layout;
use anyhow::{Context, Result, ensure};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs::File,
    io::{self, BufReader, Read, Write},
    path::{Path, PathBuf},
    time::Duration,
};
use zip::{CompressionMethod, ZipArchive};

const URL: &str = env!("INSFIX_MANIFEST");
const KEYS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/UPD_PKS"));
const IDS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/UPD_IDS"));

pub const REQUEST: [&str; 3] = [
    "insurgency/insfix-request.json",
    "insurgency/insfix-request.json.insig",
    "insurgency/insfix-request.zip",
];

pub fn read(path: &Path, limit: usize) -> Result<Vec<u8>> {
    let f = File::open(path).with_context(|| path.display().to_string())?;
    ensure!(f.metadata()?.is_file(), "expected file {}", path.display());
    let mut data = Vec::new();
    f.take(limit as u64 + 1).read_to_end(&mut data)?;
    ensure!(data.len() <= limit, "oversize file {}", path.display());
    Ok(data)
}

fn fetch(url: &str, limit: u64) -> Result<impl Read> {
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(900)))
        .build()
        .into();
    let response = agent
        .get(url)
        .call()
        .with_context(|| format!("downloading {url}"))?;
    ensure!(response.status() == 200, "unexpected HTTP response");
    Ok(response
        .into_body()
        .into_with_config()
        .limit(limit)
        .reader())
}

fn document(url: &str, limit: u64) -> Result<Vec<u8>> {
    let mut bytes = Vec::new();
    fetch(url, limit)?.read_to_end(&mut bytes)?;
    Ok(bytes)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Manifest {
    pub version: u32,
    pub label: String,
    size: u32,
    pub sha256: String,
    url: String,
}

fn verify(msg: &[u8], assertion: &[u8]) -> Result<Manifest> {
    ensure!(
        msg.len() <= 4096 && assertion.len() == 153 && assertion.starts_with(b"IFA1"),
        "invalid assertion"
    );
    let index = IDS
        .chunks_exact(48)
        .position(|id| id == &assertion[4..52])
        .context("unknown release signer")?;
    let key = VerifyingKey::from_bytes(KEYS[index * 32..][..32].try_into()?)?;
    let auth = &assertion[52..89];
    ensure!(
        auth[..32] == Sha256::digest(b"update.insfix.dev")[..] && auth[32] & 0xe7 == 5,
        "incorrect authenticator data"
    );
    let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(msg));
    let client = format!(
        r#"{{"type":"webauthn.get","challenge":"{challenge}","origin":"https://update.insfix.dev"}}"#
    );
    let mut signed = auth.to_vec();
    signed.extend(Sha256::digest(client.as_bytes()));
    key.verify_strict(&signed, &Signature::from_slice(&assertion[89..])?)
        .context("release signature mismatch")?;
    let m: Manifest = serde_json::from_slice(msg)?;
    ensure!(
        m.version > 0 && m.size != 0 && (1..=48).contains(&m.label.len()),
        "invalid release"
    );
    Ok(m)
}

pub enum Source<'a> {
    Github,
    Directory(&'a Path),
    Request(&'a Path),
}

// The on-disk receipt remains compatible with builds 45/46. A short length,
// signed JSON and assertion precede the ZIP. No whole archive allocation.
pub struct Envelope {
    pub manifest: Manifest,
    pub path: PathBuf,
    offset: u64,
    verified: File,
}

pub struct Release {
    pub files: BTreeMap<String, PathBuf>,
}

pub fn hash(path: &Path) -> Result<String> {
    let mut hasher = Sha256::new();
    io::copy(&mut File::open(path)?, &mut hasher)?;
    Ok(format!("{:x}", hasher.finalize()))
}

impl Envelope {
    pub fn download(source: Source, path: &Path) -> Result<Self> {
        let (msg, sig) = match source {
            Source::Github => (
                document(URL, 4096)?,
                document(&format!("{URL}.insig"), 153)?,
            ),
            Source::Directory(dir) => (
                read(&dir.join("manifest.json"), 4096)?,
                read(&dir.join("manifest.json.insig"), 153)?,
            ),
            Source::Request(dir) => (
                read(&dir.join(REQUEST[0]), 4096)?,
                read(&dir.join(REQUEST[1]), 153)?,
            ),
        };
        let manifest = verify(&msg, &sig)?;
        let name = format!("{}.zip", manifest.version);
        let mut out = File::create_new(path)?;
        out.write_all(&(msg.len() as u32).to_le_bytes())?;
        out.write_all(&msg)?;
        out.write_all(&sig)?;
        let github = format!("{}/{}", URL.trim_end_matches("/manifest.json"), name);
        let size = u64::from(manifest.size);
        let local = match source {
            Source::Directory(dir) => Some(dir.join(&name)),
            Source::Request(dir) => {
                let file = dir.join(REQUEST[2]);
                if file.try_exists()? {
                    Some(file)
                } else {
                    ensure!(
                        manifest.url == github
                            || (manifest.url.starts_with("http://")
                                && manifest.url.ends_with(&format!("/{name}"))),
                        "unexpected signed download URL"
                    );
                    None
                }
            }
            Source::Github => {
                ensure!(manifest.url == github, "incorrect GitHub package URL");
                None
            }
        };
        let length = if let Some(file) = local {
            io::copy(&mut File::open(file)?.take(size + 1), &mut out)?
        } else {
            io::copy(&mut fetch(&manifest.url, size + 1)?, &mut out)?
        };
        ensure!(length == size, "release length mismatch");
        out.sync_all()?;
        drop(out);
        Self::open(path)
    }

    pub fn open(path: &Path) -> Result<Self> {
        // Read members from the very handle whose bytes passed verification.
        // Allow delete sharing on Windows. The installer also closes the
        // previous receipt before replacement for compatibility with Proton.
        let mut options = File::options();
        options.read(true);
        #[cfg(windows)]
        {
            use std::os::windows::fs::OpenOptionsExt;
            options.share_mode(1 | 4); // FILE_SHARE_READ | FILE_SHARE_DELETE
        }
        let mut file = options.open(path)?;
        let mut prefix = [0; 4];
        file.read_exact(&mut prefix)?;
        let n = u32::from_le_bytes(prefix) as usize;
        ensure!(n <= 4096, "invalid receipt");
        let mut msg = vec![0; n];
        let mut sig = [0; 153];
        file.read_exact(&mut msg)?;
        file.read_exact(&mut sig)?;
        let manifest = verify(&msg, &sig)?;
        let offset = (4 + n + 153) as u64;
        ensure!(
            file.metadata()?.len() == offset + u64::from(manifest.size),
            "release length mismatch"
        );
        let mut digest = Sha256::new();
        io::copy(&mut file, &mut digest)?;
        ensure!(
            format!("{:x}", digest.finalize()) == manifest.sha256,
            "release checksum mismatch"
        );
        Ok(Self {
            manifest,
            path: path.to_owned(),
            verified: file,
            offset,
        })
    }

    fn archive(&self) -> Result<ZipArchive<BufReader<File>>> {
        let zip = ZipArchive::new(BufReader::new(self.verified.try_clone()?))?;
        ensure!(zip.offset() == self.offset, "unexpected package offset");
        Ok(zip)
    }

    // Bootstrap contract: find a signed successor without requiring the old
    // unpacker to understand any of the new payload's file types or policy.
    #[cfg(windows)]
    pub fn helper(&self) -> Result<Vec<u8>> {
        let mut zip = self.archive()?;
        let mut file = zip.by_name("InsFix.exe")?;
        ensure!(
            file.name_raw() == b"InsFix.exe"
                && file.compression() == CompressionMethod::Stored
                && file.size() == file.compressed_size()
                && file.size() <= 32 << 20,
            "unsupported updater"
        );
        let mut data = Vec::new();
        file.read_to_end(&mut data)?;
        ensure!(
            data.starts_with(b"MZ") && data.len() as u64 == file.size(),
            "invalid updater"
        );
        Ok(data)
    }

    pub fn unpack(&self, dir: &Path) -> Result<Release> {
        std::fs::create_dir(dir)?;
        let mut zip = self.archive()?;
        let legacy = zip.index_for_name(layout::INDEX).is_none();
        let paths = if legacy {
            layout::LEGACY.lines().map(str::to_owned).collect()
        } else {
            let mut index = zip.by_index(0)?;
            ensure!(
                index.name_raw() == layout::INDEX.as_bytes()
                    && index.size() <= 1 << 20
                    && index.compression() == CompressionMethod::Stored
                    && index.size() == index.compressed_size(),
                "invalid inventory"
            );
            let mut data = Vec::new();
            index.read_to_end(&mut data)?;
            layout::parse(&data)?
        };
        let start = usize::from(!legacy);
        // Older receipts predate the separate notices member.
        let notices = !legacy && zip.index_for_name("THIRD_PARTY_NOTICES.txt").is_some();
        ensure!(
            zip.len() == start + paths.len() + 2 + usize::from(notices),
            "wrong package contents"
        );
        let mut files = BTreeMap::new();
        let mut end = self.offset;
        let count = zip.len();
        for i in 0..count {
            let mut file = zip.by_index(i)?;
            let path = i.checked_sub(start).and_then(|n| paths.get(n));
            let expected = match path {
                Some(name) => layout::member(name, legacy),
                None if i == 0 => layout::INDEX.to_owned(),
                None if i == start + paths.len() => "LICENSE".to_owned(),
                None if i + 1 == count => "InsFix.exe".to_owned(),
                None => "THIRD_PARTY_NOTICES.txt".to_owned(),
            };
            ensure!(
                file.name_raw() == expected.as_bytes()
                    && file.header_start() == end
                    && file.compression() == CompressionMethod::Stored
                    && file.size() == file.compressed_size()
                    && file.size() > 0
                    && file.size() <= u64::from(self.manifest.size),
                "unexpected member {expected}"
            );
            end = file
                .data_start()
                .checked_add(file.size())
                .context("invalid member range")?;
            let length = if let Some(name) = path {
                let dst = dir.join(i.to_string());
                let mut f = File::create_new(&dst)?;
                let copied = io::copy(&mut file, &mut f)?;
                files.insert(name.clone(), dst);
                copied
            } else {
                io::copy(&mut file, &mut io::sink())?
            };
            ensure!(length == file.size(), "incomplete member {expected}");
        }
        ensure!(
            end == zip.central_directory_start(),
            "unlisted archive data"
        );
        Ok(Release { files })
    }
}
