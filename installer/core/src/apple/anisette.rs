use crate::config::validate_anisette_url;
use crate::error::{InstallerError, Result};
use chrono::Utc;
use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
use serde::{Deserialize, Serialize};

pub const DEFAULT_CLIENT_INFO: &str =
    "<MacBookPro18,3> <macOS;14.5;23F79> <com.apple.AuthKit/1 (com.apple.dt.Xcode/3594.4.19)>";

/// Anisette v3 header bundle returned by a remote or self-hosted Anisette v3 server.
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
    #[serde(rename = "X-MMe-Client-Info", alias = "X-Mme-Client-Info", default = "default_client_info")]
    pub client_info: String,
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

    pub fn to_cpd_plist_dict(&self) -> plist::Dictionary {
        let mut cpd = plist::Dictionary::new();
        cpd.insert("bootstrap".into(), plist::Value::Boolean(true));
        cpd.insert("icscrec".into(), plist::Value::Boolean(true));
        cpd.insert("pbe".into(), plist::Value::Boolean(false));
        cpd.insert("prkgen".into(), plist::Value::Boolean(true));
        cpd.insert("svct".into(), plist::Value::String("iCloud".into()));
        cpd.insert(
            "X-Apple-I-MD".into(),
            plist::Value::String(self.one_time_password.clone()),
        );
        cpd.insert(
            "X-Apple-I-MD-M".into(),
            plist::Value::String(self.machine_id.clone()),
        );
        cpd.insert(
            "X-Apple-I-MD-RINFO".into(),
            plist::Value::String(self.routing_info.clone()),
        );
        cpd.insert(
            "X-Apple-I-MD-LU".into(),
            plist::Value::String(self.local_user_id.clone()),
        );
        cpd.insert(
            "X-Apple-I-SRL-NO".into(),
            plist::Value::String(self.serial_number.clone()),
        );
        cpd.insert(
            "X-Mme-Device-Id".into(),
            plist::Value::String(self.device_id.clone()),
        );
        cpd.insert(
            "X-Apple-I-Client-Time".into(),
            plist::Value::String(self.client_time.clone()),
        );
        cpd.insert(
            "X-Apple-Locale".into(),
            plist::Value::String(self.locale.clone()),
        );
        cpd.insert(
            "X-Apple-I-TimeZone".into(),
            plist::Value::String(self.time_zone.clone()),
        );
        cpd
    }
}

pub async fn fetch_anisette(client: &reqwest::Client, server_url: &str) -> Result<AnisetteData> {
    let base = validate_anisette_url(server_url)?;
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
}
