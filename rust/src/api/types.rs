use zeroize::Zeroize;

pub enum ConnectionState {
    Disconnected,
    Connecting,
    Connected,
    Reconnecting { attempt: u32 },
    Failed { reason: String },
}

pub enum RiskLevel {
    SafeReadOnly,
    StateMutating,
    HighDanger,
}

pub struct RiskCheckResult {
    pub level: RiskLevel,
    pub reason: String,
    pub matched_rule: Option<String>,
}

pub struct SystemMetrics {
    pub timestamp_ms: i64,
    pub cpu_usage_percent: f32,
    pub load_avg_1m: f32,
    pub mem_used_mb: u64,
    pub mem_total_mb: u64,
    pub swap_used_mb: u64,
    pub disk_root_percent: f32,
    pub net_rx_kbps: f32,
    pub net_tx_kbps: f32,
}

pub struct CommandBlockResult {
    pub command: String,
    pub exit_code: i32,
    pub stdout: String,
    pub stderr: String,
    pub duration_ms: u64,
    pub truncated: bool,
}

pub enum AgentUiEvent {
    RawPtyChunk(Vec<u8>),
    PromptDetected { prompt_type: String, summary: String },
    PromptCleared,
}

pub struct HostConfig {
    pub host: String,
    pub port: u16,
    pub username: String,
}

#[derive(Zeroize)]
pub struct AuthPayload {
    pub password: Option<String>,
    pub private_key_pem: Option<String>,
    pub passphrase: Option<String>,
}
