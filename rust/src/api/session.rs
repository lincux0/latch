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
    let auth = crate::security::SecretAuth::from(auth);
    let handle = crate::ssh::global_registry().get_or_create(&host_id, || {
        crate::ssh::spawn_session_actor(host_id.clone())
    });
    handle.connect(config, auth, state_sink).await?;
    Ok(())
}

pub async fn disconnect_host(host_id: String) -> anyhow::Result<()> {
    let Some(handle) = crate::ssh::global_registry().get(&host_id) else {
        return Ok(());
    };
    handle.disconnect().await
}

pub async fn reconnect_host(host_id: String) -> anyhow::Result<ConnectionState> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.reconnect().await
}

pub async fn probe_or_reconnect(host_id: String) -> anyhow::Result<ConnectionState> {
    reconnect_host(host_id).await
}

pub async fn start_monitor_stream(
    host_id: String,
    interval_secs: u64,
    metrics_sink: StreamSink<SystemMetrics>,
) -> anyhow::Result<()> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.subscribe_monitor(interval_secs, metrics_sink).await
}

#[frb(sync)]
pub fn evaluate_command_risk(command: String) -> RiskCheckResult {
    crate::security::evaluate_command(&command)
}

pub async fn execute_command_block(
    host_id: String,
    command: String,
    timeout_secs: u64,
    confirmed: bool,
) -> anyhow::Result<CommandBlockResult> {
    crate::security::ensure_execution_allowed(&command, confirmed)?;
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.exec(command, timeout_secs).await
}

pub async fn host_fingerprint(host_id: String) -> anyhow::Result<Option<String>> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.fingerprint().await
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
