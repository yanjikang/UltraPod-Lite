use crate::error::{InstallerError, Result};
use crate::progress::{ProgressEvent, ProgressSink, ProgressStage};
use idevice::afc::opcode::AfcFopenMode;
use idevice::afc::AfcClient;
use idevice::installation_proxy::InstallationProxyClient;
use idevice::lockdown::LockdownClient;
use idevice::provider::{IdeviceProvider, UsbmuxdProvider};
use idevice::usbmuxd::{Connection, UsbmuxdAddr, UsbmuxdConnection};
use idevice::IdeviceService;
use serde::{Deserialize, Serialize};
use std::path::Path;
use std::sync::Arc;

const CLIENT_LABEL: &str = "ultrapod-installer";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ConnectedDevice {
    pub udid: String,
    pub device_id: u32,
    pub connection_type: String,
    pub wifi_address: Option<String>,
    pub name: String,
    pub model: Option<String>,
    pub ios_version: Option<String>,
    pub paired: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct InstalledAppInfo {
    pub bundle_id: String,
    pub display_name: Option<String>,
    pub short_version: Option<String>,
}

fn format_usbmuxd_error(err: idevice::IdeviceError) -> InstallerError {
    InstallerError::Device(format!(
        "Cannot connect to Apple Mobile Device Service (usbmuxd): {err}. On Windows, please install iTunes or Apple Devices from Microsoft Store and reconnect your iPhone."
    ))
}

/// Discovers USB and Wi-Fi iOS devices currently visible to local `usbmuxd`.
pub async fn discover_devices() -> Result<Vec<ConnectedDevice>> {
    let addr = UsbmuxdAddr::from_env_var().unwrap_or_default();
    let mut mux = addr.connect(0).await.map_err(format_usbmuxd_error)?;
    let raw_devices = mux
        .get_devices()
        .await
        .map_err(|e| InstallerError::Device(format!("usbmuxd ListDevices failed: {e}")))?;

    let mut out = Vec::with_capacity(raw_devices.len());
    for dev in raw_devices {
        let (connection_type, wifi_address) = match &dev.connection_type {
            Connection::Usb => ("usb".to_string(), None),
            Connection::Network(ip) => ("network".to_string(), Some(ip.to_string())),
            Connection::Unknown(other) => (other.clone(), None),
        };

        let provider = UsbmuxdProvider {
            addr: addr.clone(),
            tag: 0,
            udid: dev.udid.clone(),
            device_id: dev.device_id,
            label: CLIENT_LABEL.to_string(),
        };

        let mut name = format!("iPhone ({})", &dev.udid[..dev.udid.len().min(8)]);
        let mut model = None;
        let mut ios_version = None;
        let mut paired = false;

        if let Ok(mut lockdown) = LockdownClient::connect(&provider).await {
            if let Ok(v) = lockdown.get_value(Some("DeviceName"), None).await {
                if let Some(s) = v.as_string() {
                    name = s.to_string();
                }
            }
            if let Ok(v) = lockdown.get_value(Some("ProductType"), None).await {
                model = v.as_string().map(ToString::to_string);
            }
            if let Ok(v) = lockdown.get_value(Some("ProductVersion"), None).await {
                ios_version = v.as_string().map(ToString::to_string);
            }
            if let Ok(mut pair_mux) = addr.connect(0).await {
                paired = pair_mux.get_pair_record(&dev.udid).await.is_ok();
            }
        }

        out.push(ConnectedDevice {
            udid: dev.udid,
            device_id: dev.device_id,
            connection_type,
            wifi_address,
            name,
            model,
            ios_version,
            paired,
        });
    }

    Ok(out)
}

pub async fn resolve_provider(udid: &str) -> Result<UsbmuxdProvider> {
    let addr = UsbmuxdAddr::from_env_var().unwrap_or_default();
    let mut mux = UsbmuxdConnection::default()
        .await
        .map_err(format_usbmuxd_error)?;
    let dev = mux
        .get_device(udid)
        .await
        .map_err(|e| InstallerError::Device(format!("device {udid} not connected: {e}")))?;
    Ok(UsbmuxdProvider {
        addr,
        tag: 0,
        udid: dev.udid,
        device_id: dev.device_id,
        label: CLIENT_LABEL.to_string(),
    })
}

/// Queries whether `bundle_id` is currently installed on `udid`.
pub async fn lookup_installed_app(udid: &str, bundle_id: &str) -> Result<Option<InstalledAppInfo>> {
    let provider = resolve_provider(udid).await?;
    let mut inst = InstallationProxyClient::connect(&provider)
        .await
        .map_err(|e| InstallerError::Device(format!("installation_proxy connect failed: {e}")))?;
    let apps = inst
        .get_apps(Some("User"), Some(vec![bundle_id.to_string()]))
        .await
        .map_err(|e| InstallerError::Device(format!("installation_proxy lookup failed: {e}")))?;

    let Some(val) = apps.get(bundle_id) else {
        return Ok(None);
    };
    let dict = val.as_dictionary();
    Ok(Some(InstalledAppInfo {
        bundle_id: bundle_id.to_string(),
        display_name: dict
            .and_then(|d| d.get("CFBundleDisplayName").or_else(|| d.get("CFBundleName")))
            .and_then(|v| v.as_string())
            .map(ToString::to_string),
        short_version: dict
            .and_then(|d| d.get("CFBundleShortVersionString"))
            .and_then(|v| v.as_string())
            .map(ToString::to_string),
    }))
}

/// Uploads a signed `.ipa` over AFC to `PublicStaging/` and invokes `installation_proxy`.
pub async fn install_signed_ipa(
    udid: &str,
    signed_ipa: &Path,
    upgrade: bool,
    progress: &ProgressSink,
) -> Result<()> {
    let provider = resolve_provider(udid).await?;
    let ipa_bytes = tokio::fs::read(signed_ipa).await?;

    progress(ProgressEvent::new(
        ProgressStage::Installing,
        1,
        3,
        15,
        "Uploading signed IPA to iPhone...",
    ));

    let remote_dir = "PublicStaging";
    let remote_path = format!("{remote_dir}/UltraPod-Lite-signed.ipa");
    {
        let mut afc = AfcClient::connect(&provider)
            .await
            .map_err(|e| InstallerError::Device(format!("AFC connect failed: {e}")))?;
        let _ = afc.mk_dir(remote_dir).await;
        let mut remote_file = afc
            .open(&remote_path, AfcFopenMode::WrOnly)
            .await
            .map_err(|e| InstallerError::Device(format!("AFC open failed: {e}")))?;
        remote_file
            .write_entire(&ipa_bytes)
            .await
            .map_err(|e| InstallerError::Device(format!("AFC upload failed: {e}")))?;
        remote_file
            .close()
            .await
            .map_err(|e| InstallerError::Device(format!("AFC close failed: {e}")))?;
    }

    progress(ProgressEvent::new(
        ProgressStage::Installing,
        2,
        3,
        55,
        if upgrade {
            "Renewing UltraPod-Lite on iPhone..."
        } else {
            "Installing UltraPod-Lite on iPhone..."
        },
    ));

    let mut inst = InstallationProxyClient::connect(&provider)
        .await
        .map_err(|e| InstallerError::Device(format!("installation_proxy connect failed: {e}")))?;

    let sink = Arc::clone(progress);
    let cb = move |(pct, _): (u64, ())| {
        let sink = Arc::clone(&sink);
        async move {
            let mapped = 55 + ((pct.min(100) * 40) / 100) as u8;
            sink(ProgressEvent::new(
                ProgressStage::Installing,
                2,
                3,
                mapped,
                format!("iOS installing ({pct}%)..."),
            ));
        }
    };

    if upgrade {
        inst.upgrade_with_callback(&remote_path, None, cb, ())
            .await
            .map_err(|e| InstallerError::Device(format!("iOS app renewal failed: {e}")))?;
    } else {
        inst.install_with_callback(&remote_path, None, cb, ())
            .await
            .map_err(|e| InstallerError::Device(format!("iOS app install failed: {e}")))?;
    }

    // Best-effort cleanup of staged IPA on device
    if let Ok(mut afc) = AfcClient::connect(&provider).await {
        let _ = afc.remove(&remote_path).await;
    }

    progress(ProgressEvent::new(
        ProgressStage::Completed,
        3,
        3,
        100,
        "UltraPod-Lite installed successfully",
    ));

    Ok(())
}

/// Enables Wi-Fi sync/debugging on a USB-connected iPhone so future 7-day renewals work over Wi-Fi.
pub async fn enable_wifi_sync(udid: &str) -> Result<()> {
    let provider = resolve_provider(udid).await?;
    let mut lockdown = LockdownClient::connect(&provider)
        .await
        .map_err(|e| InstallerError::Device(format!("lockdownd connect failed: {e}")))?;
    let pairing = provider
        .get_pairing_file()
        .await
        .map_err(|e| InstallerError::Device(format!("missing pairing record: {e}")))?;
    lockdown
        .start_session(&pairing)
        .await
        .map_err(|e| InstallerError::Device(format!("lockdownd start_session failed: {e}")))?;
    lockdown
        .set_value(
            "EnableWifiDebugging",
            plist::Value::Boolean(true),
            Some("com.apple.mobile.wireless_lockdown"),
        )
        .await
        .map_err(|e| InstallerError::Device(format!("failed to enable Wi-Fi sync: {e}")))?;
    Ok(())
}
