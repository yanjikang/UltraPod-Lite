pub mod apple;
pub mod config;
pub mod device;
pub mod error;
pub mod ipa_source;
pub mod keeper;
pub mod progress;
pub mod setup;
pub mod sign;
pub mod util;
pub mod vault;

pub const APP_NAME: &str = "UltraPod Installer";
pub const SERVICE_NAME: &str = "com.ultrapod.installer";
pub const DEFAULT_ANISETTE_URL: &str = "https://ani.sidestore.io";
pub const UNSIGNED_IPA_ASSET_NAME: &str = "UltraPod-Lite-unsigned.ipa";
pub const UNSIGNED_IPA_SHA256_ASSET_NAME: &str = "UltraPod-Lite-unsigned.ipa.sha256";

pub const FREE_APPLE_ID_LIMITS_NOTICE: &str =
    "免费个人 Apple ID 自签限制：描述文件 7 天到期（本工具支持托盘自动续签）、单设备最多 3 个活跃自签 App、每 7 天最多注册 10 个 App ID；Apple Music (MusicKit) 需付费开发者账号，免费自签下不可用，其余音源与语音备忘录正常可用。";
