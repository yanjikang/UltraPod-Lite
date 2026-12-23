use crate::error::{InstallerError, Result};
use crate::util::write_private_file;
use crate::{DEFAULT_ANISETTE_URL, DEFAULT_GITHUB_REPO};
use serde::{Deserialize, Serialize};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};

pub const HOME_ENV_VAR: &str = "ULTRAPOD_INSTALLER_HOME";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InstallerPaths {
    pub home: PathBuf,
}

impl InstallerPaths {
    pub fn resolve() -> Self {
        if let Some(override_dir) = env::var_os(HOME_ENV_VAR) {
            if !override_dir.is_empty() {
                return Self {
                    home: PathBuf::from(override_dir),
                };
            }
        }
        Self {
            home: default_home_dir(),
        }
    }

    pub fn from_dir(home: impl Into<PathBuf>) -> Self {
        Self { home: home.into() }
    }

    pub fn ensure_dirs(&self) -> Result<()> {
        fs::create_dir_all(&self.home)?;
        fs::create_dir_all(self.cache_dir())?;
        fs::create_dir_all(self.logs_dir())?;
        fs::create_dir_all(self.isideload_storage_dir())?;
        Ok(())
    }

    pub fn config_path(&self) -> PathBuf {
        self.home.join("config.json")
    }

    pub fn account_meta_path(&self) -> PathBuf {
        self.home.join("account.json")
    }

    pub fn phones_path(&self) -> PathBuf {
        self.home.join("phones.json")
    }

    pub fn anisette_state_path(&self) -> PathBuf {
        self.home.join("anisette_v3.json")
    }

    pub fn isideload_storage_dir(&self) -> PathBuf {
        self.home.join("isideload")
    }

    pub fn cache_dir(&self) -> PathBuf {
        self.home.join("cache")
    }

    pub fn logs_dir(&self) -> PathBuf {
        self.home.join("logs")
    }
}

fn default_home_dir() -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        if let Some(appdata) = env::var_os("APPDATA") {
            return PathBuf::from(appdata).join("UltraPodInstaller");
        }
    }
    #[cfg(target_os = "macos")]
    {
        if let Some(home) = env::var_os("HOME") {
            return PathBuf::from(home)
                .join("Library")
                .join("Application Support")
                .join("UltraPodInstaller");
        }
    }
    if let Some(xdg) = env::var_os("XDG_DATA_HOME") {
        return PathBuf::from(xdg).join("ultrapod-installer");
    }
    if let Some(home) = env::var_os("HOME") {
        return PathBuf::from(home)
            .join(".local")
            .join("share")
            .join("ultrapod-installer");
    }
    env::temp_dir().join("ultrapod-installer")
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct InstallerConfig {
    pub anisette_url: String,
    pub github_repo: Option<String>,
    pub last_local_ipa: Option<PathBuf>,
    pub auto_renew_enabled: bool,
    pub renew_threshold_days: i64,
    pub keeper_interval_hours: u64,
}

impl Default for InstallerConfig {
    fn default() -> Self {
        Self {
            anisette_url: DEFAULT_ANISETTE_URL.to_string(),
            github_repo: Some(DEFAULT_GITHUB_REPO.to_string()),
            last_local_ipa: None,
            auto_renew_enabled: true,
            renew_threshold_days: 2,
            keeper_interval_hours: 6,
        }
    }
}

impl InstallerConfig {
    pub fn load(paths: &InstallerPaths) -> Result<Self> {
        let p = paths.config_path();
        if !p.exists() {
            return Ok(Self::default());
        }
        let raw = fs::read_to_string(&p)?;
        let cfg: Self = serde_json::from_str(&raw)?;
        validate_anisette_url(&cfg.anisette_url)?;
        if let Some(repo) = &cfg.github_repo {
            validate_github_repo(repo)?;
        }
        Ok(cfg)
    }

    pub fn save(&self, paths: &InstallerPaths) -> Result<()> {
        validate_anisette_url(&self.anisette_url)?;
        if let Some(repo) = &self.github_repo {
            validate_github_repo(repo)?;
        }
        paths.ensure_dirs()?;
        let data = serde_json::to_vec_pretty(self)?;
        write_private_file(&paths.config_path(), &data)
    }
}

pub fn validate_anisette_url(url: &str) -> Result<String> {
    let trimmed = url.trim().trim_end_matches('/');
    if trimmed.is_empty() {
        return Err(InstallerError::InvalidConfig(
            "Anisette server URL cannot be empty".into(),
        ));
    }
    let is_https = trimmed.starts_with("https://");
    let is_loopback_http = trimmed.starts_with("http://127.0.0.1")
        || trimmed.starts_with("http://localhost")
        || trimmed.starts_with("http://[::1]");
    if !is_https && !is_loopback_http {
        return Err(InstallerError::InvalidConfig(
            "Anisette server URL must use https:// (or http://localhost / 127.0.0.1 for local testing)".into(),
        ));
    }
    Ok(trimmed.to_string())
}

pub fn validate_github_repo(repo: &str) -> Result<String> {
    let trimmed = repo.trim().trim_matches('/');
    let mut parts = trimmed.split('/');
    let owner = parts.next().unwrap_or("");
    let name = parts.next().unwrap_or("");
    let extra = parts.next();
    let valid_part = |s: &str| {
        !s.is_empty()
            && s.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.')
    };
    if !valid_part(owner) || !valid_part(name) || extra.is_some() {
        return Err(InstallerError::InvalidConfig(
            "GitHub repo must follow owner/repo format".into(),
        ));
    }
    Ok(format!("{owner}/{name}"))
}

pub fn normalize_local_ipa_path(path: &Path) -> Result<PathBuf> {
    if !path.exists() {
        return Err(InstallerError::InvalidIpa(format!(
            "IPA file not found: {}",
            path.display()
        )));
    }
    Ok(path.to_path_buf())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_anisette_urls() {
        assert_eq!(
            validate_anisette_url("https://ani.sidestore.io/").unwrap(),
            "https://ani.sidestore.io"
        );
        assert!(validate_anisette_url("http://127.0.0.1:6969").is_ok());
        assert!(validate_anisette_url("http://example.com").is_err());
        assert!(validate_anisette_url("   ").is_err());
    }

    #[test]
    fn validates_github_repo_slug() {
        assert_eq!(validate_github_repo("ultrapod/UltraPod-Lite").unwrap(), "ultrapod/UltraPod-Lite");
        assert!(validate_github_repo("only-one-part").is_err());
        assert!(validate_github_repo("a/b/c").is_err());
    }

    #[test]
    fn config_roundtrip_in_custom_home() {
        let dir = env::temp_dir().join(format!("ultrapod_cfg_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let paths = InstallerPaths::from_dir(&dir);

        let mut cfg = InstallerConfig::default();
        cfg.anisette_url = "https://ani.example.org".into();
        cfg.github_repo = Some("owner/ultrapod-lite".into());
        cfg.save(&paths).unwrap();

        let loaded = InstallerConfig::load(&paths).unwrap();
        assert_eq!(loaded, cfg);

        let _ = fs::remove_dir_all(&dir);
    }
}
