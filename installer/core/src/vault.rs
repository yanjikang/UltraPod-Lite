use crate::config::InstallerPaths;
use crate::error::{InstallerError, Result};
use crate::util::{sha256_hex, write_private_file};
use crate::SERVICE_NAME;
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::sync::Mutex;

const KEY_APPLE_ID: &str = "apple_id";
const KEY_APPLE_PASSWORD: &str = "apple_password";
const KEY_APPLE_SESSION: &str = "apple_session_json";

pub trait VaultBackend: Send + Sync {
    fn get_secret(&self, key: &str) -> Result<Option<String>>;
    fn set_secret(&self, key: &str, value: &str) -> Result<()>;
    fn delete_secret(&self, key: &str) -> Result<()>;
}

/// OS native keychain backend (Windows Credential Manager / macOS Keychain / Linux Secret Service).
#[derive(Debug, Default, Clone)]
pub struct KeyringVault;

impl VaultBackend for KeyringVault {
    fn get_secret(&self, key: &str) -> Result<Option<String>> {
        let entry = keyring::Entry::new(SERVICE_NAME, key)
            .map_err(|e| InstallerError::Vault(e.to_string()))?;
        match entry.get_password() {
            Ok(v) => Ok(Some(v)),
            Err(keyring::Error::NoEntry) => Ok(None),
            Err(e) => Err(InstallerError::Vault(e.to_string())),
        }
    }

    fn set_secret(&self, key: &str, value: &str) -> Result<()> {
        let entry = keyring::Entry::new(SERVICE_NAME, key)
            .map_err(|e| InstallerError::Vault(e.to_string()))?;
        entry
            .set_password(value)
            .map_err(|e| InstallerError::Vault(e.to_string()))
    }

    fn delete_secret(&self, key: &str) -> Result<()> {
        let entry = keyring::Entry::new(SERVICE_NAME, key)
            .map_err(|e| InstallerError::Vault(e.to_string()))?;
        match entry.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
            Err(e) => Err(InstallerError::Vault(e.to_string())),
        }
    }
}

/// In-memory vault backend for deterministic unit tests without touching the OS keychain.
#[derive(Debug, Default)]
pub struct MemoryVault {
    inner: Mutex<HashMap<String, String>>,
}

impl VaultBackend for MemoryVault {
    fn get_secret(&self, key: &str) -> Result<Option<String>> {
        let guard = self
            .inner
            .lock()
            .map_err(|e| InstallerError::Vault(e.to_string()))?;
        Ok(guard.get(key).cloned())
    }

    fn set_secret(&self, key: &str, value: &str) -> Result<()> {
        let mut guard = self
            .inner
            .lock()
            .map_err(|e| InstallerError::Vault(e.to_string()))?;
        guard.insert(key.to_string(), value.to_string());
        Ok(())
    }

    fn delete_secret(&self, key: &str) -> Result<()> {
        let mut guard = self
            .inner
            .lock()
            .map_err(|e| InstallerError::Vault(e.to_string()))?;
        guard.remove(key);
        Ok(())
    }
}

/// Non-sensitive account metadata stored on disk (`account.json`).
/// Never stores raw Apple ID email, password, or session tokens.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountMeta {
    pub signed_in: bool,
    pub apple_id_masked: Option<String>,
    pub apple_id_hash: Option<String>,
    pub team_id: Option<String>,
    pub team_name: Option<String>,
    pub team_is_free: bool,
    pub password_saved: bool,
    pub pending_2fa: bool,
    pub rate_limited_until: Option<DateTime<Utc>>,
    pub revision: u64,
    pub updated_at: DateTime<Utc>,
}

impl Default for AccountMeta {
    fn default() -> Self {
        Self {
            signed_in: false,
            apple_id_masked: None,
            apple_id_hash: None,
            team_id: None,
            team_name: None,
            team_is_free: true,
            password_saved: false,
            pending_2fa: false,
            rate_limited_until: None,
            revision: 0,
            updated_at: Utc::now(),
        }
    }
}

pub struct AccountStore<V: VaultBackend> {
    paths: InstallerPaths,
    vault: V,
}

impl<V: VaultBackend> AccountStore<V> {
    pub fn new(paths: InstallerPaths, vault: V) -> Self {
        Self { paths, vault }
    }

    pub fn load_meta(&self) -> Result<AccountMeta> {
        let p = self.paths.account_meta_path();
        if !p.exists() {
            return Ok(AccountMeta::default());
        }
        let raw = fs::read_to_string(p)?;
        Ok(serde_json::from_str(&raw)?)
    }

    pub fn save_meta(&self, meta: &AccountMeta) -> Result<()> {
        self.paths.ensure_dirs()?;
        let data = serde_json::to_vec_pretty(meta)?;
        write_private_file(&self.paths.account_meta_path(), &data)
    }

    pub fn save_credentials(
        &self,
        apple_id: &str,
        password: Option<&str>,
        session_json: Option<&str>,
        team_id: Option<String>,
        team_name: Option<String>,
        team_is_free: bool,
        pending_2fa: bool,
    ) -> Result<AccountMeta> {
        let normalized_email = apple_id.trim().to_ascii_lowercase();
        self.vault.set_secret(KEY_APPLE_ID, &normalized_email)?;
        let password_saved = if let Some(pwd) = password {
            self.vault.set_secret(KEY_APPLE_PASSWORD, pwd)?;
            true
        } else {
            self.vault.delete_secret(KEY_APPLE_PASSWORD)?;
            false
        };
        if let Some(sess) = session_json {
            self.vault.set_secret(KEY_APPLE_SESSION, sess)?;
        }

        let prev = self.load_meta().unwrap_or_default();
        let meta = AccountMeta {
            signed_in: !pending_2fa,
            apple_id_masked: Some(mask_apple_id(&normalized_email)),
            apple_id_hash: Some(sha256_hex(normalized_email.as_bytes())),
            team_id,
            team_name,
            team_is_free,
            password_saved,
            pending_2fa,
            rate_limited_until: None,
            revision: prev.revision.saturating_add(1),
            updated_at: Utc::now(),
        };
        self.save_meta(&meta)?;
        Ok(meta)
    }

    pub fn load_apple_id(&self) -> Result<Option<String>> {
        self.vault.get_secret(KEY_APPLE_ID)
    }

    pub fn load_password(&self) -> Result<Option<String>> {
        self.vault.get_secret(KEY_APPLE_PASSWORD)
    }

    pub fn load_session_json(&self) -> Result<Option<String>> {
        self.vault.get_secret(KEY_APPLE_SESSION)
    }

    pub fn clear(&self) -> Result<AccountMeta> {
        self.vault.delete_secret(KEY_APPLE_ID)?;
        self.vault.delete_secret(KEY_APPLE_PASSWORD)?;
        self.vault.delete_secret(KEY_APPLE_SESSION)?;
        let prev = self.load_meta().unwrap_or_default();
        let meta = AccountMeta {
            revision: prev.revision.saturating_add(1),
            updated_at: Utc::now(),
            ..AccountMeta::default()
        };
        self.save_meta(&meta)?;
        Ok(meta)
    }
}

/// Masks an email address so logs and UI summaries never leak the full Apple ID.
pub fn mask_apple_id(email: &str) -> String {
    let trimmed = email.trim();
    if let Some((local, domain)) = trimmed.split_once('@') {
        let mut chars = local.chars();
        let first = chars.next().map(|c| c.to_string()).unwrap_or_default();
        format!("{first}***@{domain}")
    } else {
        "***".to_string()
    }
}

/// Scrubs known secrets (email, password, 2FA code, tokens) before writing any log line.
pub fn redact_log_line(line: &str, secrets: &[&str]) -> String {
    let mut out = line.to_string();
    for secret in secrets {
        if !secret.is_empty() {
            out = out.replace(secret, "[REDACTED]");
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;

    #[test]
    fn account_meta_file_never_contains_raw_email_or_password() {
        let dir = env::temp_dir().join(format!("ultrapod_vault_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let paths = InstallerPaths::from_dir(&dir);
        let store = AccountStore::new(paths.clone(), MemoryVault::default());

        let email = "secret.user@icloud.com";
        let password = "SuperSecretPassword!99";
        let session = "{\"token\":\"eyJ_secret_token\"}";

        let meta = store
            .save_credentials(
                email,
                Some(password),
                Some(session),
                Some("TEAM123456".into()),
                Some("Personal Team".into()),
                true,
                false,
            )
            .unwrap();

        assert!(meta.signed_in);
        assert!(meta.password_saved);
        assert_eq!(meta.revision, 1);
        assert_eq!(meta.apple_id_masked.as_deref(), Some("s***@icloud.com"));

        let on_disk = fs::read_to_string(paths.account_meta_path()).unwrap();
        assert!(!on_disk.contains(email), "raw email leaked into account.json");
        assert!(!on_disk.contains(password), "password leaked into account.json");
        assert!(!on_disk.contains("eyJ_secret_token"), "session token leaked into account.json");

        assert_eq!(store.load_apple_id().unwrap().as_deref(), Some(email));
        assert_eq!(store.load_password().unwrap().as_deref(), Some(password));

        let cleared = store.clear().unwrap();
        assert!(!cleared.signed_in);
        assert_eq!(cleared.revision, 2);
        assert!(store.load_password().unwrap().is_none());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn log_redaction_removes_email_and_password() {
        let email = "owner@example.com";
        let password = "MyPassword#2026";
        let raw_line = format!("auth failed for {email} with pass={password}");
        let scrubbed = redact_log_line(&raw_line, &[email, password]);
        assert!(!scrubbed.contains(email));
        assert!(!scrubbed.contains(password));
        assert!(scrubbed.contains("[REDACTED]"));
    }
}
