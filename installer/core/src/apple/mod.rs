use crate::config::{validate_anisette_url, InstallerPaths};
use crate::error::{InstallerError, Result};
use crate::init_engine;
use isideload::anisette::remote_v3::{ANISETTE_STATE_KEY, RemoteV3AnisetteProvider};
use isideload::anisette::{AnisetteDataGenerator, AnisetteProvider};
use isideload::auth::apple_account::{
    AppleAccount, TwoFactorCallbackParams, TwoFactorCallbackResponse,
};
use isideload::auth::grandslam::GrandSlam;
use isideload::dev::developer_session::DeveloperSession;
use isideload::dev::teams::TeamsApi;
use isideload::util::fs_storage::FsStorage;
use isideload::util::storage::SideloadingStorage;
use serde::{Deserialize, Serialize};
use std::future::Future;
use std::sync::Arc;
use tokio::sync::RwLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrustedPhoneInfo {
    pub id: u32,
    pub number_with_dial_code: String,
    pub last_two_digits: String,
    pub push_mode: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TwoFactorPrompt {
    pub last_error: Option<String>,
    pub unknown: bool,
    pub sms: bool,
    pub numbers: Vec<TrustedPhoneInfo>,
    pub selected_number_id: Option<u32>,
}

impl From<TwoFactorCallbackParams> for TwoFactorPrompt {
    fn from(p: TwoFactorCallbackParams) -> Self {
        Self {
            last_error: p.last_error,
            unknown: p.unknown,
            sms: p.sms,
            numbers: p
                .numbers
                .into_iter()
                .map(|n| TrustedPhoneInfo {
                    id: n.id,
                    number_with_dial_code: n.number_with_dial_code,
                    last_two_digits: n.last_two_digits,
                    push_mode: n.push_mode,
                })
                .collect(),
            selected_number_id: p.selected_number_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
pub enum TwoFactorReply {
    SubmitCode { code: String },
    SendSms { number_id: u32 },
    SendToDevices,
    ResendCode,
    Abort,
}

impl From<TwoFactorReply> for TwoFactorCallbackResponse {
    fn from(r: TwoFactorReply) -> Self {
        match r {
            TwoFactorReply::SubmitCode { code } => {
                TwoFactorCallbackResponse::SubmitCode(code.trim().to_string())
            }
            TwoFactorReply::SendSms { number_id } => TwoFactorCallbackResponse::SendSms(number_id),
            TwoFactorReply::SendToDevices => TwoFactorCallbackResponse::SendToDevices,
            TwoFactorReply::ResendCode => TwoFactorCallbackResponse::ResendCode,
            TwoFactorReply::Abort => TwoFactorCallbackResponse::Abort,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppleTeamSummary {
    pub team_id: String,
    pub name: String,
    pub is_free: bool,
}

/// Computes a deterministic team-scoped bundle identifier matching `isideload` (`{base}.{team_id}`).
pub fn team_scoped_bundle_id(base_bundle_id: &str, team_id: &str) -> String {
    let clean_team: String = team_id
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect();
    if base_bundle_id.ends_with(&format!(".{clean_team}")) {
        base_bundle_id.to_string()
    } else {
        format!("{base_bundle_id}.{clean_team}")
    }
}

/// Creates a persistent local `FsStorage` under `<home>/isideload` for `isideload`'s
/// Anisette v3 state and RSA-2048 signing private keys.
pub fn make_fs_storage(paths: &InstallerPaths) -> Result<Box<dyn SideloadingStorage>> {
    paths.ensure_dirs()?;
    Ok(Box::new(FsStorage::new(paths.isideload_storage_dir())))
}

/// Builds a configured `isideload` `RemoteV3AnisetteProvider` using the configured URL
/// and `isideload`'s maintained macOS `client_info` override.
pub fn make_anisette_provider(
    anisette_url: &str,
    paths: &InstallerPaths,
) -> Result<RemoteV3AnisetteProvider> {
    init_engine();
    let normalized = validate_anisette_url(anisette_url)?;
    let storage = make_fs_storage(paths)?;
    let provider = RemoteV3AnisetteProvider::new(&normalized, storage, "0".to_string())
        .map_err(|e| format_isideload_error(&e))?;
    Ok(provider)
}

/// Resets persisted Anisette v3 provisioning state so a fresh device fingerprint is provisioned.
pub fn reset_anisette_state(paths: &InstallerPaths) -> Result<bool> {
    let storage = make_fs_storage(paths)?;
    storage
        .delete(ANISETTE_STATE_KEY)
        .map_err(|e| format_isideload_error(&e))
}

/// Provisions/verifies Anisette v3 headers live via `isideload` and returns a short summary.
pub async fn check_anisette_v3(anisette_url: &str, paths: &InstallerPaths) -> Result<String> {
    init_engine();
    let provider = make_anisette_provider(anisette_url, paths)?;
    let client_info = provider
        .get_client_info()
        .await
        .map_err(|e| format_isideload_error(&e))?;
    let gs = Arc::new(
        GrandSlam::new(client_info, false, None)
            .await
            .map_err(|e| format_isideload_error(&e))?,
    );
    let mut gen = AnisetteDataGenerator::new(Arc::new(RwLock::new(provider)));
    let data = gen
        .get_anisette_data(gs)
        .await
        .map_err(|e| format_isideload_error(&e))?;
    let hdrs = data.get_headers();
    let dev_id = hdrs
        .get("X-Mme-Device-Id")
        .map(String::as_str)
        .unwrap_or("-");
    let otp_len = hdrs.get("X-Apple-I-MD").map(String::len).unwrap_or(0);
    let mid_len = hdrs.get("X-Apple-I-MD-M").map(String::len).unwrap_or(0);
    Ok(format!(
        "Anisette v3 OK (isideload): device_id={dev_id} rinfo={} otp_len={otp_len} mid_len={mid_len}",
        data.routing_info
    ))
}

/// Authenticates an Apple ID using `isideload` (`AppleAccount` + `DeveloperSession`) with
/// interactive support for both trusted-device 2FA and SMS 2FA.
pub async fn authenticate_apple_id<F, Fut>(
    apple_id: &str,
    password: &str,
    anisette_url: &str,
    paths: &InstallerPaths,
    on_2fa: F,
) -> Result<(DeveloperSession, Option<AppleTeamSummary>)>
where
    F: Fn(TwoFactorPrompt) -> Fut + Send + Sync + 'static,
    Fut: Future<Output = Result<TwoFactorReply>> + Send + 'static,
{
    init_engine();
    let email = apple_id.trim().to_lowercase();
    if email.is_empty() || password.is_empty() {
        return Err(InstallerError::Auth("Apple ID 邮箱和密码不能为空".into()));
    }
    let provider = make_anisette_provider(anisette_url, paths)?;
    let on_2fa = Arc::new(on_2fa);
    let cb_err: Arc<std::sync::Mutex<Option<InstallerError>>> =
        Arc::new(std::sync::Mutex::new(None));
    let cb_err_clone = Arc::clone(&cb_err);

    let login_res = AppleAccount::builder(&email)
        .anisette_provider(provider)
        .login(password, move |params: TwoFactorCallbackParams| {
            let cb = Arc::clone(&on_2fa);
            let cb_err_inner = Arc::clone(&cb_err_clone);
            async move {
                let prompt = TwoFactorPrompt::from(params);
                match cb(prompt).await {
                    Ok(reply) => Ok(TwoFactorCallbackResponse::from(reply)),
                    Err(e) => {
                        if let Ok(mut slot) = cb_err_inner.lock() {
                            *slot = Some(e);
                        }
                        Ok(TwoFactorCallbackResponse::Abort)
                    }
                }
            }
        })
        .await;

    if let Ok(mut slot) = cb_err.lock() {
        if let Some(custom_err) = slot.take() {
            return Err(custom_err);
        }
    }
    let mut account = login_res.map_err(|e| format_isideload_error(&e))?;

    let mut dev_session = DeveloperSession::from_account(&mut account)
        .await
        .map_err(|e| format_isideload_error(&e))?;

    let team = match dev_session.list_teams().await {
        Ok(teams) => teams.into_iter().next().map(|t| {
            let team_type = t.r#type.as_deref().unwrap_or("");
            let is_paid = team_type.to_ascii_lowercase().contains("company")
                || team_type.to_ascii_lowercase().contains("enterprise");
            AppleTeamSummary {
                team_id: t.team_id,
                name: t.name.unwrap_or_else(|| "Personal Team".to_string()),
                is_free: !is_paid,
            }
        }),
        Err(_) => None,
    };

    Ok((dev_session, team))
}

/// Converts verbose `isideload` / `rootcause` reports into clear user-facing `InstallerError` variants.
pub fn format_isideload_error(err: &dyn std::fmt::Display) -> InstallerError {
    let raw = err.to_string();
    if raw.contains("-20209") || raw.contains("locked for security reasons") {
        return InstallerError::AccountLocked(raw);
    }
    if raw.contains("-22421") {
        return InstallerError::RateLimited(raw);
    }
    if raw.contains("-22406") {
        return InstallerError::Auth(
            "Apple ID 或密码错误 (-22406)，请核对后重试。".into(),
        );
    }
    if raw.contains("503 Service") || raw.contains("503 ") {
        return InstallerError::Auth(format!(
            "苹果认证服务器返回 503（常见于当前代理出口 IP 被苹果拦截/限流）。请在代理软件中将 apple.com 设为直连 DIRECT 或切换节点后重试。详情：{raw}"
        ));
    }
    if raw.contains("Maximum number of certificates")
        || raw.contains("maximum number of certificates")
        || raw.contains("7460")
    {
        return InstallerError::CertificateReplacementRequired;
    }
    if raw.contains("No 2FA code provided") || raw.contains("TwoFactorRequired") {
        return InstallerError::TwoFactorRequired;
    }
    InstallerError::Auth(raw)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_team_scoped_bundle_id() {
        assert_eq!(
            team_scoped_bundle_id("com.ultrapod.ultrapodLite", "AB12CD34EF"),
            "com.ultrapod.ultrapodLite.AB12CD34EF"
        );
        assert_eq!(
            team_scoped_bundle_id("com.ultrapod.ultrapodLite.AB12CD34EF", "AB12CD34EF"),
            "com.ultrapod.ultrapodLite.AB12CD34EF"
        );
    }

    #[test]
    fn maps_isideload_errors_to_structured_variants() {
        assert!(matches!(
            format_isideload_error(&"Auth error -20209: This Apple Account has been locked for security reasons"),
            InstallerError::AccountLocked(_)
        ));
        assert!(matches!(
            format_isideload_error(&"Auth error -22421: Too many requests"),
            InstallerError::RateLimited(_)
        ));
        assert!(matches!(
            format_isideload_error(&"Maximum number of certificates reached (7460)"),
            InstallerError::CertificateReplacementRequired
        ));
        assert!(matches!(
            format_isideload_error(&"No 2FA code provided, aborting"),
            InstallerError::TwoFactorRequired
        ));
    }

    #[test]
    fn fs_storage_roundtrips_under_installer_home() {
        let dir = std::env::temp_dir().join(format!("ultrapod_is_store_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let paths = InstallerPaths::from_dir(&dir);

        let storage = make_fs_storage(&paths).unwrap();
        storage.store("probe_key", "probe_val").unwrap();
        assert_eq!(
            storage.retrieve("probe_key").unwrap().as_deref(),
            Some("probe_val")
        );
        assert!(storage.delete("probe_key").unwrap());
        assert_eq!(storage.retrieve("probe_key").unwrap(), None);

        let _ = std::fs::remove_dir_all(&dir);
    }
}
