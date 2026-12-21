//! The same detached FIDO assertion and exact manifest bytes as the game.
use anyhow::{Context, Result, ensure};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    fs::File,
    io::{Cursor, Read},
    path::Path,
    time::Duration,
};
use zip::{CompressionMethod, ZipArchive};

const URL: &str = env!("INSFIX_MANIFEST");
const KEYS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/UPD_PKS"));
const IDS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/UPD_IDS"));
const MAX: usize = 12 << 20;
pub const PATHS: &str = include_str!("../paths.txt");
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

fn fetch(url: &str, limit: usize) -> Result<Vec<u8>> {
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(90)))
        .build()
        .into();
    let mut response = agent
        .get(url)
        .call()
        .with_context(|| format!("downloading {url}"))?;
    ensure!(response.status() == 200, "unexpected HTTP response");
    Ok(response
        .body_mut()
        .with_config()
        .limit(limit as u64)
        .read_to_vec()?)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Manifest {
    pub version: u32,
    pub label: String,
    size: usize,
    sha256: String,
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
        m.version > 0 && (1..=MAX).contains(&m.size) && (1..=48).contains(&m.label.len()),
        "invalid release"
    );
    Ok(m)
}

pub enum Source<'a> {
    Github,
    Directory(&'a Path),
    Request(&'a Path),
}

pub struct Release {
    pub manifest: Manifest,
    pub receipt: Vec<u8>,
    pub payload: Vec<Vec<u8>>,
}

impl Release {
    pub fn load(source: Source) -> Result<Self> {
        let (msg, sig) = match source {
            Source::Github => (fetch(URL, 4096)?, fetch(&format!("{URL}.insig"), 153)?),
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
        let zip = match source {
            Source::Github => {
                ensure!(
                    manifest.url == format!("{}/{}", URL.trim_end_matches("/manifest.json"), name),
                    "incorrect GitHub package URL"
                );
                fetch(&manifest.url, manifest.size)?
            }
            Source::Directory(dir) => read(&dir.join(name), manifest.size)?,
            Source::Request(dir) => read(&dir.join(REQUEST[2]), manifest.size)?,
        };
        let mut receipt = (msg.len() as u32).to_le_bytes().to_vec();
        receipt.extend(msg);
        receipt.extend(sig);
        receipt.extend(zip);
        Self::parse(receipt)
    }

    // Also re-check the saved release before offline verify, repair or upgrade.
    pub fn parse(receipt: Vec<u8>) -> Result<Self> {
        let n =
            u32::from_le_bytes(receipt.get(..4).context("missing receipt")?.try_into()?) as usize;
        ensure!(n <= 4096 && receipt.len() >= 4 + n + 153, "invalid receipt");
        let manifest = verify(&receipt[4..4 + n], &receipt[4 + n..4 + n + 153])?;
        let data = &receipt[4 + n + 153..];
        ensure!(
            data.len() == manifest.size && format!("{:x}", Sha256::digest(data)) == manifest.sha256,
            "release checksum mismatch"
        );
        let mut zip = ZipArchive::new(Cursor::new(data))?;
        let names = PATHS.lines().chain(["LICENSE", "InsFix.exe"]);
        ensure!(zip.len() == names.clone().count(), "wrong package contents");
        let mut payload = Vec::new();
        for (i, name) in names.enumerate() {
            let member = if let Some(dll) = name.strip_suffix(".dll") {
                format!("patches/{}.ifd", dll.rsplit('/').next().unwrap())
            } else {
                name.to_owned()
            };
            let mut file = zip.by_index(i)?;
            ensure!(
                file.name_raw() == member.as_bytes()
                    && file.compression() == CompressionMethod::Stored
                    && file.size() == file.compressed_size()
                    && file.size() > 0
                    && file.size() <= MAX as u64,
                "unexpected member {member}"
            );
            let mut bytes = Vec::new();
            file.read_to_end(&mut bytes)?;
            ensure!(
                bytes.len() as u64 == file.size(),
                "incomplete member {member}"
            );
            if i < PATHS.lines().count() {
                payload.push(bytes);
            }
        }
        Ok(Self {
            manifest,
            receipt,
            payload,
        })
    }
}
