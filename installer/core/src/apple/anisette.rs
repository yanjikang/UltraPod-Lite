use crate::config::{validate_anisette_url, InstallerPaths};
use crate::error::{InstallerError, Result};
use crate::util::{base64_decode, base64_encode, hex_encode, write_private_file};
use chrono::Utc;
use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::Cursor;
use tokio_tungstenite::tungstenite::Message;

pub const DEFAULT_CLIENT_INFO: &str =
    "<MacBookPro18,3> <macOS;14.5;23F79> <com.apple.AuthKit/1 (com.apple.dt.Xcode/3594.4.19)>";
pub const DEFAULT_USER_AGENT: &str = "akd/1.0 CFNetwork/978.0.7 Darwin/18.7.0";
const GSA_LOOKUP_URL: &str = "https://gsa.apple.com/grandslam/GsService2/lookup";

/// Per-machine persistent Anisette v3 identity (`anisette_v3.json`), ensuring this PC gets its own
/// unique `X-Mme-Device-Id`, `X-Apple-I-MD-LU`, and `adi_pb` instead of sharing a public v1 ID.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnisetteV3State {
    pub identifier_b64: String,
    pub adi_pb_b64: Option<String>,
}

impl AnisetteV3State {
    pub fn generate_new() -> Self {
        let mut hasher = Sha256::new();
        hasher.update(Utc::now().timestamp_nanos_opt().unwrap_or_default().to_le_bytes());
        hasher.update(std::process::id().to_le_bytes());
        let addr = (&hasher as *const Sha256) as usize;
        hasher.update(addr.to_le_bytes());
        if let Ok(host) = std::env::var("COMPUTERNAME").or_else(|_| std::env::var("HOSTNAME")) {
            hasher.update(host.as_bytes());
        }
        let digest = hasher.finalize();
        let mut id = [0u8; 16];
        id.copy_from_slice(&digest[..16]);
        // Set UUID v4 variant/version bits
        id[6] = (id[6] & 0x0f) | 0x40;
        id[8] = (id[8] & 0x3f) | 0x80;
        Self {
            identifier_b64: base64_encode(&id),
            adi_pb_b64: None,
        }
    }

    pub fn load_or_create(paths: &InstallerPaths) -> Result<Self> {
        let p = paths.anisette_state_path();
        if p.exists() {
            if let Ok(raw) = fs::read_to_string(&p) {
                if let Ok(state) = serde_json::from_str::<Self>(&raw) {
                    if base64_decode(&state.identifier_b64)
                        .map(|b| b.len() == 16)
                        .unwrap_or(false)
                    {
                        return Ok(state);
                    }
                }
            }
        }
        let state = Self::generate_new();
        state.save(paths)?;
        Ok(state)
    }

    pub fn save(&self, paths: &InstallerPaths) -> Result<()> {
        paths.ensure_dirs()?;
        let data = serde_json::to_vec_pretty(self)?;
        write_private_file(&paths.anisette_state_path(), &data)
    }

    pub fn identifier_bytes(&self) -> Result<[u8; 16]> {
        let raw = base64_decode(&self.identifier_b64)?;
        raw.try_into()
            .map_err(|_| InstallerError::Auth("invalid 16-byte Anisette identifier".into()))
    }

    /// Formats the 16-byte identifier as an uppercase canonical UUID string for `X-Mme-Device-Id`.
    pub fn device_uuid(&self) -> Result<String> {
        let b = self.identifier_bytes()?;
        let h = hex_encode(&b).to_ascii_uppercase();
        Ok(format!(
            "{}-{}-{}-{}-{}",
            &h[0..8],
            &h[8..12],
            &h[12..16],
            &h[16..20],
            &h[20..32]
        ))
    }

    /// `X-Apple-I-MD-LU` = lowercase SHA-256 hex of the 16-byte identifier.
    pub fn md_lu_hex(&self) -> Result<String> {
        let b = self.identifier_bytes()?;
        let digest = Sha256::digest(b);
        Ok(hex_encode(&digest))
    }
}

/// Anisette header bundle used for Apple Grandslam & Developer Portal requests.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnisetteData {
    #[serde(rename = "X-Apple-I-MD")]
    pub one_time_password: String,
    #[serde(rename = "X-Apple-I-MD-M")]
    pub machine_id: String,
    #[serde(rename = "X-Apple-I-MD-RINFO", default = "default_routing_info")]
    pub routing_info: String,
    #[serde(rename = "X-Apple-I-MD-LU", default)]
    pub local_user_id: String,
    #[serde(rename = "X-Apple-I-SRL-NO", default = "default_serial")]
    pub serial_number: String,
    #[serde(rename = "X-MMe-Device-Id", alias = "X-Mme-Device-Id", default)]
    pub device_id: String,
    #[serde(rename = "X-Apple-I-Client-Time", default = "default_client_time")]
    pub client_time: String,
    #[serde(rename = "X-Apple-Locale", default = "default_locale")]
    pub locale: String,
    #[serde(rename = "X-Apple-I-TimeZone", default = "default_timezone")]
    pub time_zone: String,
    #[serde(
        rename = "X-MMe-Client-Info",
        alias = "X-Mme-Client-Info",
        default = "default_client_info"
    )]
    pub client_info: String,
    #[serde(skip, default = "default_user_agent")]
    pub user_agent: String,
}

fn default_routing_info() -> String {
    "17106176".to_string()
}

fn default_serial() -> String {
    "0".to_string()
}

fn default_client_time() -> String {
    Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string()
}

fn default_locale() -> String {
    "en_US".to_string()
}

fn default_timezone() -> String {
    "UTC".to_string()
}

fn default_client_info() -> String {
    DEFAULT_CLIENT_INFO.to_string()
}

fn default_user_agent() -> String {
    DEFAULT_USER_AGENT.to_string()
}

impl AnisetteData {
    pub fn to_header_map(&self) -> Result<HeaderMap> {
        let mut headers = HeaderMap::new();
        let pairs = [
            ("X-Apple-I-MD", self.one_time_password.as_str()),
            ("X-Apple-I-MD-M", self.machine_id.as_str()),
            ("X-Apple-I-MD-RINFO", self.routing_info.as_str()),
            ("X-Apple-I-MD-LU", self.local_user_id.as_str()),
            ("X-Apple-I-SRL-NO", self.serial_number.as_str()),
            ("X-Mme-Device-Id", self.device_id.as_str()),
            ("X-Apple-I-Client-Time", self.client_time.as_str()),
            ("X-Apple-Locale", self.locale.as_str()),
            ("X-Apple-I-TimeZone", self.time_zone.as_str()),
            ("X-MMe-Client-Info", self.client_info.as_str()),
        ];

        for (k, v) in pairs {
            if v.is_empty() {
                continue;
            }
            let name = HeaderName::from_bytes(k.as_bytes())
                .map_err(|e| InstallerError::Auth(format!("invalid header name {k}: {e}")))?;
            let val = HeaderValue::from_str(v)
                .map_err(|e| InstallerError::Auth(format!("invalid header value for {k}: {e}")))?;
            headers.insert(name, val);
        }
        Ok(headers)
    }

    /// Minimal Anisette headers required on 2FA and Developer Portal HTTP requests.
    pub fn to_auth_header_map(&self) -> Result<HeaderMap> {
        let mut headers = HeaderMap::new();
        let pairs = [
            ("X-Mme-Device-Id", self.device_id.as_str()),
            ("X-Apple-I-MD", self.one_time_password.as_str()),
            ("X-Apple-I-MD-M", self.machine_id.as_str()),
        ];
        for (k, v) in pairs {
            if v.is_empty() {
                continue;
            }
            let name = HeaderName::from_bytes(k.as_bytes())
                .map_err(|e| InstallerError::Auth(format!("invalid header name {k}: {e}")))?;
            let val = HeaderValue::from_str(v)
                .map_err(|e| InstallerError::Auth(format!("invalid header value for {k}: {e}")))?;
            headers.insert(name, val);
        }
        Ok(headers)
    }

    pub fn to_cpd_plist_dict(&self) -> plist::Dictionary {
        let mut cpd = plist::Dictionary::new();
        cpd.insert("bootstrap".into(), plist::Value::String("true".into()));
        cpd.insert("icscrec".into(), plist::Value::String("true".into()));
        cpd.insert(
            "loc".into(),
            plist::Value::String(if self.locale.is_empty() {
                "en_US".into()
            } else {
                self.locale.clone()
            }),
        );
        cpd.insert("pbe".into(), plist::Value::String("false".into()));
        cpd.insert("prkgen".into(), plist::Value::String("true".into()));
        cpd.insert("svct".into(), plist::Value::String("iCloud".into()));
        cpd.insert(
            "X-Mme-Device-Id".into(),
            plist::Value::String(self.device_id.clone()),
        );
        cpd.insert(
            "X-Apple-I-MD".into(),
            plist::Value::String(self.one_time_password.clone()),
        );
        cpd.insert(
            "X-Apple-I-MD-M".into(),
            plist::Value::String(self.machine_id.clone()),
        );
        cpd
    }
}

#[derive(Debug, Clone, Deserialize)]
struct V3ClientInfo {
    client_info: String,
    user_agent: String,
}

#[derive(Debug, Serialize)]
struct V3GetHeadersReq<'a> {
    identifier: &'a str,
    adi_pb: &'a str,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "result")]
enum V3GetHeadersResp {
    GetHeadersError {
        message: String,
    },
    Headers {
        #[serde(rename = "X-Apple-I-MD-M")]
        machine_id: String,
        #[serde(rename = "X-Apple-I-MD")]
        one_time_password: String,
        #[serde(rename = "X-Apple-I-MD-RINFO")]
        routing_info: String,
    },
}

#[derive(Debug, Deserialize)]
#[serde(tag = "result")]
enum V3ProvisionMsg {
    GiveIdentifier,
    GiveStartProvisioningData,
    GiveEndProvisioningData { cpim: String },
    ProvisioningSuccess { adi_pb: String },
    #[serde(other)]
    Unknown,
}

fn build_provision_apple_headers(
    info: &V3ClientInfo,
    state: &AnisetteV3State,
) -> Result<HeaderMap> {
    let mut headers = HeaderMap::new();
    let pairs = [
        ("X-Mme-Client-Info", info.client_info.clone()),
        ("User-Agent", info.user_agent.clone()),
        ("Content-Type", "text/x-xml-plist".to_string()),
        ("X-Apple-I-MD-LU", state.md_lu_hex()?),
        ("X-Mme-Device-Id", state.device_uuid()?),
        ("X-Apple-I-Client-Time", default_client_time()),
        ("X-Apple-I-TimeZone", "UTC".to_string()),
        ("X-Apple-Locale", "en_US".to_string()),
    ];
    for (k, v) in pairs {
        headers.insert(
            HeaderName::from_bytes(k.as_bytes())
                .map_err(|e| InstallerError::Auth(format!("invalid header {k}: {e}")))?,
            HeaderValue::from_str(&v)
                .map_err(|e| InstallerError::Auth(format!("invalid header value {k}: {e}")))?,
        );
    }
    Ok(headers)
}

fn build_provision_plist_body(request: plist::Dictionary) -> Result<Vec<u8>> {
    let mut root = plist::Dictionary::new();
    root.insert("Header".into(), plist::Value::Dictionary(plist::Dictionary::new()));
    root.insert("Request".into(), plist::Value::Dictionary(request));
    let mut out = Vec::new();
    plist::Value::Dictionary(root).to_writer_xml(&mut out)?;
    Ok(out)
}

async fn provision_v3_state(
    client: &reqwest::Client,
    base_url: &str,
    info: &V3ClientInfo,
    state: &mut AnisetteV3State,
) -> Result<()> {
    // Step 1: Fetch Apple midStartProvisioning / midFinishProvisioning URLs from GSA url bag
    let lookup_headers = build_provision_apple_headers(info, state)?;
    let lookup_bytes = client
        .get(GSA_LOOKUP_URL)
        .headers(lookup_headers)
        .send()
        .await?
        .error_for_status()?
        .bytes()
        .await?;

    let lookup_root = plist::Value::from_reader(Cursor::new(&lookup_bytes))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::Auth("GSA lookup response is not a dictionary".into()))?;
    let urls = lookup_root
        .get("urls")
        .and_then(|v| v.as_dictionary())
        .ok_or_else(|| InstallerError::Auth("GSA lookup response missing `urls`".into()))?;

    let start_url = urls
        .get("midStartProvisioning")
        .and_then(|v| v.as_string())
        .ok_or_else(|| InstallerError::Auth("GSA lookup missing `midStartProvisioning`".into()))?
        .to_string();
    let finish_url = urls
        .get("midFinishProvisioning")
        .and_then(|v| v.as_string())
        .ok_or_else(|| InstallerError::Auth("GSA lookup missing `midFinishProvisioning`".into()))?
        .to_string();

    // Step 2: Run Anisette v3 WebSocket provisioning session
    let ws_url = if let Some(rest) = base_url.strip_prefix("https://") {
        format!("wss://{rest}/v3/provisioning_session")
    } else if let Some(rest) = base_url.strip_prefix("http://") {
        format!("ws://{rest}/v3/provisioning_session")
    } else {
        return Err(InstallerError::InvalidConfig(
            "Invalid Anisette v3 URL scheme".into(),
        ));
    };

    let client_cloned = client.clone();
    let info_cloned = info.clone();
    let state_cloned = state.clone();
    let handle = tokio::runtime::Handle::current();

    let adi_pb_b64 = tokio::task::spawn_blocking(move || -> Result<String> {
        let (mut ws, _) = tokio_tungstenite::tungstenite::connect(&ws_url)
            .map_err(|e| InstallerError::Auth(format!("Anisette v3 WebSocket connect failed: {e}")))?;

        loop {
            let msg = ws
                .read()
                .map_err(|e| InstallerError::Auth(format!("Anisette v3 WebSocket read failed: {e}")))?;
            match msg {
                Message::Text(txt) => {
                    let parsed: V3ProvisionMsg = serde_json::from_str(txt.as_str()).map_err(|e| {
                        InstallerError::Auth(format!("Anisette v3 server error or bad JSON ({txt}): {e}"))
                    })?;
                    match parsed {
                        V3ProvisionMsg::GiveIdentifier => {
                            let payload = serde_json::json!({
                                "identifier": state_cloned.identifier_b64
                            })
                            .to_string();
                            ws.send(Message::Text(payload.into())).map_err(|e| {
                                InstallerError::Auth(format!("Anisette v3 send identifier failed: {e}"))
                            })?;
                        }
                        V3ProvisionMsg::GiveStartProvisioningData => {
                            let body = build_provision_plist_body(plist::Dictionary::new())?;
                            let headers = build_provision_apple_headers(&info_cloned, &state_cloned)?;
                            let spim = handle.block_on(async {
                                let bytes = client_cloned
                                    .post(&start_url)
                                    .headers(headers)
                                    .body(body)
                                    .send()
                                    .await?
                                    .error_for_status()?
                                    .bytes()
                                    .await?;
                                let root = plist::Value::from_reader(Cursor::new(&bytes))?
                                    .into_dictionary()
                                    .ok_or_else(|| {
                                        InstallerError::Auth("midStartProvisioning root invalid".into())
                                    })?;
                                let spim = root
                                    .get("Response")
                                    .and_then(|v| v.as_dictionary())
                                    .and_then(|d| d.get("spim"))
                                    .and_then(|v| v.as_string())
                                    .ok_or_else(|| {
                                        InstallerError::Auth("midStartProvisioning missing `spim`".into())
                                    })?;
                                Ok::<String, InstallerError>(spim.to_string())
                            })?;
                            let payload = serde_json::json!({ "spim": spim }).to_string();
                            ws.send(Message::Text(payload.into())).map_err(|e| {
                                InstallerError::Auth(format!("Anisette v3 send spim failed: {e}"))
                            })?;
                        }
                        V3ProvisionMsg::GiveEndProvisioningData { cpim } => {
                            let mut req = plist::Dictionary::new();
                            req.insert("cpim".into(), plist::Value::String(cpim));
                            let body = build_provision_plist_body(req)?;
                            let headers = build_provision_apple_headers(&info_cloned, &state_cloned)?;
                            let (ptm, tk) = handle.block_on(async {
                                let bytes = client_cloned
                                    .post(&finish_url)
                                    .headers(headers)
                                    .body(body)
                                    .send()
                                    .await?
                                    .error_for_status()?
                                    .bytes()
                                    .await?;
                                let root = plist::Value::from_reader(Cursor::new(&bytes))?
                                    .into_dictionary()
                                    .ok_or_else(|| {
                                        InstallerError::Auth("midFinishProvisioning root invalid".into())
                                    })?;
                                let resp = root
                                    .get("Response")
                                    .and_then(|v| v.as_dictionary())
                                    .ok_or_else(|| {
                                        InstallerError::Auth("midFinishProvisioning missing Response".into())
                                    })?;
                                let ptm = resp
                                    .get("ptm")
                                    .and_then(|v| v.as_string())
                                    .ok_or_else(|| {
                                        InstallerError::Auth("midFinishProvisioning missing `ptm`".into())
                                    })?;
                                let tk = resp
                                    .get("tk")
                                    .and_then(|v| v.as_string())
                                    .ok_or_else(|| {
                                        InstallerError::Auth("midFinishProvisioning missing `tk`".into())
                                    })?;
                                Ok::<(String, String), InstallerError>((ptm.to_string(), tk.to_string()))
                            })?;
                            let payload = serde_json::json!({ "ptm": ptm, "tk": tk }).to_string();
                            ws.send(Message::Text(payload.into())).map_err(|e| {
                                InstallerError::Auth(format!("Anisette v3 send ptm/tk failed: {e}"))
                            })?;
                        }
                        V3ProvisionMsg::ProvisioningSuccess { adi_pb } => {
                            let _ = ws.close(None);
                            return Ok(adi_pb);
                        }
                        V3ProvisionMsg::Unknown => {
                            return Err(InstallerError::Auth(format!(
                                "Unexpected Anisette v3 message: {txt}"
                            )));
                        }
                    }
                }
                Message::Close(_) => {
                    return Err(InstallerError::Auth(
                        "Anisette v3 provisioning WebSocket closed before ProvisioningSuccess".into(),
                    ));
                }
                Message::Ping(p) => {
                    let _ = ws.send(Message::Pong(p));
                }
                _ => {}
            }
        }
    })
    .await
    .map_err(|e| InstallerError::Auth(format!("Anisette v3 task join error: {e}")))??;

    state.adi_pb_b64 = Some(adi_pb_b64);
    Ok(())
}

async fn request_v3_headers(
    client: &reqwest::Client,
    base_url: &str,
    info: &V3ClientInfo,
    state: &AnisetteV3State,
) -> std::result::Result<AnisetteData, (bool, InstallerError)> {
    let Some(ref adi_pb_b64) = state.adi_pb_b64 else {
        return Err((true, InstallerError::Auth("Anisette v3 not provisioned".into())));
    };
    let req_body = V3GetHeadersReq {
        identifier: &state.identifier_b64,
        adi_pb: adi_pb_b64,
    };
    let resp = client
        .post(format!("{base_url}/v3/get_headers"))
        .header(reqwest::header::USER_AGENT, "UltraPod-Installer/0.1")
        .json(&req_body)
        .send()
        .await
        .map_err(|e| (false, InstallerError::Http(e)))?
        .error_for_status()
        .map_err(|e| (false, InstallerError::Http(e)))?
        .json::<V3GetHeadersResp>()
        .await
        .map_err(|e| (false, InstallerError::Http(e)))?;

    match resp {
        V3GetHeadersResp::GetHeadersError { message } => {
            let needs_reprovision = message.contains("-45061") || message.to_ascii_lowercase().contains("provision");
            Err((
                needs_reprovision,
                InstallerError::Auth(format!("Anisette v3 get_headers error: {message}")),
            ))
        }
        V3GetHeadersResp::Headers {
            machine_id,
            one_time_password,
            routing_info,
        } => {
            let local_user_id = state.md_lu_hex().map_err(|e| (false, e))?;
            let device_id = state.device_uuid().map_err(|e| (false, e))?;
            Ok(AnisetteData {
                one_time_password,
                machine_id,
                routing_info,
                local_user_id,
                serial_number: default_serial(),
                device_id,
                client_time: default_client_time(),
                locale: default_locale(),
                time_zone: default_timezone(),
                client_info: info.client_info.clone(),
                user_agent: info.user_agent.clone(),
            })
        }
    }
}

/// Fetches Anisette headers using the true per-machine **Anisette v3** protocol (persisting a
/// private `adi_pb` + unique `X-Mme-Device-Id` under `paths.anisette_state_path()`).
/// Falls back to legacy `GET /` only if a custom server does not expose `/v3/client_info` (404).
pub async fn fetch_anisette(
    client: &reqwest::Client,
    server_url: &str,
    paths: &InstallerPaths,
) -> Result<AnisetteData> {
    let base = validate_anisette_url(server_url)?;
    let info_resp = client
        .get(format!("{base}/v3/client_info"))
        .header(reqwest::header::USER_AGENT, "UltraPod-Installer/0.1")
        .send()
        .await?;

    if info_resp.status().is_success() {
        let info: V3ClientInfo = info_resp.json().await?;
        let mut state = AnisetteV3State::load_or_create(paths)?;
        if state.adi_pb_b64.is_none() {
            provision_v3_state(client, &base, &info, &mut state).await?;
            state.save(paths)?;
        }

        match request_v3_headers(client, &base, &info, &state).await {
            Ok(data) => return Ok(data),
            Err((true, _)) => {
                // Re-provision once if server reports -45061 / unprovisioned adi_pb
                provision_v3_state(client, &base, &info, &mut state).await?;
                state.save(paths)?;
                return request_v3_headers(client, &base, &info, &state)
                    .await
                    .map_err(|(_, e)| e);
            }
            Err((false, err)) => return Err(err),
        }
    }

    // Fallback for custom legacy v1 mock servers only
    let resp = client
        .get(&base)
        .header(reqwest::header::USER_AGENT, "UltraPod-Installer/0.1")
        .send()
        .await?
        .error_for_status()?;
    let mut data: AnisetteData = resp.json().await?;
    if data.one_time_password.is_empty() || data.machine_id.is_empty() {
        return Err(InstallerError::Auth(
            "Anisette server returned empty X-Apple-I-MD or X-Apple-I-MD-M".into(),
        ));
    }
    if data.client_time.is_empty() {
        data.client_time = default_client_time();
    }
    if data.client_info.is_empty() {
        data.client_info = default_client_info();
    }
    if data.user_agent.is_empty() {
        data.user_agent = default_user_agent();
    }
    Ok(data)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_anisette_v3_json_and_builds_headers() {
        let raw = r#"{
            "X-Apple-I-MD": "OTP_VALUE",
            "X-Apple-I-MD-M": "MACHINE_ID_VALUE",
            "X-Apple-I-MD-RINFO": "17106176",
            "X-Apple-I-MD-LU": "USER_HASH",
            "X-Apple-I-SRL-NO": "0",
            "X-MMe-Device-Id": "DEV-UUID-1234",
            "X-Apple-I-Client-Time": "2026-12-22T06:00:00Z",
            "X-Apple-Locale": "en_US",
            "X-Apple-I-TimeZone": "UTC"
        }"#;
        let data: AnisetteData = serde_json::from_str(raw).unwrap();
        let headers = data.to_header_map().unwrap();
        assert_eq!(headers.get("X-Apple-I-MD").unwrap(), "OTP_VALUE");
        assert_eq!(headers.get("X-Apple-I-MD-M").unwrap(), "MACHINE_ID_VALUE");
        assert_eq!(headers.get("X-Mme-Device-Id").unwrap(), "DEV-UUID-1234");
        let cpd = data.to_cpd_plist_dict();
        assert_eq!(
            cpd.get("X-Apple-I-MD").and_then(|v| v.as_string()),
            Some("OTP_VALUE")
        );
    }

    #[test]
    fn anisette_v3_state_persists_unique_uuid_and_md_lu() {
        let dir = std::env::temp_dir().join(format!("ultrapod_ani_state_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let paths = InstallerPaths::from_dir(&dir);

        let st1 = AnisetteV3State::load_or_create(&paths).unwrap();
        let uuid1 = st1.device_uuid().unwrap();
        assert_eq!(uuid1.len(), 36);
        assert_eq!(st1.md_lu_hex().unwrap().len(), 64);

        let st2 = AnisetteV3State::load_or_create(&paths).unwrap();
        assert_eq!(st1, st2);

        let _ = fs::remove_dir_all(&dir);
    }
}
