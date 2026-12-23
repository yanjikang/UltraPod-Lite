use crate::apple::anisette::fetch_anisette;
use crate::apple::gsa::{
    build_apple_http_client, login_apple_id, submit_two_factor_code, AppleSession, LoginOutcome,
    PendingTwoFactor,
};
use crate::apple::portal::{
    generate_development_csr, team_scoped_bundle_id, DeveloperPortalClient,
};
use crate::config::{InstallerConfig, InstallerPaths};
use crate::device::{discover_devices, enable_wifi_sync, install_signed_ipa, lookup_installed_app};
use crate::error::{InstallerError, Result};
use crate::ipa_source::{cache_ultrapod_ipa, inspect_ultrapod_ipa, resolve_ready_ultrapod_ipa};
use crate::keeper::{
    default_profile_expiry, evaluate_renewal, PhoneRecord, PhonesStore, RenewalDecision,
    RenewalGuardContext,
};
use crate::progress::{ProgressEvent, ProgressSink, ProgressStage};
use crate::sign::{resign_ipa, SigningIdentity, SigningRequest};
use crate::util::sha256_hex;
use crate::vault::{AccountMeta, AccountStore, KeyringVault};
use chrono::Utc;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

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

/// High-level single-flight orchestrator shared by the CLI and Tauri 2 desktop shell.
pub struct SetupOrchestrator {
    paths: InstallerPaths,
    http: reqwest::Client,
    busy: Arc<AtomicBool>,
    /// In-memory only credentials retained while waiting for 6-digit 2FA completion,
    /// so post-2FA re-login works even when `save_password` is false.
    pending_login: Mutex<Option<(String, String, bool)>>,
}

struct BusyGuard(Arc<AtomicBool>);

impl Drop for BusyGuard {
    fn drop(&mut self) {
        self.0.store(false, Ordering::SeqCst);
    }
}

impl SetupOrchestrator {
    pub fn new(paths: InstallerPaths) -> Self {
        let http = build_apple_http_client().unwrap_or_else(|_| reqwest::Client::new());
        Self {
            paths,
            http,
            busy: Arc::new(AtomicBool::new(false)),
            pending_login: Mutex::new(None),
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

    pub async fn sign_in_apple_id(
        &self,
        apple_id: &str,
        password: &str,
        save_password: bool,
    ) -> Result<(AccountMeta, Option<PendingTwoFactor>)> {
        let cfg = InstallerConfig::load(&self.paths)?;
        let store = AccountStore::new(self.paths.clone(), KeyringVault);
        let outcome =
            login_apple_id(&self.http, &cfg.anisette_url, &self.paths, apple_id, password).await?;

        match outcome {
            LoginOutcome::TwoFactorRequired(pending) => {
                if let Ok(mut slot) = self.pending_login.lock() {
                    *slot = Some((apple_id.to_string(), password.to_string(), save_password));
                }
                let pending_json = serde_json::to_string(&pending)?;
                let meta = store.save_credentials(
                    apple_id,
                    if save_password { Some(password) } else { None },
                    Some(&pending_json),
                    None,
                    None,
                    true,
                    true,
                )?;
                Ok((meta, Some(pending)))
            }
            LoginOutcome::Authenticated(session) => {
                if let Ok(mut slot) = self.pending_login.lock() {
                    *slot = None;
                }
                let anisette = fetch_anisette(&self.http, &cfg.anisette_url, &self.paths).await?;
                let portal = DeveloperPortalClient::new(&self.http, &session, &anisette);
                let teams = portal.list_teams().await.unwrap_or_default();
                let team = teams.into_iter().next();
                let sess_json = serde_json::to_string(&session)?;
                let meta = store.save_credentials(
                    apple_id,
                    if save_password { Some(password) } else { None },
                    Some(&sess_json),
                    team.as_ref().map(|t| t.team_id.clone()),
                    team.as_ref().map(|t| t.name.clone()),
                    team.as_ref().map(|t| t.is_free).unwrap_or(true),
                    false,
                )?;
                Ok((meta, None))
            }
        }
    }

    pub async fn complete_two_factor(&self, code: &str) -> Result<AccountMeta> {
        let store = AccountStore::new(self.paths.clone(), KeyringVault);
        let pending_raw = store
            .load_session_json()?
            .ok_or_else(|| InstallerError::Auth("no pending 2FA session found".into()))?;
        let pending: PendingTwoFactor = serde_json::from_str(&pending_raw)?;
        submit_two_factor_code(&self.http, &self.paths, &pending, code).await?;

        // Re-authenticate to obtain full Xcode app token (`com.apple.gs.xcode.auth`).
        let mem = self.pending_login.lock().ok().and_then(|g| g.clone());
        let (apple_id, password, save_password) = if let Some(creds) = mem {
            creds
        } else {
            let apple_id = store
                .load_apple_id()?
                .ok_or_else(|| InstallerError::Auth("Apple ID missing after 2FA".into()))?;
            let password = store.load_password()?.ok_or_else(|| {
                InstallerError::Auth("请重新输入 Apple ID 密码以完成双重认证后的登录".into())
            })?;
            (apple_id, password, true)
        };
        let (meta, _) = self
            .sign_in_apple_id(&apple_id, &password, save_password)
            .await?;
        Ok(meta)
    }

    async fn load_or_refresh_session(&self) -> Result<(AppleSession, AccountMeta)> {
        let store = AccountStore::new(self.paths.clone(), KeyringVault);
        let meta = store.load_meta()?;
        if meta.pending_2fa {
            return Err(InstallerError::TwoFactorRequired);
        }
        if let Some(raw) = store.load_session_json()? {
            if let Ok(session) = serde_json::from_str::<AppleSession>(&raw) {
                if !session.is_expired(Utc::now()) {
                    return Ok((session, meta));
                }
            }
        }
        let apple_id = store
            .load_apple_id()?
            .ok_or_else(|| InstallerError::Auth("Not signed in to Apple ID".into()))?;
        let password = store.load_password()?.ok_or_else(|| {
            InstallerError::Auth("Apple ID session expired and password is not saved".into())
        })?;
        let (new_meta, pending) = self.sign_in_apple_id(&apple_id, &password, true).await?;
        if pending.is_some() {
            return Err(InstallerError::TwoFactorRequired);
        }
        let raw = store
            .load_session_json()?
            .ok_or_else(|| InstallerError::Auth("failed to reload refreshed session".into()))?;
        let session: AppleSession = serde_json::from_str(&raw)?;
        Ok((session, new_meta))
    }

    /// Full install or renewal pipeline for a single device.
    pub async fn install_to_device(
        &self,
        opts: &InstallOptions,
        is_renewal: bool,
        progress: &ProgressSink,
    ) -> Result<PhoneRecord> {
        let _guard = self.acquire_lock()?;
        let cfg = InstallerConfig::load(&self.paths)?;
        let ipa_meta = inspect_ultrapod_ipa(&opts.ipa_path)?;
        let _ = cache_ultrapod_ipa(&self.paths, &opts.ipa_path);

        progress(ProgressEvent::new(
            ProgressStage::Authenticating,
            1,
            5,
            10,
            "Refreshing Apple ID session & Anisette headers...",
        ));
        let (session, account_meta) = self.load_or_refresh_session().await?;
        let anisette = fetch_anisette(&self.http, &cfg.anisette_url, &self.paths).await?;
        let portal = DeveloperPortalClient::new(&self.http, &session, &anisette);

        let teams = portal.list_teams().await?;
        let team = teams
            .into_iter()
            .next()
            .ok_or_else(|| InstallerError::Auth("No Apple Developer team available for this account".into()))?;

        progress(ProgressEvent::new(
            ProgressStage::Provisioning,
            2,
            5,
            28,
            "Registering device & provisioning profile...",
        ));
        let devices = discover_devices().await?;
        let dev = devices
            .into_iter()
            .find(|d| d.udid == opts.udid)
            .ok_or_else(|| InstallerError::Device(format!("Device {} is not connected", opts.udid)))?;

        portal
            .register_device(&team.team_id, &dev.udid, &dev.name)
            .await?;

        let existing_certs = portal.list_development_certificates(&team.team_id).await?;
        if !existing_certs.is_empty() && !opts.approve_certificate_replacement {
            // Free teams allow only 1-2 active development certificates; require explicit approval before revoking.
            return Err(InstallerError::CertificateReplacementRequired);
        }
        if opts.approve_certificate_replacement {
            for cert in &existing_certs {
                portal
                    .revoke_development_certificate(&team.team_id, &cert.serial_number, true)
                    .await?;
            }
        }

        let csr = generate_development_csr("UltraPod Installer")?;
        portal
            .submit_development_csr(&team.team_id, &csr.csr_pem, "UltraPod-Installer")
            .await?;
        let certs_after = portal.list_development_certificates(&team.team_id).await?;
        let active_cert = certs_after
            .into_iter()
            .find(|c| !c.cert_der.is_empty())
            .ok_or_else(|| {
                InstallerError::Signing(
                    "Apple portal did not return certificate content after CSR submission".into(),
                )
            })?;

        let target_bundle_id = team_scoped_bundle_id(&ipa_meta.bundle_id, &team.team_id);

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

        let app_id = portal
            .ensure_app_id(&team.team_id, &target_bundle_id, &ipa_meta.display_name)
            .await?;
        let profile = portal
            .download_provisioning_profile(&team.team_id, &app_id.app_id_id)
            .await?;

        let signed_ipa_path = self
            .paths
            .cache_dir()
            .join(format!("signed-{}-{}.ipa", dev.udid, Utc::now().timestamp()));

        let report = resign_ipa(
            &SigningRequest {
                input_ipa: opts.ipa_path.clone(),
                output_ipa: signed_ipa_path.clone(),
                target_bundle_id: target_bundle_id.clone(),
                identity: SigningIdentity {
                    private_key_pkcs8_der: csr.private_key_pkcs8_der,
                    certificate_der: active_cert.cert_der,
                    team_id: team.team_id.clone(),
                    provisioning_profile: profile.raw_bytes,
                },
            },
            progress,
        )?;

        install_signed_ipa(&dev.udid, &report.output_ipa, is_renewal, progress).await?;

        if opts.enable_wifi_renewal && dev.connection_type == "usb" {
            let _ = enable_wifi_sync(&dev.udid).await;
        }

        let _ = std::fs::remove_file(&signed_ipa_path);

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
            team_is_free: team.is_free,
            signed_at: now,
            profile_expires_at: if report.profile_expires_at > now {
                report.profile_expires_at
            } else {
                default_profile_expiry(now, team.is_free)
            },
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
