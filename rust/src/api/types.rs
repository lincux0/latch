use zeroize::Zeroize;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ConnectionState {
    Disconnected,
    Connecting,
    Connected,
    Reconnecting { attempt: u32 },
    Failed { reason: String },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RiskLevel {
    SafeReadOnly,
    StateMutating,
    HighDanger,
}

#[derive(Debug, Clone)]
pub struct RiskCheckResult {
    pub level: RiskLevel,
    pub reason: String,
    pub matched_rule: Option<String>,
}

#[derive(Debug, Clone, PartialEq)]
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

#[derive(Debug, Clone)]
pub struct CommandBlockResult {
    pub command: String,
    pub exit_code: i32,
    pub stdout: String,
    pub stderr: String,
    pub duration_ms: u64,
    pub truncated: bool,
}

#[derive(Debug, Clone)]
pub enum CommandStreamEvent {
    Stdout(Vec<u8>),
    Stderr(Vec<u8>),
    Finished(CommandBlockResult),
    Failed(String),
}

#[derive(Debug, Clone)]
pub enum AgentUiEvent {
    Attached,
    RawPtyChunk(Vec<u8>),
    PromptDetected { prompt_type: String, summary: String },
    PromptCleared,
    OutputSummary { summary: String, diff: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HostKeyProbe {
    pub host: String,
    pub port: u16,
    pub fingerprint: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TmuxSessionInfo {
    pub name: String,
    pub attached: bool,
    pub windows: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentSessionInfo {
    pub id: String,
    pub title: String,
    pub directory: String,
    pub updated_at_ms: i64,
    pub source: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentToolCall {
    pub name: String,
    pub status: String,
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentWorkItem {
    pub kind: String,
    pub text: String,
    pub tool_name: String,
    pub tool_status: String,
    pub tool_detail: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentConversationMessage {
    pub id: String,
    pub role: String,
    pub text: String,
    pub reasoning: String,
    pub tool_calls: Vec<AgentToolCall>,
    pub work_items: Vec<AgentWorkItem>,
    pub timestamp_ms: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentEnvironment {
    pub tmux_path: Option<String>,
    pub shell: String,
    pub path: String,
}

#[derive(Debug, Clone)]
pub struct HostConfig {
    pub host: String,
    pub port: u16,
    pub username: String,
    pub known_host_fingerprint: Option<String>,
}

#[derive(Zeroize)]
pub struct AuthPayload {
    pub password: Option<String>,
    pub private_key_pem: Option<String>,
    pub passphrase: Option<String>,
}
