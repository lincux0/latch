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
use russh::{Channel, Disconnect, MethodKind};
use tokio::sync::{mpsc, oneshot, watch, OwnedSemaphorePermit, Semaphore};
use tokio::task::JoinHandle;
use tokio::time::{timeout, timeout_at, Instant};

use crate::agent::{
    build_attach_command, clamp_rows, clamp_virtual_width, spawn_agent_pty, AgentPtyCommand,
};
use crate::api::types::{
    AgentUiEvent, CommandBlockResult, CommandStreamEvent, ConnectionState, HostConfig,
    HostKeyProbe, SystemMetrics,
};
use crate::frb_generated::StreamSink;
use crate::monitor::{parse_sample, MonitorCalculator, MONITOR_SAMPLE_SCRIPT};
use crate::security::SecretAuth;

use super::exec::{execute_command, execute_command_until, execute_command_until_stream};
use super::hostkey::{
    fingerprint_of, host_key_allows_authentication, verify_host_key, HostKeyVerdict,
};
use super::state::{ConnectionFsm, ReconnectGate, ReconnectPolicy};

const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
const AUTH_TIMEOUT: Duration = Duration::from_secs(15);
const PROBE_TIMEOUT: Duration = Duration::from_millis(3000);
const MONITOR_EXEC_TIMEOUT: Duration = Duration::from_secs(10);
const MONITOR_ERROR_THRESHOLD: u32 = 3;
const KEEPALIVE_INTERVAL: Duration = Duration::from_secs(15);
const MAX_CONCURRENT_EXEC_TASKS: usize = 4;
const MAX_PENDING_EXEC_TASKS: usize = 16;
const AGENT_ATTACH_TIMEOUT: Duration = Duration::from_secs(15);
const AGENT_INPUT_TIMEOUT: Duration = Duration::from_secs(15);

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
    AgentAttachFinished {
        generation: u64,
        request_id: u64,
        attachment_id: String,
        result: std::result::Result<AgentAttachment, String>,
    },
    ConnectFinished {
        generation: u64,
        result: std::result::Result<(Handle<ClientHandler>, String, u64), String>,
    },
}

impl std::fmt::Debug for BackendEvent {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            BackendEvent::Disconnected { generation, reason } => f
                .debug_struct("Disconnected")
                .field("generation", generation)
                .field("reason", reason)
                .finish(),
            BackendEvent::MonitorFinished {
                generation,
                result,
                closed,
            } => f
                .debug_struct("MonitorFinished")
                .field("generation", generation)
                .field("result", result)
                .field("closed", closed)
                .finish(),
            BackendEvent::AgentAttachFinished {
                generation,
                request_id,
                attachment_id,
                result,
            } => f
                .debug_struct("AgentAttachFinished")
                .field("generation", generation)
                .field("request_id", request_id)
                .field("attachment_id", attachment_id)
                .field("result", &result.as_ref().map(|_| "ok").map_err(|e| e))
                .finish(),
            BackendEvent::ConnectFinished { generation, result } => f
                .debug_struct("ConnectFinished")
                .field("generation", generation)
                .field("result", &result.as_ref().map(|_| "ok").map_err(|e| e))
                .finish(),
        }
    }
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
    consecutive_failures: u32,
}

impl MonitorState {
    fn note_failure(&mut self) -> u32 {
        self.consecutive_failures = self.consecutive_failures.saturating_add(1);
        self.consecutive_failures
    }

    fn note_success(&mut self) {
        self.consecutive_failures = 0;
    }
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
    ExecStream {
        command: String,
        timeout_secs: u64,
        sink: StreamSink<CommandStreamEvent>,
        reply: oneshot::Sender<Result<()>>,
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
    task: JoinHandle<()>,
}

impl AgentAttachment {
    fn close_gracefully(self) -> Option<JoinHandle<()>> {
        if self.control.try_send(AgentPtyCommand::Close).is_err() {
            self.task.abort();
            return None;
        }
        let mut task = self.task;
        Some(tokio::spawn(async move {
            if timeout(Duration::from_millis(200), &mut task).await.is_err() {
                task.abort();
            }
        }))
    }

    fn abort(self) {
        let _ = self.control.try_send(AgentPtyCommand::Close);
        self.task.abort();
    }
}

#[derive(Clone, Copy)]
enum ConnectMode {
    Initial,
    ForegroundReconnect,
    AutoReconnect,
}

struct PendingConnect {
    generation: u64,
    mode: ConnectMode,
    reply: Option<oneshot::Sender<Result<ConnectionState>>>,
    task: JoinHandle<()>,
}

struct PendingAgentAttach {
    request_id: u64,
    attachment_id: String,
    generation: u64,
    reply: Option<oneshot::Sender<Result<()>>>,
    task: JoinHandle<()>,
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
    exec_queue_semaphore: Arc<Semaphore>,
    exec_tasks: Vec<JoinHandle<()>>,
    agent_tasks: Vec<JoinHandle<()>>,
    pending_connect: Option<PendingConnect>,
    pending_attach: Option<PendingAgentAttach>,
    next_agent_request_id: u64,
    monitor_task: Option<JoinHandle<()>>,
    shutdown_requested: bool,
    #[cfg(test)]
    test_exec_pending: bool,
    config: Option<HostConfig>,
    auth: Option<Arc<SecretAuth>>,
    fingerprint: Option<String>,
    last_handshake_ms: Option<u64>,
    generation: u64,
    state_sinks: Vec<StreamSink<ConnectionState>>,
    retry_at: Option<Instant>,
    monitor: Option<MonitorState>,
    agent: Option<AgentAttachment>,
}

async fn acquire_exec_slot(
    exec_semaphore: Arc<Semaphore>,
    queue_semaphore: Arc<Semaphore>,
    started: Instant,
    deadline: Instant,
) -> Result<OwnedSemaphorePermit> {
    if let Ok(permit) = exec_semaphore.clone().try_acquire_owned() {
        return Ok(permit);
    }
    let queue_permit = queue_semaphore
        .try_acquire_owned()
        .map_err(|_| anyhow!("command queue is busy; retry later"))?;
    let permit = match timeout_at(deadline, exec_semaphore.acquire_owned()).await {
        Ok(Ok(permit)) => permit,
        Ok(Err(_)) => bail!("command executor stopped"),
        Err(_) => bail!(
            "command timed out after {} ms while waiting for execution slot",
            started.elapsed().as_millis()
        ),
    };
    drop(queue_permit);
    Ok(permit)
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
            exec_queue_semaphore: Arc::new(Semaphore::new(MAX_PENDING_EXEC_TASKS)),
            exec_tasks: Vec::new(),
            agent_tasks: Vec::new(),
            pending_connect: None,
            pending_attach: None,
            next_agent_request_id: 0,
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
            self.agent_tasks.retain(|task| !task.is_finished());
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
                self.auth = Some(Arc::new(auth));
                self.fsm.begin_connect();
                self.state_sinks.push(state_sink);
                self.publish_state();

                self.start_connect(ConnectMode::Initial, Some(reply));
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
                self.reconnect(reply).await;
            }
            SessionCommand::Exec {
                command,
                timeout_secs,
                reply,
            } => {
                self.spawn_exec(command, timeout_secs, reply);
            }
            SessionCommand::ExecStream {
                command,
                timeout_secs,
                sink,
                reply,
            } => {
                self.spawn_exec_stream(command, timeout_secs, sink, reply);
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
                self.spawn_attach_agent(attachment_id, session_name, cols, rows, event_sink, reply);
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
                self.spawn_send_agent_input(attachment_id, data, use_bracketed_paste, reply);
            }
            SessionCommand::ResizeAgent {
                attachment_id,
                cols,
                rows,
                reply,
            } => {
                self.spawn_resize_agent(attachment_id, cols, rows, reply);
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
                            if let Some(monitor) = self.monitor.as_mut() {
                                monitor.note_success();
                            }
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
                        let failures = self
                            .monitor
                            .as_mut()
                            .map(|monitor| monitor.note_failure())
                            .unwrap_or(0);
                        if closed {
                            self.mark_lost(&format!("monitor exec failed: {error}"));
                            self.retry_at =
                                Some(Instant::now() + self.policy.delay_for_attempt(1));
                        } else if failures >= MONITOR_ERROR_THRESHOLD {
                            self.broadcast_monitor_error(error);
                        }
                    }
                }
            }
            BackendEvent::AgentAttachFinished {
                generation,
                request_id,
                attachment_id,
                result,
            } => {
                if generation != self.generation {
                    if let Ok(attachment) = result {
                        attachment.abort();
                    }
                    return;
                }
                let matches = self
                    .pending_attach
                    .as_ref()
                    .map(|pending| {
                        pending.request_id == request_id
                            && pending.attachment_id == attachment_id
                            && pending.generation == generation
                    })
                    .unwrap_or(false);
                if !matches {
                    if let Ok(attachment) = result {
                        attachment.abort();
                    }
                    return;
                }
                let pending = self.pending_attach.take().expect("pending attach checked");
                match result {
                    Ok(attachment) => {
                        if attachment.id != pending.attachment_id {
                            attachment.abort();
                            if let Some(reply) = pending.reply {
                                let _ = reply.send(Err(anyhow!(
                                    "agent attachment result did not match request"
                                )));
                            }
                            return;
                        }
                        if let Some(old) = self.agent.replace(attachment) {
                            old.abort();
                        }
                        if let Some(reply) = pending.reply {
                            let _ = reply.send(Ok(()));
                        }
                    }
                    Err(error) => {
                        if let Some(reply) = pending.reply {
                            let _ = reply.send(Err(anyhow!(error)));
                        }
                    }
                }
            }
            BackendEvent::ConnectFinished { generation, result } => {
                let matches = self
                    .pending_connect
                    .as_ref()
                    .map(|pending| pending.generation == generation)
                    .unwrap_or(false)
                    && generation == self.generation;
                if !matches {
                    if let Ok((handle, _, _)) = result {
                        tokio::spawn(async move {
                            let _ = handle
                                .disconnect(
                                    Disconnect::ByApplication,
                                    "stale connect attempt",
                                    "en",
                                )
                                .await;
                        });
                    }
                    return;
                }
                let pending = self
                    .pending_connect
                    .take()
                    .expect("pending connect checked");
                match result {
                    Ok((handle, observed, handshake_ms)) => {
                        self.last_handshake_ms = Some(handshake_ms);
                        self.fingerprint = Some(observed);
                        self.handle = Some(Arc::new(handle));
                        self.record_connected();
                        if let Some(reply) = pending.reply {
                            let _ = reply.send(Ok(self.fsm.state().clone()));
                        }
                    }
                    Err(error) => match pending.mode {
                        ConnectMode::Initial => {
                            self.fsm.fail_initial(error.clone());
                            self.auth = None;
                            self.publish_state();
                            if let Some(reply) = pending.reply {
                                let _ = reply.send(Err(anyhow!(error)));
                            }
                        }
                        ConnectMode::ForegroundReconnect | ConnectMode::AutoReconnect => {
                            self.record_retry_failure(anyhow!(error));
                            if let Some(reply) = pending.reply {
                                let _ = reply.send(Ok(self.fsm.state().clone()));
                            }
                        }
                    },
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

    async fn reconnect(&mut self, reply: oneshot::Sender<Result<ConnectionState>>) {
        match self.fsm.state() {
            ConnectionState::Connected => {
                if self.probe().await {
                    let _ = reply.send(Ok(self.fsm.state().clone()));
                    return;
                }
                self.mark_lost("keepalive probe failed");
                self.retry_at = None;
                self.start_connect(ConnectMode::ForegroundReconnect, Some(reply));
            }
            ConnectionState::Disconnected | ConnectionState::Failed { .. } => {
                if self.auth.is_none() || self.config.is_none() {
                    let _ = reply.send(Err(anyhow!(
                        "credentials unavailable; call connect_host again"
                    )));
                    return;
                }
                if !self.gate.try_begin() {
                    let _ = reply.send(Ok(self.fsm.state().clone()));
                    return;
                }
                self.fsm.begin_reconnect();
                self.publish_state();
                self.retry_at = None;
                self.start_connect(ConnectMode::ForegroundReconnect, Some(reply));
            }
            ConnectionState::Connecting | ConnectionState::Reconnecting { .. } => {
                // Coalesce concurrent reconnect requests into the active loop.
                let _ = reply.send(Ok(self.fsm.state().clone()));
            }
        }
    }

    async fn auto_reconnect(&mut self) {
        if !self.gate.is_active() {
            let _ = self.gate.try_begin();
        }
        self.start_connect(ConnectMode::AutoReconnect, None);
    }

    fn start_connect(
        &mut self,
        mode: ConnectMode,
        reply: Option<oneshot::Sender<Result<ConnectionState>>>,
    ) {
        let Some(config) = self.config.clone() else {
            let error = anyhow!("host config is not available");
            self.finish_connect_setup_error(mode, error, reply);
            return;
        };
        let Some(auth) = self.auth.clone() else {
            let error = anyhow!("credentials are not available");
            self.finish_connect_setup_error(mode, error, reply);
            return;
        };

        self.abort_background_tasks();
        self.handle = None;
        self.generation = self.generation.wrapping_add(1);
        let generation = self.generation;
        let event_tx = self.event_tx.clone();
        let task = tokio::spawn(async move {
            let handshake_started = Instant::now();
            let result = establish_connection(
                &config,
                auth.as_ref(),
                event_tx.clone(),
                generation,
            )
            .await
            .map(|(handle, observed)| {
                let elapsed = handshake_started.elapsed().as_millis() as u64;
                (handle, observed, elapsed)
            })
            .map_err(|error| format!("{error:#}"));
            let _ = event_tx.send(BackendEvent::ConnectFinished { generation, result });
        });
        self.pending_connect = Some(PendingConnect {
            generation,
            mode,
            reply,
            task,
        });
    }

    fn finish_connect_setup_error(
        &mut self,
        mode: ConnectMode,
        error: anyhow::Error,
        reply: Option<oneshot::Sender<Result<ConnectionState>>>,
    ) {
        match mode {
            ConnectMode::Initial => {
                self.fsm.fail_initial(format!("{error:#}"));
                self.auth = None;
                self.publish_state();
                if let Some(reply) = reply {
                    let _ = reply.send(Err(error));
                }
            }
            ConnectMode::ForegroundReconnect | ConnectMode::AutoReconnect => {
                self.record_retry_failure(error);
                if let Some(reply) = reply {
                    let _ = reply.send(Ok(self.fsm.state().clone()));
                }
            }
        }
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
        let queue_semaphore = Arc::clone(&self.exec_queue_semaphore);
        let started = Instant::now();
        let deadline = started + Duration::from_secs(timeout_secs.clamp(1, 300));
        #[cfg(test)]
        if self.test_exec_pending {
            let task = tokio::spawn(async move {
                let _permit =
                    match acquire_exec_slot(semaphore, queue_semaphore, started, deadline).await {
                        Ok(permit) => permit,
                        Err(error) => {
                            let _ = reply.send(Err(error));
                            return;
                        }
                    };
                std::future::pending::<()>().await;
                drop((_permit, reply, event_tx, generation));
            });
            self.exec_tasks.push(task);
            return;
        }
        let Some(handle) = self.handle.clone() else {
            let _ = reply.send(Err(anyhow!("SSH handle is not available")));
            return;
        };
        let task = tokio::spawn(async move {
            let _permit =
                match acquire_exec_slot(semaphore, queue_semaphore, started, deadline).await {
                    Ok(permit) => permit,
                    Err(error) => {
                        let _ = reply.send(Err(error));
                        return;
                    }
                };
            let result = execute_command_until(handle.as_ref(), command, started, deadline).await;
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

    fn spawn_exec_stream(
        &mut self,
        command: String,
        timeout_secs: u64,
        sink: StreamSink<CommandStreamEvent>,
        reply: oneshot::Sender<Result<()>>,
    ) {
        if !matches!(self.fsm.state(), ConnectionState::Connected) {
            let _ = sink.add(CommandStreamEvent::Failed(
                "host is not connected".to_owned(),
            ));
            let _ = reply.send(Ok(()));
            return;
        }
        let Some(handle) = self.handle.clone() else {
            let _ = sink.add(CommandStreamEvent::Failed(
                "SSH handle is not available".to_owned(),
            ));
            let _ = reply.send(Ok(()));
            return;
        };
        let event_tx = self.event_tx.clone();
        let generation = self.generation;
        let semaphore = Arc::clone(&self.exec_semaphore);
        let queue_semaphore = Arc::clone(&self.exec_queue_semaphore);
        let started = Instant::now();
        let deadline = started + Duration::from_secs(timeout_secs.clamp(1, 300));
        let task = tokio::spawn(async move {
            let _permit =
                match acquire_exec_slot(semaphore, queue_semaphore, started, deadline).await {
                    Ok(permit) => permit,
                    Err(error) => {
                        let _ = sink.add(CommandStreamEvent::Failed(format!("{error:#}")));
                        let _ = reply.send(Ok(()));
                        return;
                    }
                };
            let result = execute_command_until_stream(
                handle.as_ref(),
                command,
                started,
                deadline,
                |stderr, data| {
                    let event = if stderr {
                        CommandStreamEvent::Stderr(data)
                    } else {
                        CommandStreamEvent::Stdout(data)
                    };
                    let _ = sink.add(event);
                },
            )
            .await;
            let closed = handle.is_closed();
            if closed {
                let _ = event_tx.send(BackendEvent::Disconnected {
                    generation,
                    reason: "exec channel lost".to_owned(),
                });
            }
            match result {
                Ok(block) => {
                    let _ = sink.add(CommandStreamEvent::Finished(block));
                }
                Err(error) => {
                    let _ = sink.add(CommandStreamEvent::Failed(format!("{error:#}")));
                }
            }
            let _ = reply.send(Ok(()));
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
                consecutive_failures: 0,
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

    fn current_agent_control(&self, attachment_id: &str) -> Result<mpsc::Sender<AgentPtyCommand>> {
        let agent = self
            .agent
            .as_ref()
            .ok_or_else(|| anyhow!("agent PTY is not attached"))?;
        if agent.id != attachment_id {
            bail!("agent attachment is no longer current");
        }
        Ok(agent.control.clone())
    }

    fn spawn_attach_agent(
        &mut self,
        attachment_id: String,
        session_name: String,
        cols: u16,
        rows: u16,
        event_sink: StreamSink<AgentUiEvent>,
        reply: oneshot::Sender<Result<()>>,
    ) {
        if attachment_id.trim().is_empty() {
            let _ = reply.send(Err(anyhow!("agent attachment id is empty")));
            return;
        }
        if !matches!(self.fsm.state(), ConnectionState::Connected) {
            let _ = reply.send(Err(anyhow!("host is not connected")));
            return;
        }
        let Some(handle) = self.handle.clone() else {
            let _ = reply.send(Err(anyhow!("SSH handle is not available")));
            return;
        };
        if let Some(pending) = self.pending_attach.take() {
            pending.task.abort();
            if let Some(old_reply) = pending.reply {
                let _ = old_reply.send(Err(anyhow!("agent attach superseded by newer request")));
            }
        }
        self.next_agent_request_id = self.next_agent_request_id.wrapping_add(1);
        let request_id = self.next_agent_request_id;
        let generation = self.generation;
        let event_tx = self.event_tx.clone();
        let task_attachment_id = attachment_id.clone();
        let worker_attachment_id = attachment_id.clone();
        let task = tokio::spawn(async move {
            let outcome: std::result::Result<AgentAttachment, String> = match timeout(
                AGENT_ATTACH_TIMEOUT,
                open_agent_channel(handle.as_ref(), session_name, cols, rows),
            )
            .await
            {
                Ok(Ok(channel)) => {
                    let (control, task) = spawn_agent_pty(
                        channel,
                        clamp_virtual_width(cols),
                        clamp_rows(rows),
                        event_sink,
                    );
                    Ok(AgentAttachment {
                        id: worker_attachment_id,
                        control,
                        task,
                    })
                }
                Ok(Err(error)) => Err(format!("{error:#}")),
                Err(_) => Err(format!(
                    "agent attach timed out after {}s",
                    AGENT_ATTACH_TIMEOUT.as_secs()
                )),
            };
            let _ = event_tx.send(BackendEvent::AgentAttachFinished {
                generation,
                request_id,
                attachment_id: task_attachment_id,
                result: outcome,
            });
        });
        self.pending_attach = Some(PendingAgentAttach {
            request_id,
            attachment_id,
            generation,
            reply: Some(reply),
            task,
        });
    }

    fn detach_agent(&mut self, attachment_id: &str) -> Result<()> {
        let pending_matches = self
            .pending_attach
            .as_ref()
            .map(|pending| pending.attachment_id == attachment_id)
            .unwrap_or(false);
        if pending_matches {
            if let Some(pending) = self.pending_attach.take() {
                pending.task.abort();
                if let Some(reply) = pending.reply {
                    let _ = reply.send(Err(anyhow!("agent attach cancelled")));
                }
            }
        }
        if self
            .agent
            .as_ref()
            .map(|agent| agent.id == attachment_id)
            .unwrap_or(false)
        {
            if let Some(old) = self.agent.take() {
                if let Some(cleanup_task) = old.close_gracefully() {
                    self.agent_tasks.push(cleanup_task);
                }
            }
        }
        Ok(())
    }

    fn spawn_send_agent_input(
        &mut self,
        attachment_id: String,
        data: Vec<u8>,
        use_bracketed_paste: bool,
        reply: oneshot::Sender<Result<()>>,
    ) {
        let control = match self.current_agent_control(&attachment_id) {
            Ok(control) => control,
            Err(error) => {
                let _ = reply.send(Err(error));
                return;
            }
        };
        let task = tokio::spawn(async move {
            let result = async {
                let (ack_tx, ack_rx) = oneshot::channel();
                let exchange = async {
                    control
                        .send(AgentPtyCommand::Input {
                            data,
                            use_bracketed_paste,
                            result: ack_tx,
                        })
                        .await
                        .map_err(|_| anyhow!("agent PTY task stopped"))?;
                    match ack_rx.await {
                        Ok(result) => result,
                        Err(_) => Err(anyhow!("agent PTY task stopped")),
                    }
                };
                timeout(AGENT_INPUT_TIMEOUT, exchange)
                    .await
                    .map_err(|_| {
                        anyhow!(
                            "agent input timed out after {}s",
                            AGENT_INPUT_TIMEOUT.as_secs()
                        )
                    })?
            }
            .await;
            let _ = reply.send(result);
        });
        self.agent_tasks.push(task);
    }

    fn spawn_resize_agent(
        &mut self,
        attachment_id: String,
        cols: u16,
        rows: u16,
        reply: oneshot::Sender<Result<()>>,
    ) {
        let control = match self.current_agent_control(&attachment_id) {
            Ok(control) => control,
            Err(error) => {
                let _ = reply.send(Err(error));
                return;
            }
        };
        let task = tokio::spawn(async move {
            let result = async {
                let (ack_tx, ack_rx) = oneshot::channel();
                let exchange = async {
                    control
                        .send(AgentPtyCommand::Resize {
                            cols: clamp_virtual_width(cols),
                            rows: clamp_rows(rows),
                            result: ack_tx,
                        })
                        .await
                        .map_err(|_| anyhow!("agent PTY task stopped"))?;
                    match ack_rx.await {
                        Ok(result) => result,
                        Err(_) => Err(anyhow!("agent PTY task stopped")),
                    }
                };
                timeout(AGENT_INPUT_TIMEOUT, exchange)
                    .await
                    .map_err(|_| {
                        anyhow!(
                            "agent resize timed out after {}s",
                            AGENT_INPUT_TIMEOUT.as_secs()
                        )
                    })?
            }
            .await;
            let _ = reply.send(result);
        });
        self.agent_tasks.push(task);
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
        for task in self.agent_tasks.drain(..) {
            task.abort();
        }
        if let Some(pending) = self.pending_connect.take() {
            pending.task.abort();
            if let Some(reply) = pending.reply {
                let _ = reply.send(Err(anyhow!("connection cancelled")));
            }
        }
        if let Some(pending) = self.pending_attach.take() {
            pending.task.abort();
            if let Some(reply) = pending.reply {
                let _ = reply.send(Err(anyhow!("connection closed during agent attach")));
            }
        }
        if let Some(agent) = self.agent.take() {
            agent.abort();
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
            monitor.note_success();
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

async fn open_agent_channel(
    handle: &Handle<ClientHandler>,
    session_name: String,
    cols: u16,
    rows: u16,
) -> Result<Channel<russh::client::Msg>> {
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
    Ok(channel)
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

    pub async fn exec_stream(
        &self,
        command: String,
        timeout_secs: u64,
        sink: StreamSink<CommandStreamEvent>,
    ) -> Result<()> {
        let (reply, response) = oneshot::channel();
        self.tx
            .send(SessionCommand::ExecStream {
                command,
                timeout_secs,
                sink,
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

    #[test]
    fn monitor_failures_only_surface_after_threshold() {
        let mut monitor = MonitorState {
            interval: Duration::from_secs(1),
            next_tick: Instant::now(),
            calculator: MonitorCalculator::new(),
            sinks: Vec::new(),
            in_flight: false,
            consecutive_failures: 0,
        };
        assert_eq!(monitor.note_failure(), 1);
        assert_eq!(monitor.note_failure(), 2);
        assert!(monitor.consecutive_failures < MONITOR_ERROR_THRESHOLD);
        assert_eq!(monitor.note_failure(), MONITOR_ERROR_THRESHOLD);
        assert!(monitor.consecutive_failures >= MONITOR_ERROR_THRESHOLD);
        monitor.note_success();
        assert_eq!(monitor.consecutive_failures, 0);
        assert_eq!(monitor.note_failure(), 1);
    }

    #[tokio::test]
    async fn retry_exhaustion_clears_secret_auth() {
        use crate::api::types::AuthPayload;
        let (tx, rx) = mpsc::channel(1);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        drop(tx);
        actor.auth = Some(Arc::new(
            AuthPayload {
                password: Some("secret".to_owned()),
                private_key_pem: None,
                passphrase: None,
            }
            .into(),
        ));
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
    async fn actor_responsive_while_exec_and_input_ack_pending() {
        let (tx, rx) = mpsc::channel(8);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        actor.fsm.on_connected();
        actor.test_exec_pending = true;
        let (agent_tx, mut agent_rx) = mpsc::channel(8);
        actor.agent = Some(AgentAttachment {
            id: "attach-1".to_owned(),
            control: agent_tx,
            task: tokio::spawn(async {}),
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
        let command = timeout(Duration::from_millis(500), agent_rx.recv())
            .await
            .expect("actor blocked before forwarding input")
            .expect("agent command channel closed");
        let AgentPtyCommand::Input { data, result, .. } = command else {
            panic!("expected input command");
        };
        assert_eq!(data, b"hi");
        result.send(Ok(())).unwrap();
        let input_result = timeout(Duration::from_millis(500), input_response)
            .await
            .expect("actor blocked by pending exec")
            .unwrap();
        assert!(input_result.is_ok());
        assert!(exec_response.try_recv().is_err());

        let (pending_reply, pending_response) = oneshot::channel();
        tx.send(SessionCommand::SendAgentInput {
            attachment_id: "attach-1".to_owned(),
            data: b"waiting".to_vec(),
            use_bracketed_paste: false,
            reply: pending_reply,
        })
        .await
        .unwrap();
        let pending_command = timeout(Duration::from_millis(500), agent_rx.recv())
            .await
            .expect("input was not forwarded")
            .expect("agent command channel closed");
        let AgentPtyCommand::Input { result: pending_ack, .. } = pending_command else {
            panic!("expected input command");
        };

        let (fingerprint_reply, fingerprint_response) = oneshot::channel();
        tx.send(SessionCommand::Fingerprint {
            reply: fingerprint_reply,
        })
        .await
        .unwrap();
        timeout(Duration::from_millis(500), fingerprint_response)
            .await
            .expect("actor blocked while waiting for PTY write ack")
            .unwrap();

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
        let pending_closed = timeout(Duration::from_millis(500), pending_response)
            .await
            .expect("pending input task was not aborted");
        assert!(pending_closed.is_err());
        drop(pending_ack);

        drop(tx);
        actor_task.await.unwrap();
    }

    #[tokio::test]
    async fn send_agent_input_propagates_pty_write_failure() {
        let (tx, rx) = mpsc::channel(8);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        actor.fsm.on_connected();
        let (agent_tx, mut agent_rx) = mpsc::channel(8);
        actor.agent = Some(AgentAttachment {
            id: "attach-1".to_owned(),
            control: agent_tx,
            task: tokio::spawn(async {}),
        });
        let actor_task = tokio::spawn(actor.run());

        let (input_reply, input_response) = oneshot::channel();
        tx.send(SessionCommand::SendAgentInput {
            attachment_id: "attach-1".to_owned(),
            data: b"hi".to_vec(),
            use_bracketed_paste: false,
            reply: input_reply,
        })
        .await
        .unwrap();
        let command = timeout(Duration::from_millis(500), agent_rx.recv())
            .await
            .unwrap()
            .unwrap();
        let AgentPtyCommand::Input { result, .. } = command else {
            panic!("expected input command");
        };
        result.send(Err(anyhow!("pty write rejected"))).unwrap();
        let response = timeout(Duration::from_millis(500), input_response)
            .await
            .unwrap()
            .unwrap();
        let error = response.expect_err("write failure must reach caller");
        assert!(error.to_string().contains("pty write rejected"));

        drop(tx);
        actor_task.await.unwrap();
    }

    #[tokio::test]
    async fn command_queue_is_bounded_and_releases_after_wait() {
        let exec_semaphore = Arc::new(Semaphore::new(1));
        let queue_semaphore = Arc::new(Semaphore::new(1));
        let held = exec_semaphore.clone().acquire_owned().await.unwrap();
        let started = Instant::now();
        let deadline = started + Duration::from_secs(30);
        let waiter = tokio::spawn({
            let exec_semaphore = Arc::clone(&exec_semaphore);
            let queue_semaphore = Arc::clone(&queue_semaphore);
            async move {
                acquire_exec_slot(exec_semaphore, queue_semaphore, started, deadline).await
            }
        });
        for _ in 0..100 {
            if queue_semaphore.available_permits() == 0 {
                break;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
        assert_eq!(queue_semaphore.available_permits(), 0);

        let busy = acquire_exec_slot(
            Arc::clone(&exec_semaphore),
            Arc::clone(&queue_semaphore),
            started,
            deadline,
        )
        .await
        .expect_err("pending queue should reject excess command");
        assert!(busy.to_string().contains("busy"));
        assert_eq!(queue_semaphore.available_permits(), 0);

        drop(held);
        let permit = timeout(Duration::from_millis(500), waiter)
            .await
            .expect("queued command did not acquire released slot")
            .unwrap()
            .expect("queued command failed");
        assert_eq!(queue_semaphore.available_permits(), 1);
        drop(permit);
    }

    #[tokio::test]
    async fn queued_command_timeout_includes_queue_wait() {
        let exec_semaphore = Arc::new(Semaphore::new(1));
        let queue_semaphore = Arc::new(Semaphore::new(1));
        let _held = exec_semaphore.clone().acquire_owned().await.unwrap();
        let started = Instant::now();
        let error = acquire_exec_slot(
            Arc::clone(&exec_semaphore),
            Arc::clone(&queue_semaphore),
            started,
            started + Duration::from_millis(80),
        )
        .await
        .expect_err("queued command must time out before execution");
        let message = error.to_string();
        assert!(message.contains("timed out"));
        assert!(message.contains("waiting for execution slot"));
        assert_eq!(queue_semaphore.available_permits(), 1);
    }

    #[tokio::test]
    async fn detach_cancels_pending_agent_attach() {
        let (tx, rx) = mpsc::channel(4);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        drop(tx);
        let (reply, response) = oneshot::channel();
        actor.pending_attach = Some(PendingAgentAttach {
            request_id: 7,
            attachment_id: "attach-pending".to_owned(),
            generation: 1,
            reply: Some(reply),
            task: tokio::spawn(async {
                std::future::pending::<()>().await;
            }),
        });

        actor.detach_agent("attach-pending").unwrap();
        let result = timeout(Duration::from_millis(500), response)
            .await
            .expect("pending attach was not cancelled")
            .unwrap();
        assert!(result.is_err());
        assert!(actor.pending_attach.is_none());
    }

    #[tokio::test]
    async fn disconnect_cancels_pending_connect_without_blocking() {
        let (tx, rx) = mpsc::channel(8);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        actor.fsm.begin_connect();
        let (connect_reply, connect_response) = oneshot::channel();
        let (drop_tx, drop_rx) = oneshot::channel::<()>();
        actor.pending_connect = Some(PendingConnect {
            generation: 1,
            mode: ConnectMode::Initial,
            reply: Some(connect_reply),
            task: tokio::spawn(async move {
                let _guard = drop_tx;
                std::future::pending::<()>().await;
            }),
        });
        let actor_task = tokio::spawn(actor.run());

        let (disconnect_reply, disconnect_response) = oneshot::channel();
        tx.send(SessionCommand::Disconnect {
            reply: disconnect_reply,
        })
        .await
        .unwrap();
        let disconnected = timeout(Duration::from_millis(500), disconnect_response)
            .await
            .expect("disconnect blocked on pending connect")
            .unwrap();
        assert!(disconnected.is_ok());

        let connect_err = timeout(Duration::from_millis(500), connect_response)
            .await
            .expect("pending connect reply was not cancelled")
            .unwrap()
            .expect_err("pending connect must fail as cancelled");
        assert!(connect_err.to_string().contains("cancelled"));
        assert!(
            timeout(Duration::from_millis(500), drop_rx)
                .await
                .expect("pending connect task was not aborted")
                .is_err()
        );

        drop(tx);
        actor_task.await.unwrap();
    }

    #[tokio::test]
    async fn detach_aborts_unresponsive_agent_pty_task() {
        let (tx, rx) = mpsc::channel(4);
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let mut actor = SessionActor::new(rx, event_tx, event_rx);
        drop(tx);
        let (control_tx, _control_rx) = mpsc::channel(1);
        let (drop_tx, drop_rx) = oneshot::channel::<()>();
        actor.agent = Some(AgentAttachment {
            id: "attach-stuck".to_owned(),
            control: control_tx,
            task: tokio::spawn(async move {
                let _guard = drop_tx;
                std::future::pending::<()>().await;
            }),
        });

        actor.detach_agent("attach-stuck").unwrap();
        assert!(actor.agent.is_none());
        assert!(
            timeout(Duration::from_millis(600), drop_rx)
                .await
                .expect("unresponsive PTY task was not aborted after grace timeout")
                .is_err()
        );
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
