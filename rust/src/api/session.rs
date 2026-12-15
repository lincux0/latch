use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;

use super::types::{
    AgentUiEvent, AuthPayload, CommandBlockResult, ConnectionState, HostConfig, RiskCheckResult,
    SystemMetrics,
};

pub async fn connect_host(
    host_id: String,
    config: HostConfig,
    auth: AuthPayload,
    state_sink: StreamSink<ConnectionState>,
) -> anyhow::Result<()> {
    let secret_auth = crate::security::SecretAuth::from(auth);
    let _ = (host_id, config, state_sink);
    drop(secret_auth);
    Err(anyhow::anyhow!("connect_host is not implemented yet"))
}

pub async fn probe_or_reconnect(host_id: String) -> anyhow::Result<ConnectionState> {
    let _ = host_id;
    Err(anyhow::anyhow!(
        "probe_or_reconnect is not implemented yet"
    ))
}

pub async fn start_monitor_stream(
    host_id: String,
    interval_secs: u64,
    metrics_sink: StreamSink<SystemMetrics>,
) -> anyhow::Result<()> {
    let _ = (host_id, interval_secs, metrics_sink);
    Err(anyhow::anyhow!(
        "start_monitor_stream is not implemented yet"
    ))
}

#[frb(sync)]
pub fn evaluate_command_risk(command: String) -> RiskCheckResult {
    crate::security::evaluate_command(&command)
}

pub async fn execute_command_block(
    host_id: String,
    command: String,
    timeout_secs: u64,
) -> anyhow::Result<CommandBlockResult> {
    let _ = (host_id, command, timeout_secs);
    Err(anyhow::anyhow!(
        "execute_command_block is not implemented yet"
    ))
}

pub async fn attach_agent_tmux(
    host_id: String,
    session_name: String,
    cols: u16,
    rows: u16,
    event_sink: StreamSink<AgentUiEvent>,
) -> anyhow::Result<()> {
    let _ = (host_id, session_name, cols, rows, event_sink);
    Err(anyhow::anyhow!("attach_agent_tmux is not implemented yet"))
}

pub async fn send_agent_input(
    host_id: String,
    data: Vec<u8>,
    use_bracketed_paste: bool,
) -> anyhow::Result<()> {
    let _ = (host_id, data, use_bracketed_paste);
    Err(anyhow::anyhow!("send_agent_input is not implemented yet"))
}

pub async fn resize_agent_pty(host_id: String, cols: u16, rows: u16) -> anyhow::Result<()> {
    let _ = (host_id, cols, rows);
    Err(anyhow::anyhow!("resize_agent_pty is not implemented yet"))
}
