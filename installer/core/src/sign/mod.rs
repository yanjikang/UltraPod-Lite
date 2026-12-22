use crate::apple::portal::parse_provisioning_profile;
use crate::error::{InstallerError, Result};
use crate::progress::{ProgressEvent, ProgressSink, ProgressStage};
use crate::util::sha256_file;
use apple_codesign::cryptography::InMemoryPrivateKey;
use apple_codesign::{SettingsScope, SigningSettings, UnifiedSigner};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{Cursor, Read, Write};
use std::path::{Path, PathBuf};
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

#[derive(Debug, Clone)]
pub struct SigningIdentity {
    pub private_key_pkcs8_der: Vec<u8>,
    pub certificate_der: Vec<u8>,
    pub team_id: String,
    pub provisioning_profile: Vec<u8>,
}

#[derive(Debug, Clone)]
pub struct SigningRequest {
    pub input_ipa: PathBuf,
    pub output_ipa: PathBuf,
    pub target_bundle_id: String,
    pub identity: SigningIdentity,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SignedIpaReport {
    pub output_ipa: PathBuf,
    pub bundle_id: String,
    pub sha256: String,
    pub profile_expires_at: DateTime<Utc>,
}

/// Rewrites `CFBundleIdentifier` inside an `Info.plist` byte buffer while preserving all other keys.
pub fn rewrite_info_plist_bundle_id(plist_bytes: &[u8], new_bundle_id: &str) -> Result<Vec<u8>> {
    let mut dict = plist::Value::from_reader(Cursor::new(plist_bytes))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::InvalidIpa("Info.plist root is not a dictionary".into()))?;
    dict.insert(
        "CFBundleIdentifier".into(),
        plist::Value::String(new_bundle_id.to_string()),
    );
    let mut out = Vec::new();
    plist::Value::Dictionary(dict).to_writer_xml(&mut out)?;
    Ok(out)
}

/// Extracts an `.ipa` ZIP archive to `dest_dir` and returns the path to `Payload/<App>.app`.
pub fn unpack_ipa(ipa_path: &Path, dest_dir: &Path) -> Result<PathBuf> {
    if dest_dir.exists() {
        fs::remove_dir_all(dest_dir)?;
    }
    fs::create_dir_all(dest_dir)?;

    let file = File::open(ipa_path)?;
    let mut archive = ZipArchive::new(file)?;
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        let Some(rel_path) = entry.enclosed_name().map(|p| p.to_path_buf()) else {
            return Err(InstallerError::InvalidIpa(format!(
                "unsafe path in IPA archive: {}",
                entry.name()
            )));
        };
        let out_path = dest_dir.join(&rel_path);
        if entry.is_dir() {
            fs::create_dir_all(&out_path)?;
        } else {
            if let Some(parent) = out_path.parent() {
                fs::create_dir_all(parent)?;
            }
            let mut out_file = File::create(&out_path)?;
            std::io::copy(&mut entry, &mut out_file)?;
            #[cfg(unix)]
            if let Some(mode) = entry.unix_mode() {
                use std::os::unix::fs::PermissionsExt;
                fs::set_permissions(&out_path, fs::Permissions::from_mode(mode))?;
            }
        }
    }

    let payload_dir = dest_dir.join("Payload");
    if !payload_dir.is_dir() {
        return Err(InstallerError::InvalidIpa(
            "IPA missing Payload/ directory".into(),
        ));
    }
    for entry in fs::read_dir(&payload_dir)? {
        let entry = entry?;
        let p = entry.path();
        if p.is_dir() && p.extension().and_then(|e| e.to_str()) == Some("app") {
            return Ok(p);
        }
    }
    Err(InstallerError::InvalidIpa(
        "IPA Payload/ directory does not contain an .app bundle".into(),
    ))
}

/// Repacks `payload_root` (containing `Payload/<App>.app`) into an `.ipa` ZIP archive.
pub fn pack_ipa(payload_root: &Path, output_ipa: &Path) -> Result<()> {
    if let Some(parent) = output_ipa.parent() {
        fs::create_dir_all(parent)?;
    }
    let out_file = File::create(output_ipa)?;
    let mut zip = ZipWriter::new(out_file);
    let payload_dir = payload_root.join("Payload");
    write_dir_to_zip(&mut zip, payload_root, &payload_dir)?;
    zip.finish()?;
    Ok(())
}

fn write_dir_to_zip(zip: &mut ZipWriter<File>, root: &Path, dir: &Path) -> Result<()> {
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let path = entry.path();
        let rel = path
            .strip_prefix(root)
            .map_err(|e| InstallerError::Signing(e.to_string()))?;
        let name = rel.to_string_lossy().replace('\\', "/");

        if path.is_dir() {
            let opts = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
            zip.add_directory(format!("{name}/"), opts)?;
            write_dir_to_zip(zip, root, &path)?;
        } else {
            let mut opts =
                SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                let mode = fs::metadata(&path)?.permissions().mode();
                opts = opts.unix_permissions(mode);
            }
            #[cfg(not(unix))]
            {
                // Preserve executable bit on main app binary & dylibs when repacking on Windows.
                let is_exec = path.extension().is_none()
                    || path
                        .extension()
                        .and_then(|e| e.to_str())
                        .map(|e| e.eq_ignore_ascii_case("dylib"))
                        .unwrap_or(false);
                opts = opts.unix_permissions(if is_exec { 0o755 } else { 0o644 });
            }
            zip.start_file(name, opts)?;
            let mut f = File::open(&path)?;
            let mut buf = Vec::new();
            f.read_to_end(&mut buf)?;
            zip.write_all(&buf)?;
        }
    }
    Ok(())
}

/// Full pure-Rust `.ipa` resigning pipeline using `apple-codesign`.
pub fn resign_ipa(req: &SigningRequest, progress: &ProgressSink) -> Result<SignedIpaReport> {
    let profile = parse_provisioning_profile(&req.identity.provisioning_profile)?;

    let work_dir = std::env::temp_dir().join(format!(
        "ultrapod_sign_{}_{}",
        std::process::id(),
        Utc::now().timestamp_millis()
    ));
    let unpack_dir = work_dir.join("unpacked");
    let signed_root = work_dir.join("signed");

    progress(ProgressEvent::new(
        ProgressStage::Signing,
        1,
        4,
        15,
        "Unpacking IPA archive...",
    ));
    let app_dir = unpack_ipa(&req.input_ipa, &unpack_dir)?;
    let app_dir_name = app_dir
        .file_name()
        .ok_or_else(|| InstallerError::InvalidIpa("invalid .app bundle name".into()))?
        .to_os_string();

    progress(ProgressEvent::new(
        ProgressStage::Signing,
        2,
        4,
        35,
        "Updating Info.plist & embedding provisioning profile...",
    ));
    let info_plist_path = app_dir.join("Info.plist");
    let info_bytes = fs::read(&info_plist_path)?;
    let updated_info = rewrite_info_plist_bundle_id(&info_bytes, &req.target_bundle_id)?;
    fs::write(&info_plist_path, updated_info)?;

    let old_sig = app_dir.join("_CodeSignature");
    if old_sig.exists() {
        fs::remove_dir_all(&old_sig)?;
    }
    fs::write(
        app_dir.join("embedded.mobileprovision"),
        &req.identity.provisioning_profile,
    )?;

    progress(ProgressEvent::new(
        ProgressStage::Signing,
        3,
        4,
        65,
        "Signing Mach-O binaries and nested frameworks...",
    ));
    let private_key = InMemoryPrivateKey::from_pkcs8_der(&req.identity.private_key_pkcs8_der)
        .map_err(|e| InstallerError::Signing(format!("invalid PKCS#8 private key: {e}")))?;

    let mut cert_loader = SigningSettings::default();
    cert_loader
        .chain_certificate_der(&req.identity.certificate_der)
        .map_err(|e| InstallerError::Signing(format!("invalid DER certificate: {e}")))?;
    let leaf_cert = cert_loader
        .certificate_chain()
        .first()
        .cloned()
        .ok_or_else(|| InstallerError::Signing("missing parsed leaf certificate".into()))?;

    let mut settings = SigningSettings::default();
    settings.set_signing_key(&private_key, leaf_cert);
    settings.chain_apple_certificates();
    settings
        .set_entitlements_xml(SettingsScope::Main, &profile.entitlements_xml)
        .map_err(|e| InstallerError::Signing(format!("failed to apply entitlements: {e}")))?;

    let signed_app_dir = signed_root.join("Payload").join(&app_dir_name);
    if let Some(parent) = signed_app_dir.parent() {
        fs::create_dir_all(parent)?;
    }

    let signer = UnifiedSigner::new(settings);
    signer
        .sign_bundle(&app_dir, &signed_app_dir)
        .map_err(|e| InstallerError::Signing(format!("apple-codesign bundle signing failed: {e}")))?;

    progress(ProgressEvent::new(
        ProgressStage::Signing,
        4,
        4,
        92,
        "Repacking signed IPA...",
    ));
    pack_ipa(&signed_root, &req.output_ipa)?;
    let sha256 = sha256_file(&req.output_ipa)?;

    let _ = fs::remove_dir_all(&work_dir);

    Ok(SignedIpaReport {
        output_ipa: req.output_ipa.clone(),
        bundle_id: req.target_bundle_id.clone(),
        sha256,
        profile_expires_at: profile.expiration_date,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ipa_source::inspect_ipa;

    #[test]
    fn rewrites_bundle_id_and_roundtrips_ipa_archive() {
        let dir = std::env::temp_dir().join(format!("ultrapod_sign_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        let src_root = dir.join("src");
        let app_dir = src_root.join("Payload").join("Runner.app");
        fs::create_dir_all(&app_dir).unwrap();

        let mut dict = plist::Dictionary::new();
        dict.insert(
            "CFBundleIdentifier".into(),
            plist::Value::String("com.ultrapod.ultrapodLite".into()),
        );
        dict.insert(
            "CFBundleDisplayName".into(),
            plist::Value::String("Ultrapod Lite".into()),
        );
        dict.insert(
            "CFBundleShortVersionString".into(),
            plist::Value::String("1.0.0".into()),
        );
        let mut raw_plist = Vec::new();
        plist::Value::Dictionary(dict).to_writer_xml(&mut raw_plist).unwrap();

        let updated = rewrite_info_plist_bundle_id(&raw_plist, "com.ultrapod.ultrapodLite.TEAM9").unwrap();
        fs::write(app_dir.join("Info.plist"), updated).unwrap();

        let ipa_out = dir.join("repacked.ipa");
        pack_ipa(&src_root, &ipa_out).unwrap();

        let meta = inspect_ipa(&ipa_out).unwrap();
        assert_eq!(meta.bundle_id, "com.ultrapod.ultrapodLite.TEAM9");

        let unpacked = unpack_ipa(&ipa_out, &dir.join("unpacked")).unwrap();
        assert!(unpacked.join("Info.plist").exists());

        let _ = fs::remove_dir_all(&dir);
    }
}
