use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;

use super::types::{
    AgentConversationMessage, AgentEnvironment, AgentSessionInfo, AgentUiEvent, AuthPayload,
    CommandBlockResult, CommandStreamEvent, ConnectionState, HostConfig, HostKeyProbe,
    RiskCheckResult, SystemMetrics, TmuxSessionInfo,
};

pub async fn probe_host_key(host: String, port: u16) -> anyhow::Result<HostKeyProbe> {
    crate::ssh::probe_host_key(&host, port).await
}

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
    subscription_id: String,
    interval_secs: u64,
    metrics_sink: StreamSink<SystemMetrics>,
) -> anyhow::Result<()> {
    start_monitor_stream_ms(
        host_id,
        subscription_id,
        interval_secs.saturating_mul(1000),
        metrics_sink,
    )
    .await
}

pub async fn start_monitor_stream_ms(
    host_id: String,
    subscription_id: String,
    interval_ms: u64,
    metrics_sink: StreamSink<SystemMetrics>,
) -> anyhow::Result<()> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle
        .subscribe_monitor(subscription_id, interval_ms, metrics_sink)
        .await
}

pub async fn stop_monitor_stream(
    host_id: String,
    subscription_id: String,
) -> anyhow::Result<()> {
    let Some(handle) = crate::ssh::global_registry().get(&host_id) else {
        return Ok(());
    };
    handle.unsubscribe_monitor(subscription_id).await
}

pub async fn remove_host_session(host_id: String) -> anyhow::Result<()> {
    let Some(handle) = crate::ssh::global_registry().remove(&host_id) else {
        return Ok(());
    };
    let _ = handle.shutdown().await;
    Ok(())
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

pub async fn execute_command_stream(
    host_id: String,
    command: String,
    timeout_secs: u64,
    confirmed: bool,
    sink: StreamSink<CommandStreamEvent>,
) -> anyhow::Result<()> {
    crate::security::ensure_execution_allowed(&command, confirmed)?;
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.exec_stream(command, timeout_secs, sink).await
}

pub async fn host_fingerprint(host_id: String) -> anyhow::Result<Option<String>> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.fingerprint().await
}

pub async fn host_handshake_latency_ms(host_id: String) -> anyhow::Result<Option<u64>> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.handshake_latency_ms().await
}

pub async fn list_tmux_sessions(host_id: String) -> anyhow::Result<Vec<TmuxSessionInfo>> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    let command = crate::agent::build_list_sessions_command();
    let output = handle.exec(command, 10).await?;
    Ok(crate::agent::parse_list_sessions(&output.stdout))
}

pub async fn ensure_tmux_session(
    host_id: String,
    session_name: String,
    workdir: String,
) -> anyhow::Result<TmuxSessionInfo> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    let command = crate::agent::build_ensure_session_command(&session_name, &workdir);
    let output = handle.exec(command, 15).await?;
    if output.exit_code != 0 {
        anyhow::bail!(
            "failed to create tmux session: {}",
            output.stderr.trim()
        );
    }
    let sessions = {
        let list_command = crate::agent::build_list_sessions_command();
        let list_output = handle.exec(list_command, 10).await?;
        crate::agent::parse_list_sessions(&list_output.stdout)
    };
    Ok(sessions
        .into_iter()
        .find(|session| session.name == session_name)
        .unwrap_or(TmuxSessionInfo {
            name: session_name,
            attached: false,
            windows: 1,
        }))
}

fn agent_exec_error(label: &str, output: &CommandBlockResult) -> anyhow::Error {
    let detail = output.stderr.trim();
    if detail.is_empty() {
        anyhow::anyhow!("{label} failed (exit {})", output.exit_code)
    } else {
        anyhow::anyhow!("{label} failed (exit {}): {detail}", output.exit_code)
    }
}

pub async fn list_agent_sessions(
    host_id: String,
    source: String,
    limit: u32,
) -> anyhow::Result<Vec<AgentSessionInfo>> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    let mut effective_limit = limit.clamp(1, 500);
    loop {
        let command = crate::agent::build_list_agent_sessions_command(&source, effective_limit);
        let output = handle.exec(command, 40).await?;
        if output.exit_code != 0 {
            return Err(agent_exec_error("agent session probe", &output));
        }
        if output.truncated {
            if effective_limit > 1 {
                effective_limit = (effective_limit / 2).max(1);
                continue;
            }
            anyhow::bail!("agent session probe output exceeded 512 KiB even at limit 1");
        }
        return crate::agent::parse_agent_sessions(&output.stdout, effective_limit);
    }
}

pub async fn load_agent_conversation(
    host_id: String,
    source: String,
    session_id: String,
    limit: u32,
) -> anyhow::Result<Vec<AgentConversationMessage>> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    let mut effective_limit = limit.clamp(1, 200);
    loop {
        let command = crate::agent::build_load_conversation_command(
            &source,
            &session_id,
            effective_limit,
        );
        let output = handle.exec(command, 30).await?;
        if output.exit_code != 0 {
            return Err(agent_exec_error("agent conversation load", &output));
        }
        if output.truncated {
            if effective_limit > 1 {
                effective_limit = (effective_limit / 2).max(1);
                continue;
            }
            anyhow::bail!("agent conversation output exceeded 512 KiB even at limit 1");
        }
        return crate::agent::parse_agent_conversation(&output.stdout, effective_limit);
    }
}

pub async fn ensure_agent_tmux_session(
    host_id: String,
    source: String,
    session_id: String,
    directory: String,
) -> anyhow::Result<TmuxSessionInfo> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    let session_name = crate::agent::agent_tmux_session_name(&source, &session_id);
    let command =
        crate::agent::build_ensure_agent_session_command(&source, &session_id, &directory);
    let output = handle.exec(command, 15).await?;
    if output.exit_code != 0 {
        anyhow::bail!(
            "failed to open agent session in tmux: {}",
            output.stderr.trim()
        );
    }
    Ok(TmuxSessionInfo {
        name: session_name,
        attached: false,
        windows: 1,
    })
}

pub async fn probe_agent_environment(host_id: String) -> anyhow::Result<AgentEnvironment> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    let command = crate::agent::build_probe_environment_command();
    let output = handle.exec(command, 10).await?;
    Ok(crate::agent::parse_environment(&output.stdout))
}

pub async fn attach_agent_tmux(
    host_id: String,
    attachment_id: String,
    session_name: String,
    cols: u16,
    rows: u16,
    event_sink: StreamSink<AgentUiEvent>,
) -> anyhow::Result<()> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle
        .attach_agent(attachment_id, session_name, cols, rows, event_sink)
        .await
}

pub async fn detach_agent_tmux(
    host_id: String,
    attachment_id: String,
) -> anyhow::Result<()> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.detach_agent(attachment_id).await
}

pub async fn send_agent_input(
    host_id: String,
    attachment_id: String,
    data: Vec<u8>,
    use_bracketed_paste: bool,
) -> anyhow::Result<()> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle
        .send_agent_input(attachment_id, data, use_bracketed_paste)
        .await
}

pub async fn resize_agent_pty(
    host_id: String,
    attachment_id: String,
    cols: u16,
    rows: u16,
) -> anyhow::Result<()> {
    let handle = crate::ssh::global_registry()
        .get(&host_id)
        .ok_or_else(|| anyhow::anyhow!("host session has not been initialized"))?;
    handle.resize_agent(attachment_id, cols, rows).await
}
