use crate::apple::anisette::{fetch_anisette, AnisetteData};
use crate::config::InstallerPaths;
use crate::error::{InstallerError, Result};
use crate::util::{base64_encode, hex_encode};
use aes::cipher::{block_padding::Pkcs7, BlockDecryptMut, KeyIvInit};
use apple_codesign::KnownCertificate;
use chrono::{DateTime, Duration, Utc};
use hmac::{Hmac, Mac};
use pbkdf2::pbkdf2_hmac;
use reqwest::header::HeaderValue;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use srp::client::SrpClient;
use srp::groups::G_2048;
use std::collections::HashMap;
use std::io::Cursor;

type HmacSha256 = Hmac<Sha256>;
type Aes256CbcDec = cbc::Decryptor<aes::Aes256>;

const GSA_ENDPOINT: &str = "https://gsa.apple.com/grandslam/GsService2";
const GSA_AUTH_VERIFY_2FA: &str = "https://gsa.apple.com/grandslam/GsService2/validate";
const XCODE_APP_TOKEN_KEY: &str = "com.apple.gs.xcode.auth";

/// Builds a strict TLS `reqwest::Client` that trusts both standard web roots and
/// Apple's official Root CAs (`Apple Root CA`, `G2`, `G3`) embedded in `apple-codesign`.
/// Required because `gsa.apple.com` is issued by `Apple Server Authentication CA` -> `Apple Root CA - G3`,
/// which is not present in Mozilla `webpki-roots` or the default Windows trust store.
pub fn build_apple_http_client() -> Result<reqwest::Client> {
    let mut builder = reqwest::Client::builder()
        .http1_only()
        .http1_title_case_headers();
    for root in KnownCertificate::all_roots() {
        let der = root
            .encode_der()
            .map_err(|e| InstallerError::Auth(format!("failed to encode Apple root CA DER: {e}")))?;
        let cert = reqwest::Certificate::from_der(&der)?;
        builder = builder.add_root_certificate(cert);
    }
    Ok(builder.build()?)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AppleSession {
    pub adsid: String,
    pub idms_token: String,
    pub xcode_token: Option<String>,
    pub pet: Option<String>,
    pub created_at: DateTime<Utc>,
    pub expires_at: DateTime<Utc>,
}

impl AppleSession {
    pub fn is_expired(&self, now: DateTime<Utc>) -> bool {
        now >= self.expires_at
    }
}

#[derive(Debug, Clone)]
pub enum LoginOutcome {
    Authenticated(AppleSession),
    TwoFactorRequired(PendingTwoFactor),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PendingTwoFactor {
    pub adsid: String,
    pub idms_token: String,
    pub anisette_url: String,
}

/// Derives the Apple GSA password digest according to protocol (`s2k` or `s2k_fo`).
pub fn derive_gsa_password(password: &str, salt: &[u8], iterations: u32, protocol: &str) -> Result<Vec<u8>> {
    let mut sha = Sha256::new();
    sha.update(password.as_bytes());
    let digest = sha.finalize();

    let password_material: Vec<u8> = match protocol {
        "s2k" => digest.to_vec(),
        "s2k_fo" => hex_encode(&digest).into_bytes(),
        other => {
            return Err(InstallerError::Auth(format!(
                "unsupported Apple GSA password protocol: {other}"
            )));
        }
    };

    let mut out = vec![0u8; 32];
    pbkdf2_hmac::<Sha256>(&password_material, salt, iterations, &mut out);
    Ok(out)
}

/// Derives the AES-256 key and 16-byte IV from the SRP session key `K` to decrypt Apple's `spd` blob.
pub fn derive_spd_key_and_iv(session_key: &[u8]) -> Result<([u8; 32], [u8; 16])> {
    let mut key_mac = <HmacSha256 as Mac>::new_from_slice(session_key)
        .map_err(|e| InstallerError::Auth(format!("HMAC key init failed: {e}")))?;
    key_mac.update(b"extra data key:");
    let key_bytes = key_mac.finalize().into_bytes();

    let mut iv_mac = <HmacSha256 as Mac>::new_from_slice(session_key)
        .map_err(|e| InstallerError::Auth(format!("HMAC iv init failed: {e}")))?;
    iv_mac.update(b"extra data iv:");
    let iv_bytes = iv_mac.finalize().into_bytes();

    let mut key = [0u8; 32];
    key.copy_from_slice(&key_bytes[..32]);
    let mut iv = [0u8; 16];
    iv.copy_from_slice(&iv_bytes[..16]);
    Ok((key, iv))
}

/// Decrypts Apple's `spd` (Sensitive Personal Data) AES-256-CBC PKCS#7 payload into a plist Dictionary.
pub fn decrypt_spd_plist(session_key: &[u8], encrypted_spd: &[u8]) -> Result<plist::Dictionary> {
    let (key, iv) = derive_spd_key_and_iv(session_key)?;
    let mut buf = encrypted_spd.to_vec();
    let plaintext = Aes256CbcDec::new(&key.into(), &iv.into())
        .decrypt_padded_mut::<Pkcs7>(&mut buf)
        .map_err(|_| InstallerError::Auth("failed to decrypt Apple GSA spd payload".into()))?;

    let val = plist::Value::from_reader(Cursor::new(plaintext))?;
    val.into_dictionary()
        .ok_or_else(|| InstallerError::Auth("decrypted Apple spd payload is not a dictionary".into()))
}

fn build_gsa_envelope(request_body: plist::Dictionary) -> Result<Vec<u8>> {
    let mut header = plist::Dictionary::new();
    header.insert("Version".into(), plist::Value::String("1.0.1".into()));

    let mut root = plist::Dictionary::new();
    root.insert("Header".into(), plist::Value::Dictionary(header));
    root.insert("Request".into(), plist::Value::Dictionary(request_body));

    let mut out = Vec::new();
    plist::Value::Dictionary(root).to_writer_xml(&mut out)?;
    Ok(out)
}

async fn post_gsa_plist(
    client: &reqwest::Client,
    anisette: &AnisetteData,
    request_body: plist::Dictionary,
) -> Result<plist::Dictionary> {
    let xml = build_gsa_envelope(request_body)?;
    let mut headers = anisette.to_header_map()?;
    headers.insert(
        reqwest::header::CONTENT_TYPE,
        reqwest::header::HeaderValue::from_static("text/x-xml-plist"),
    );
    headers.insert(
        reqwest::header::ACCEPT,
        reqwest::header::HeaderValue::from_static("*/*"),
    );
    let ua = HeaderValue::from_str(&anisette.user_agent)
        .unwrap_or_else(|_| HeaderValue::from_static("akd/1.0 CFNetwork/978.0.7 Darwin/18.7.0"));
    headers.insert(reqwest::header::USER_AGENT, ua);

    let mut resp_bytes = None;
    for attempt in 0..2 {
        let resp = client
            .post(GSA_ENDPOINT)
            .headers(headers.clone())
            .body(xml.clone())
            .send()
            .await?;
        let status = resp.status();
        if status == reqwest::StatusCode::SERVICE_UNAVAILABLE {
            if attempt == 0 {
                tokio::time::sleep(std::time::Duration::from_millis(1200)).await;
                continue;
            }
            return Err(InstallerError::Auth(
                "苹果认证服务器返回 503（常见于当前代理节点 IP 被苹果限流/拦截）。请在代理软件中将 apple.com 设为直连（DIRECT）或切换节点后重试。".into(),
            ));
        }
        resp_bytes = Some(resp.error_for_status()?.bytes().await?);
        break;
    }
    let resp_bytes = resp_bytes
        .ok_or_else(|| InstallerError::Auth("empty response from Apple GSA".into()))?;

    let root = plist::Value::from_reader(Cursor::new(&resp_bytes))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::Auth("GSA response root is not a plist dictionary".into()))?;

    let response = root
        .get("Response")
        .and_then(|v| v.as_dictionary())
        .cloned()
        .ok_or_else(|| InstallerError::Auth("GSA response missing Response dictionary".into()))?;

    if let Some(status) = response.get("Status").and_then(|v| v.as_dictionary()) {
        let ec = status
            .get("ec")
            .and_then(|v| v.as_signed_integer())
            .unwrap_or(0);
        if ec != 0 {
            let em = status
                .get("em")
                .and_then(|v| v.as_string())
                .unwrap_or("unknown Apple auth error");
            if ec == -20209 {
                return Err(InstallerError::AccountLocked(em.to_string()));
            }
            if ec == -22421 {
                return Err(InstallerError::RateLimited(em.to_string()));
            }
            return Err(InstallerError::Auth(format!("Apple GSA error ({ec}): {em}")));
        }
    }

    Ok(response)
}

fn generate_ephemeral_a(srp_client: &SrpClient<Sha256>, n_len: usize) -> ([u8; 32], Vec<u8>) {
    // Combine timestamp + process id + counter hashed with SHA-256 and ensure A has full N-byte width (no leading zero).
    let base_ts = Utc::now().timestamp_nanos_opt().unwrap_or_default();
    let pid = std::process::id();
    for nonce in 0u64..1024 {
        let mut hasher = Sha256::new();
        hasher.update(base_ts.to_le_bytes());
        hasher.update(pid.to_le_bytes());
        hasher.update(nonce.to_le_bytes());
        let stack_addr = (&hasher as *const Sha256) as usize;
        hasher.update(stack_addr.to_le_bytes());
        let digest = hasher.finalize();
        let mut a = [0u8; 32];
        a.copy_from_slice(&digest[..32]);
        let a_pub = srp_client.compute_public_ephemeral(&a);
        if a_pub.len() == n_len {
            return (a, a_pub);
        }
    }
    let a = [0x33u8; 32];
    let a_pub = srp_client.compute_public_ephemeral(&a);
    (a, a_pub)
}

fn trim_leading_zeros(bytes: &[u8]) -> &[u8] {
    let first_nz = bytes.iter().position(|&b| b != 0).unwrap_or(bytes.len().saturating_sub(1));
    &bytes[first_nz..]
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct AppleSrpProof {
    session_key: [u8; 32],
    m1: [u8; 32],
    m2: [u8; 32],
}

/// Computes Apple Grandslam RFC 5054 SRP-6a proof (`no_username_in_x`, `K = SHA256(S)`,
/// `M1 = H(H(N) XOR H(PAD(g)) || H(I) || s || A || B || K)`, `M2 = H(A || M1 || K)`).
fn compute_apple_srp_proof(
    srp_client: &SrpClient<Sha256>,
    private_a: &[u8],
    apple_id: &str,
    derived_pwd: &[u8],
    salt: &[u8],
    b_pub: &[u8],
) -> Result<AppleSrpProof> {
    let n_bytes = G_2048.n.to_bytes_be();
    let g_bytes = G_2048.g.to_bytes_be();
    let a_pub = srp_client.compute_public_ephemeral(private_a);
    let b_trimmed = trim_leading_zeros(b_pub);

    // Apple GSA uses `no_username_in_x`: x = H(salt || H(":" || derived_pwd))
    let verifier = srp_client
        .process_reply(private_a, b"", derived_pwd, salt, b_trimmed)
        .map_err(|e| InstallerError::Auth(format!("SRP reply verification failed: {e}")))?;

    // RFC 5054 session key K = SHA-256(S)
    let k_digest = Sha256::digest(verifier.key());
    let mut session_key = [0u8; 32];
    session_key.copy_from_slice(&k_digest);

    // H(N) XOR H(PAD_N(g))
    let h_n = Sha256::digest(&n_bytes);
    let mut g_padded = vec![0u8; n_bytes.len()];
    g_padded[n_bytes.len() - g_bytes.len()..].copy_from_slice(&g_bytes);
    let h_g = Sha256::digest(&g_padded);
    let mut h_n_xor_g = [0u8; 32];
    for i in 0..32 {
        h_n_xor_g[i] = h_n[i] ^ h_g[i];
    }

    let h_i = Sha256::digest(apple_id.trim().as_bytes());

    let mut m1_hasher = Sha256::new();
    m1_hasher.update(h_n_xor_g);
    m1_hasher.update(h_i);
    m1_hasher.update(salt);
    m1_hasher.update(trim_leading_zeros(&a_pub));
    m1_hasher.update(b_trimmed);
    m1_hasher.update(session_key);
    let m1_digest = m1_hasher.finalize();
    let mut m1 = [0u8; 32];
    m1.copy_from_slice(&m1_digest);

    let mut m2_hasher = Sha256::new();
    m2_hasher.update(trim_leading_zeros(&a_pub));
    m2_hasher.update(m1);
    m2_hasher.update(session_key);
    let m2_digest = m2_hasher.finalize();
    let mut m2 = [0u8; 32];
    m2.copy_from_slice(&m2_digest);

    Ok(AppleSrpProof {
        session_key,
        m1,
        m2,
    })
}

/// Performs Apple GSA SRP-6a login using a remote/self-hosted Anisette v3 server.
pub async fn login_apple_id(
    client: &reqwest::Client,
    anisette_url: &str,
    paths: &InstallerPaths,
    apple_id: &str,
    password: &str,
) -> Result<LoginOutcome> {
    let anisette = fetch_anisette(client, anisette_url, paths).await?;
    let srp_client = SrpClient::<Sha256>::new(&G_2048);
    let n_len = G_2048.n.to_bytes_be().len();
    let (private_a, a_pub) = generate_ephemeral_a(&srp_client, n_len);

    // Step 1: Init SRP handshake
    let mut init_req = plist::Dictionary::new();
    init_req.insert("A2k".into(), plist::Value::Data(a_pub));
    init_req.insert("cpd".into(), plist::Value::Dictionary(anisette.to_cpd_plist_dict()));
    init_req.insert("o".into(), plist::Value::String("init".into()));
    init_req.insert(
        "ps".into(),
        plist::Value::Array(vec![
            plist::Value::String("s2k".into()),
            plist::Value::String("s2k_fo".into()),
        ]),
    );
    init_req.insert("u".into(), plist::Value::String(apple_id.trim().to_string()));

    let init_resp = post_gsa_plist(client, &anisette, init_req).await?;

    let sp = init_resp
        .get("sp")
        .and_then(|v| v.as_string())
        .unwrap_or("s2k");
    let salt = init_resp
        .get("s")
        .and_then(|v| v.as_data())
        .ok_or_else(|| InstallerError::Auth("GSA init response missing salt `s`".into()))?;
    let b_pub = init_resp
        .get("B")
        .and_then(|v| v.as_data())
        .ok_or_else(|| InstallerError::Auth("GSA init response missing server public `B`".into()))?;
    let iterations = init_resp
        .get("i")
        .and_then(|v| v.as_unsigned_integer())
        .ok_or_else(|| InstallerError::Auth("GSA init response missing iteration count `i`".into()))?
        as u32;
    let cookie = init_resp
        .get("c")
        .and_then(|v| v.as_string())
        .ok_or_else(|| InstallerError::Auth("GSA init response missing challenge cookie `c`".into()))?;

    let derived_pwd = derive_gsa_password(password, salt, iterations, sp)?;
    let proof = compute_apple_srp_proof(&srp_client, &private_a, apple_id, &derived_pwd, salt, b_pub)?;

    // Step 2: Complete SRP handshake
    let mut complete_req = plist::Dictionary::new();
    complete_req.insert("M1".into(), plist::Value::Data(proof.m1.to_vec()));
    complete_req.insert("c".into(), plist::Value::String(cookie.to_string()));
    complete_req.insert("cpd".into(), plist::Value::Dictionary(anisette.to_cpd_plist_dict()));
    complete_req.insert("o".into(), plist::Value::String("complete".into()));
    complete_req.insert("u".into(), plist::Value::String(apple_id.trim().to_string()));

    let complete_resp = post_gsa_plist(client, &anisette, complete_req).await?;

    if let Some(m2) = complete_resp.get("M2").and_then(|v| v.as_data()) {
        if m2 != proof.m2.as_slice() {
            return Err(InstallerError::Auth(
                "Apple server M2 proof verification failed".into(),
            ));
        }
    }

    let encrypted_spd = complete_resp
        .get("spd")
        .and_then(|v| v.as_data())
        .ok_or_else(|| InstallerError::Auth("GSA complete response missing `spd`".into()))?;
    let spd = decrypt_spd_plist(&proof.session_key, encrypted_spd)?;

    let adsid = spd
        .get("adsid")
        .and_then(|v| v.as_string())
        .ok_or_else(|| InstallerError::Auth("decrypted spd missing `adsid`".into()))?
        .to_string();
    let idms_token = spd
        .get("GsIdmsToken")
        .and_then(|v| v.as_string())
        .ok_or_else(|| InstallerError::Auth("decrypted spd missing `GsIdmsToken`".into()))?
        .to_string();

    let status_au = complete_resp
        .get("Status")
        .and_then(|v| v.as_dictionary())
        .and_then(|s| s.get("au"))
        .and_then(|v| v.as_string());

    if matches!(status_au, Some("trustedDeviceSecondaryAuth" | "secondaryAuth")) {
        return Ok(LoginOutcome::TwoFactorRequired(PendingTwoFactor {
            adsid,
            idms_token,
            anisette_url: anisette_url.to_string(),
        }));
    }

    let mut tokens = HashMap::new();
    if let Some(t_dict) = spd.get("t").and_then(|v| v.as_dictionary()) {
        for (k, v) in t_dict {
            if let Some(tok) = v.as_dictionary().and_then(|d| d.get("token")).and_then(|s| s.as_string()) {
                tokens.insert(k.clone(), tok.to_string());
            }
        }
    }

    let now = Utc::now();
    Ok(LoginOutcome::Authenticated(AppleSession {
        adsid,
        idms_token,
        xcode_token: tokens.get(XCODE_APP_TOKEN_KEY).cloned(),
        pet: spd.get("pet").and_then(|v| v.as_string()).map(ToString::to_string),
        created_at: now,
        expires_at: now + Duration::hours(12),
    }))
}

/// Submits a 6-digit Apple two-factor authentication code for a pending GSA session.
pub async fn submit_two_factor_code(
    client: &reqwest::Client,
    paths: &InstallerPaths,
    pending: &PendingTwoFactor,
    code: &str,
) -> Result<()> {
    let trimmed = code.trim();
    if trimmed.len() != 6 || !trimmed.bytes().all(|b| b.is_ascii_digit()) {
        return Err(InstallerError::Auth(
            "2FA security code must be a 6-digit number".into(),
        ));
    }
    let anisette = fetch_anisette(client, &pending.anisette_url, paths).await?;
    let mut headers = anisette.to_header_map()?;
    let identity_token = base64_encode(format!("{}:{}", pending.adsid, pending.idms_token).as_bytes());
    headers.insert(
        reqwest::header::HeaderName::from_static("x-apple-identity-token"),
        reqwest::header::HeaderValue::from_str(&identity_token)
            .map_err(|e| InstallerError::Auth(e.to_string()))?,
    );
    headers.insert(
        reqwest::header::HeaderName::from_static("security-code"),
        reqwest::header::HeaderValue::from_str(trimmed)
            .map_err(|e| InstallerError::Auth(e.to_string()))?,
    );

    let resp = client
        .get(GSA_AUTH_VERIFY_2FA)
        .headers(headers)
        .send()
        .await?;

    if !resp.status().is_success() {
        return Err(InstallerError::Auth(format!(
            "Apple 2FA verification failed with HTTP {}",
            resp.status()
        )));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use aes::cipher::{BlockEncryptMut, KeyIvInit};

    type Aes256CbcEnc = cbc::Encryptor<aes::Aes256>;

    #[test]
    fn derives_s2k_and_s2k_fo_password_keys_deterministically() {
        let salt = b"0123456789abcdef";
        let k1 = derive_gsa_password("test-pass", salt, 100, "s2k").unwrap();
        let k2 = derive_gsa_password("test-pass", salt, 100, "s2k_fo").unwrap();
        assert_eq!(k1.len(), 32);
        assert_eq!(k2.len(), 32);
        assert_ne!(k1, k2);
        assert!(derive_gsa_password("test-pass", salt, 100, "unknown").is_err());
    }

    #[test]
    fn decrypts_aes256_cbc_spd_plist_payload() {
        let session_key = [0x42u8; 32];
        let (key, iv) = derive_spd_key_and_iv(&session_key).unwrap();

        let mut dict = plist::Dictionary::new();
        dict.insert("adsid".into(), plist::Value::String("001234-test".into()));
        dict.insert("GsIdmsToken".into(), plist::Value::String("tok-xyz".into()));
        let mut plain = Vec::new();
        plist::Value::Dictionary(dict).to_writer_xml(&mut plain).unwrap();

        let mut buf = vec![0u8; plain.len() + 16];
        buf[..plain.len()].copy_from_slice(&plain);
        let ct = Aes256CbcEnc::new(&key.into(), &iv.into())
            .encrypt_padded_mut::<Pkcs7>(&mut buf, plain.len())
            .unwrap()
            .to_vec();

        let decrypted = decrypt_spd_plist(&session_key, &ct).unwrap();
        assert_eq!(
            decrypted.get("adsid").and_then(|v| v.as_string()),
            Some("001234-test")
        );
        assert_eq!(
            decrypted.get("GsIdmsToken").and_then(|v| v.as_string()),
            Some("tok-xyz")
        );
    }

    #[test]
    fn builds_apple_http_client_with_embedded_apple_roots() {
        let client = build_apple_http_client().unwrap();
        drop(client);
    }

    #[test]
    fn apple_srp_proof_matches_rfc5054_no_username_in_x_golden_vector() {
        let srp_client = SrpClient::<Sha256>::new(&G_2048);
        let private_a = [0x33u8; 32];
        let derived_pwd = [0x11u8; 32];
        let salt = [0x22u8; 16];
        let b_pub = crate::util::hex_decode(
            "0361c93b313fa581f6aee92006f8b56358d72e2cf89e2c6e40842fa66da19cc7c9aedcce5801422aaa1429f421816ca6f83014542c2dc837947cddc52df309837782de064327ba020c1e0127658cc709a4ac9c48b2ebf4152dbc7159e4a0180b03b82753ce63ebc6af02e7a0129dc95f3d071d1c05151bced94fa83688cbb16fa1224341aa24619c4a87f1496a0ec94eb7bb46dcc3fef87c3bbf643f653b996bdc9cf15d3b366f2eeb3c3fc3a8677c97fef8bf0275dc847789da1bcfe71980d9f002694b5a69099213c6461215b9df2d5141757adef5a747488e9045142619354e3d4714b14c9676aa576843717526295d5e5b185ff2d98c4f6ab26d04d02300",
        )
        .unwrap();

        let proof = compute_apple_srp_proof(
            &srp_client,
            &private_a,
            "user@icloud.com",
            &derived_pwd,
            &salt,
            &b_pub,
        )
        .unwrap();

        assert_eq!(
            hex_encode(&proof.session_key),
            "a76c71ce83315c7ff4ca95b7c5db3f9434142eabb0ee414f536d185f4ff3ad7a"
        );
        assert_eq!(
            hex_encode(&proof.m1),
            "33e5fc5b0b5c18faa7b95d5d80bd7a88329864ef72e078c4aef70088a98fb831"
        );
        assert_eq!(
            hex_encode(&proof.m2),
            "75ef53e045d592e37bf7b7a83deba938391b0e3754f47f09c82c71baafad7fc9"
        );
    }
}
