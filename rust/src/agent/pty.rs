use std::time::Duration;

use russh::{Channel, ChannelId, ChannelMsg};
use tokio::sync::mpsc;
use tokio::time::{Instant, MissedTickBehavior};

use crate::api::types::AgentUiEvent;
use crate::frb_generated::StreamSink;
use crate::throttle::{ByteBatchBuffer, DEFAULT_FLUSH_INTERVAL, DEFAULT_MAX_BATCH_BYTES};

use super::input::{clamp_rows, clamp_virtual_width, encode_bracketed_paste};
use super::screen::{PromptMatch, ScreenAnalyzer};

pub const PROMPT_DEBOUNCE: Duration = Duration::from_millis(150);

pub enum AgentPtyCommand {
    Input {
        data: Vec<u8>,
        use_bracketed_paste: bool,
    },
    Resize {
        cols: u16,
        rows: u16,
    },
    Close,
}

pub fn spawn_agent_pty<S>(
    channel: Channel<S>,
    cols: u16,
    rows: u16,
    event_sink: StreamSink<AgentUiEvent>,
) -> mpsc::Sender<AgentPtyCommand>
where
    S: From<(ChannelId, ChannelMsg)> + Send + Sync + 'static,
{
    let (control_tx, control_rx) = mpsc::channel(32);
    tokio::spawn(async move {
        run_pty_task(channel, cols, rows, event_sink, control_rx).await;
    });
    control_tx
}

async fn run_pty_task<S>(
    channel: Channel<S>,
    cols: u16,
    rows: u16,
    event_sink: StreamSink<AgentUiEvent>,
    mut control_rx: mpsc::Receiver<AgentPtyCommand>,
) where
    S: From<(ChannelId, ChannelMsg)> + Send + Sync + 'static,
{
    let (mut read_half, write_half) = channel.split();
    let mut analyzer = ScreenAnalyzer::new(cols, rows);
    let mut raw_buffer = ByteBatchBuffer::new(DEFAULT_MAX_BATCH_BYTES);
    let mut active_prompt: Option<PromptMatch> = None;
    let mut last_output: Option<Instant> = None;
    let mut ticker = tokio::time::interval(DEFAULT_FLUSH_INTERVAL);
    ticker.set_missed_tick_behavior(MissedTickBehavior::Delay);

    loop {
        tokio::select! {
            message = read_half.wait() => {
                match message {
                    Some(ChannelMsg::Data { data }) => {
                        raw_buffer.push(&data);
                        analyzer.process(&data);
                        last_output = Some(Instant::now());
                    }
                    Some(ChannelMsg::Close) | None => break,
                    _ => {}
                }
            }
            command = control_rx.recv() => {
                match command {
                    Some(AgentPtyCommand::Input { data, use_bracketed_paste }) => {
                        let payload = if use_bracketed_paste {
                            encode_bracketed_paste(&data)
                        } else {
                            data
                        };
                        if write_half.data_bytes(payload).await.is_err() {
                            break;
                        }
                    }
                    Some(AgentPtyCommand::Resize { cols, rows }) => {
                        let cols = clamp_virtual_width(cols);
                        let rows = clamp_rows(rows);
                        analyzer.resize(cols, rows);
                        if write_half
                            .window_change(cols as u32, rows as u32, 0, 0)
                            .await
                            .is_err()
                        {
                            break;
                        }
                    }
                    Some(AgentPtyCommand::Close) | None => {
                        let _ = write_half.close().await;
                        break;
                    }
                }
            }
            _ = ticker.tick() => {
                if let Some(chunk) = raw_buffer.take_batch() {
                    if event_sink
                        .add(AgentUiEvent::RawPtyChunk(chunk))
                        .is_err()
                    {
                        break;
                    }
                }

                let quiet = last_output
                    .map(|last| last.elapsed() >= PROMPT_DEBOUNCE)
                    .unwrap_or(false);
                if quiet {
                    last_output = None;
                    let prompt = analyzer.detect_prompt();
                    if prompt != active_prompt {
                        if let Some(prompt) = &prompt {
                            if event_sink
                                .add(AgentUiEvent::PromptDetected {
                                    prompt_type: prompt.prompt_type.clone(),
                                    summary: prompt.summary.clone(),
                                })
                                .is_err()
                            {
                                break;
                            }
                        } else if event_sink.add(AgentUiEvent::PromptCleared).is_err() {
                            break;
                        }
                        active_prompt = prompt;
                    }

                    if let Some(update) = analyzer.summary_update() {
                        if event_sink
                            .add(AgentUiEvent::OutputSummary {
                                summary: update.summary,
                                diff: update.diff,
                            })
                            .is_err()
                        {
                            break;
                        }
                    }
                }
            }
        }
    }

    let _ = write_half.close().await;
}
