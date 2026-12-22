use thiserror::Error;

pub type Result<T> = std::result::Result<T, InstallerError>;

#[derive(Debug, Error)]
pub enum InstallerError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("HTTP request failed: {0}")]
    Http(#[from] reqwest::Error),

    #[error("JSON serialization error: {0}")]
    Json(#[from] serde_json::Error),

    #[error("Plist parse error: {0}")]
    Plist(#[from] plist::Error),

    #[error("ZIP archive error: {0}")]
    Zip(#[from] zip::result::ZipError),

    #[error("Credential vault error: {0}")]
    Vault(String),

    #[error("Invalid configuration: {0}")]
    InvalidConfig(String),

    #[error("Invalid IPA package: {0}")]
    InvalidIpa(String),

    #[error("SHA-256 checksum mismatch: expected {expected}, got {actual}")]
    ChecksumMismatch { expected: String, actual: String },

    #[error("Apple authentication failed: {0}")]
    Auth(String),

    #[error("Two-factor authentication code required")]
    TwoFactorRequired,

    #[error("Explicit user confirmation required before replacing an existing development certificate")]
    CertificateReplacementRequired,

    #[error("Code signing failed: {0}")]
    Signing(String),

    #[error("iOS device error: {0}")]
    Device(String),

    #[error("Installed app identity does not match recorded setup entry: {0}")]
    IdentityMismatch(String),

    #[error("Apple ID 已因安全原因被苹果临时锁定，请先前往 https://iforgot.apple.com 解锁后再重试（解锁前请勿反复点登录）。苹果返回：{0}")]
    AccountLocked(String),

    #[error("Apple account is temporarily rate-limited: {0}")]
    RateLimited(String),

    #[error("Another install or renewal task is currently in progress")]
    Busy,
}
