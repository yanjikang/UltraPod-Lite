use crate::apple::{
    authenticate_apple_id, format_isideload_error, make_fs_storage, team_scoped_bundle_id,
    TwoFactorPrompt, TwoFactorReply,
};
use crate::config::{InstallerConfig, InstallerPaths};
use crate::device::{discover_devices, enable_wifi_sync, lookup_installed_app, resolve_provider};
use crate::error::{InstallerError, Result};
use crate::init_engine;
use crate::ipa_source::{cache_ultrapod_ipa, inspect_ultrapod_ipa, resolve_ready_ultrapod_ipa};
use crate::keeper::{
    default_profile_expiry, evaluate_renewal, PhoneRecord, PhonesStore, RenewalDecision,
    RenewalGuardContext,
};
use crate::progress::{ProgressEvent, ProgressSink, ProgressStage};
use crate::util::sha256_hex;
use crate::vault::{AccountMeta, AccountStore, KeyringVault};
use chrono::{DateTime, Duration, Utc};
use isideload::dev::developer_session::DeveloperSession;
use isideload::dev::teams::TeamsApi;
use isideload::sideload::builder::{ExtensionsBehavior, ExtensionsBehaviorSelection, MaxCertsBehavior};
use isideload::sideload::{SideloaderBuilder, TeamSelection};
use isideload::util::callbacks::{ExtensionsBehaviorCallbackBox, MaxCertsCallbackBox};
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use tokio::sync::{oneshot, Mutex as AsyncMutex};
use zip::ZipArchive;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InstallOptions {
    pub udid: String,
    pub ipa_path: PathBuf,
    pub approve_certificate_replacement: bool,
    pub enable_wifi_renewal: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct KeeperDeviceResult {
    pub udid: String,
    pub name: String,
    pub decision: RenewalDecision,
    pub renewed: bool,
    pub error: Option<String>,
}

struct ActiveAppleSession {
    apple_id: String,
    dev_session: DeveloperSession,
    created_at: DateTime<Utc>,
}

impl ActiveAppleSession {
    fn is_expired(&self, now: DateTime<Utc>) -> bool {
        now >= self.created_at + Duration::hours(6)
    }
}

/// Recursively clears Windows read-only attributes so `apple-codesign-quick` and
/// `remove_dir_all` never hit `os error 5 (ACCESS_DENIED)` on `0555` framework binaries.
fn clear_readonly_recursive(path: &Path) {
    if let Ok(meta) = fs::metadata(path) {
        let mut perms = meta.permissions();
        if perms.readonly() {
            perms.set_readonly(false);
            let _ = fs::set_permissions(path, perms);
        }
        if meta.is_dir() {
            if let Ok(entries) = fs::read_dir(path) {
                for entry in entries.flatten() {
                    clear_readonly_recursive(&entry.path());
                }
            }
        }
    }
}

/// Extracts an `.ipa` archive into `dest_dir` with all files writable (no `ReadOnly` bit on Windows)
/// and returns the extracted `Payload/<App>.app` directory path for `isideload::Sideloader`.
fn extract_ipa_writable(ipa_path: &Path, dest_dir: &Path) -> Result<PathBuf> {
    if dest_dir.exists() {
        clear_readonly_recursive(dest_dir);
        let _ = fs::remove_dir_all(dest_dir);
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
                // Preserve execute bits while ensuring owner write bit (0o200) is always set.
                let _ = fs::set_permissions(&out_path, fs::Permissions::from_mode(mode | 0o200));
            }
        }
    }
    clear_readonly_recursive(dest_dir);

    let payload_dir = dest_dir.join("Payload");
    if !payload_dir.is_dir() {
        return Err(InstallerError::InvalidIpa("IPA missing Payload/ directory".into()));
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

struct TempDirGuard(PathBuf);

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        clear_readonly_recursive(&self.0);
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// High-level single-flight orchestrator shared by the CLI and Tauri 2 desktop shell,
/// backed by the MIT-licensed `isideload` engine.
pub struct SetupOrchestrator {
    paths: InstallerPaths,
    busy: Arc<AtomicBool>,
    active_session: AsyncMutex<Option<ActiveAppleSession>>,
    pending_2fa_tx: Arc<Mutex<Option<oneshot::Sender<TwoFactorReply>>>>,
}

struct BusyGuard(Arc<AtomicBool>);

impl Drop for BusyGuard {
    fn drop(&mut self) {
        self.0.store(false, Ordering::SeqCst);
    }
}

impl SetupOrchestrator {
    pub fn new(paths: InstallerPaths) -> Self {
        init_engine();
        Self {
            paths,
            busy: Arc::new(AtomicBool::new(false)),
            active_session: AsyncMutex::new(None),
            pending_2fa_tx: Arc::new(Mutex::new(None)),
        }
    }

    pub fn paths(&self) -> &InstallerPaths {
        &self.paths
    }

    pub fn is_busy(&self) -> bool {
        self.busy.load(Ordering::SeqCst)
    }

    fn acquire_lock(&self) -> Result<BusyGuard> {
        if self
            .busy
            .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
            .is_err()
        {
            return Err(InstallerError::Busy);
        }
        Ok(BusyGuard(Arc::clone(&self.busy)))
    }

    /// Interactive Apple ID sign-in backed by `isideload`.
    /// When Apple requests 2FA (trusted device or SMS), `on_2fa_prompt` is called with
    /// the prompt details and this method awaits `respond_two_factor(...)` from the UI/caller.
    pub async fn sign_in_apple_id<F>(
        &self,
        apple_id: &str,
        password: &str,
        save_password: bool,
        on_2fa_prompt: F,
    ) -> Result<AccountMeta>
    where
        F: Fn(TwoFactorPrompt) + Send + Sync + 'static,
    {
        let cfg = InstallerConfig::load(&self.paths)?;
        let store = AccountStore::new(self.paths.clone(), KeyringVault);
        let on_2fa_prompt = Arc::new(on_2fa_prompt);
        let tx_slot = Arc::clone(&self.pending_2fa_tx);

        let (dev_session, team) = authenticate_apple_id(
            apple_id,
            password,
            &cfg.anisette_url,
            &self.paths,
            move |prompt| {
                let notify = Arc::clone(&on_2fa_prompt);
                let tx_slot = Arc::clone(&tx_slot);
                async move {
                    let (tx, rx) = oneshot::channel::<TwoFactorReply>();
                    if let Ok(mut guard) = tx_slot.lock() {
                        *guard = Some(tx);
                    }
                    notify(prompt);
                    match tokio::time::timeout(std::time::Duration::from_secs(180), rx).await {
                        Ok(Ok(reply)) => Ok(reply),
                        Ok(Err(_)) => Ok(TwoFactorReply::Abort),
                        Err(_) => {
                            if let Ok(mut guard) = tx_slot.lock() {
                                *guard = None;
                            }
                            Err(InstallerError::Auth(
                                "等待双重认证验证码超时（180 秒），请重新登录。".into(),
                            ))
                        }
                    }
                }
            },
        )
        .await?;

        if let Ok(mut guard) = self.pending_2fa_tx.lock() {
            *guard = None;
        }

        let email_lower = apple_id.trim().to_lowercase();
        {
            let mut active = self.active_session.lock().await;
            *active = Some(ActiveAppleSession {
                apple_id: email_lower.clone(),
                dev_session,
                created_at: Utc::now(),
            });
        }

        let meta = store.save_credentials(
            &email_lower,
            if save_password { Some(password) } else { None },
            None,
            team.as_ref().map(|t| t.team_id.clone()),
            team.as_ref().map(|t| t.name.clone()),
            team.as_ref().map(|t| t.is_free).unwrap_or(true),
            false,
        )?;
        Ok(meta)
    }

    /// Delivers the user's 2FA response (6-digit code, SMS switch, resend, or abort)
    /// to an in-flight `sign_in_apple_id` call.
    pub fn respond_two_factor(&self, reply: TwoFactorReply) -> Result<()> {
        let sender = self
            .pending_2fa_tx
            .lock()
            .map_err(|_| InstallerError::Auth("2FA channel lock poisoned".into()))?
            .take();
        let Some(tx) = sender else {
            return Err(InstallerError::Auth(
                "当前没有等待输入的双重认证会话，请重新点击登录。".into(),
            ));
        };
        tx.send(reply)
            .map_err(|_| InstallerError::Auth("双重认证会话已结束，请重新登录。".into()))?;
        Ok(())
    }

    pub async fn sign_out(&self) -> Result<AccountMeta> {
        if let Ok(mut guard) = self.pending_2fa_tx.lock() {
            if let Some(tx) = guard.take() {
                let _ = tx.send(TwoFactorReply::Abort);
            }
        }
        {
            let mut active = self.active_session.lock().await;
            *active = None;
        }
        AccountStore::new(self.paths.clone(), KeyringVault).clear()
    }

    /// Obtains an active `DeveloperSession` from memory or silently re-authenticates via keyring
    /// (for unattended background 7-day renewals; aborts cleanly with `TwoFactorRequired` if Apple asks for 2FA).
    async fn load_or_refresh_session(&self) -> Result<(String, DeveloperSession, AccountMeta)> {
        let store = AccountStore::new(self.paths.clone(), KeyringVault);
        let meta = store.load_meta()?;
        if meta.pending_2fa {
            return Err(InstallerError::TwoFactorRequired);
        }

        {
            let active = self.active_session.lock().await;
            if let Some(sess) = active.as_ref() {
                if !sess.is_expired(Utc::now()) {
                    return Ok((sess.apple_id.clone(), sess.dev_session.clone(), meta));
                }
            }
        }

        let apple_id = store
            .load_apple_id()?
            .ok_or_else(|| InstallerError::Auth("尚未登录 Apple ID".into()))?;
        let password = store.load_password()?.ok_or_else(|| {
            InstallerError::Auth(
                "Apple ID 会话已过期且未保存密码，请在「Apple ID」页面重新登录。".into(),
            )
        })?;
        let cfg = InstallerConfig::load(&self.paths)?;

        let (dev_session, team) = authenticate_apple_id(
            &apple_id,
            &password,
            &cfg.anisette_url,
            &self.paths,
            |_prompt| async { Ok(TwoFactorReply::Abort) },
        )
        .await?;

        let email_lower = apple_id.trim().to_lowercase();
        {
            let mut active = self.active_session.lock().await;
            *active = Some(ActiveAppleSession {
                apple_id: email_lower.clone(),
                dev_session: dev_session.clone(),
                created_at: Utc::now(),
            });
        }

        let updated_meta = store.save_credentials(
            &email_lower,
            Some(&password),
            None,
            team.as_ref().map(|t| t.team_id.clone()).or(meta.team_id),
            team.as_ref().map(|t| t.name.clone()).or(meta.team_name),
            team.as_ref().map(|t| t.is_free).unwrap_or(meta.team_is_free),
            false,
        )?;

        Ok((email_lower, dev_session, updated_meta))
    }

    /// Full install or renewal pipeline for a single device, powered by `isideload::Sideloader`.
    pub async fn install_to_device(
        &self,
        opts: &InstallOptions,
        is_renewal: bool,
        progress: &ProgressSink,
    ) -> Result<PhoneRecord> {
        let _guard = self.acquire_lock()?;
        let ipa_meta = inspect_ultrapod_ipa(&opts.ipa_path)?;
        let _ = cache_ultrapod_ipa(&self.paths, &opts.ipa_path);

        progress(ProgressEvent::new(
            ProgressStage::Authenticating,
            1,
            4,
            10,
            "正在校验 Apple ID 会话与 Anisette 身份…",
        ));
        let (apple_id, mut dev_session, account_meta) = self.load_or_refresh_session().await?;

        let teams = dev_session
            .list_teams()
            .await
            .map_err(|e| format_isideload_error(&e))?;
        let team = teams.into_iter().next().ok_or_else(|| {
            InstallerError::Auth("该 Apple ID 未找到可用的开发者团队 (Team)".into())
        })?;
        let team_type = team.r#type.as_deref().unwrap_or("");
        let team_is_free = !team_type.to_ascii_lowercase().contains("company")
            && !team_type.to_ascii_lowercase().contains("enterprise");
        let target_bundle_id = team_scoped_bundle_id(&ipa_meta.bundle_id, &team.team_id);

        progress(ProgressEvent::new(
            ProgressStage::Provisioning,
            2,
            4,
            20,
            "正在核验已连接的 iPhone 设备…",
        ));
        let devices = discover_devices().await?;
        let dev = devices
            .into_iter()
            .find(|d| d.udid == opts.udid)
            .ok_or_else(|| {
                InstallerError::Device(format!("设备 {} 未连接，请检查数据线或 Wi-Fi", opts.udid))
            })?;

        if is_renewal {
            // Safety rule: renewal must match the installed bundle identity; never uninstall to bypass.
            let phones = PhonesStore::new(self.paths.clone()).load()?;
            if let Some(existing) = phones.devices.iter().find(|p| p.udid == dev.udid) {
                if existing.bundle_id != target_bundle_id {
                    return Err(InstallerError::IdentityMismatch(format!(
                        "recorded bundle {} != target {}",
                        existing.bundle_id, target_bundle_id
                    )));
                }
            }
            if lookup_installed_app(&dev.udid, &target_bundle_id)
                .await?
                .is_none()
            {
                return Err(InstallerError::IdentityMismatch(format!(
                    "expected {} to be installed on {}",
                    target_bundle_id, dev.name
                )));
            }
        }

        let provider = resolve_provider(&dev.udid).await?;
        let storage = make_fs_storage(&self.paths)?;

        let max_certs_behavior = if opts.approve_certificate_replacement {
            MaxCertsBehavior::Revoke
        } else {
            MaxCertsBehavior::Error
        };

        let mut sideloader =
            SideloaderBuilder::<MaxCertsCallbackBox, ExtensionsBehaviorCallbackBox>::new(
                dev_session,
                apple_id,
            )
            .machine_name("UltraPod-Installer".to_string())
            .storage(storage)
            .team_selection(TeamSelection::First)
            .extensions_behavior(ExtensionsBehaviorSelection::Fixed(
                ExtensionsBehavior::ReuseMain,
            ))
            .max_certs_behavior(max_certs_behavior)
            .build();

        progress(ProgressEvent::new(
            ProgressStage::Signing,
            3,
            4,
            30,
            "正在签发个人证书、重签 UltraPod-Lite 并推送至 iPhone…",
        ));

        let sink = Arc::clone(progress);
        let progress_cb = move |frac: f32| {
            let sink = Arc::clone(&sink);
            async move {
                let pct = (30.0 + frac.clamp(0.0, 1.0) * 65.0).round() as u8;
                let (stage, msg) = if frac < 0.55 {
                    (ProgressStage::Signing, "正在签名 UltraPod-Lite 安装包…")
                } else {
                    (ProgressStage::Installing, "正在上传并安装到 iPhone…")
                };
                sink(ProgressEvent::new(stage, 3, 4, pct, msg));
            }
        };

        let extract_root = std::env::temp_dir().join(format!(
            "ultrapod_stage_{}_{}",
            std::process::id(),
            Utc::now().timestamp_millis()
        ));
        let _extract_guard = TempDirGuard(extract_root.clone());
        let extracted_app_dir = extract_ipa_writable(&opts.ipa_path, &extract_root)?;

        sideloader
            .install_app(
                &provider,
                extracted_app_dir,
                false,
                Some(progress_cb),
                None,
            )
            .await
            .map_err(|e| format_isideload_error(&e))?;

        if opts.enable_wifi_renewal && dev.connection_type == "usb" {
            let _ = enable_wifi_sync(&dev.udid).await;
        }

        progress(ProgressEvent::new(
            ProgressStage::Completed,
            4,
            4,
            100,
            "UltraPod-Lite 安装成功！",
        ));

        let now = Utc::now();
        let apple_id_hash = account_meta
            .apple_id_hash
            .unwrap_or_else(|| sha256_hex(team.team_id.as_bytes()));
        let record = PhoneRecord {
            udid: dev.udid,
            name: dev.name,
            model: dev.model,
            ios_version: dev.ios_version,
            bundle_id: target_bundle_id,
            app_name: ipa_meta.display_name,
            app_version: ipa_meta.short_version,
            apple_id_hash,
            team_is_free,
            signed_at: now,
            profile_expires_at: default_profile_expiry(now, team_is_free),
            wifi_address: dev.wifi_address,
            last_renewed_at: if is_renewal { Some(now) } else { None },
            last_attempt_at: Some(now),
            last_error: None,
        };

        PhonesStore::new(self.paths.clone()).upsert(record.clone())?;
        Ok(record)
    }

    /// Runs a single unattended keeper pass over `phones.json`.
    pub async fn run_keeper_pass(
        &self,
        ipa_fallback: Option<&Path>,
        progress: &ProgressSink,
    ) -> Result<Vec<KeeperDeviceResult>> {
        let cfg = InstallerConfig::load(&self.paths)?;
        let account = AccountStore::new(self.paths.clone(), KeyringVault).load_meta()?;
        let phones_store = PhonesStore::new(self.paths.clone());
        let state = phones_store.load()?;
        let now = Utc::now();

        let ipa_path = ipa_fallback
            .map(Path::to_path_buf)
            .or_else(|| {
                resolve_ready_ultrapod_ipa(&self.paths, &cfg, &[]).map(|r| r.metadata.path)
            });

        let mut results = Vec::new();
        for mut record in state.devices {
            let installed = lookup_installed_app(&record.udid, &record.bundle_id)
                .await
                .ok()
                .flatten();
            let ctx = RenewalGuardContext {
                now,
                threshold_days: cfg.renew_threshold_days,
                auto_renew_enabled: cfg.auto_renew_enabled,
                password_saved: account.password_saved,
                pending_2fa: account.pending_2fa,
                rate_limited_until: account.rate_limited_until,
                busy_with_other_task: self.is_busy(),
                installed_bundle_id: installed.as_ref().map(|a| a.bundle_id.clone()),
                installed_udid: Some(record.udid.clone()),
            };

            let decision = evaluate_renewal(&record, &ctx);
            if decision != RenewalDecision::Eligible {
                results.push(KeeperDeviceResult {
                    udid: record.udid,
                    name: record.name,
                    decision,
                    renewed: false,
                    error: None,
                });
                continue;
            }

            let Some(ref ipa) = ipa_path else {
                results.push(KeeperDeviceResult {
                    udid: record.udid,
                    name: record.name,
                    decision,
                    renewed: false,
                    error: Some("No local or cached .ipa available for renewal".into()),
                });
                continue;
            };

            let opts = InstallOptions {
                udid: record.udid.clone(),
                ipa_path: ipa.clone(),
                approve_certificate_replacement: false,
                enable_wifi_renewal: false,
            };

            match self.install_to_device(&opts, true, progress).await {
                Ok(updated) => {
                    results.push(KeeperDeviceResult {
                        udid: updated.udid,
                        name: updated.name,
                        decision,
                        renewed: true,
                        error: None,
                    });
                }
                Err(err) => {
                    let msg = err.to_string();
                    record.last_attempt_at = Some(Utc::now());
                    record.last_error = Some(msg.clone());
                    let _ = phones_store.upsert(record.clone());
                    results.push(KeeperDeviceResult {
                        udid: record.udid,
                        name: record.name,
                        decision,
                        renewed: false,
                        error: Some(msg),
                    });
                }
            }
        }

        Ok(results)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    #[test]
    fn extract_ipa_writable_clears_readonly_on_0555_framework_binaries() {
        let base = std::env::temp_dir().join(format!(
            "ultrapod_extract_test_{}",
            Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _cleanup = TempDirGuard(base.clone());
        fs::create_dir_all(&base).unwrap();

        let ipa_path = base.join("test.ipa");
        {
            let file = File::create(&ipa_path).unwrap();
            let mut zip = ZipWriter::new(file);
            let ro_opts = SimpleFileOptions::default().unix_permissions(0o555);
            zip.start_file("Payload/Runner.app/Info.plist", ro_opts)
                .unwrap();
            zip.write_all(b"<plist></plist>").unwrap();
            zip.start_file(
                "Payload/Runner.app/Frameworks/SpotifyiOS.framework/SpotifyiOS",
                ro_opts,
            )
            .unwrap();
            zip.write_all(b"macho-bytes").unwrap();
            zip.finish().unwrap();
        }

        let extract_dir = base.join("extracted");
        let app_dir = extract_ipa_writable(&ipa_path, &extract_dir).unwrap();
        assert_eq!(app_dir.file_name().and_then(|s| s.to_str()), Some("Runner.app"));

        let bin_path = app_dir.join("Frameworks/SpotifyiOS.framework/SpotifyiOS");
        let meta = fs::metadata(&bin_path).unwrap();
        assert!(
            !meta.permissions().readonly(),
            "extracted 0555 binary must be writable on Windows for in-place codesigning"
        );
        let mut f = fs::OpenOptions::new().write(true).open(&bin_path).unwrap();
        f.write_all(b"signed").unwrap();
    }
}
