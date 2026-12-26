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
const RELEASES: &str = env!("INSFIX_RELEASES");
const KEYS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/UPD_PKS"));
const IDS: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/UPD_IDS"));
const HISTORY: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/history"));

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

fn fetch(url: &str, limit: u64, seconds: u64) -> Result<impl Read> {
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .timeout_global(Some(Duration::from_secs(seconds)))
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

fn document(url: &str, limit: u64, seconds: u64) -> Result<Vec<u8>> {
    let mut bytes = Vec::new();
    fetch(url, limit, seconds)?.read_to_end(&mut bytes)?;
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
    #[serde(default, deserialize_with = "present")]
    track: Option<String>,
    #[serde(default, deserialize_with = "present")]
    generation: Option<u32>,
}

// Missing fields identify legacy releases. Explicit nulls are invalid.
fn present<'de, D: serde::Deserializer<'de>, T: Deserialize<'de>>(
    d: D,
) -> Result<Option<T>, D::Error> {
    T::deserialize(d).map(Some)
}

impl Manifest {
    pub fn preview(&self) -> bool {
        self.track.is_some()
    }

    fn validate_track(&self, purpose: Purpose) -> Result<()> {
        match (self.track.as_deref(), self.generation) {
            (None, None) => Ok(()),
            (Some("prerelease"), Some(g)) => {
                ensure!(
                    self.version > g && Source::Github.allows_download(self.version, &self.url),
                    "invalid prerelease generation or URL"
                );
                if let Purpose::Offer = purpose {
                    ensure!(
                        g == env!("INSFIX_CHANNEL").parse::<u32>()?,
                        "wrong prerelease generation"
                    );
                }
                Ok(())
            }
            _ => anyhow::bail!("invalid release track"),
        }
    }

    pub fn consistent_with(&self, other: &Self) -> Result<()> {
        ensure!(
            self.version != other.version
                || (self.sha256 == other.sha256
                    && self.track == other.track
                    && self.generation == other.generation),
            "conflicting release version"
        );
        Ok(())
    }
}

#[derive(Clone, Copy)]
enum Purpose {
    Offer,
    Receipt,
}

fn signer(id: &[u8], version: u32, purpose: Purpose) -> Result<VerifyingKey> {
    if let Purpose::Receipt = purpose {
        for row in HISTORY.chunks_exact(4 + 2 * 80) {
            if version < u32::from_le_bytes(row[..4].try_into()?) {
                let pair = row[4..]
                    .chunks_exact(80)
                    .find(|pair| &pair[32..] == id)
                    .context("unknown historical receipt signer")?;
                return Ok(VerifyingKey::from_bytes(pair[..32].try_into()?)?);
            }
        }
    }
    let index = IDS
        .chunks_exact(48)
        .position(|cred| cred == id)
        .context("unknown release signer")?;
    Ok(VerifyingKey::from_bytes(
        KEYS[index * 32..][..32].try_into()?,
    )?)
}

fn verify(msg: &[u8], assertion: &[u8], purpose: Purpose) -> Result<Manifest> {
    ensure!(
        msg.len() <= 4096 && assertion.len() == 153 && assertion.starts_with(b"IFA1"),
        "invalid assertion"
    );
    let m: Manifest = serde_json::from_slice(msg)?;
    let key = signer(&assertion[4..52], m.version, purpose)?;
    if let Purpose::Offer = purpose {
        ensure!(
            m.version >= env!("INSFIX_CHANNEL").parse::<u32>()?,
            "release precedes the active update channel"
        );
    }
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
    ensure!(
        m.version > 0 && m.size != 0 && (1..=48).contains(&m.label.len()),
        "invalid release"
    );
    m.validate_track(purpose)?;
    Ok(m)
}

pub enum Source<'a> {
    Github,
    Directory(&'a Path),
    Request(&'a Path),
    Lan(&'a str),
}

impl Source<'_> {
    fn allows_download(&self, version: u32, url: &str) -> bool {
        match self {
            Self::Directory(_) => return false,
            Self::Lan(base) => return url == format!("{base}/{version}.zip"),
            _ => (),
        }
        // The game can queue a signed LAN offer as well as a GitHub release.
        url == format!("{RELEASES}/download/v{version}/{version}.zip")
            || (matches!(self, Self::Request(_))
                && url.starts_with("http://")
                && url.ends_with(&format!("/{version}.zip")))
    }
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

struct Offer {
    msg: Vec<u8>,
    sig: Vec<u8>,
    manifest: Manifest,
}

impl Offer {
    fn remote(url: &str, source: &Source, preview: bool) -> Result<Self> {
        let seconds = if preview { 5 } else { 30 };
        let msg = document(url, 4096, seconds)?;
        let sig = document(&format!("{url}.insig"), 153, seconds)?;
        let manifest = verify(&msg, &sig, Purpose::Offer)?;
        ensure!(
            manifest.preview() == preview
                && source.allows_download(manifest.version, &manifest.url),
            "unexpected update feed or download URL"
        );
        Ok(Self { msg, sig, manifest })
    }

    fn choose(
        self,
        enabled: bool,
        mut fetch_preview: impl FnMut() -> Result<Self>,
    ) -> Result<Self> {
        if enabled {
            match fetch_preview().or_else(|_| fetch_preview()) {
                Ok(other) => {
                    self.manifest.consistent_with(&other.manifest)?;
                    if other.manifest.version > self.manifest.version {
                        return Ok(other);
                    }
                }
                Err(e) => eprintln!("Prerelease feed unavailable, using release: {e:#}"),
            }
        }
        Ok(self)
    }

    fn github(enabled: bool) -> Result<Self> {
        let stable = Self::remote(URL, &Source::Github, false)?;
        stable.choose(enabled, || {
            Self::remote(env!("INSFIX_PREVIEW"), &Source::Github, true)
        })
    }
}

impl Envelope {
    pub fn successor(&self, path: &Path, enabled: bool) -> Result<Option<Self>> {
        let old = &self.manifest;
        let (source, offer) = if old.url.starts_with("http://") {
            let base = old
                .url
                .strip_suffix(&format!("/{}.zip", old.version))
                .context("invalid transition package URL")?;
            let url = format!("{base}/g{}-manifest.json", env!("INSFIX_CHANNEL"));
            let source = Source::Lan(base);
            let next = Offer::remote(&url, &source, false)?;
            (source, next)
        } else {
            ensure!(
                Source::Github.allows_download(old.version, &old.url),
                "unknown transition source"
            );
            (Source::Github, Offer::github(enabled)?)
        };
        ensure!(
            offer.manifest.version >= old.version,
            "transition offered a downgrade"
        );
        old.consistent_with(&offer.manifest)?;
        if offer.manifest.version == old.version {
            return Ok(None);
        }
        Self::download_verified(source, path, &offer.msg, &offer.sig, offer.manifest).map(Some)
    }

    // None is an online no-op when the installed build is ahead of the feed.
    pub fn download(
        source: Source,
        path: &Path,
        enabled: bool,
        prior: Option<&Manifest>,
    ) -> Result<Option<Self>> {
        let offer = match source {
            Source::Lan(_) => anyhow::bail!("LAN downloads require a signed game request"),
            Source::Github => Offer::github(enabled)?,
            Source::Directory(dir) | Source::Request(dir) => {
                let (a, b) = if matches!(source, Source::Directory(_)) {
                    ("manifest.json", "manifest.json.insig")
                } else {
                    (REQUEST[0], REQUEST[1])
                };
                let msg = read(&dir.join(a), 4096)?;
                let sig = read(&dir.join(b), 153)?;
                let manifest = verify(&msg, &sig, Purpose::Offer)?;
                ensure!(
                    !manifest.preview() || enabled,
                    "prerelease requires explicit opt-in"
                );
                if matches!(source, Source::Request(_)) {
                    ensure!(
                        source.allows_download(manifest.version, &manifest.url),
                        "unexpected signed download URL"
                    );
                }
                Offer { msg, sig, manifest }
            }
        };
        if let Some(old) = prior {
            old.consistent_with(&offer.manifest)?;
            if matches!(source, Source::Github) && old.version > offer.manifest.version {
                return Ok(None);
            }
            ensure!(
                old.version <= offer.manifest.version,
                "refusing a downgrade"
            );
        }
        Self::download_verified(source, path, &offer.msg, &offer.sig, offer.manifest).map(Some)
    }

    fn download_verified(
        source: Source,
        path: &Path,
        msg: &[u8],
        sig: &[u8],
        manifest: Manifest,
    ) -> Result<Self> {
        let name = format!("{}.zip", manifest.version);
        let mut out = File::create_new(path)?;
        out.write_all(&(msg.len() as u32).to_le_bytes())?;
        out.write_all(msg)?;
        out.write_all(sig)?;
        let size = u64::from(manifest.size);
        let local = match source {
            Source::Directory(dir) => Some(dir.join(&name)),
            Source::Request(dir) => {
                let file = dir.join(REQUEST[2]);
                file.try_exists()?.then_some(file)
            }
            Source::Github | Source::Lan(_) => None,
        };
        let length = if let Some(file) = local {
            io::copy(&mut File::open(file)?.take(size + 1), &mut out)?
        } else {
            ensure!(
                source.allows_download(manifest.version, &manifest.url),
                "unexpected signed download URL"
            );
            io::copy(&mut fetch(&manifest.url, size + 1, 900)?, &mut out)?
        };
        ensure!(length == size, "release length mismatch");
        out.sync_all()?;
        drop(out);
        Self::open(path)
    }

    pub fn open(path: &Path) -> Result<Self> {
        Self::open_verified(path, Purpose::Offer)
    }

    pub fn installed(path: &Path) -> Result<Self> {
        Self::open_verified(path, Purpose::Receipt)
    }

    fn open_verified(path: &Path, purpose: Purpose) -> Result<Self> {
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
        let manifest = verify(&msg, &sig, purpose)?;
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

#[cfg(test)]
mod tests {
    use super::*;

    fn offer(version: u32, preview: bool) -> Offer {
        Offer {
            msg: vec![],
            sig: vec![],
            manifest: Manifest {
                version,
                label: "test".to_owned(),
                size: 1,
                sha256: "test".to_owned(),
                url: format!("{RELEASES}/download/v{version}/{version}.zip"),
                track: preview.then(|| "prerelease".to_owned()),
                generation: preview.then(|| env!("INSFIX_CHANNEL").parse().unwrap()),
            },
        }
    }

    #[test]
    fn highest_eligible_build_and_failure_policy() {
        let stable = || offer(50, false);
        assert!(
            !stable()
                .choose(false, || panic!("contacted preview feed"))
                .unwrap()
                .manifest
                .preview()
        );
        assert!(
            stable()
                .choose(true, || Ok(offer(51, true)))
                .unwrap()
                .manifest
                .preview()
        );
        assert!(
            !stable()
                .choose(true, || Ok(offer(49, true)))
                .unwrap()
                .manifest
                .preview()
        );
        assert!(stable().choose(true, || Ok(offer(50, true))).is_err());
        let mut attempts = 0;
        let fallback = stable()
            .choose(true, || {
                attempts += 1;
                anyhow::bail!("missing or mismatched feed")
            })
            .unwrap();
        assert_eq!(attempts, 2);
        assert!(!fallback.manifest.preview());
    }

    #[test]
    fn signed_track_requires_both_fields_and_matching_generation() {
        let g: u32 = env!("INSFIX_CHANNEL").parse().unwrap();
        let mut m = offer(g + 2, true).manifest;
        m.validate_track(Purpose::Offer).unwrap();
        m.generation = Some(g + 1);
        assert!(m.validate_track(Purpose::Offer).is_err());
        m.validate_track(Purpose::Receipt).unwrap();
        m.generation = None;
        assert!(m.validate_track(Purpose::Offer).is_err());
        for fields in [
            r#""track":null"#,
            r#""generation":null"#,
            r#""track":"prerelease","track":"release""#,
        ] {
            let json =
                format!(r#"{{"version":1,"label":"x","size":1,"sha256":"x","url":"x",{fields}}}"#);
            assert!(serde_json::from_str::<Manifest>(&json).is_err());
        }
    }

    #[test]
    fn downloads_follow_the_signed_version() {
        let tagged = format!("{RELEASES}/download/v47/47.zip");
        for source in [Source::Github, Source::Request(Path::new("."))] {
            assert!(source.allows_download(47, &tagged));
            assert!(!source.allows_download(48, &tagged));
            for path in [
                "latest/download/47.zip",
                "download/v48/47.zip",
                "download/v47/48.zip",
            ] {
                assert!(!source.allows_download(47, &format!("{RELEASES}/{path}")));
            }
        }
        let dev = "http://127.0.0.1:8767/47.zip";
        assert!(Source::Request(Path::new(".")).allows_download(47, dev));
        assert!(!Source::Github.allows_download(47, dev));
        assert!(!Source::Directory(Path::new(".")).allows_download(47, &tagged));
    }
}
