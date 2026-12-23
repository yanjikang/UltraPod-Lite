import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";

export interface InstallerConfig {
  anisette_url: string;
  github_repo: string | null;
  last_local_ipa: string | null;
  auto_renew_enabled: boolean;
  renew_threshold_days: number;
  keeper_interval_hours: number;
}

export interface AccountMeta {
  signed_in: boolean;
  apple_id_masked: string | null;
  apple_id_hash: string | null;
  team_id: string | null;
  team_name: string | null;
  team_is_free: boolean;
  password_saved: boolean;
  pending_2fa: boolean;
  rate_limited_until: string | null;
  revision: number;
  updated_at: string;
}

export interface IpaMetadata {
  path: string;
  bundle_id: string;
  display_name: string;
  short_version: string;
  build_version: string;
  minimum_os_version: string | null;
  sha256: string;
  size_bytes: number;
  app_dir_name: string;
  has_musickit_usage: boolean;
}

export interface ReleaseAssetInfo {
  name: string;
  browser_download_url: string;
  size: number;
}

export interface ReleaseInfo {
  tag_name: string;
  name: string;
  html_url: string;
  published_at: string | null;
  ipa_asset: ReleaseAssetInfo;
  sha256_asset: ReleaseAssetInfo | null;
}

export interface ConnectedDevice {
  udid: string;
  device_id: number;
  connection_type: string;
  wifi_address: string | null;
  name: string;
  model: string | null;
  ios_version: string | null;
  paired: boolean;
}

export interface PhoneRecord {
  udid: string;
  name: string;
  model: string | null;
  ios_version: string | null;
  bundle_id: string;
  app_name: string;
  app_version: string;
  apple_id_hash: string;
  team_is_free: boolean;
  signed_at: string;
  profile_expires_at: string;
  wifi_address: string | null;
  last_renewed_at: string | null;
  last_attempt_at: string | null;
  last_error: string | null;
}

export interface ProgressEvent {
  stage: string;
  step: number;
  total_steps: number;
  percent: number;
  message: string;
}

export interface KeeperDeviceResult {
  udid: string;
  name: string;
  decision: string;
  renewed: boolean;
  error: string | null;
}

export type IpaOrigin = "bundled" | "cached" | "local" | "github_release";

export interface ResolvedIpa {
  origin: IpaOrigin;
  metadata: IpaMetadata;
}

export interface StatusSnapshot {
  home_dir: string;
  config: InstallerConfig;
  account: AccountMeta;
  tracked_devices: PhoneRecord[];
  ready_ipa: ResolvedIpa | null;
  free_limits_notice: string;
  busy: boolean;
}

export interface TrustedPhoneInfo {
  id: number;
  number_with_dial_code: string;
  last_two_digits: string;
  push_mode: string;
}

export interface TwoFactorPrompt {
  last_error: string | null;
  unknown: boolean;
  sms: boolean;
  numbers: TrustedPhoneInfo[];
  selected_number_id: number | null;
}

export type TwoFactorReply =
  | { action: "submit_code"; code: string }
  | { action: "send_sms"; number_id: number }
  | { action: "send_to_devices" }
  | { action: "resend_code" }
  | { action: "abort" };

export const api = {
  getStatus: () => invoke<StatusSnapshot>("get_status"),
  saveConfig: (config: InstallerConfig) => invoke<InstallerConfig>("save_config", { config }),
  pickLocalIpa: () => invoke<IpaMetadata | null>("pick_local_ipa"),
  inspectLocalIpa: (path: string) => invoke<IpaMetadata>("inspect_local_ipa", { path }),
  checkLatestRelease: (repo?: string) => invoke<ReleaseInfo>("check_latest_release", { repo: repo ?? null }),
  downloadLatestRelease: (repo?: string) => invoke<IpaMetadata>("download_latest_release", { repo: repo ?? null }),
  discoverDevices: () => invoke<ConnectedDevice[]>("discover_devices"),
  removeTrackedDevice: (udid: string) => invoke<PhoneRecord[]>("remove_tracked_device", { udid }),
  signInAppleId: (appleId: string, password: string, savePassword: boolean) =>
    invoke<AccountMeta>("sign_in_apple_id", { appleId, password, savePassword }),
  respond2fa: (reply: TwoFactorReply) => invoke<void>("respond_2fa", { reply }),
  resetAnisette: () => invoke<boolean>("reset_anisette"),
  signOutAppleId: () => invoke<AccountMeta>("sign_out_apple_id"),
  installUltrapod: (
    udid: string,
    ipaPath: string | null,
    approveCertificateReplacement: boolean,
    enableWifiRenewal: boolean
  ) =>
    invoke<PhoneRecord>("install_ultrapod", {
      udid,
      ipaPath,
      approveCertificateReplacement,
      enableWifiRenewal,
    }),
  renewNow: (ipaPath?: string) =>
    invoke<KeeperDeviceResult[]>("renew_now", { ipaPath: ipaPath ?? null }),
  onProgress: (cb: (ev: ProgressEvent) => void): Promise<UnlistenFn> =>
    listen<ProgressEvent>("progress", (e) => cb(e.payload)),
  onKeeperResult: (cb: (res: KeeperDeviceResult[]) => void): Promise<UnlistenFn> =>
    listen<KeeperDeviceResult[]>("keeper-result", (e) => cb(e.payload)),
  onAccountChanged: (cb: (meta: AccountMeta) => void): Promise<UnlistenFn> =>
    listen<AccountMeta>("account-changed", (e) => cb(e.payload)),
  onTwoFactorRequired: (cb: (prompt: TwoFactorPrompt) => void): Promise<UnlistenFn> =>
    listen<TwoFactorPrompt>("2fa-required", (e) => cb(e.payload)),
  onTwoFactorCleared: (cb: () => void): Promise<UnlistenFn> =>
    listen("2fa-cleared", () => cb()),
  onRenewRequested: (cb: () => void): Promise<UnlistenFn> =>
    listen("renew-requested", () => cb()),
};
