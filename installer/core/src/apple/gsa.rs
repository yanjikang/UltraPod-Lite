use crate::apple::anisette::{fetch_anisette, AnisetteData};
use crate::config::InstallerPaths;
use crate::error::{InstallerError, Result};
use crate::util::{base64_encode, hex_encode};
use aes::cipher::{block_padding::Pkcs7, BlockDecryptMut, BlockEncrypt, KeyInit, KeyIvInit};
use apple_codesign::KnownCertificate;
use chrono::{DateTime, Duration, Utc};
use hmac::{Hmac, Mac};
use pbkdf2::pbkdf2_hmac;
use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use srp::client::SrpClient;
use srp::groups::G_2048;
use std::collections::HashMap;
use std::io::Cursor;

type HmacSha256 = Hmac<Sha256>;
type Aes256CbcDec = cbc::Decryptor<aes::Aes256>;

const GSA_ENDPOINT: &str = "https://gsa.apple.com/grandslam/GsService2";
const GSA_AUTH_REQUEST_2FA: &str = "https://gsa.apple.com/auth/verify/trusteddevice";
const GSA_AUTH_VERIFY_2FA: &str = "https://gsa.apple.com/grandslam/GsService2/validate";
const XCODE_APP_TOKEN_KEY: &str = "com.apple.gs.xcode.auth";
const XCODE_VERSION_HEADER: &str = "27.0 (27A5218g)";

/// Builds a strict TLS `reqwest::Client` that trusts both standard web roots and
/// Apple's official Root CAs (`Apple Root CA`, `G2`, `G3`) embedded in `apple-codesign`.
/// Disables keep-alive pooling (`pool_max_idle_per_host(0)`) because Apple's GSA edge
/// frequently rejects reused HTTP/1.1 connections between `init` and `complete` with HTTP 503.
pub fn build_apple_http_client() -> Result<reqwest::Client> {
    let mut builder = reqwest::Client::builder()
        .http1_only()
        .http1_title_case_headers()
        .pool_max_idle_per_host(0);
    for root in KnownCertificate::all_roots() {
        let der = root
            .encode_der()
            .map_err(|e| InstallerError::Auth(format!("failed to encode Apple root CA DER: {e}")))?;
        let cert = reqwest::Certificate::from_der(&der)?;
        builder = builder.add_root_certificate(cert);
    }
    Ok(builder.build()?)
}

/// Builds the exact GrandSlam HTTP base headers (`Content-Type`, `Accept`, `X-Mme-Client-Info`,
/// `User-Agent`, `X-Xcode-Version`, `X-Apple-App-Info`, `Connection: close`) shared by GSA,
/// 2FA, and Apple Developer Portal requests.
pub fn build_grandslam_base_headers(anisette: &AnisetteData) -> Result<HeaderMap> {
    let mut headers = HeaderMap::new();
    headers.insert(
        reqwest::header::CONTENT_TYPE,
        HeaderValue::from_static("text/x-xml-plist"),
    );
    headers.insert(
        reqwest::header::ACCEPT,
        HeaderValue::from_static("text/x-xml-plist"),
    );
    headers.insert(
        HeaderName::from_static("x-mme-client-info"),
        HeaderValue::from_str(&anisette.client_info)
            .map_err(|e| InstallerError::Auth(format!("invalid X-Mme-Client-Info: {e}")))?,
    );
    let ua = HeaderValue::from_str(&anisette.user_agent)
        .unwrap_or_else(|_| HeaderValue::from_static("akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0"));
    headers.insert(reqwest::header::USER_AGENT, ua);
    headers.insert(
        HeaderName::from_static("x-xcode-version"),
        HeaderValue::from_static(XCODE_VERSION_HEADER),
    );
    headers.insert(
        HeaderName::from_static("x-apple-app-info"),
        HeaderValue::from_static(XCODE_APP_TOKEN_KEY),
    );
    headers.insert(
        reqwest::header::CONNECTION,
        HeaderValue::from_static("close"),
    );
    Ok(headers)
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

/// Multiplies two 128-bit elements in GF(2^128) per NIST SP 800-38D (polynomial x^128 + x^7 + x^2 + x + 1).
fn gf128_mul(x: u128, y: u128) -> u128 {
    let mut z = 0u128;
    let mut v = y;
    for i in 0..128 {
        if ((x >> (127 - i)) & 1) == 1 {
            z ^= v;
        }
        let lsb = v & 1;
        v >>= 1;
        if lsb == 1 {
            v ^= 0xE100_0000_0000_0000_0000_0000_0000_0000u128;
        }
    }
    z
}

fn ghash_update(mut y: u128, h: u128, data: &[u8]) -> u128 {
    for chunk in data.chunks(16) {
        let mut block = [0u8; 16];
        block[..chunk.len()].copy_from_slice(chunk);
        y ^= u128::from_be_bytes(block);
        y = gf128_mul(y, h);
    }
    y
}

fn aes256_encrypt_block(cipher: &aes::Aes256, input: [u8; 16]) -> [u8; 16] {
    let mut block = aes::Block::from(input);
    cipher.encrypt_block(&mut block);
    block.into()
}

fn inc32(counter: &mut [u8; 16]) {
    let c = u32::from_be_bytes([counter[12], counter[13], counter[14], counter[15]]);
    let next = c.wrapping_add(1).to_be_bytes();
    counter[12..16].copy_from_slice(&next);
}

/// Decrypts Apple's `apptokens` `et` blob (`b"XYZ"` AAD + 16-byte IV + AES-256-GCM ciphertext + 16-byte tag)
/// following NIST SP 800-38D (arbitrary IV length via GHASH J0 derivation).
pub fn decrypt_app_token_gcm(data: &[u8], key: &[u8]) -> Result<Vec<u8>> {
    if data.len() < 3 + 16 + 16 {
        return Err(InstallerError::Auth(format!(
            "Apple encrypted app token too short ({} bytes)",
            data.len()
        )));
    }
    if key.len() != 32 {
        return Err(InstallerError::Auth(format!(
            "invalid Apple session key length: {} bytes",
            key.len()
        )));
    }
    let aad = &data[0..3];
    if aad != b"XYZ" {
        return Err(InstallerError::Auth(format!(
            "unexpected Apple encrypted app token header: {:?}",
            String::from_utf8_lossy(aad)
        )));
    }
    let iv = &data[3..19];
    let ct_and_tag = &data[19..];
    let (ciphertext, tag) = ct_and_tag.split_at(ct_and_tag.len() - 16);

    let cipher = aes::Aes256::new_from_slice(key)
        .map_err(|e| InstallerError::Auth(format!("AES-256 init failed: {e}")))?;
    let h = u128::from_be_bytes(aes256_encrypt_block(&cipher, [0u8; 16]));

    // NIST SP 800-38D Section 7.1: for len(IV) != 96 bits (Apple uses 128-bit IV),
    // J0 = GHASH_H(IV || 0^(s+64) || [len(IV)*8]_64)
    let mut j0_y = ghash_update(0, h, iv);
    let mut iv_len_block = [0u8; 16];
    iv_len_block[8..16].copy_from_slice(&((iv.len() as u64) * 8).to_be_bytes());
    j0_y = ghash_update(j0_y, h, &iv_len_block);
    let j0 = j0_y.to_be_bytes();

    // Verify GHASH authentication tag over AAD and ciphertext
    let mut s = ghash_update(0, h, aad);
    s = ghash_update(s, h, ciphertext);
    let mut len_block = [0u8; 16];
    len_block[0..8].copy_from_slice(&((aad.len() as u64) * 8).to_be_bytes());
    len_block[8..16].copy_from_slice(&((ciphertext.len() as u64) * 8).to_be_bytes());
    s = ghash_update(s, h, &len_block);

    let e_j0 = aes256_encrypt_block(&cipher, j0);
    let s_bytes = s.to_be_bytes();
    let mut diff = 0u8;
    for i in 0..16 {
        diff |= (e_j0[i] ^ s_bytes[i]) ^ tag[i];
    }
    if diff != 0 {
        return Err(InstallerError::Auth(
            "Apple app token AES-256-GCM authentication tag mismatch".into(),
        ));
    }

    // Decrypt ciphertext with GCTR starting at inc32(J0)
    let mut ctr = j0;
    let mut plaintext = Vec::with_capacity(ciphertext.len());
    for chunk in ciphertext.chunks(16) {
        inc32(&mut ctr);
        let keystream = aes256_encrypt_block(&cipher, ctr);
        for (i, &b) in chunk.iter().enumerate() {
            plaintext.push(b ^ keystream[i]);
        }
    }
    Ok(plaintext)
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
    step_name: &str,
) -> Result<plist::Dictionary> {
    let xml = build_gsa_envelope(request_body)?;
    let headers = build_grandslam_base_headers(anisette)?;

    let mut resp_bytes = None;
    for attempt in 0..2 {
        let resp = client
            .post(GSA_ENDPOINT)
            .headers(headers.clone())
            .body(xml.clone())
            .send()
            .await?;
        let status = resp.status();
        if status == reqwest::StatusCode::SERVICE_UNAVAILABLE
            || status == reqwest::StatusCode::TOO_MANY_REQUESTS
        {
            if attempt == 0 {
                tokio::time::sleep(std::time::Duration::from_millis(1200)).await;
                continue;
            }
            return Err(InstallerError::Auth(format!(
                "苹果认证服务器在 [{step_name}] 步骤返回 HTTP {}（若持续出现，请在代理软件中将 apple.com 设为直连 DIRECT 或切换节点后重试）。",
                status.as_u16()
            )));
        }
        resp_bytes = Some(resp.error_for_status()?.bytes().await?);
        break;
    }
    let resp_bytes = resp_bytes
        .ok_or_else(|| InstallerError::Auth(format!("empty response from Apple GSA [{step_name}]")))?;

    let root = plist::Value::from_reader(Cursor::new(&resp_bytes))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::Auth("GSA response root is not a plist dictionary".into()))?;

    let response = root
        .get("Response")
        .and_then(|v| v.as_dictionary())
        .cloned()
        .ok_or_else(|| InstallerError::Auth("GSA response missing Response dictionary".into()))?;

    if let Some(status) = response.get("Status").and_then(|v| v.as_dictionary()) {
        if status.get("hsc").and_then(|v| v.as_signed_integer()) == Some(434) {
            return Err(InstallerError::Auth(
                "Apple 要求重新同步 Anisette 设备状态 (hsc=434)，请重试登录。".into(),
            ));
        }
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

fn build_2fa_headers(
    anisette: &AnisetteData,
    adsid: &str,
    idms_token: &str,
) -> Result<HeaderMap> {
    let mut headers = build_grandslam_base_headers(anisette)?;
    for (k, v) in anisette.to_auth_header_map()? {
        if let Some(name) = k {
            headers.insert(name, v);
        }
    }
    let identity_token = base64_encode(format!("{adsid}:{idms_token}").as_bytes());
    headers.insert(
        HeaderName::from_static("x-apple-identity-token"),
        HeaderValue::from_str(&identity_token)
            .map_err(|e| InstallerError::Auth(e.to_string()))?,
    );
    if !anisette.routing_info.is_empty() {
        headers.insert(
            HeaderName::from_static("x-apple-i-md-rinfo"),
            HeaderValue::from_str(&anisette.routing_info)
                .map_err(|e| InstallerError::Auth(e.to_string()))?,
        );
    }
    Ok(headers)
}

async fn request_trusted_device_2fa(
    client: &reqwest::Client,
    anisette: &AnisetteData,
    adsid: &str,
    idms_token: &str,
) -> Result<()> {
    let headers = build_2fa_headers(anisette, adsid, idms_token)?;
    let resp = client
        .get(GSA_AUTH_REQUEST_2FA)
        .headers(headers)
        .send()
        .await?;
    if !resp.status().is_success() {
        return Err(InstallerError::Auth(format!(
            "触发 Apple 受信任设备双重认证弹窗失败 (HTTP {})",
            resp.status().as_u16()
        )));
    }
    Ok(())
}

async fn fetch_app_token(
    client: &reqwest::Client,
    anisette: &AnisetteData,
    adsid: &str,
    idms_token: &str,
    session_key: &[u8],
    cookie: &[u8],
    app_name: &str,
) -> Result<String> {
    let mut mac = <HmacSha256 as Mac>::new_from_slice(session_key)
        .map_err(|e| InstallerError::Auth(format!("apptokens HMAC init failed: {e}")))?;
    mac.update(b"apptokens");
    mac.update(adsid.as_bytes());
    mac.update(app_name.as_bytes());
    let checksum = mac.finalize().into_bytes().to_vec();

    let mut req = plist::Dictionary::new();
    req.insert(
        "app".into(),
        plist::Value::Array(vec![plist::Value::String(app_name.to_string())]),
    );
    req.insert("c".into(), plist::Value::Data(cookie.to_vec()));
    req.insert("checksum".into(), plist::Value::Data(checksum));
    req.insert("cpd".into(), plist::Value::Dictionary(anisette.to_cpd_plist_dict()));
    req.insert("o".into(), plist::Value::String("apptokens".into()));
    req.insert("u".into(), plist::Value::String(adsid.to_string()));
    req.insert("t".into(), plist::Value::String(idms_token.to_string()));

    let resp = post_gsa_plist(client, anisette, req, "apptokens").await?;
    let encrypted = resp
        .get("et")
        .and_then(|v| v.as_data())
        .ok_or_else(|| InstallerError::Auth("GSA apptokens response missing encrypted `et`".into()))?;
    let decrypted = decrypt_app_token_gcm(encrypted, session_key)?;
    let token_plist = plist::Value::from_reader(Cursor::new(&decrypted))?
        .into_dictionary()
        .ok_or_else(|| InstallerError::Auth("decrypted apptokens payload is not a dictionary".into()))?;

    let status_code = token_plist
        .get("status-code")
        .and_then(|v| v.as_signed_integer())
        .unwrap_or(200);
    if status_code != 200 {
        return Err(InstallerError::Auth(format!(
            "Apple apptokens returned status-code {status_code}"
        )));
    }

    let token = token_plist
        .get("t")
        .and_then(|v| v.as_dictionary())
        .and_then(|d| d.get(app_name))
        .and_then(|v| v.as_dictionary())
        .and_then(|d| d.get("token"))
        .and_then(|v| v.as_string())
        .ok_or_else(|| {
            InstallerError::Auth(format!("decrypted apptokens missing `{app_name}` token"))
        })?;
    Ok(token.to_string())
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

    let init_resp = post_gsa_plist(client, &anisette, init_req, "init").await?;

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

    let complete_resp = post_gsa_plist(client, &anisette, complete_req, "complete").await?;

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

    let status_dict = complete_resp.get("Status").and_then(|v| v.as_dictionary());
    let status_au = status_dict
        .and_then(|s| s.get("au"))
        .and_then(|v| v.as_string());
    let status_hsc = status_dict
        .and_then(|s| s.get("hsc"))
        .and_then(|v| v.as_signed_integer());

    if status_au == Some("trustedDeviceSecondaryAuth") {
        // Trigger the 6-digit verification code popup on the user's trusted iPhone/Mac.
        request_trusted_device_2fa(client, &anisette, &adsid, &idms_token).await?;
        return Ok(LoginOutcome::TwoFactorRequired(PendingTwoFactor {
            adsid,
            idms_token,
            anisette_url: anisette_url.to_string(),
        }));
    }
    if status_au == Some("secondaryAuth") || status_hsc == Some(409) {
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

    // Step 3: Exchange GsIdmsToken + session key for `com.apple.gs.xcode.auth` app token.
    let xcode_token = if let Some(existing) = tokens.get(XCODE_APP_TOKEN_KEY).cloned() {
        Some(existing)
    } else if let (Some(sk), Some(c_bytes)) = (
        spd.get("sk").and_then(|v| v.as_data()),
        spd.get("c").and_then(|v| v.as_data()),
    ) {
        Some(
            fetch_app_token(
                client,
                &anisette,
                &adsid,
                &idms_token,
                sk,
                c_bytes,
                XCODE_APP_TOKEN_KEY,
            )
            .await?,
        )
    } else {
        None
    };

    let pet = tokens
        .get("com.apple.gs.idms.pet")
        .cloned()
        .or_else(|| spd.get("pet").and_then(|v| v.as_string()).map(ToString::to_string));

    let now = Utc::now();
    Ok(LoginOutcome::Authenticated(AppleSession {
        adsid,
        idms_token,
        xcode_token,
        pet,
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
            "双重认证验证码必须为 6 位数字".into(),
        ));
    }
    let anisette = fetch_anisette(client, &pending.anisette_url, paths).await?;
    let mut headers = build_2fa_headers(&anisette, &pending.adsid, &pending.idms_token)?;
    headers.insert(
        HeaderName::from_static("security-code"),
        HeaderValue::from_str(trimmed).map_err(|e| InstallerError::Auth(e.to_string()))?,
    );

    let resp = client
        .get(GSA_AUTH_VERIFY_2FA)
        .headers(headers)
        .send()
        .await?;

    if !resp.status().is_success() {
        return Err(InstallerError::Auth(format!(
            "Apple 双重认证校验失败 (HTTP {})",
            resp.status().as_u16()
        )));
    }

    let body_bytes = resp.bytes().await?;
    if !body_bytes.is_empty() {
        if let Ok(val) = plist::Value::from_reader(Cursor::new(&body_bytes)) {
            if let Some(root) = val.as_dictionary() {
                let status = root
                    .get("Status")
                    .and_then(|v| v.as_dictionary())
                    .unwrap_or(root);
                let ec = status
                    .get("ec")
                    .and_then(|v| v.as_signed_integer())
                    .unwrap_or(0);
                if ec != 0 {
                    let em = status
                        .get("em")
                        .and_then(|v| v.as_string())
                        .unwrap_or("2FA code rejected");
                    if ec == -21669 {
                        return Err(InstallerError::Auth(
                            "6 位双重认证验证码错误，请重新输入 iPhone 上显示的最新验证码。".into(),
                        ));
                    }
                    return Err(InstallerError::Auth(format!(
                        "Apple 2FA error ({ec}): {em}"
                    )));
                }
            }
        }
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

    #[test]
    fn decrypts_apple_app_token_aes256_gcm_16byte_nonce() {
        let key = crate::util::hex_decode(
            "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
        )
        .unwrap();
        let et = crate::util::hex_decode(
            "58595aa0a1a2a3a4a5a6a7a8a9aaabacadaeaf16d34fd56bb9f34aa7f77cc5d328e6f5fb7b300d1f4024dfd07105d27c0909ec69e8d85ffcbdcbd8896c429c2a7287cc3553c916b162c853d8055100c806d4d735b1866e61bfcb561dab388940c3a932f5b56e5d0300f876",
        )
        .unwrap();
        let pt = decrypt_app_token_gcm(&et, &key).unwrap();
        assert_eq!(
            String::from_utf8(pt).unwrap(),
            "<plist><dict><key>status-code</key><integer>200</integer></dict></plist>"
        );

        let mut tampered = et.clone();
        tampered[25] ^= 0x01;
        assert!(decrypt_app_token_gcm(&tampered, &key).is_err());
    }
}
