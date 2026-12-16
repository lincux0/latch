use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::{anyhow, bail, Result};
use russh::client::{
    self, AuthResult, Config as RusshConfig, DisconnectReason, Handle, Handler,
    KeyboardInteractiveAuthResponse,
};
use russh::keys::{
    decode_secret_key, HashAlg, PrivateKeyWithHashAlg, PublicKeyOrCertificate,
};
use russh::{Disconnect, MethodKind};
use tokio::sync::{mpsc, oneshot, watch, Semaphore};
use tokio::task::JoinHandle;
use tokio::time::{Instant, timeout};

use crate::agent::{
    build_attach_command, clamp_rows, clamp_virtual_width, spawn_agent_pty, AgentPtyCommand,
};
use crate::api::types::{
    AgentUiEvent, CommandBlockResult, ConnectionState, HostConfig, HostKeyProbe, SystemMetrics,
};
use crate::frb_generated::StreamSink;
use crate::monitor::{parse_sample, MonitorCalculator, MONITOR_SAMPLE_SCRIPT};
use crate::security::SecretAuth;

use super::exec::execute_command;
use super::hostkey::{
    fingerprint_of, host_key_allows_authentication, verify_host_key, HostKeyVerdict,
};
use super::state::{ConnectionFsm, ReconnectGate, ReconnectPolicy};

const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
const AUTH_TIMEOUT: Duration = Duration::from_secs(15);
const PROBE_TIMEOUT: Duration = Duration::from_millis(800);
const MONITOR_EXEC_TIMEOUT: Duration = Duration::from_secs(5);
const KEEPALIVE_INTERVAL: Duration = Duration::from_secs(15);
const MAX_CONCURRENT_EXEC_TASKS: usize = 4;

#[derive(Debug)]
enum BackendEvent {
    Disconnected {
        generation: u64,
        reason: String,
    },
    MonitorFinished {
        generation: u64,
        result: std::result::Result<CommandBlockResult, String>,
        closed: bool,
    },
}

struct ClientHandler {
    expected_fingerprint: Option<String>,
    observed_tx: watch::Sender<Option<String>>,
    event_tx: mpsc::UnboundedSender<BackendEvent>,
    generation: u64,
}

impl Handler for ClientHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &PublicKeyOrCertificate,
    ) -> Result<bool, Self::Error> {
        let observed = fingerprint_of(&server_public_key.public_key());
        let _ = self.observed_tx.send(Some(observed.clone()));
        Ok(host_key_allows_authentication(
            self.expected_fingerprint.as_deref(),
            &observed,
        ))
    }

    async fn disconnected(
        &mut self,
        reason: DisconnectReason<Self::Error>,
    ) -> Result<(), Self::Error> {
        let reason = match reason {
            DisconnectReason::ReceivedDisconnect(_) => "remote disconnected".to_owned(),
            DisconnectReason::Error(error) => format!("transport error: {error:?}"),
        };
        let _ = self.event_tx.send(BackendEvent::Disconnected {
            generation: self.generation,
            reason,
        });
        Ok(())
    }
}

struct MonitorSink {
    id: String,
    sink: StreamSink<SystemMetrics>,
}

struct MonitorState {
    interval: Duration,
    next_tick: Instant,
    calculator: MonitorCalculator,
    sinks: Vec<MonitorSink>,
    in_flight: bool,
}

pub(crate) enum SessionCommand {
    Connect {
        config: HostConfig,
        auth: SecretAuth,
        state_sink: StreamSink<ConnectionState>,
        reply: oneshot::Sender<Result<ConnectionState>>,
    },
    Disconnect {
        reply: oneshot::Sender<Result<()>>,
    },
    Reconnect {
        reply: oneshot::Sender<Result<ConnectionState>>,
    },
    Exec {
        command: String,
        timeout_secs: u64,
        reply: oneshot::Sender<Result<CommandBlockResult>>,
    },
    SubscribeMonitor {
        subscription_id: String,
        interval_ms: u64,
        sink: StreamSink<SystemMetrics>,
        reply: oneshot::Sender<Result<()>>,
    },
    UnsubscribeMonitor {
        subscription_id: String,
        reply: oneshot::Sender<Result<()>>,
    },
    Shutdown {
        reply: oneshot::Sender<Result<()>>,
    },
    AttachAgent {
        attachment_id: String,
        session_name: String,
        cols: u16,
        rows: u16,
        event_sink: StreamSink<AgentUiEvent>,
        reply: oneshot::Sender<Result<()>>,
    },
    DetachAgent {
        attachment_id: String,
        reply: oneshot::Sender<Result<()>>,
    },
    SendAgentInput {
        attachment_id: String,
        data: Vec<u8>,
        use_bracketed_paste: bool,
        reply: oneshot::Sender<Result<()>>,
    },
    ResizeAgent {
        attachment_id: String,
        cols: u16,
        rows: u16,
        reply: oneshot::Sender<Result<()>>,
    },
    Fingerprint {
        reply: oneshot::Sender<Option<String>>,
    },
    HandshakeLatency {
        reply: oneshot::Sender<Option<u64>>,
    },
}

struct AgentAttachment {
    id: String,
    control: mpsc::Sender<AgentPtyCommand>,
}

struct SessionActor {
    commands: mpsc::Receiver<SessionCommand>,
    event_tx: mpsc::UnboundedSender<BackendEvent>,
    events: mpsc::UnboundedReceiver<BackendEvent>,
    fsm: ConnectionFsm,
    policy: ReconnectPolicy,
    gate: ReconnectGate,
    handle: Option<Arc<Handle<ClientHandler>>>,
    exec_semaphore: Arc<Semaphore>,
    exec_tasks: Vec<JoinHandle<()>>,
    monitor_task: Option<JoinHandle<()>>,
    shutdown_requested: bool,
    #[cfg(test)]
    test_exec_pending: bool,
    config: Option<HostConfig>,
    auth: Option<SecretAuth>,
    fingerprint: Option<String>,
    last_handshake_ms: Option<u64>,
    generation: u64,
    state_sinks: Vec<StreamSink<ConnectionState>>,
    retry_at: Option<Instant>,
    monitor: Option<MonitorState>,
    agent: Option<AgentAttachment>,
}

impl SessionActor {
    fn new(
        commands: mpsc::Receiver<SessionCommand>,
        event_tx: mpsc::UnboundedSender<BackendEvent>,
        events: mpsc::UnboundedReceiver<BackendEvent>,
    ) -> Self {
        Self {
            commands,
            event_tx,
            events,
            fsm: ConnectionFsm::default(),
            policy: ReconnectPolicy::default(),
            gate: ReconnectGate::default(),
            handle: None,
            exec_semaphore: Arc::new(Semaphore::new(MAX_CONCURRENT_EXEC_TASKS)),
            exec_tasks: Vec::new(),
            monitor_task: None,
            shutdown_requested: false,
            #[cfg(test)]
            test_exec_pending: false,
            config: None,
            auth: None,
            fingerprint: None,
            last_handshake_ms: None,
            generation: 0,
            state_sinks: Vec::new(),
            retry_at: None,
            monitor: None,
            agent: None,
        }
    }

    async fn run(mut self) {
        loop {
            self.exec_tasks.retain(|task| !task.is_finished());
            let retry_deadline = self.retry_at.unwrap_or_else(far_future);
            let monitor_deadline = self
                .monitor
                .as_ref()
                .filter(|monitor| !monitor.in_flight)
                .map(|monitor| monitor.next_tick)
                .unwrap_or_else(far_future);

            tokio::select! {
                command = self.commands.recv() => {
                    let Some(command) = command else {
                        self.abort_background_tasks();
                        break;
                    };
                    self.handle_command(command).await;
                    if self.shutdown_requested {
                        self.abort_background_tasks();
                        break;
                    }
                }
                event = self.events.recv() => {
                    if let Some(event) = event {
                        self.handle_backend_event(event);
                    }
                }
                _ = tokio::time::sleep_until(retry_deadline), if self.retry_at.is_some() => {
                    self.retry_at = None;
                    self.auto_reconnect().await;
                }
                _ = tokio::time::sleep_until(monitor_deadline), if self.monitor_active() => {
                    self.poll_monitor();
                }
            }
        }
    }

    async fn handle_command(&mut self, command: SessionCommand) {
        match command {
            SessionCommand::Connect {
                config,
                auth,
                state_sink,
                reply,
            } => {
                let current = self.fsm.state().clone();
                if matches!(
                    current,
                    ConnectionState::Connected
                        | ConnectionState::Connecting
                        | ConnectionState::Reconnecting { .. }
                ) {
                    self.state_sinks.push(state_sink);
                    self.publish_state();
                    let _ = reply.send(Ok(current));
                    return;
                }

                self.abort_background_tasks();
                self.config = Some(config);
                self.auth = Some(auth);
                self.fsm.begin_connect();
                self.state_sinks.push(state_sink);
                self.publish_state();

                match self.attempt_connect().await {
                    Ok(()) => {
                        self.record_connected();
                        let _ = reply.send(Ok(self.fsm.state().clone()));
                    }
                    Err(error) => {
                        self.fsm.fail_initial(format!("{error:#}"));
                        self.auth = None;
                        self.publish_state();
                        let _ = reply.send(Err(error));
                    }
                }
            }
            SessionCommand::Disconnect { reply } => {
                self.abort_background_tasks();
                if let Some(handle) = self.handle.take() {
                    let _ = handle
                        .disconnect(Disconnect::ByApplication, "user disconnect", "en")
                        .await;
                }
                self.generation = self.generation.wrapping_add(1);
                self.config = None;
                self.auth = None;
                self.fingerprint = None;
                self.last_handshake_ms = None;
                self.monitor = None;
                self.agent = None;
                self.retry_at = None;
                self.gate.finish();
                self.fsm.on_disconnect();
                self.publish_state();
                let _ = reply.send(Ok(()));
            }
            SessionCommand::Shutdown { reply } => {
                self.abort_background_tasks();
                if let Some(handle) = self.handle.take() {
                    let _ = handle
                        .disconnect(Disconnect::ByApplication, "host removed", "en")
                        .await;
                }
                self.generation = self.generation.wrapping_add(1);
                self.config = None;
                self.auth = None;
                self.fingerprint = None;
                self.last_handshake_ms = None;
                self.monitor = None;
                self.agent = None;
                self.retry_at = None;
                self.gate.finish();
                self.fsm.on_disconnect();
                self.publish_state();
                self.shutdown_requested = true;
                let _ = reply.send(Ok(()));
            }
            SessionCommand::Reconnect { reply } => {
                let result = self.reconnect().await;
                let _ = reply.send(result);
            }
            SessionCommand::Exec {
                command,
                timeout_secs,
                reply,
            } => {
                self.spawn_exec(command, timeout_secs, reply);
            }
            SessionCommand::SubscribeMonitor {
                subscription_id,
                interval_ms,
                sink,
                reply,
            } => {
                let result = self.subscribe_monitor(subscription_id, interval_ms, sink);
                let _ = reply.send(result);
            }
            SessionCommand::UnsubscribeMonitor {
                subscription_id,
                reply,
            } => {
                let result = self.unsubscribe_monitor(&subscription_id);
                let _ = reply.send(result);
            }
            SessionCommand::AttachAgent {
                attachment_id,
                session_name,
                cols,
                rows,
                event_sink,
                reply,
            } => {
                let result = self
                    .attach_agent(attachment_id, session_name, cols, rows, event_sink)
                    .await;
                let _ = reply.send(result);
            }
            SessionCommand::DetachAgent {
                attachment_id,
                reply,
            } => {
                let result = self.detach_agent(&attachment_id);
                let _ = reply.send(result);
            }
            SessionCommand::SendAgentInput {
                attachment_id,
                data,
                use_bracketed_paste,
                reply,
            } => {
                let result = self
                    .send_agent_input(&attachment_id, data, use_bracketed_paste)
                    .await;
                let _ = reply.send(result);
            }
            SessionCommand::ResizeAgent {
                attachment_id,
                cols,
                rows,
                reply,
            } => {
                let result = self.resize_agent(&attachment_id, cols, rows).await;
                let _ = reply.send(result);
            }
            SessionCommand::Fingerprint { reply } => {
                let _ = reply.send(self.fingerprint.clone());
            }
            SessionCommand::HandshakeLatency { reply } => {
                let _ = reply.send(self.last_handshake_ms);
            }
        }
    }

    fn handle_backend_event(&mut self, event: BackendEvent) {
        match event {
            BackendEvent::Disconnected { generation, reason } => {
                if generation != self.generation {
                    return;
                }
                if matches!(self.fsm.state(), ConnectionState::Connected) {
                    self.mark_lost(&reason);
                    self.retry_at =
                        Some(Instant::now() + self.policy.delay_for_attempt(1));
                }
            }
            BackendEvent::MonitorFinished {
                generation,
                result,
                closed,
            } => {
                if generation != self.generation {
                    return;
                }
                if let Some(monitor) = self.monitor.as_mut() {
                    monitor.in_flight = false;
                    monitor.next_tick = Instant::now() + monitor.interval;
                }
                if !matches!(self.fsm.state(), ConnectionState::Connected) {
                    return;
                }
                match result {
                    Ok(output) => match parse_sample(&output.stdout) {
                        Ok(sample) => {
                            let metrics = self
                                .monitor
                                .as_mut()
                                .map(|monitor| monitor.calculator.ingest(now_ms(), &sample));
                            if let (Some(metrics), Some(monitor)) =
                                (metrics, self.monitor.as_mut())
                            {
                                monitor
                                    .sinks
                                    .retain(|sink| sink.sink.add(metrics.clone()).is_ok());
                            }
                            let empty = self
                                .monitor
                                .as_ref()
                                .map(|monitor| monitor.sinks.is_empty())
                                .unwrap_or(false);
                            if empty {
                                self.monitor = None;
                                if let Some(task) = self.monitor_task.take() {
                                    task.abort();
                                }
                            }
                        }
                        Err(error) => {
                            self.broadcast_monitor_error(format!("monitor parse failed: {error}"));
                        }
                    },
                    Err(error) => {
                        self.broadcast_monitor_error(error.clone());
                        if closed {
                            self.mark_lost(&format!("monitor exec failed: {error}"));
                            self.retry_at =
                                Some(Instant::now() + self.policy.delay_for_attempt(1));
                        }
                    }
                }
            }
        }
    }

    fn broadcast_monitor_error(&mut self, error: String) {
        if let Some(monitor) = self.monitor.as_mut() {
            monitor
                .sinks
                .retain(|sink| sink.sink.add_error(error.clone()).is_ok());
        }
        let empty = self
            .monitor
            .as_ref()
            .map(|monitor| monitor.sinks.is_empty())
            .unwrap_or(false);
        if empty {
            self.monitor = None;
            if let Some(task) = self.monitor_task.take() {
                task.abort();
            }
        }
    }

    async fn reconnect(&mut self) -> Result<ConnectionState> {
        match self.fsm.state() {
            ConnectionState::Connected => {
                if self.probe().await {
                    return Ok(self.fsm.state().clone());
                }
                self.mark_lost("keepalive probe failed");
                return self.attempt_foreground_reconnect().await;
            }
            ConnectionState::Disconnected | ConnectionState::Failed { .. } => {
                if self.auth.is_none() || self.config.is_none() {
                    bail!("credentials unavailable; call connect_host again");
                }
                if !self.gate.try_begin() {
                    return Ok(self.fsm.state().clone());
                }
                self.fsm.begin_reconnect();
                self.publish_state();
                self.attempt_foreground_reconnect().await
            }
            ConnectionState::Connecting | ConnectionState::Reconnecting { .. } => {
                // Coalesce concurrent reconnect requests into the active loop.
                Ok(self.fsm.state().clone())
            }
        }
    }

    async fn attempt_foreground_reconnect(&mut self) -> Result<ConnectionState> {
        self.retry_at = None;
        match self.attempt_connect().await {
            Ok(()) => {
                self.record_connected();
                Ok(self.fsm.state().clone())
            }
            Err(error) => {
                self.record_retry_failure(error);
                Ok(self.fsm.state().clone())
            }
        }
    }

    async fn auto_reconnect(&mut self) {
        if !self.gate.is_active() {
            let _ = self.gate.try_begin();
        }
        match self.attempt_connect().await {
            Ok(()) => self.record_connected(),
            Err(error) => self.record_retry_failure(error),
        }
    }

    async fn attempt_connect(&mut self) -> Result<()> {
        let config = self
            .config
            .clone()
            .ok_or_else(|| anyhow!("host config is not available"))?;

        self.abort_background_tasks();
        self.handle = None;
        self.generation = self.generation.wrapping_add(1);
        let generation = self.generation;

        let handshake_started = Instant::now();
        let (handle, observed) = {
            let auth = self
                .auth
                .as_ref()
                .ok_or_else(|| anyhow!("credentials are not available"))?;
            establish_connection(
                &config,
                auth,
                self.event_tx.clone(),
                generation,
            )
            .await?
        };
        self.last_handshake_ms = Some(handshake_started.elapsed().as_millis() as u64);

        self.fingerprint = Some(observed);

        self.handle = Some(Arc::new(handle));
        Ok(())
    }

    fn spawn_exec(
        &mut self,
        command: String,
        timeout_secs: u64,
        reply: oneshot::Sender<Result<CommandBlockResult>>,
    ) {
        if !matches!(self.fsm.state(), ConnectionState::Connected) {
            let _ = reply.send(Err(anyhow!("host is not connected")));
            return;
        }
        let event_tx = self.event_tx.clone();
        let generation = self.generation;
        let semaphore = Arc::clone(&self.exec_semaphore);
        #[cfg(test)]
        if self.test_exec_pending {
            let task = tokio::spawn(async move {
                let Ok(_permit) = semaphore.acquire_owned().await else {
                    let _ = reply.send(Err(anyhow!("command executor stopped")));
                    return;
                };
                std::future::pending::<()>().await;
                drop((reply, event_tx, generation));
            });
            self.exec_tasks.push(task);
            return;
        }
        let Some(handle) = self.handle.clone() else {
            let _ = reply.send(Err(anyhow!("SSH handle is not available")));
            return;
        };
        let timeout = Duration::from_secs(timeout_secs.clamp(1, 300));
        let task = tokio::spawn(async move {
            let Ok(_permit) = semaphore.acquire_owned().await else {
                let _ = reply.send(Err(anyhow!("command executor stopped")));
                return;
            };
            let result = execute_command(handle.as_ref(), command, timeout).await;
            let closed = handle.is_closed();
            if closed {
                let _ = event_tx.send(BackendEvent::Disconnected {
                    generation,
                    reason: "exec channel lost".to_owned(),
                });
            }
            let _ = reply.send(result);
        });
        self.exec_tasks.push(task);
    }

    fn subscribe_monitor(
        &mut self,
        subscription_id: String,
        interval_ms: u64,
        sink: StreamSink<SystemMetrics>,
    ) -> Result<()> {
        if subscription_id.trim().is_empty() {
            bail!("monitor subscription id is empty");
        }
        if !matches!(self.fsm.state(), ConnectionState::Connected) {
            bail!("host is not connected");
        }
        let interval = Duration::from_millis(interval_ms.clamp(100, 60_000));
        let next_tick = Instant::now() + interval;
        if let Some(monitor) = self.monitor.as_mut() {
            monitor.interval = interval;
            monitor.next_tick = next_tick;
            monitor.sinks.push(MonitorSink {
                id: subscription_id,
                sink,
            });
        } else {
            self.monitor = Some(MonitorState {
                interval,
                next_tick,
                calculator: MonitorCalculator::new(),
                sinks: vec![MonitorSink {
                    id: subscription_id,
                    sink,
                }],
                in_flight: false,
            });
        }
        Ok(())
    }

    fn unsubscribe_monitor(&mut self, subscription_id: &str) -> Result<()> {
        if let Some(monitor) = self.monitor.as_mut() {
            monitor.sinks.retain(|sink| sink.id != subscription_id);
            if monitor.sinks.is_empty() {
                self.monitor = None;
                if let Some(task) = self.monitor_task.take() {
                    task.abort();
                }
            }
        }
        Ok(())
    }

    fn monitor_active(&self) -> bool {
        self.monitor.is_some() && matches!(self.fsm.state(), ConnectionState::Connected)
    }

    async fn attach_agent(
        &mut self,
        attachment_id: String,
        session_name: String,
        cols: u16,
        rows: u16,
        event_sink: StreamSink<AgentUiEvent>,
    ) -> Result<()> {
        if attachment_id.trim().is_empty() {
            bail!("agent attachment id is empty");
        }
        if !matches!(self.fsm.state(), ConnectionState::Connected) {
            bail!("host is not connected");
        }
        let handle = self
            .handle
            .as_ref()
            .ok_or_else(|| anyhow!("SSH handle is not available"))?;
        let cols = clamp_virtual_width(cols);
        let rows = clamp_rows(rows);
        let channel = handle
            .channel_open_session()
            .await
            .map_err(|error| anyhow!("failed to open PTY channel: {error:?}"))?;

        if let Err(error) = channel
            .request_pty(
                true,
                "xterm-256color",
                cols as u32,
                rows as u32,
                0,
                0,
                &[],
            )
            .await
        {
            let _ = channel.close().await;
            bail!("failed to request PTY: {error:?}");
        }

        let command = build_attach_command(&session_name);
        if let Err(error) = channel.exec(true, command.as_bytes().to_vec()).await {
            let _ = channel.close().await;
            bail!("failed to attach tmux: {error:?}");
        }

        let control = spawn_agent_pty(channel, cols, rows, event_sink);
        if let Some(old) = self.agent.take() {
            let _ = old.control.try_send(AgentPtyCommand::Close);
        }
        self.agent = Some(AgentAttachment {
            id: attachment_id,
            control,
        });
        Ok(())
    }

    fn detach_agent(&mut self, attachment_id: &str) -> Result<()> {
        if self
            .agent
            .as_ref()
            .map(|agent| agent.id == attachment_id)
            .unwrap_or(false)
        {
            if let Some(old) = self.agent.take() {
                let _ = old.control.try_send(AgentPtyCommand::Close);
            }
        }
        Ok(())
    }

    async fn send_agent_input(
        &mut self,
        attachment_id: &str,
        data: Vec<u8>,
        use_bracketed_paste: bool,
    ) -> Result<()> {
        let agent = self
            .agent
            .as_ref()
            .ok_or_else(|| anyhow!("agent PTY is not attached"))?;
        if agent.id != attachment_id {
            bail!("agent attachment is no longer current");
        }
        agent
            .control
            .send(AgentPtyCommand::Input {
                data,
                use_bracketed_paste,
            })
            .await
            .map_err(|_| anyhow!("agent PTY task stopped"))
    }

    async fn resize_agent(
        &mut self,
        attachment_id: &str,
        cols: u16,
        rows: u16,
    ) -> Result<()> {
        let agent = self
            .agent
            .as_ref()
            .ok_or_else(|| anyhow!("agent PTY is not attached"))?;
        if agent.id != attachment_id {
            bail!("agent attachment is no longer current");
        }
        agent
            .control
            .send(AgentPtyCommand::Resize {
                cols: clamp_virtual_width(cols),
                rows: clamp_rows(rows),
            })
            .await
            .map_err(|_| anyhow!("agent PTY task stopped"))
    }

    fn poll_monitor(&mut self) {
        if self.monitor.is_none() {
            return;
        }
        if self
            .monitor
            .as_ref()
            .map(|monitor| monitor.in_flight)
            .unwrap_or(false)
        {
            return;
        }
        let Some(handle) = self.handle.clone() else {
            return;
        };
        if let Some(monitor) = self.monitor.as_mut() {
            monitor.in_flight = true;
        }
        let event_tx = self.event_tx.clone();
        let generation = self.generation;
        let semaphore = Arc::clone(&self.exec_semaphore);
        let task = tokio::spawn(async move {
            let result = match semaphore.acquire_owned().await {
                Ok(_permit) => execute_command(
                    handle.as_ref(),
                    MONITOR_SAMPLE_SCRIPT.to_owned(),
                    MONITOR_EXEC_TIMEOUT,
                )
                .await
                .map_err(|error| format!("{error:#}")),
                Err(_) => Err("monitor executor stopped".to_owned()),
            };
            let closed = handle.is_closed();
            let _ = event_tx.send(BackendEvent::MonitorFinished {
                generation,
                result,
                closed,
            });
        });
        self.monitor_task = Some(task);
    }

    fn abort_background_tasks(&mut self) {
        for task in self.exec_tasks.drain(..) {
            task.abort();
        }
        if let Some(task) = self.monitor_task.take() {
            task.abort();
        }
        if let Some(monitor) = self.monitor.as_mut() {
            monitor.in_flight = false;
        }
    }

    async fn probe(&self) -> bool {
        let Some(handle) = self.handle.as_ref() else {
            return false;
        };
        if handle.is_closed() {
            return false;
        }
        matches!(
            timeout(PROBE_TIMEOUT, handle.send_ping()).await,
            Ok(Ok(()))
        )
    }

    fn mark_lost(&mut self, reason: &str) {
        if !matches!(self.fsm.state(), ConnectionState::Connected) {
            return;
        }
        let _ = reason;
        self.abort_background_tasks();
        self.handle = None;
        self.agent = None;
        self.generation = self.generation.wrapping_add(1);
        self.fsm.begin_reconnect();
        let _ = self.gate.try_begin();
        self.retry_at = None;
        self.publish_state();
    }

    fn record_connected(&mut self) {
        self.fsm.on_connected();
        self.gate.finish();
        self.retry_at = None;
        if let Some(monitor) = self.monitor.as_mut() {
            monitor.next_tick = Instant::now() + monitor.interval;
        }
        self.publish_state();
    }

    fn record_retry_failure(&mut self, error: anyhow::Error) {
        if let Some(delay) = self
            .fsm
            .note_retry_failure(&self.policy, format!("{error:#}"))
        {
            self.retry_at = Some(Instant::now() + delay);
        } else {
            self.retry_at = None;
            self.gate.finish();
            self.auth = None;
        }
        self.publish_state();
    }

    fn publish_state(&mut self) {
        let state = self.fsm.state().clone();
        self.state_sinks
            .retain(|sink| sink.add(state.clone()).is_ok());
    }
}

async fn establish_connection(
    config: &HostConfig,
    auth: &SecretAuth,
    event_tx: mpsc::UnboundedSender<BackendEvent>,
    generation: u64,
) -> Result<(Handle<ClientHandler>, String)> {
    let (observed_tx, observed_rx) = watch::channel(None);
    let handler = ClientHandler {
        expected_fingerprint: config.known_host_fingerprint.clone(),
        observed_tx,
        event_tx,
        generation,
    };
    let ssh_config = Arc::new(RusshConfig {
        keepalive_interval: Some(KEEPALIVE_INTERVAL),
        keepalive_max: 3,
        nodelay: true,
        ..Default::default()
    });

    let connect_result = timeout(
        CONNECT_TIMEOUT,
        client::connect(
            ssh_config,
            (config.host.as_str(), config.port),
            handler,
        ),
    )
    .await
    .map_err(|_| anyhow!("SSH connect timed out after {}s", CONNECT_TIMEOUT.as_secs()))?;

    let mut handle = match connect_result {
        Ok(handle) => handle,
        Err(error) => {
            let observed = observed_rx
                .borrow()
                .clone()
                .map(|value| value.trim().to_owned())
                .filter(|value| !value.is_empty());
            if let Some(observed) = observed.as_deref() {
                match verify_host_key(config.known_host_fingerprint.as_deref(), observed) {
                    HostKeyVerdict::Trusted => {}
                    HostKeyVerdict::FirstUse => bail!(
                        "host key is not trusted: {observed}; confirm fingerprint before connecting"
                    ),
                    HostKeyVerdict::Changed { expected, .. } => bail!(
                        "host key changed: expected {expected}, observed {observed}; connection blocked"
                    ),
                }
            }
            bail!("SSH connect failed: {error:?}");
        }
    };

    let observed = observed_rx
        .borrow()
        .clone()
        .map(|value| value.trim().to_owned())
        .filter(|value| !value.is_empty())
        .ok_or_else(|| anyhow!("server host key fingerprint is unavailable"))?;
    match verify_host_key(config.known_host_fingerprint.as_deref(), &observed) {
        HostKeyVerdict::Trusted => {}
        HostKeyVerdict::FirstUse => bail!(
            "host key is not trusted: {observed}; confirm fingerprint before connecting"
        ),
        HostKeyVerdict::Changed { expected, .. } => bail!(
            "host key changed: expected {expected}, observed {observed}; connection blocked"
        ),
    }

    let authenticated = timeout(
        AUTH_TIMEOUT,
        authenticate(&mut handle, &config.username, auth),
    )
    .await
    .map_err(|_| anyhow!("SSH authentication timed out"))??;
    let _ = authenticated;

    Ok((handle, observed))
}

async fn authenticate(
    handle: &mut Handle<ClientHandler>,
    username: &str,
    auth: &SecretAuth,
) -> Result<()> {
    if let Some(private_key_pem) = auth.private_key_pem() {
        let key = decode_secret_key(private_key_pem, auth.passphrase())
            .map_err(|error| anyhow!("failed to decode private key: {error:?}"))?;
        let key = PrivateKeyWithHashAlg::new(Arc::new(key), Some(HashAlg::Sha256));
        let result = handle
            .authenticate_publickey(username, key)
            .await
            .map_err(|error| anyhow!("public-key authentication failed: {error:?}"))?;
        if result.success() {
            return Ok(());
        }
        if let Some(password) = auth.password() {
            return authenticate_with_password(handle, username, password).await;
        }
        bail!("SSH public-key authentication was rejected by the server");
    }

    if let Some(password) = auth.password() {
        return authenticate_with_password(handle, username, password).await;
    }

    bail!("no password or private key was provided");
}

async fn authenticate_with_password(
    handle: &mut Handle<ClientHandler>,
    username: &str,
    password: &str,
) -> Result<()> {
    let result = handle
        .authenticate_password(username, password)
        .await
        .map_err(|error| anyhow!("password authentication failed: {error:?}"))?;
    if result.success() {
        return Ok(());
    }

    let keyboard_interactive_offered = matches!(
        &result,
        AuthResult::Failure {
            remaining_methods,
            ..
        } if remaining_methods.contains(&MethodKind::KeyboardInteractive)
    );
    if keyboard_interactive_offered
        && authenticate_keyboard_interactive(handle, username, password).await?
    {
        return Ok(());
    }

    if keyboard_interactive_offered {
        bail!(
            "SSH authentication was rejected by the server (password and keyboard-interactive failed)"
        );
    }
    bail!("SSH authentication was rejected by the server (password authentication is disabled or credentials are invalid)");
}

async fn authenticate_keyboard_interactive(
    handle: &mut Handle<ClientHandler>,
    username: &str,
    password: &str,
) -> Result<bool> {
    let mut response = handle
        .authenticate_keyboard_interactive_start(username, None::<String>)
        .await
        .map_err(|error| anyhow!("keyboard-interactive start failed: {error:?}"))?;

    for _ in 0..4 {
        match response {
            KeyboardInteractiveAuthResponse::Success => return Ok(true),
            KeyboardInteractiveAuthResponse::Failure { .. } => return Ok(false),
            KeyboardInteractiveAuthResponse::InfoRequest { prompts, .. } => {
                let responses = keyboard_interactive_responses(&prompts, username, password);
                response = handle
                    .authenticate_keyboard_interactive_respond(responses)
                    .await
                    .map_err(|error| anyhow!("keyboard-interactive response failed: {error:?}"))?;
            }
        }
    }
    Ok(false)
}

fn keyboard_interactive_responses(
    prompts: &[russh::client::Prompt],
    username: &str,
    password: &str,
) -> Vec<String> {
    prompts
        .iter()
        .map(|prompt| {
            let lower = prompt.prompt.to_ascii_lowercase();
            if prompt.echo {
                if lower.contains("user") || lower.contains("login") {
                    username.to_owned()
                } else {
                    String::new()
                }
            } else if lower.contains("password") || lower.contains("passcode") {
                password.to_owned()
            } else {
                String::new()
            }
        })
        .collect()
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_millis() as i64)
        .unwrap_or(0)
}

fn far_future() -> Instant {
    Instant::now() + Duration::from_secs(86_400)
}

struct HostKeyProbeHandler {
    observed_tx: watch::Sender<Option<String>>,
}

impl Handler for HostKeyProbeHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &PublicKeyOrCertificate,
    ) -> Result<bool, Self::Error> {
        let observed = fingerprint_of(&server_public_key.public_key());
        let _ = self.observed_tx.send(Some(observed));
        Ok(true)
    }

    async fn disconnected(
        &mut self,
        _reason: DisconnectReason<Self::Error>,
    ) -> Result<(), Self::Error> {
        Ok(())
    }
}

/// Performs an SSH key exchange without authentication to obtain the server host key.
pub async fn probe_host_key(host: &str, port: u16) -> Result<HostKeyProbe> {
    let host = host.trim();
    if host.is_empty() {
        bail!("host is empty");
    }
    if port == 0 {
        bail!("invalid SSH port");
    }
    let (observed_tx, observed_rx) = watch::channel(None);
    let ssh_config = Arc::new(RusshConfig {
        keepalive_interval: Some(KEEPALIVE_INTERVAL),
        keepalive_max: 3,
        nodelay: true,
        ..Default::default()
    });
    let connect_result = timeout(
        CONNECT_TIMEOUT,
        client::connect(
            ssh_config,
            (host, port),
            HostKeyProbeHandler { observed_tx },
        ),
    )
    .await
    .map_err(|_| anyhow!("SSH connect timed out after {}s", CONNECT_TIMEOUT.as_secs()))?;
    let handle = connect_result.map_err(|error| anyhow!("SSH handshake failed: {error:?}"))?;
    let fingerprint = observed_rx
        .borrow()
        .clone()
        .map(|value| value.trim().to_owned())
        .filter(|value| !value.is_empty())
        .ok_or_else(|| anyhow!("server did not present a host key"))?;
    let _ = handle
        .disconnect(Disconnect::ByApplication, "host key probe complete", "en")
        .await;
    Ok(HostKeyProbe {
        host: host.to_owned(),
        port,
        fingerprint,
    })
}

static NEXT_HANDLE_ID: AtomicU64 = AtomicU64::new(1);

#[derive(Clone)]
pub struct SessionHandle {
    id: u64,
    tx: mpsc::Sender<SessionCommand>,
}

impl SessionHandle {
    pub(crate) fn new(tx: mpsc::Sender<SessionCommand>) -> Self {
        Self {
            id: NEXT_HANDLE_ID.fetch_add(1, Ordering::Relaxed),
            tx,
        }
    }

    #[cfg(test)]
    pub(crate) fn dummy() -> Self {
        let (tx, _rx) = mpsc::channel(1);
        Self::new(tx)
    }

    pub fn id(&self) -> u64 {
        self.id
    }

    pub async fn connect(
        &self,
        config: HostConfig,
        auth: SecretAuth,
        state_sink: StreamSink<ConnectionState>,
    ) -> Result<ConnectionState> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::Connect {
                config,
                auth,
                state_sink,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn disconnect(&self) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::Disconnect { reply })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn reconnect(&self) -> Result<ConnectionState> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::Reconnect { reply })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn exec(&self, command: String, timeout_secs: u64) -> Result<CommandBlockResult> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::Exec {
                command,
                timeout_secs,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn subscribe_monitor(
        &self,
        subscription_id: String,
        interval_ms: u64,
        sink: StreamSink<SystemMetrics>,
    ) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::SubscribeMonitor {
                subscription_id,
                interval_ms,
                sink,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn unsubscribe_monitor(&self, subscription_id: String) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::UnsubscribeMonitor {
                subscription_id,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn shutdown(&self) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::Shutdown { reply })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn attach_agent(
        &self,
        attachment_id: String,
        session_name: String,
        cols: u16,
        rows: u16,
        event_sink: StreamSink<AgentUiEvent>,
    ) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::AttachAgent {
                attachment_id,
                session_name,
                cols,
                rows,
                event_sink,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn detach_agent(&self, attachment_id: String) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::DetachAgent {
                attachment_id,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn send_agent_input(
        &self,
        attachment_id: String,
        data: Vec<u8>,
        use_bracketed_paste: bool,
    ) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::SendAgentInput {
                attachment_id,
                data,
                use_bracketed_paste,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn resize_agent(
        &self,
        attachment_id: String,
        cols: u16,
        rows: u16,
    ) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::ResizeAgent {
                attachment_id,
                cols,
                rows,
                reply,
            })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))?
    }

    pub async fn fingerprint(&self) -> Result<Option<String>> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::Fingerprint { reply })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))
    }

    pub async fn handshake_latency_ms(&self) -> Result<Option<u64>> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::HandshakeLatency { reply })
            .await
            .map_err(|_| anyhow!("session actor stopped"))?;
        response.await.map_err(|_| anyhow!("session actor stopped"))
    }
}

pub fn spawn_session_actor(host_id: String) -> SessionHandle {
    let _ = host_id;
    let (tx, rx) = mpsc::channel(32);
    let (event_tx, event_rx) = mpsc::unbounded_channel();
    tokio::spawn(async move {
        SessionActor::new(rx, event_tx, event_rx).run().await;
    });
    SessionHandle::new(tx)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn handle_with_events() -> (
        SessionHandle,
        mpsc::UnboundedSender<BackendEvent>,
        mpsc::UnboundedReceiver<BackendEvent>,
        mpsc::Receiver<SessionCommand>,
    ) {
        let (tx, rx) = mpsc::channel(4);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        (SessionHandle::new(tx), event_tx, event_rx, rx)
    }

    #[test]
    fn handle_ids_are_unique() {
        let (first, _, _, _) = handle_with_events();
        let (second, _, _, _) = handle_with_events();
        assert_ne!(first.id(), second.id());
    }

    #[tokio::test]
    async fn host_key_probe_rejects_invalid_endpoint() {
        assert!(probe_host_key("  ", 22).await.is_err());
        assert!(probe_host_key("127.0.0.1", 0).await.is_err());
    }

    #[tokio::test]
    async fn retry_exhaustion_clears_secret_auth() {
        use crate::api::types::AuthPayload;
        let (tx, rx) = mpsc::channel(1);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        drop(tx);
        actor.auth = Some(
            AuthPayload {
                password: Some("secret".to_owned()),
                private_key_pem: None,
                passphrase: None,
            }
            .into(),
        );
        actor.fsm.on_connected();
        actor.fsm.begin_reconnect();
        for _ in 0..actor.policy.max_attempts {
            actor.record_retry_failure(anyhow!("attempt failed"));
        }
        assert!(actor.auth.is_none());
    }

    #[test]
    fn keyboard_interactive_answers_password_and_login_prompts() {
        let prompts = <[russh::client::Prompt; 3]>::from([
            russh::client::Prompt {
                prompt: "Password: ".to_owned(),
                echo: false,
            },
            russh::client::Prompt {
                prompt: "Login: ".to_owned(),
                echo: true,
            },
            russh::client::Prompt {
                prompt: "Verification code: ".to_owned(),
                echo: true,
            },
        ]);
        assert_eq!(
            keyboard_interactive_responses(&prompts, "ubuntu", "secret"),
            vec!["secret", "ubuntu", ""]
        );
        let hidden_other = <[russh::client::Prompt; 1]>::from([russh::client::Prompt {
            prompt: "Verification code: ".to_owned(),
            echo: false,
        }]);
        assert_eq!(
            keyboard_interactive_responses(&hidden_other, "ubuntu", "secret"),
            vec![""]
        );
    }

    #[tokio::test]
    async fn actor_responsive_while_exec_pending_and_disconnect_aborts_it() {
        let (tx, rx) = mpsc::channel(8);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        actor.fsm.on_connected();
        actor.test_exec_pending = true;
        let (agent_tx, mut agent_rx) = mpsc::channel(8);
        actor.agent = Some(AgentAttachment {
            id: "attach-1".to_owned(),
            control: agent_tx,
        });
        let actor_task = tokio::spawn(actor.run());

        let (exec_reply, mut exec_response) = oneshot::channel();
        tx.send(SessionCommand::Exec {
            command: "sleep 300".to_owned(),
            timeout_secs: 300,
            reply: exec_reply,
        })
        .await
        .unwrap();

        let (input_reply, input_response) = oneshot::channel();
        tx.send(SessionCommand::SendAgentInput {
            attachment_id: "attach-1".to_owned(),
            data: b"hi".to_vec(),
            use_bracketed_paste: false,
            reply: input_reply,
        })
        .await
        .unwrap();
        let input_result = timeout(Duration::from_millis(500), input_response)
            .await
            .expect("actor blocked by pending exec")
            .unwrap();
        assert!(input_result.is_ok());
        assert!(matches!(
            agent_rx.recv().await,
            Some(AgentPtyCommand::Input { data, .. }) if data == b"hi"
        ));
        assert!(exec_response.try_recv().is_err());

        let (disconnect_reply, disconnect_response) = oneshot::channel();
        tx.send(SessionCommand::Disconnect {
            reply: disconnect_reply,
        })
        .await
        .unwrap();
        let disconnect_result = timeout(Duration::from_millis(500), disconnect_response)
            .await
            .expect("actor blocked by pending exec during disconnect")
            .unwrap();
        assert!(disconnect_result.is_ok());
        let exec_closed = timeout(Duration::from_millis(500), &mut exec_response)
            .await
            .expect("pending exec task was not aborted");
        assert!(exec_closed.is_err());

        drop(tx);
        actor_task.await.unwrap();
    }

    #[test]
    fn backend_events_are_generation_scoped() {
        let (_, event_tx, mut event_rx, _) = handle_with_events();
        event_tx
            .send(BackendEvent::Disconnected {
                generation: 2,
                reason: "lost".to_owned(),
            })
            .unwrap();
        drop(event_tx);
        match event_rx.blocking_recv() {
            Some(BackendEvent::Disconnected { generation, .. }) => assert_eq!(generation, 2),
            other => panic!("unexpected event: {other:?}"),
        }
    }
}
