use serde::{Deserialize, Serialize};
use std::sync::Arc;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ProgressStage {
    Idle,
    FetchingIpa,
    Authenticating,
    Provisioning,
    Signing,
    Installing,
    Renewing,
    Completed,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProgressEvent {
    pub stage: ProgressStage,
    pub step: u8,
    pub total_steps: u8,
    pub percent: u8,
    pub message: String,
}

impl ProgressEvent {
    pub fn new(
        stage: ProgressStage,
        step: u8,
        total_steps: u8,
        percent: u8,
        message: impl Into<String>,
    ) -> Self {
        Self {
            stage,
            step,
            total_steps,
            percent: percent.min(100),
            message: message.into(),
        }
    }
}

pub type ProgressSink = Arc<dyn Fn(ProgressEvent) + Send + Sync>;

pub fn noop_progress_sink() -> ProgressSink {
    Arc::new(|_| {})
}
