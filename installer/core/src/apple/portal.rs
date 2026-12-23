use crate::apple::anisette::AnisetteData;
use crate::apple::gsa::{build_grandslam_base_headers, AppleSession};
use crate::error::{InstallerError, Result};
use crate::util::hex_encode;
use chrono::{DateTime, Utc};
use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::io::Cursor;

const DEVELOPER_SERVICES_BASE: &str = "https://developerservices2.apple.com/services/QH65B2";
const XCODE_CLIENT_ID: &str = "XABBG36SBA";
const PROTOCOL_VERSION: &str = "QH65B2";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DeveloperTeam {
    pub team_id: String,
    pub name: String,
    pub is_free: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DevelopmentCertificate {
    pub certificate_id: String,
    pub serial_number: String,
    pub machine_name: String,
    pub cert_der: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppIdRecord {
    pub app_id_id: String,
    pub identifier: String,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GeneratedCsr {
    pub private_key_pkcs8_der: Vec<u8>,
    pub csr_pem: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedProvisioningProfile {
    pub raw_bytes: Vec<u8>,
    pub uuid: String,
    pub team_id: String,
    pub app_id_name: String,
    pub expiration_date: DateTime<Utc>,
    pub entitlements_xml: String,
}

/// Computes a deterministic team-scoped bundle identifier so personal free Apple IDs
/// never collide with globally registered bundle IDs.
pub fn team_scoped_bundle_id(base_bundle_id: &str, team_id: &str) -> String {
    let clean_team: String = team_id
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect();
    if base_bundle_id.ends_with(&format!(".{clean_team}")) {
        base_bundle_id.to_string()
    } else {
        format!("{base_bundle_id}.{clean_team}")
    }
}

/// Generates a fresh ECDSA P-256 private key (PKCS#8 DER) and PEM CSR via `rcgen`.
pub fn generate_development_csr(common_name: &str) -> Result<GeneratedCsr> {
    let key_pair = KeyPair::generate()
        .map_err(|e| InstallerError::Signing(format!("failed to generate signing keypair: {e}")))?;
    let mut params = CertificateParams::default();
    let mut dn = DistinguishedName::new();
    dn.push(DnType::CommonName, common_name);
    params.distinguished_name = dn;
    let csr = params
        .serialize_request(&key_pair)
        .map_err(|e| InstallerError::Signing(format!("failed to create CSR: {e}")))?;
    let csr_pem = csr
        .pem()
        .map_err(|e| InstallerError::Signing(format!("failed to encode CSR PEM: {e}")))?;
    Ok(GeneratedCsr {
        private_key_pkcs8_der: key_pair.serialize_der(),
        csr_pem,
    })
}

/// Extracts the embedded XML plist from a CMS/PKCS#7 `.mobileprovision` file.
pub fn parse_provisioning_profile(raw_bytes: &[u8]) -> Result<ParsedProvisioningProfile> {
    let start_marker = b"<?xml";
    let end_marker = b"</plist>";
    let start = raw_bytes
        .windows(start_marker.len())
        .position(|w| w == start_marker)
        .ok_or_else(|| {
            InstallerError::Signing("provisioning profile does not contain embedded XML plist".into())
        })?;
    let rel_end = raw_bytes[start..]
        .windows(end_marker.len())
        .position(|w| w == end_marker)
        .ok_or_else(|| {
            InstallerError::Signing("provisioning profile XML plist missing closing </plist>".into())
        })?;
    let xml_slice = &raw_bytes[start..start + rel_end + end_marker.len()];

    let dict = plist::Value::from_reader_xml(Cursor::new(xml_slice))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::Signing("provisioning profile root is not a dictionary".into()))?;

    let uuid = dict
        .get("UUID")
        .and_then(|v| v.as_string())
        .unwrap_or("")
        .to_string();
    let app_id_name = dict
        .get("AppIDName")
        .and_then(|v| v.as_string())
        .unwrap_or("UltraPod Lite")
        .to_string();
    let team_id = dict
        .get("TeamIdentifier")
        .and_then(|v| v.as_array())
        .and_then(|arr| arr.first())
        .and_then(|v| v.as_string())
        .unwrap_or("")
        .to_string();
    let expiration_date = dict
        .get("ExpirationDate")
        .and_then(|v| v.as_date())
        .map(|d| DateTime::<Utc>::from(std::time::SystemTime::from(d)))
        .ok_or_else(|| {
            InstallerError::Signing("provisioning profile missing ExpirationDate".into())
        })?;

    let entitlements = dict
        .get("Entitlements")
        .cloned()
        .ok_or_else(|| InstallerError::Signing("provisioning profile missing Entitlements".into()))?;
    let mut ent_buf = Vec::new();
    entitlements.to_writer_xml(&mut ent_buf)?;
    let entitlements_xml = String::from_utf8(ent_buf)
        .map_err(|e| InstallerError::Signing(format!("invalid UTF-8 in entitlements XML: {e}")))?;

    Ok(ParsedProvisioningProfile {
        raw_bytes: raw_bytes.to_vec(),
        uuid,
        team_id,
        app_id_name,
        expiration_date,
        entitlements_xml,
    })
}

pub struct DeveloperPortalClient<'a> {
    client: &'a reqwest::Client,
    session: &'a AppleSession,
    anisette: &'a AnisetteData,
}

impl<'a> DeveloperPortalClient<'a> {
    pub fn new(
        client: &'a reqwest::Client,
        session: &'a AppleSession,
        anisette: &'a AnisetteData,
    ) -> Self {
        Self {
            client,
            session,
            anisette,
        }
    }

    async fn post_action(
        &self,
        endpoint: &str,
        mut body: plist::Dictionary,
    ) -> Result<plist::Dictionary> {
        let mut req_id_hash = Sha256::new();
        req_id_hash.update(endpoint.as_bytes());
        req_id_hash.update(Utc::now().timestamp_nanos_opt().unwrap_or_default().to_le_bytes());
        let req_id = hex_encode(&req_id_hash.finalize())[..32].to_ascii_uppercase();

        body.insert("clientId".into(), plist::Value::String(XCODE_CLIENT_ID.into()));
        body.insert("protocolVersion".into(), plist::Value::String(PROTOCOL_VERSION.into()));
        body.insert("requestId".into(), plist::Value::String(req_id));
        body.insert(
            "userLocale".into(),
            plist::Value::Array(vec![plist::Value::String("en_US".into())]),
        );

        let mut xml = Vec::new();
        plist::Value::Dictionary(body).to_writer_xml(&mut xml)?;

        let mut headers = build_grandslam_base_headers(self.anisette)?;
        for (k, v) in self.anisette.to_auth_header_map()? {
            if let Some(name) = k {
                headers.insert(name, v);
            }
        }
        headers.insert(
            reqwest::header::HeaderName::from_static("x-apple-gs-token"),
            reqwest::header::HeaderValue::from_str(
                self.session
                    .xcode_token
                    .as_deref()
                    .unwrap_or(&self.session.idms_token),
            )
            .map_err(|e| InstallerError::Auth(e.to_string()))?,
        );
        headers.insert(
            reqwest::header::HeaderName::from_static("x-apple-i-identity-id"),
            reqwest::header::HeaderValue::from_str(&self.session.adsid)
                .map_err(|e| InstallerError::Auth(e.to_string()))?,
        );

        let url = format!("{DEVELOPER_SERVICES_BASE}/{endpoint}");
        let bytes = self
            .client
            .post(&url)
            .headers(headers)
            .body(xml)
            .send()
            .await?
            .error_for_status()?
            .bytes()
            .await?;

        let resp = plist::Value::from_reader(Cursor::new(&bytes))?
            .into_dictionary()
            .ok_or_else(|| InstallerError::Auth("Developer Portal response is not a dictionary".into()))?;

        let result_code = resp
            .get("resultCode")
            .and_then(|v| v.as_signed_integer())
            .unwrap_or(0);
        if result_code != 0 {
            let msg = resp
                .get("userString")
                .or_else(|| resp.get("resultString"))
                .and_then(|v| v.as_string())
                .unwrap_or("Apple Developer Portal rejected request");
            return Err(InstallerError::Auth(format!(
                "Developer Portal error ({result_code}): {msg}"
            )));
        }

        Ok(resp)
    }

    pub async fn list_teams(&self) -> Result<Vec<DeveloperTeam>> {
        let resp = self
            .post_action("listTeams.action", plist::Dictionary::new())
            .await?;
        let mut out = Vec::new();
        if let Some(arr) = resp.get("teams").and_then(|v| v.as_array()) {
            for item in arr {
                if let Some(d) = item.as_dictionary() {
                    let team_id = d
                        .get("teamId")
                        .and_then(|v| v.as_string())
                        .unwrap_or("")
                        .to_string();
                    let name = d
                        .get("name")
                        .and_then(|v| v.as_string())
                        .unwrap_or("Personal Team")
                        .to_string();
                    let memberships = d
                        .get("memberships")
                        .and_then(|v| v.as_array())
                        .cloned()
                        .unwrap_or_default();
                    let is_free = memberships.is_empty()
                        || memberships.iter().any(|m| {
                            m.as_dictionary()
                                .and_then(|md| md.get("name"))
                                .and_then(|n| n.as_string())
                                .map(|s| s.to_ascii_lowercase().contains("free"))
                                .unwrap_or(true)
                        });
                    if !team_id.is_empty() {
                        out.push(DeveloperTeam {
                            team_id,
                            name,
                            is_free,
                        });
                    }
                }
            }
        }
        Ok(out)
    }

    pub async fn list_development_certificates(
        &self,
        team_id: &str,
    ) -> Result<Vec<DevelopmentCertificate>> {
        let mut body = plist::Dictionary::new();
        body.insert("teamId".into(), plist::Value::String(team_id.into()));
        let resp = self
            .post_action("ios/listAllDevelopmentCerts.action", body)
            .await?;
        let mut certs = Vec::new();
        if let Some(arr) = resp.get("certificates").and_then(|v| v.as_array()) {
            for item in arr {
                if let Some(d) = item.as_dictionary() {
                    let cert_id = d
                        .get("certificateId")
                        .and_then(|v| v.as_string())
                        .unwrap_or("")
                        .to_string();
                    let serial = d
                        .get("serialNumber")
                        .and_then(|v| v.as_string())
                        .unwrap_or("")
                        .to_string();
                    let machine_name = d
                        .get("machineName")
                        .and_then(|v| v.as_string())
                        .unwrap_or("")
                        .to_string();
                    let cert_der = d
                        .get("certContent")
                        .and_then(|v| v.as_data())
                        .map(|b| b.to_vec())
                        .unwrap_or_default();
                    if !serial.is_empty() {
                        certs.push(DevelopmentCertificate {
                            certificate_id: cert_id,
                            serial_number: serial,
                            machine_name,
                            cert_der,
                        });
                    }
                }
            }
        }
        Ok(certs)
    }

    /// Revokes an existing development certificate **only** when the user explicitly approved replacement.
    pub async fn revoke_development_certificate(
        &self,
        team_id: &str,
        serial_number: &str,
        approved_replacement: bool,
    ) -> Result<()> {
        if !approved_replacement {
            return Err(InstallerError::CertificateReplacementRequired);
        }
        let mut body = plist::Dictionary::new();
        body.insert("teamId".into(), plist::Value::String(team_id.into()));
        body.insert(
            "serialNumber".into(),
            plist::Value::String(serial_number.into()),
        );
        self.post_action("ios/revokeDevelopmentCert.action", body)
            .await?;
        Ok(())
    }

    pub async fn submit_development_csr(
        &self,
        team_id: &str,
        csr_pem: &str,
        machine_name: &str,
    ) -> Result<String> {
        let mut machine_hash = Sha256::new();
        machine_hash.update(team_id.as_bytes());
        machine_hash.update(machine_name.as_bytes());
        machine_hash.update(Utc::now().timestamp_nanos_opt().unwrap_or_default().to_le_bytes());
        let h = hex_encode(&machine_hash.finalize()).to_ascii_uppercase();
        let machine_id = format!(
            "{}-{}-{}-{}-{}",
            &h[0..8],
            &h[8..12],
            &h[12..16],
            &h[16..20],
            &h[20..32]
        );

        let mut body = plist::Dictionary::new();
        body.insert("teamId".into(), plist::Value::String(team_id.into()));
        body.insert("csrContent".into(), plist::Value::String(csr_pem.into()));
        body.insert("machineName".into(), plist::Value::String(machine_name.into()));
        body.insert("machineId".into(), plist::Value::String(machine_id));
        let resp = self
            .post_action("ios/submitDevelopmentCSR.action", body)
            .await?;
        let cert_req_id = resp
            .get("certRequest")
            .and_then(|v| v.as_dictionary())
            .and_then(|d| d.get("certRequestId"))
            .and_then(|v| v.as_string())
            .unwrap_or("")
            .to_string();
        Ok(cert_req_id)
    }

    pub async fn register_device(&self, team_id: &str, udid: &str, name: &str) -> Result<()> {
        let mut list_body = plist::Dictionary::new();
        list_body.insert("teamId".into(), plist::Value::String(team_id.into()));
        if let Ok(list_resp) = self.post_action("ios/listDevices.action", list_body).await {
            if let Some(arr) = list_resp.get("devices").and_then(|v| v.as_array()) {
                let already = arr.iter().any(|item| {
                    item.as_dictionary()
                        .and_then(|d| d.get("deviceNumber"))
                        .and_then(|v| v.as_string())
                        == Some(udid)
                });
                if already {
                    return Ok(());
                }
            }
        }

        let mut body = plist::Dictionary::new();
        body.insert("teamId".into(), plist::Value::String(team_id.into()));
        body.insert("deviceNumber".into(), plist::Value::String(udid.into()));
        body.insert("name".into(), plist::Value::String(name.into()));
        match self.post_action("ios/addDevice.action", body).await {
            Ok(_) => Ok(()),
            Err(InstallerError::Auth(ref msg)) if msg.contains("(35)") => Ok(()),
            Err(err) => Err(err),
        }
    }

    pub async fn ensure_app_id(
        &self,
        team_id: &str,
        bundle_id: &str,
        name: &str,
    ) -> Result<AppIdRecord> {
        let safe_name: String = name
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() || c == ' ' { c } else { ' ' })
            .collect::<String>()
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ");
        let safe_name = if safe_name.is_empty() {
            "UltraPod Lite".to_string()
        } else {
            safe_name
        };

        let mut list_body = plist::Dictionary::new();
        list_body.insert("teamId".into(), plist::Value::String(team_id.into()));
        let list_resp = self.post_action("ios/listAppIds.action", list_body).await?;
        if let Some(arr) = list_resp.get("appIds").and_then(|v| v.as_array()) {
            for item in arr {
                if let Some(d) = item.as_dictionary() {
                    let ident = d.get("identifier").and_then(|v| v.as_string()).unwrap_or("");
                    if ident == bundle_id {
                        return Ok(AppIdRecord {
                            app_id_id: d
                                .get("appIdId")
                                .and_then(|v| v.as_string())
                                .unwrap_or("")
                                .to_string(),
                            identifier: ident.to_string(),
                            name: d
                                .get("name")
                                .and_then(|v| v.as_string())
                                .unwrap_or(&safe_name)
                                .to_string(),
                        });
                    }
                }
            }
        }

        let mut add_body = plist::Dictionary::new();
        add_body.insert("teamId".into(), plist::Value::String(team_id.into()));
        add_body.insert("identifier".into(), plist::Value::String(bundle_id.into()));
        add_body.insert("name".into(), plist::Value::String(safe_name.clone()));
        let add_resp = self.post_action("ios/addAppId.action", add_body).await?;
        let d = add_resp
            .get("appId")
            .and_then(|v| v.as_dictionary())
            .ok_or_else(|| InstallerError::Auth("addAppId response missing appId dictionary".into()))?;
        Ok(AppIdRecord {
            app_id_id: d
                .get("appIdId")
                .and_then(|v| v.as_string())
                .unwrap_or("")
                .to_string(),
            identifier: bundle_id.to_string(),
            name: safe_name,
        })
    }

    pub async fn download_provisioning_profile(
        &self,
        team_id: &str,
        app_id_id: &str,
    ) -> Result<ParsedProvisioningProfile> {
        let mut body = plist::Dictionary::new();
        body.insert("teamId".into(), plist::Value::String(team_id.into()));
        body.insert("appIdId".into(), plist::Value::String(app_id_id.into()));
        let resp = self
            .post_action("ios/downloadTeamProvisioningProfile.action", body)
            .await?;
        let raw = resp
            .get("provisioningProfile")
            .and_then(|v| v.as_dictionary())
            .and_then(|d| d.get("encodedProfile"))
            .and_then(|v| v.as_data())
            .ok_or_else(|| {
                InstallerError::Signing(
                    "downloadTeamProvisioningProfile response missing encodedProfile".into(),
                )
            })?;
        parse_provisioning_profile(raw)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_csr_and_team_scoped_bundle_id() {
        let csr = generate_development_csr("UltraPod Installer").unwrap();
        assert!(csr.csr_pem.contains("BEGIN CERTIFICATE REQUEST"));
        assert!(!csr.private_key_pkcs8_der.is_empty());

        assert_eq!(
            team_scoped_bundle_id("com.ultrapod.ultrapodLite", "AB12CD34EF"),
            "com.ultrapod.ultrapodLite.AB12CD34EF"
        );
        assert_eq!(
            team_scoped_bundle_id("com.ultrapod.ultrapodLite.AB12CD34EF", "AB12CD34EF"),
            "com.ultrapod.ultrapodLite.AB12CD34EF"
        );
    }

    #[test]
    fn parses_cms_wrapped_mobileprovision_plist() {
        let mut ents = plist::Dictionary::new();
        ents.insert(
            "application-identifier".into(),
            plist::Value::String("TEAM123456.com.ultrapod.ultrapodLite.TEAM123456".into()),
        );
        ents.insert("get-task-allow".into(), plist::Value::Boolean(true));

        let mut profile = plist::Dictionary::new();
        profile.insert("UUID".into(), plist::Value::String("1111-2222-3333".into()));
        profile.insert("AppIDName".into(), plist::Value::String("UltraPod Lite".into()));
        profile.insert(
            "TeamIdentifier".into(),
            plist::Value::Array(vec![plist::Value::String("TEAM123456".into())]),
        );
        profile.insert(
            "ExpirationDate".into(),
            plist::Value::Date(plist::Date::from(std::time::SystemTime::now())),
        );
        profile.insert("Entitlements".into(), plist::Value::Dictionary(ents));

        let mut xml = Vec::new();
        plist::Value::Dictionary(profile).to_writer_xml(&mut xml).unwrap();

        let mut cms_mock = b"\x30\x82\x01\x00MOCK_CMS_HEADER".to_vec();
        cms_mock.extend_from_slice(&xml);
        cms_mock.extend_from_slice(b"MOCK_CMS_TRAILER\x00");

        let parsed = parse_provisioning_profile(&cms_mock).unwrap();
        assert_eq!(parsed.uuid, "1111-2222-3333");
        assert_eq!(parsed.team_id, "TEAM123456");
        assert!(parsed.entitlements_xml.contains("get-task-allow"));
    }

    #[tokio::test]
    async fn revoking_certificate_requires_explicit_user_approval() {
        let client = reqwest::Client::new();
        let session = AppleSession {
            adsid: "adsid".into(),
            idms_token: "tok".into(),
            xcode_token: None,
            pet: None,
            created_at: Utc::now(),
            expires_at: Utc::now(),
        };
        let anisette = AnisetteData {
            one_time_password: "otp".into(),
            machine_id: "mid".into(),
            routing_info: "1".into(),
            local_user_id: "lu".into(),
            serial_number: "0".into(),
            device_id: "dev".into(),
            client_time: "2026-12-22T06:00:00Z".into(),
            locale: "en_US".into(),
            time_zone: "UTC".into(),
            client_info: "info".into(),
            user_agent: "akd/1.0".into(),
        };
        let portal = DeveloperPortalClient::new(&client, &session, &anisette);
        let err = portal
            .revoke_development_certificate("TEAM1", "SER1", false)
            .await
            .unwrap_err();
        assert!(matches!(err, InstallerError::CertificateReplacementRequired));
    }
}
