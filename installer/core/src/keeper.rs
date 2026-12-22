use crate::config::InstallerPaths;
use crate::error::Result;
use crate::util::write_private_file;
use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use std::fs;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PhoneRecord {
    pub udid: String,
    pub name: String,
    pub model: Option<String>,
    pub ios_version: Option<String>,
    pub bundle_id: String,
    pub app_name: String,
    pub app_version: String,
    pub apple_id_hash: String,
    pub team_is_free: bool,
    pub signed_at: DateTime<Utc>,
    pub profile_expires_at: DateTime<Utc>,
    pub wifi_address: Option<String>,
    pub last_renewed_at: Option<DateTime<Utc>>,
    pub last_attempt_at: Option<DateTime<Utc>>,
    pub last_error: Option<String>,
}

impl PhoneRecord {
    /// Whole days remaining before the provisioning profile expires (rounded down; negative if expired).
    pub fn days_left(&self, now: DateTime<Utc>) -> i64 {
        let secs = (self.profile_expires_at - now).num_seconds();
        if secs < 0 {
            (secs - 86_399) / 86_400
        } else {
            secs / 86_400
        }
    }

    pub fn is_due(&self, now: DateTime<Utc>, threshold_days: i64) -> bool {
        self.days_left(now) <= threshold_days
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RenewalGuardContext {
    pub now: DateTime<Utc>,
    pub threshold_days: i64,
    pub auto_renew_enabled: bool,
    pub password_saved: bool,
    pub pending_2fa: bool,
    pub rate_limited_until: Option<DateTime<Utc>>,
    pub busy_with_other_task: bool,
    pub installed_bundle_id: Option<String>,
    pub installed_udid: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RenewalDecision {
    Eligible,
    Disabled,
    NotDue,
    SkipNoSavedPassword,
    SkipPending2fa,
    SkipRateLimited,
    SkipBusy,
    SkipIdentityMismatch,
}

/// Evaluates whether an unattended background renewal is allowed to run for `record`.
/// Never allows deleting/reinstalling an app to bypass an identity mismatch.
pub fn evaluate_renewal(record: &PhoneRecord, ctx: &RenewalGuardContext) -> RenewalDecision {
    if !ctx.auto_renew_enabled {
        return RenewalDecision::Disabled;
    }
    if !record.is_due(ctx.now, ctx.threshold_days) {
        return RenewalDecision::NotDue;
    }
    if ctx.busy_with_other_task {
        return RenewalDecision::SkipBusy;
    }
    if !ctx.password_saved {
        return RenewalDecision::SkipNoSavedPassword;
    }
    if ctx.pending_2fa {
        return RenewalDecision::SkipPending2fa;
    }
    if let Some(until) = ctx.rate_limited_until {
        if until > ctx.now {
            return RenewalDecision::SkipRateLimited;
        }
    }
    if let Some(ref udid) = ctx.installed_udid {
        if udid != &record.udid {
            return RenewalDecision::SkipIdentityMismatch;
        }
    }
    if let Some(ref installed_bid) = ctx.installed_bundle_id {
        if installed_bid != &record.bundle_id {
            return RenewalDecision::SkipIdentityMismatch;
        }
    }
    RenewalDecision::Eligible
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PhonesState {
    pub schema_version: u32,
    pub devices: Vec<PhoneRecord>,
}

pub struct PhonesStore {
    paths: InstallerPaths,
}

impl PhonesStore {
    pub fn new(paths: InstallerPaths) -> Self {
        Self { paths }
    }

    pub fn load(&self) -> Result<PhonesState> {
        let p = self.paths.phones_path();
        if !p.exists() {
            return Ok(PhonesState {
                schema_version: 1,
                devices: Vec::new(),
            });
        }
        let raw = fs::read_to_string(p)?;
        Ok(serde_json::from_str(&raw)?)
    }

    pub fn save(&self, state: &PhonesState) -> Result<()> {
        self.paths.ensure_dirs()?;
        let data = serde_json::to_vec_pretty(state)?;
        write_private_file(&self.paths.phones_path(), &data)
    }

    pub fn upsert(&self, record: PhoneRecord) -> Result<PhonesState> {
        let mut state = self.load()?;
        state.schema_version = 1;
        if let Some(existing) = state.devices.iter_mut().find(|d| d.udid == record.udid) {
            *existing = record;
        } else {
            state.devices.push(record);
        }
        self.save(&state)?;
        Ok(state)
    }

    pub fn remove(&self, udid: &str) -> Result<PhonesState> {
        let mut state = self.load()?;
        state.devices.retain(|d| d.udid != udid);
        self.save(&state)?;
        Ok(state)
    }

    pub fn due_devices(&self, now: DateTime<Utc>, threshold_days: i64) -> Result<Vec<PhoneRecord>> {
        let state = self.load()?;
        Ok(state
            .devices
            .into_iter()
            .filter(|d| d.is_due(now, threshold_days))
            .collect())
    }
}

pub fn default_profile_expiry(signed_at: DateTime<Utc>, team_is_free: bool) -> DateTime<Utc> {
    if team_is_free {
        signed_at + Duration::days(7)
    } else {
        signed_at + Duration::days(365)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;

    fn sample_record(now: DateTime<Utc>, days_remaining: i64) -> PhoneRecord {
        PhoneRecord {
            udid: "00008120-0011223344556677".into(),
            name: "My iPhone".into(),
            model: Some("iPhone15,2".into()),
            ios_version: Some("18.2".into()),
            bundle_id: "com.ultrapod.ultrapodLite.TEAM1".into(),
            app_name: "Ultrapod Lite".into(),
            app_version: "1.0.0".into(),
            apple_id_hash: "deadbeef".into(),
            team_is_free: true,
            signed_at: now - Duration::days(7 - days_remaining),
            profile_expires_at: now + Duration::days(days_remaining),
            wifi_address: Some("192.168.1.42".into()),
            last_renewed_at: None,
            last_attempt_at: None,
            last_error: None,
        }
    }

    fn base_ctx(now: DateTime<Utc>) -> RenewalGuardContext {
        RenewalGuardContext {
            now,
            threshold_days: 2,
            auto_renew_enabled: true,
            password_saved: true,
            pending_2fa: false,
            rate_limited_until: None,
            busy_with_other_task: false,
            installed_bundle_id: Some("com.ultrapod.ultrapodLite.TEAM1".into()),
            installed_udid: Some("00008120-0011223344556677".into()),
        }
    }

    #[test]
    fn renewal_guard_checks_all_safety_conditions() {
        let now = Utc::now();
        let fresh = sample_record(now, 5);
        assert_eq!(evaluate_renewal(&fresh, &base_ctx(now)), RenewalDecision::NotDue);

        let due = sample_record(now, 2);
        assert_eq!(evaluate_renewal(&due, &base_ctx(now)), RenewalDecision::Eligible);

        let mut no_pwd = base_ctx(now);
        no_pwd.password_saved = false;
        assert_eq!(evaluate_renewal(&due, &no_pwd), RenewalDecision::SkipNoSavedPassword);

        let mut need_2fa = base_ctx(now);
        need_2fa.pending_2fa = true;
        assert_eq!(evaluate_renewal(&due, &need_2fa), RenewalDecision::SkipPending2fa);

        let mut limited = base_ctx(now);
        limited.rate_limited_until = Some(now + Duration::hours(1));
        assert_eq!(evaluate_renewal(&due, &limited), RenewalDecision::SkipRateLimited);

        let mut busy = base_ctx(now);
        busy.busy_with_other_task = true;
        assert_eq!(evaluate_renewal(&due, &busy), RenewalDecision::SkipBusy);

        let mut mismatch = base_ctx(now);
        mismatch.installed_bundle_id = Some("com.other.app".into());
        assert_eq!(evaluate_renewal(&due, &mismatch), RenewalDecision::SkipIdentityMismatch);
    }

    #[test]
    fn phones_store_persists_and_filters_due_devices() {
        let dir = env::temp_dir().join(format!("ultrapod_phones_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let store = PhonesStore::new(InstallerPaths::from_dir(&dir));
        let now = Utc::now();

        store.upsert(sample_record(now, 1)).unwrap();
        let mut second = sample_record(now, 6);
        second.udid = "00008120-9999999999999999".into();
        store.upsert(second).unwrap();

        let due = store.due_devices(now, 2).unwrap();
        assert_eq!(due.len(), 1);
        assert_eq!(due[0].udid, "00008120-0011223344556677");

        store.remove("00008120-0011223344556677").unwrap();
        assert_eq!(store.load().unwrap().devices.len(), 1);

        let _ = fs::remove_dir_all(&dir);
    }
}
