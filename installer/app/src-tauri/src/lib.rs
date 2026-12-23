use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent};
use tauri_plugin_dialog::DialogExt;
use ultrapod_installer_core::apple::{reset_anisette_state as core_reset_anisette, TwoFactorReply};
use ultrapod_installer_core::config::{InstallerConfig, InstallerPaths};
use ultrapod_installer_core::device::{discover_devices as core_discover_devices, ConnectedDevice};
use ultrapod_installer_core::init_engine;
use ultrapod_installer_core::ipa_source::{
    cache_ultrapod_ipa, download_release_ipa, fetch_latest_github_release, inspect_ultrapod_ipa,
    resolve_ready_ultrapod_ipa, IpaMetadata, ReleaseInfo, ResolvedIpa,
};
use ultrapod_installer_core::keeper::{PhoneRecord, PhonesStore};
use ultrapod_installer_core::progress::{ProgressEvent, ProgressSink};
use ultrapod_installer_core::setup::{InstallOptions, KeeperDeviceResult, SetupOrchestrator};
use ultrapod_installer_core::vault::{AccountMeta, AccountStore, KeyringVault};
use ultrapod_installer_core::FREE_APPLE_ID_LIMITS_NOTICE;

struct AppState {
    orchestrator: Arc<SetupOrchestrator>,
    http: reqwest::Client,
}

#[derive(Debug, Serialize)]
struct StatusSnapshot {
    home_dir: String,
    config: InstallerConfig,
    account: AccountMeta,
    tracked_devices: Vec<PhoneRecord>,
    ready_ipa: Option<ResolvedIpa>,
    free_limits_notice: &'static str,
    busy: bool,
}

fn bundled_ipa_search_dirs(app: &AppHandle) -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    if let Ok(res_dir) = app.path().resource_dir() {
        dirs.push(res_dir.clone());
        dirs.push(res_dir.join("ipa"));
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_dir) = exe.parent() {
            dirs.push(exe_dir.to_path_buf());
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        dirs.push(cwd.clone());
        dirs.push(cwd.join("app").join("build").join("ios").join("ipa"));
    }
    dirs
}

fn emit_progress_sink(app: AppHandle) -> ProgressSink {
    Arc::new(move |ev: ProgressEvent| {
        let _ = app.emit("progress", &ev);
    })
}

#[tauri::command]
async fn get_status(app: AppHandle, state: State<'_, AppState>) -> Result<StatusSnapshot, String> {
    let paths = state.orchestrator.paths().clone();
    let config = InstallerConfig::load(&paths).map_err(|e| e.to_string())?;
    let account = AccountStore::new(paths.clone(), KeyringVault)
        .load_meta()
        .map_err(|e| e.to_string())?;
    let tracked_devices = PhonesStore::new(paths.clone())
        .load()
        .map_err(|e| e.to_string())?
        .devices;
    let search_dirs = bundled_ipa_search_dirs(&app);
    let ready_ipa = resolve_ready_ultrapod_ipa(&paths, &config, &search_dirs);
    Ok(StatusSnapshot {
        home_dir: paths.home.display().to_string(),
        config,
        account,
        tracked_devices,
        ready_ipa,
        free_limits_notice: FREE_APPLE_ID_LIMITS_NOTICE,
        busy: state.orchestrator.is_busy(),
    })
}

#[tauri::command]
async fn save_config(
    state: State<'_, AppState>,
    config: InstallerConfig,
) -> Result<InstallerConfig, String> {
    let paths = state.orchestrator.paths();
    config.save(paths).map_err(|e| e.to_string())?;
    Ok(config)
}

#[tauri::command]
async fn inspect_local_ipa(
    state: State<'_, AppState>,
    path: String,
) -> Result<IpaMetadata, String> {
    let pb = PathBuf::from(path);
    let meta = inspect_ultrapod_ipa(&pb).map_err(|e| e.to_string())?;
    let paths = state.orchestrator.paths();
    let _ = cache_ultrapod_ipa(paths, &pb);
    if let Ok(mut cfg) = InstallerConfig::load(paths) {
        cfg.last_local_ipa = Some(pb);
        let _ = cfg.save(paths);
    }
    Ok(meta)
}

#[tauri::command]
async fn pick_local_ipa(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<Option<IpaMetadata>, String> {
    let picked = app
        .dialog()
        .file()
        .add_filter("UltraPod-Lite iOS Package", &["ipa"])
        .blocking_pick_file();

    let Some(file_path) = picked else {
        return Ok(None);
    };
    let pb = file_path
        .into_path()
        .map_err(|e| format!("Invalid selected path: {e}"))?;
    let meta = inspect_ultrapod_ipa(&pb).map_err(|e| e.to_string())?;
    let paths = state.orchestrator.paths();
    let _ = cache_ultrapod_ipa(paths, &pb);
    if let Ok(mut cfg) = InstallerConfig::load(paths) {
        cfg.last_local_ipa = Some(pb);
        let _ = cfg.save(paths);
    }
    Ok(Some(meta))
}

#[tauri::command]
async fn check_latest_release(
    state: State<'_, AppState>,
    repo: Option<String>,
) -> Result<ReleaseInfo, String> {
    let cfg = InstallerConfig::load(state.orchestrator.paths()).map_err(|e| e.to_string())?;
    let target = repo
        .or(cfg.github_repo)
        .ok_or_else(|| "请先在「设备与续签」中配置 GitHub Releases 仓库 (owner/repo)".to_string())?;
    fetch_latest_github_release(&state.http, &target)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn download_latest_release(
    app: AppHandle,
    state: State<'_, AppState>,
    repo: Option<String>,
) -> Result<IpaMetadata, String> {
    let paths = state.orchestrator.paths();
    let cfg = InstallerConfig::load(paths).map_err(|e| e.to_string())?;
    let target = repo
        .or(cfg.github_repo.clone())
        .ok_or_else(|| "请先配置 GitHub Releases 仓库 (owner/repo)".to_string())?;
    let rel = fetch_latest_github_release(&state.http, &target)
        .await
        .map_err(|e| e.to_string())?;
    let sink = emit_progress_sink(app);
    let meta = download_release_ipa(&state.http, &rel, &paths.cache_dir(), &sink)
        .await
        .map_err(|e| e.to_string())?;
    let mut updated_cfg = cfg;
    updated_cfg.last_local_ipa = Some(meta.path.clone());
    let _ = updated_cfg.save(paths);
    Ok(meta)
}

#[tauri::command]
async fn discover_devices() -> Result<Vec<ConnectedDevice>, String> {
    core_discover_devices().await.map_err(|e| e.to_string())
}

#[tauri::command]
async fn remove_tracked_device(
    state: State<'_, AppState>,
    udid: String,
) -> Result<Vec<PhoneRecord>, String> {
    let store = PhonesStore::new(state.orchestrator.paths().clone());
    let next = store.remove(&udid).map_err(|e| e.to_string())?;
    Ok(next.devices)
}

#[tauri::command]
async fn sign_in_apple_id(
    app: AppHandle,
    state: State<'_, AppState>,
    apple_id: String,
    password: String,
    save_password: bool,
) -> Result<AccountMeta, String> {
    let app_for_2fa = app.clone();
    let res = state
        .orchestrator
        .sign_in_apple_id(&apple_id, &password, save_password, move |prompt| {
            let _ = app_for_2fa.emit("2fa-required", &prompt);
        })
        .await;
    let _ = app.emit("2fa-cleared", ());
    let account = res.map_err(|e| e.to_string())?;
    let _ = app.emit("account-changed", &account);
    Ok(account)
}

#[tauri::command]
async fn respond_2fa(
    state: State<'_, AppState>,
    reply: TwoFactorReply,
) -> Result<(), String> {
    state
        .orchestrator
        .respond_two_factor(reply)
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn reset_anisette(state: State<'_, AppState>) -> Result<bool, String> {
    core_reset_anisette(state.orchestrator.paths()).map_err(|e| e.to_string())
}

#[tauri::command]
async fn sign_out_apple_id(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<AccountMeta, String> {
    let account = state
        .orchestrator
        .sign_out()
        .await
        .map_err(|e| e.to_string())?;
    let _ = app.emit("2fa-cleared", ());
    let _ = app.emit("account-changed", &account);
    Ok(account)
}

#[tauri::command]
async fn install_ultrapod(
    app: AppHandle,
    state: State<'_, AppState>,
    udid: String,
    ipa_path: Option<String>,
    approve_certificate_replacement: bool,
    enable_wifi_renewal: bool,
) -> Result<PhoneRecord, String> {
    let sink = emit_progress_sink(app.clone());
    let paths = state.orchestrator.paths();
    let cfg = InstallerConfig::load(paths).map_err(|e| e.to_string())?;

    let resolved_path = if let Some(explicit) = ipa_path.filter(|s| !s.trim().is_empty()) {
        PathBuf::from(explicit)
    } else if let Some(found) = resolve_ready_ultrapod_ipa(paths, &cfg, &bundled_ipa_search_dirs(&app)) {
        found.metadata.path
    } else if let Some(repo) = cfg.github_repo.clone() {
        let rel = fetch_latest_github_release(&state.http, &repo)
            .await
            .map_err(|e| e.to_string())?;
        let meta = download_release_ipa(&state.http, &rel, &paths.cache_dir(), &sink)
            .await
            .map_err(|e| e.to_string())?;
        meta.path
    } else {
        return Err(
            "未找到 UltraPod-Lite 安装包：请将 UltraPod-Lite-unsigned.ipa 放在安装器同目录、在高级选项手动选择，或配置 GitHub Releases 仓库。"
                .to_string(),
        );
    };

    state
        .orchestrator
        .install_to_device(
            &InstallOptions {
                udid,
                ipa_path: resolved_path,
                approve_certificate_replacement,
                enable_wifi_renewal,
            },
            false,
            &sink,
        )
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn renew_now(
    app: AppHandle,
    state: State<'_, AppState>,
    ipa_path: Option<String>,
) -> Result<Vec<KeeperDeviceResult>, String> {
    let sink = emit_progress_sink(app.clone());
    let pb = ipa_path.map(PathBuf::from);
    let res = state
        .orchestrator
        .run_keeper_pass(pb.as_deref(), &sink)
        .await
        .map_err(|e| e.to_string())?;
    let _ = app.emit("keeper-result", &res);
    Ok(res)
}

fn show_main_window(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.show();
        let _ = win.unminimize();
        let _ = win.set_focus();
    }
}

fn spawn_background_daemons(app: AppHandle, orchestrator: Arc<SetupOrchestrator>) {
    // 1. Account revision watcher (syncs UI if CLI signs in/out)
    let watch_app = app.clone();
    let watch_paths = orchestrator.paths().clone();
    tauri::async_runtime::spawn(async move {
        let store = AccountStore::new(watch_paths, KeyringVault);
        let mut last_rev = store.load_meta().map(|m| m.revision).unwrap_or(0);
        loop {
            tokio::time::sleep(Duration::from_secs(2)).await;
            if let Ok(meta) = store.load_meta() {
                if meta.revision != last_rev {
                    last_rev = meta.revision;
                    let _ = watch_app.emit("account-changed", &meta);
                }
            }
        }
    });

    // 2. Keeper loop: waits 30s on startup, then runs every `keeper_interval_hours` (default 6h)
    tauri::async_runtime::spawn(async move {
        tokio::time::sleep(Duration::from_secs(30)).await;
        loop {
            let interval_hours = InstallerConfig::load(orchestrator.paths())
                .map(|c| c.keeper_interval_hours.max(1))
                .unwrap_or(6);
            let sink = emit_progress_sink(app.clone());
            if let Ok(results) = orchestrator.run_keeper_pass(None, &sink).await {
                if !results.is_empty() {
                    let _ = app.emit("keeper-result", &results);
                }
            }
            tokio::time::sleep(Duration::from_secs(interval_hours * 3600)).await;
        }
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    init_engine();
    let paths = InstallerPaths::resolve();
    let _ = paths.ensure_dirs();
    let orchestrator = Arc::new(SetupOrchestrator::new(paths));

    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_log::Builder::new().build())
        .manage(AppState {
            orchestrator: Arc::clone(&orchestrator),
            http: reqwest::Client::new(),
        })
        .setup(move |app| {
            let open_item = MenuItem::with_id(app, "open", "打开 UltraPod Installer", true, None::<&str>)?;
            let renew_item = MenuItem::with_id(app, "renew", "立即续签 UltraPod-Lite", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "退出", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&open_item, &renew_item, &quit_item])?;

            let mut tray_builder = TrayIconBuilder::new()
                .menu(&menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "open" => show_main_window(app),
                    "renew" => {
                        show_main_window(app);
                        let _ = app.emit("renew-requested", ());
                    }
                    "quit" => app.exit(0),
                    _ => {}
                })
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        show_main_window(tray.app_handle());
                    }
                });

            if let Some(icon) = app.default_window_icon().cloned() {
                tray_builder = tray_builder.icon(icon);
            }
            tray_builder.build(app)?;

            spawn_background_daemons(app.handle().clone(), Arc::clone(&orchestrator));
            Ok(())
        })
        .on_window_event(|window, event| {
            // Close-to-tray: keep 7-day auto-renewal keeper running silently in background
            if let WindowEvent::CloseRequested { api, .. } = event {
                let _ = window.hide();
                api.prevent_close();
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_status,
            save_config,
            inspect_local_ipa,
            pick_local_ipa,
            check_latest_release,
            download_latest_release,
            discover_devices,
            remove_tracked_device,
            sign_in_apple_id,
            respond_2fa,
            reset_anisette,
            sign_out_apple_id,
            install_ultrapod,
            renew_now,
        ])
        .run(tauri::generate_context!())
        .expect("error while running UltraPod Installer");
}
