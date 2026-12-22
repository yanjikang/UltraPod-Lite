use chrono::Utc;
use clap::{Parser, Subcommand};
use std::path::PathBuf;
use std::sync::Arc;
use ultrapod_installer_core::apple::anisette::fetch_anisette;
use ultrapod_installer_core::apple::gsa::build_apple_http_client;
use ultrapod_installer_core::config::{
    validate_anisette_url, validate_github_repo, InstallerConfig, InstallerPaths,
};
use ultrapod_installer_core::device::discover_devices;
use ultrapod_installer_core::ipa_source::{fetch_latest_github_release, inspect_ipa};
use ultrapod_installer_core::keeper::PhonesStore;
use ultrapod_installer_core::progress::ProgressEvent;
use ultrapod_installer_core::setup::{InstallOptions, SetupOrchestrator};
use ultrapod_installer_core::vault::{AccountStore, KeyringVault};
use ultrapod_installer_core::FREE_APPLE_ID_LIMITS_NOTICE;

#[derive(Parser)]
#[command(
    name = "ultrapod-installer",
    version,
    about = "UltraPod-Lite iOS self-signing installer & 7-day auto-renewal CLI"
)]
struct Cli {
    /// Override installer data directory (same as ULTRAPOD_INSTALLER_HOME)
    #[arg(long, global = true)]
    home: Option<PathBuf>,

    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Show data paths, configuration, Apple ID summary, and tracked devices
    Status,
    /// Inspect and validate a local .ipa file
    InspectIpa { path: PathBuf },
    /// Manage installer configuration
    Config {
        #[command(subcommand)]
        action: ConfigAction,
    },
    /// Discover connected devices or inspect tracked renewal schedules
    Devices {
        #[command(subcommand)]
        action: DeviceAction,
    },
    /// Manage saved Apple ID account state
    Account {
        #[command(subcommand)]
        action: AccountAction,
    },
    /// Sign and install UltraPod-Lite onto a connected iPhone
    Install {
        #[arg(long)]
        udid: String,
        #[arg(long)]
        ipa: PathBuf,
        #[arg(long, default_value_t = false)]
        approve_cert_replacement: bool,
        #[arg(long, default_value_t = true)]
        enable_wifi_renewal: bool,
    },
    /// Run a renewal check/pass across tracked devices
    Renew {
        #[arg(long)]
        ipa: Option<PathBuf>,
    },
    /// Query latest unsigned IPA release from configured GitHub repository
    CheckRelease {
        #[arg(long)]
        repo: Option<String>,
    },
    /// Provision and verify private Anisette v3 headers for this machine
    CheckAnisette,
}

#[derive(Subcommand)]
enum ConfigAction {
    Get,
    SetAnisette { url: String },
    SetRepo { repo: String },
}

#[derive(Subcommand)]
enum DeviceAction {
    Scan,
    List,
    CheckDue,
}

#[derive(Subcommand)]
enum AccountAction {
    Status,
    Verify2fa { code: String },
    Logout,
}

#[tokio::main]
async fn main() {
    if let Err(err) = run().await {
        eprintln!("Error: {err}");
        std::process::exit(1);
    }
}

async fn run() -> ultrapod_installer_core::error::Result<()> {
    let cli = Cli::parse();
    let paths = match cli.home {
        Some(dir) => InstallerPaths::from_dir(dir),
        None => InstallerPaths::resolve(),
    };

    match cli.command {
        Commands::Status => {
            let cfg = InstallerConfig::load(&paths)?;
            let account = AccountStore::new(paths.clone(), KeyringVault).load_meta()?;
            let phones = PhonesStore::new(paths.clone()).load()?;
            let now = Utc::now();

            println!("Home: {}", paths.home.display());
            println!("Anisette v3: {}", cfg.anisette_url);
            println!(
                "GitHub Releases Repo: {}",
                cfg.github_repo.as_deref().unwrap_or("(not configured)")
            );
            println!(
                "Apple ID: {} (signed_in={}, free_team={}, saved_password={})",
                account.apple_id_masked.as_deref().unwrap_or("(none)"),
                account.signed_in,
                account.team_is_free,
                account.password_saved
            );
            println!("Tracked Devices: {}", phones.devices.len());
            for d in &phones.devices {
                println!(
                    "  - {} [{}] bundle={} days_left={}",
                    d.name,
                    d.udid,
                    d.bundle_id,
                    d.days_left(now)
                );
            }
        }
        Commands::InspectIpa { path } => {
            let meta = inspect_ipa(&path)?;
            println!("{}", serde_json::to_string_pretty(&meta)?);
            if meta.has_musickit_usage {
                eprintln!("\nNotice: {FREE_APPLE_ID_LIMITS_NOTICE}");
            }
        }
        Commands::Config { action } => match action {
            ConfigAction::Get => {
                let cfg = InstallerConfig::load(&paths)?;
                println!("{}", serde_json::to_string_pretty(&cfg)?);
            }
            ConfigAction::SetAnisette { url } => {
                let normalized = validate_anisette_url(&url)?;
                let mut cfg = InstallerConfig::load(&paths)?;
                cfg.anisette_url = normalized.clone();
                cfg.save(&paths)?;
                println!("Updated anisette_url = {normalized}");
            }
            ConfigAction::SetRepo { repo } => {
                let normalized = validate_github_repo(&repo)?;
                let mut cfg = InstallerConfig::load(&paths)?;
                cfg.github_repo = Some(normalized.clone());
                cfg.save(&paths)?;
                println!("Updated github_repo = {normalized}");
            }
        },
        Commands::Devices { action } => {
            let store = PhonesStore::new(paths.clone());
            let cfg = InstallerConfig::load(&paths)?;
            let now = Utc::now();
            match action {
                DeviceAction::Scan => {
                    let devices = discover_devices().await?;
                    println!("{}", serde_json::to_string_pretty(&devices)?);
                }
                DeviceAction::List => {
                    let state = store.load()?;
                    println!("{}", serde_json::to_string_pretty(&state.devices)?);
                }
                DeviceAction::CheckDue => {
                    let due = store.due_devices(now, cfg.renew_threshold_days)?;
                    println!("{}", serde_json::to_string_pretty(&due)?);
                }
            }
        }
        Commands::Account { action } => {
            let store = AccountStore::new(paths.clone(), KeyringVault);
            match action {
                AccountAction::Status => {
                    let meta = store.load_meta()?;
                    println!("{}", serde_json::to_string_pretty(&meta)?);
                }
                AccountAction::Verify2fa { code } => {
                    let orchestrator = SetupOrchestrator::new(paths);
                    let meta = orchestrator.complete_two_factor(&code).await?;
                    println!("{}", serde_json::to_string_pretty(&meta)?);
                }
                AccountAction::Logout => {
                    let meta = store.clear()?;
                    println!("Cleared saved credentials (revision={})", meta.revision);
                }
            }
        }
        Commands::Install {
            udid,
            ipa,
            approve_cert_replacement,
            enable_wifi_renewal,
        } => {
            let orchestrator = SetupOrchestrator::new(paths);
            let sink = Arc::new(|ev: ProgressEvent| {
                eprintln!("[{:?} {}%] {}", ev.stage, ev.percent, ev.message);
            });
            let record = orchestrator
                .install_to_device(
                    &InstallOptions {
                        udid,
                        ipa_path: ipa,
                        approve_certificate_replacement: approve_cert_replacement,
                        enable_wifi_renewal,
                    },
                    false,
                    &(sink as _),
                )
                .await?;
            println!("{}", serde_json::to_string_pretty(&record)?);
        }
        Commands::Renew { ipa } => {
            let orchestrator = SetupOrchestrator::new(paths);
            let sink = Arc::new(|ev: ProgressEvent| {
                eprintln!("[{:?} {}%] {}", ev.stage, ev.percent, ev.message);
            });
            let results = orchestrator
                .run_keeper_pass(ipa.as_deref(), &(sink as _))
                .await?;
            println!("{}", serde_json::to_string_pretty(&results)?);
        }
        Commands::CheckRelease { repo } => {
            let cfg = InstallerConfig::load(&paths)?;
            let target_repo = repo.or(cfg.github_repo).ok_or_else(|| {
                ultrapod_installer_core::error::InstallerError::InvalidConfig(
                    "No GitHub repository configured. Pass --repo owner/repo or run `config set-repo`.".into(),
                )
            })?;
            let client = reqwest::Client::new();
            let release = fetch_latest_github_release(&client, &target_repo).await?;
            println!("{}", serde_json::to_string_pretty(&release)?);
        }
        Commands::CheckAnisette => {
            let cfg = InstallerConfig::load(&paths)?;
            let client = build_apple_http_client()?;
            let data = fetch_anisette(&client, &cfg.anisette_url, &paths).await?;
            println!(
                "Anisette v3 OK: device_id={} rinfo={} otp_len={} mid_len={}",
                data.device_id,
                data.routing_info,
                data.one_time_password.len(),
                data.machine_id.len()
            );
        }
    }

    Ok(())
}
