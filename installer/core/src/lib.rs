pub mod apple;
pub mod config;
pub mod device;
pub mod error;
pub mod ipa_source;
pub mod keeper;
pub mod progress;
pub mod setup;
pub mod util;
pub mod vault;

use std::sync::Once;

static ENGINE_INIT: Once = Once::new();

/// Initializes the global `rustls` Ring crypto provider and `isideload` error hooks once per process.
#[allow(deprecated)]
pub fn init_engine() {
    ENGINE_INIT.call_once(|| {
        let _ = rustls::crypto::ring::default_provider().install_default();
        let _ = isideload::init();
    });
}

pub const APP_NAME: &str = "UltraPod Installer";
pub const TARGET_APP_NAME: &str = "UltraPod-Lite";
pub const ULTRAPOD_BUNDLE_ID: &str = "com.ultrapod.ultrapodLite";
pub const SERVICE_NAME: &str = "com.ultrapod.installer";
pub const DEFAULT_ANISETTE_URL: &str = "https://ani.iloader.app";
pub const DEFAULT_GITHUB_REPO: &str = "yanjikang/UltraPod-Lite";
pub const UNSIGNED_IPA_ASSET_NAME: &str = "UltraPod-Lite-unsigned.ipa";
pub const UNSIGNED_IPA_SHA256_ASSET_NAME: &str = "UltraPod-Lite-unsigned.ipa.sha256";
pub const CACHED_LATEST_IPA_NAME: &str = "UltraPod-Lite-latest.ipa";

pub const FREE_APPLE_ID_LIMITS_NOTICE: &str =
    "使用免费个人 Apple ID 安装 UltraPod-Lite 时：描述文件 7 天到期（本安装器常驻托盘会自动 Wi-Fi 续签）；本地音乐、OpenSubsonic、Spotify、开放曲库、网易云/QQ 中继与语音备忘录均可正常使用，仅 Apple Music (MusicKit) 需要付费开发者账号。";
