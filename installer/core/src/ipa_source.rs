use crate::config::{validate_github_repo, InstallerConfig, InstallerPaths};
use crate::error::{InstallerError, Result};
use crate::progress::{ProgressEvent, ProgressSink, ProgressStage};
use crate::util::{parse_sha256_manifest, sha256_file};
use crate::{
    CACHED_LATEST_IPA_NAME, ULTRAPOD_BUNDLE_ID, UNSIGNED_IPA_ASSET_NAME,
    UNSIGNED_IPA_SHA256_ASSET_NAME,
};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use zip::ZipArchive;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IpaOrigin {
    Bundled,
    Cached,
    Local,
    GithubRelease,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedIpa {
    pub origin: IpaOrigin,
    pub metadata: IpaMetadata,
}

/// Checks whether a bundle identifier belongs to UltraPod-Lite (`com.ultrapod.ultrapodLite` or team-scoped suffix).
pub fn is_ultrapod_bundle_id(bundle_id: &str) -> bool {
    bundle_id == ULTRAPOD_BUNDLE_ID
        || bundle_id.starts_with(&format!("{ULTRAPOD_BUNDLE_ID}."))
}

/// Validates that `path` is a genuine UltraPod-Lite `.ipa` package.
pub fn inspect_ultrapod_ipa(path: &Path) -> Result<IpaMetadata> {
    let meta = inspect_ipa(path)?;
    if !is_ultrapod_bundle_id(&meta.bundle_id) {
        return Err(InstallerError::InvalidIpa(format!(
            "该安装包不是 UltraPod-Lite（Bundle ID 为 {}，预期 {}）",
            meta.bundle_id, ULTRAPOD_BUNDLE_ID
        )));
    }
    Ok(meta)
}

/// Copies a verified UltraPod-Lite `.ipa` into `cache/UltraPod-Lite-latest.ipa` so unattended 7-day
/// background renewals always have a valid package even if the original file is moved or deleted.
pub fn cache_ultrapod_ipa(paths: &InstallerPaths, source_ipa: &Path) -> Result<PathBuf> {
    paths.ensure_dirs()?;
    let dest = paths.cache_dir().join(CACHED_LATEST_IPA_NAME);
    if source_ipa != dest {
        fs::copy(source_ipa, &dest)?;
    }
    Ok(dest)
}

/// Automatically locates a ready-to-install UltraPod-Lite `.ipa` without requiring the user
/// to manually browse for files:
/// 1. Bundled alongside the installer binary / resources (`UltraPod-Lite-unsigned.ipa`)
/// 2. Previously cached `cache/UltraPod-Lite-latest.ipa`
/// 3. Last manually selected local IPA path
pub fn resolve_ready_ultrapod_ipa(
    paths: &InstallerPaths,
    cfg: &InstallerConfig,
    bundled_search_dirs: &[PathBuf],
) -> Option<ResolvedIpa> {
    for dir in bundled_search_dirs {
        let candidate = dir.join(UNSIGNED_IPA_ASSET_NAME);
        if candidate.is_file() {
            if let Ok(metadata) = inspect_ultrapod_ipa(&candidate) {
                return Some(ResolvedIpa {
                    origin: IpaOrigin::Bundled,
                    metadata,
                });
            }
        }
    }

    let cached = paths.cache_dir().join(CACHED_LATEST_IPA_NAME);
    if cached.is_file() {
        if let Ok(metadata) = inspect_ultrapod_ipa(&cached) {
            return Some(ResolvedIpa {
                origin: IpaOrigin::Cached,
                metadata,
            });
        }
    }

    if let Some(ref last) = cfg.last_local_ipa {
        if last.is_file() {
            if let Ok(metadata) = inspect_ultrapod_ipa(last) {
                return Some(ResolvedIpa {
                    origin: IpaOrigin::Local,
                    metadata,
                });
            }
        }
    }

    None
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IpaMetadata {
    pub path: PathBuf,
    pub bundle_id: String,
    pub display_name: String,
    pub short_version: String,
    pub build_version: String,
    pub minimum_os_version: Option<String>,
    pub sha256: String,
    pub size_bytes: u64,
    pub app_dir_name: String,
    pub has_musickit_usage: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReleaseAssetInfo {
    pub name: String,
    pub browser_download_url: String,
    pub size: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReleaseInfo {
    pub tag_name: String,
    pub name: String,
    pub html_url: String,
    pub published_at: Option<String>,
    pub ipa_asset: ReleaseAssetInfo,
    pub sha256_asset: Option<ReleaseAssetInfo>,
}

/// Validates a local `.ipa` ZIP archive, parses `Payload/<App>.app/Info.plist`, and computes SHA-256.
pub fn inspect_ipa(path: &Path) -> Result<IpaMetadata> {
    if !path.exists() {
        return Err(InstallerError::InvalidIpa(format!(
            "IPA file does not exist: {}",
            path.display()
        )));
    }
    let meta = fs::metadata(path)?;
    let size_bytes = meta.len();
    let sha256 = sha256_file(path)?;

    let file = File::open(path)?;
    let mut archive = ZipArchive::new(file)?;

    let mut info_plist_name: Option<String> = None;
    let mut app_dir_name: Option<String> = None;

    for i in 0..archive.len() {
        let entry = archive.by_index(i)?;
        let name = entry.name().replace('\\', "/");
        if let Some(rest) = name.strip_prefix("Payload/") {
            if let Some((app_dir, inner)) = rest.split_once('/') {
                if app_dir.ends_with(".app") && inner == "Info.plist" {
                    info_plist_name = Some(entry.name().to_string());
                    app_dir_name = Some(app_dir.to_string());
                    break;
                }
            }
        }
    }

    let info_plist_entry = info_plist_name.ok_or_else(|| {
        InstallerError::InvalidIpa(
            "IPA does not contain Payload/<App>.app/Info.plist".into(),
        )
    })?;

    let mut plist_bytes = Vec::new();
    archive
        .by_name(&info_plist_entry)?
        .read_to_end(&mut plist_bytes)?;

    let dict = plist::Value::from_reader(std::io::Cursor::new(&plist_bytes))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::InvalidIpa("Info.plist root is not a dictionary".into()))?;

    let str_field = |key: &str| -> Option<String> {
        dict.get(key)
            .and_then(|v| v.as_string())
            .map(|s| s.to_string())
    };

    let bundle_id = str_field("CFBundleIdentifier").ok_or_else(|| {
        InstallerError::InvalidIpa("Info.plist missing CFBundleIdentifier".into())
    })?;
    let display_name = str_field("CFBundleDisplayName")
        .or_else(|| str_field("CFBundleName"))
        .unwrap_or_else(|| "UltraPod Lite".into());
    let short_version = str_field("CFBundleShortVersionString").unwrap_or_else(|| "0.0.0".into());
    let build_version = str_field("CFBundleVersion").unwrap_or_else(|| "1".into());
    let minimum_os_version = str_field("MinimumOSVersion");
    let has_musickit_usage = dict.contains_key("NSAppleMusicUsageDescription");

    Ok(IpaMetadata {
        path: path.to_path_buf(),
        bundle_id,
        display_name,
        short_version,
        build_version,
        minimum_os_version,
        sha256,
        size_bytes,
        app_dir_name: app_dir_name.unwrap_or_else(|| "Runner.app".into()),
        has_musickit_usage,
    })
}

pub fn verify_ipa_checksum(path: &Path, expected_sha256: &str) -> Result<()> {
    let expected = expected_sha256.trim().to_ascii_lowercase();
    let actual = sha256_file(path)?;
    if actual != expected {
        return Err(InstallerError::ChecksumMismatch { expected, actual });
    }
    Ok(())
}

pub fn verify_ipa_with_sidecar(ipa_path: &Path, sidecar_path: &Path) -> Result<()> {
    let manifest = fs::read_to_string(sidecar_path)?;
    let file_name = ipa_path.file_name().and_then(|s| s.to_str());
    let expected = parse_sha256_manifest(&manifest, file_name).ok_or_else(|| {
        InstallerError::InvalidIpa(format!(
            "Could not parse SHA-256 hash from {}",
            sidecar_path.display()
        ))
    })?;
    verify_ipa_checksum(ipa_path, &expected)
}

#[derive(Debug, Deserialize)]
struct GitHubReleaseApi {
    tag_name: String,
    name: Option<String>,
    html_url: String,
    published_at: Option<String>,
    assets: Vec<ReleaseAssetInfo>,
}

pub async fn fetch_latest_github_release(
    client: &reqwest::Client,
    github_repo: &str,
) -> Result<ReleaseInfo> {
    let repo = validate_github_repo(github_repo)?;
    let url = format!("https://api.github.com/repos/{repo}/releases/latest");
    let resp = client
        .get(&url)
        .header(reqwest::header::USER_AGENT, "UltraPod-Installer/0.1")
        .header(reqwest::header::ACCEPT, "application/vnd.github+json")
        .send()
        .await?
        .error_for_status()?;
    let rel: GitHubReleaseApi = resp.json().await?;

    let ipa_asset = rel
        .assets
        .iter()
        .find(|a| a.name == UNSIGNED_IPA_ASSET_NAME)
        .or_else(|| rel.assets.iter().find(|a| a.name.ends_with(".ipa")))
        .cloned()
        .ok_or_else(|| {
            InstallerError::InvalidIpa(format!(
                "Release {} does not contain an .ipa asset",
                rel.tag_name
            ))
        })?;

    let sha256_asset = rel
        .assets
        .iter()
        .find(|a| a.name == UNSIGNED_IPA_SHA256_ASSET_NAME || a.name == format!("{}.sha256", ipa_asset.name))
        .cloned();

    Ok(ReleaseInfo {
        tag_name: rel.tag_name.clone(),
        name: rel.name.unwrap_or(rel.tag_name),
        html_url: rel.html_url,
        published_at: rel.published_at,
        ipa_asset,
        sha256_asset,
    })
}

pub async fn download_release_ipa(
    client: &reqwest::Client,
    release: &ReleaseInfo,
    cache_dir: &Path,
    progress: &ProgressSink,
) -> Result<IpaMetadata> {
    fs::create_dir_all(cache_dir)?;
    let target_ipa = cache_dir.join(format!(
        "UltraPod-Lite-{}.ipa",
        release.tag_name.replace(['/', '\\', ':'], "_")
    ));

    progress(ProgressEvent::new(
        ProgressStage::FetchingIpa,
        1,
        3,
        10,
        format!("Downloading {} ...", release.ipa_asset.name),
    ));

    let ipa_bytes = client
        .get(&release.ipa_asset.browser_download_url)
        .header(reqwest::header::USER_AGENT, "UltraPod-Installer/0.1")
        .send()
        .await?
        .error_for_status()?
        .bytes()
        .await?;

    let mut f = File::create(&target_ipa)?;
    f.write_all(&ipa_bytes)?;
    f.sync_all()?;

    if let Some(ref sha_asset) = release.sha256_asset {
        progress(ProgressEvent::new(
            ProgressStage::FetchingIpa,
            2,
            3,
            75,
            "Verifying SHA-256 checksum...",
        ));
        let manifest = client
            .get(&sha_asset.browser_download_url)
            .header(reqwest::header::USER_AGENT, "UltraPod-Installer/0.1")
            .send()
            .await?
            .error_for_status()?
            .text()
            .await?;
        let expected = parse_sha256_manifest(&manifest, Some(&release.ipa_asset.name))
            .ok_or_else(|| InstallerError::InvalidIpa("Invalid remote .sha256 manifest".into()))?;
        verify_ipa_checksum(&target_ipa, &expected)?;
    }

    progress(ProgressEvent::new(
        ProgressStage::FetchingIpa,
        3,
        3,
        100,
        "UltraPod-Lite 安装包校验通过",
    ));

    let meta = inspect_ultrapod_ipa(&target_ipa)?;
    let latest_copy = cache_dir.join(CACHED_LATEST_IPA_NAME);
    if target_ipa != latest_copy {
        let _ = fs::copy(&target_ipa, &latest_copy);
    }
    Ok(meta)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    fn create_synthetic_ipa_with_bundle(path: &Path, bundle_id: &str, include_musickit: bool) {
        let f = File::create(path).unwrap();
        let mut zip = ZipWriter::new(f);
        let opts = SimpleFileOptions::default();
        zip.start_file("Payload/Runner.app/Info.plist", opts).unwrap();

        let mut dict = plist::Dictionary::new();
        dict.insert(
            "CFBundleIdentifier".into(),
            plist::Value::String(bundle_id.into()),
        );
        dict.insert(
            "CFBundleDisplayName".into(),
            plist::Value::String("Ultrapod Lite".into()),
        );
        dict.insert(
            "CFBundleShortVersionString".into(),
            plist::Value::String("1.0.0".into()),
        );
        dict.insert(
            "CFBundleVersion".into(),
            plist::Value::String("42".into()),
        );
        dict.insert(
            "MinimumOSVersion".into(),
            plist::Value::String("15.0".into()),
        );
        if include_musickit {
            dict.insert(
                "NSAppleMusicUsageDescription".into(),
                plist::Value::String("Apple Music access".into()),
            );
        }
        let mut buf = Vec::new();
        plist::Value::Dictionary(dict).to_writer_xml(&mut buf).unwrap();
        zip.write_all(&buf).unwrap();
        zip.finish().unwrap();
    }

    #[test]
    fn inspects_valid_ipa_and_verifies_sidecar_checksum() {
        let dir = env::temp_dir().join(format!("ultrapod_ipa_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        let ipa_path = dir.join("UltraPod-Lite-unsigned.ipa");
        create_synthetic_ipa_with_bundle(&ipa_path, ULTRAPOD_BUNDLE_ID, true);

        let meta = inspect_ultrapod_ipa(&ipa_path).unwrap();
        assert_eq!(meta.bundle_id, ULTRAPOD_BUNDLE_ID);
        assert_eq!(meta.display_name, "Ultrapod Lite");
        assert_eq!(meta.short_version, "1.0.0");
        assert_eq!(meta.build_version, "42");
        assert_eq!(meta.minimum_os_version.as_deref(), Some("15.0"));
        assert!(meta.has_musickit_usage);

        let sidecar = dir.join("UltraPod-Lite-unsigned.ipa.sha256");
        fs::write(&sidecar, format!("{}  UltraPod-Lite-unsigned.ipa\n", meta.sha256)).unwrap();
        verify_ipa_with_sidecar(&ipa_path, &sidecar).unwrap();

        let bad_err = verify_ipa_checksum(&ipa_path, &"0".repeat(64)).unwrap_err();
        assert!(matches!(bad_err, InstallerError::ChecksumMismatch { .. }));

        let other_ipa = dir.join("OtherApp.ipa");
        create_synthetic_ipa_with_bundle(&other_ipa, "com.example.unrelated", false);
        assert!(inspect_ultrapod_ipa(&other_ipa).is_err());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn resolves_bundled_and_cached_ultrapod_ipa_automatically() {
        let dir = env::temp_dir().join(format!("ultrapod_resolve_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let paths = InstallerPaths::from_dir(dir.join("home"));
        let bundled_dir = dir.join("bundled");
        fs::create_dir_all(&bundled_dir).unwrap();
        let cfg = InstallerConfig::default();

        assert!(resolve_ready_ultrapod_ipa(&paths, &cfg, &[bundled_dir.clone()]).is_none());

        let bundled_ipa = bundled_dir.join(UNSIGNED_IPA_ASSET_NAME);
        create_synthetic_ipa_with_bundle(&bundled_ipa, ULTRAPOD_BUNDLE_ID, true);

        let found = resolve_ready_ultrapod_ipa(&paths, &cfg, &[bundled_dir.clone()]).unwrap();
        assert_eq!(found.origin, IpaOrigin::Bundled);
        assert_eq!(found.metadata.bundle_id, ULTRAPOD_BUNDLE_ID);

        cache_ultrapod_ipa(&paths, &bundled_ipa).unwrap();
        let cached = resolve_ready_ultrapod_ipa(&paths, &cfg, &[]).unwrap();
        assert_eq!(cached.origin, IpaOrigin::Cached);

        let _ = fs::remove_dir_all(&dir);
    }
}
