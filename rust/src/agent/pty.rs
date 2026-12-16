use std::time::Duration;

use anyhow::{anyhow, Result};
use russh::{Channel, ChannelId, ChannelMsg};
use tokio::sync::{mpsc, oneshot};
use tokio::task::JoinHandle;
use tokio::time::{Instant, MissedTickBehavior};

use crate::api::types::AgentUiEvent;
use crate::frb_generated::StreamSink;
use crate::throttle::{run_coalescer, ThrottleConfig, DEFAULT_FLUSH_INTERVAL};

use super::input::{clamp_rows, clamp_virtual_width, encode_bracketed_paste};
use super::screen::{PromptMatch, ScreenAnalyzer};

pub const PROMPT_DEBOUNCE: Duration = Duration::from_millis(150);

pub enum AgentPtyCommand {
    Input {
        data: Vec<u8>,
        use_bracketed_paste: bool,
        result: oneshot::Sender<Result<()>>,
    },
    Resize {
        cols: u16,
        rows: u16,
        result: oneshot::Sender<Result<()>>,
    },
    Close,
}

pub fn spawn_agent_pty<S>(
    channel: Channel<S>,
    cols: u16,
    rows: u16,
    event_sink: StreamSink<AgentUiEvent>,
) -> (mpsc::Sender<AgentPtyCommand>, JoinHandle<()>)
where
    S: From<(ChannelId, ChannelMsg)> + Send + Sync + 'static,
{
    let (control_tx, control_rx) = mpsc::channel(32);
    let task = tokio::spawn(async move {
        run_pty_task(channel, cols, rows, event_sink, control_rx).await;
    });
    (control_tx, task)
}

// Two chunk slots plus two batch slots bound queued output; when both are
// full, reading pauses and the SSH channel window backpressures the remote.
const RAW_OUTPUT_QUEUE_CAPACITY: usize = 2;

fn spawn_raw_output_pipeline(
) -> (mpsc::Sender<Vec<u8>>, mpsc::Receiver<Vec<u8>>, JoinHandle<()>) {
    let (raw_tx, raw_rx) = mpsc::channel(RAW_OUTPUT_QUEUE_CAPACITY);
    let (batched_tx, batched_rx) = mpsc::channel(RAW_OUTPUT_QUEUE_CAPACITY);
    let task = tokio::spawn(run_coalescer(
        raw_rx,
        batched_tx,
        ThrottleConfig::default(),
    ));
    (raw_tx, batched_rx, task)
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
    let (raw_tx, mut batched_rx, coalescer) = spawn_raw_output_pipeline();
    let mut active_prompt: Option<PromptMatch> = None;
    let mut last_output: Option<Instant> = None;
    let mut ticker = tokio::time::interval(DEFAULT_FLUSH_INTERVAL);
    ticker.set_missed_tick_behavior(MissedTickBehavior::Delay);

    if event_sink.add(AgentUiEvent::Attached).is_err() {
        coalescer.abort();
        let _ = write_half.close().await;
        return;
    }

    let mut aborted = false;
    loop {
        let can_read = raw_tx.capacity() > 0;
        tokio::select! {
            message = read_half.wait(), if can_read => {
                match message {
                    Some(ChannelMsg::Data { data }) => {
                        analyzer.process(&data);
                        last_output = Some(Instant::now());
                        if raw_tx.try_send(data.to_vec()).is_err() {
                            aborted = true;
                            break;
                        }
                    }
                    Some(ChannelMsg::Close) | None => break,
                    _ => {}
                }
            }
            command = control_rx.recv() => {
                match command {
                    Some(AgentPtyCommand::Input { data, use_bracketed_paste, result }) => {
                        let payload = if use_bracketed_paste {
                            encode_bracketed_paste(&data)
                        } else {
                            data
                        };
                        match write_half.data_bytes(payload).await {
                            Ok(()) => {
                                let _ = result.send(Ok(()));
                            }
                            Err(error) => {
                                let _ = result.send(Err(anyhow!(
                                    "failed to write agent PTY input: {error:?}"
                                )));
                                aborted = true;
                                break;
                            }
                        }
                    }
                    Some(AgentPtyCommand::Resize { cols, rows, result }) => {
                        let cols = clamp_virtual_width(cols);
                        let rows = clamp_rows(rows);
                        analyzer.resize(cols, rows);
                        match write_half.window_change(cols as u32, rows as u32, 0, 0).await {
                            Ok(()) => {
                                let _ = result.send(Ok(()));
                            }
                            Err(error) => {
                                let _ = result.send(Err(anyhow!(
                                    "failed to resize agent PTY: {error:?}"
                                )));
                                aborted = true;
                                break;
                            }
                        }
                    }
                    Some(AgentPtyCommand::Close) | None => break,
                }
            }
            batch = batched_rx.recv() => {
                match batch {
                    Some(chunk) => {
                        if event_sink
                            .add(AgentUiEvent::RawPtyChunk(chunk))
                            .is_err()
                        {
                            aborted = true;
                            break;
                        }
                    }
                    None => break,
                }
            }
            _ = ticker.tick() => {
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
                                aborted = true;
                                break;
                            }
                        } else if event_sink.add(AgentUiEvent::PromptCleared).is_err() {
                            aborted = true;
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
                            aborted = true;
                            break;
                        }
                    }
                }
            }
        }
    }

    drop(raw_tx);
    if aborted {
        coalescer.abort();
    } else {
        let mut sink_open = true;
        while let Some(chunk) = batched_rx.recv().await {
            if event_sink
                .add(AgentUiEvent::RawPtyChunk(chunk))
                .is_err()
            {
                sink_open = false;
                break;
            }
        }
        if sink_open {
            let _ = coalescer.await;
        } else {
            coalescer.abort();
        }
    }
    let _ = write_half.close().await;
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::throttle::{DEFAULT_MAX_BATCH_BYTES, DEFAULT_MAX_PENDING_BYTES};
    use std::time::Duration;

    #[tokio::test]
    async fn raw_output_pipeline_backpressures_and_flushes_tail() {
        let (raw_tx, mut batches, task) = spawn_raw_output_pipeline();
        assert!(
            RAW_OUTPUT_QUEUE_CAPACITY * DEFAULT_MAX_BATCH_BYTES * 2
                <= DEFAULT_MAX_PENDING_BYTES
        );

        let full = vec![b'a'; DEFAULT_MAX_BATCH_BYTES];
        let mut sent_full = 0_usize;
        while raw_tx.try_send(full.clone()).is_ok() {
            sent_full += 1;
            assert!(sent_full < 16, "raw queue must stay bounded");
        }
        assert!(sent_full >= 1);

        let mut received = Vec::new();
        while received.len() < sent_full * full.len() {
            let batch = tokio::time::timeout(Duration::from_millis(500), batches.recv())
                .await
                .expect("coalescer stalled")
                .expect("pipeline closed early");
            assert!(!batch.is_empty());
            assert!(batch.len() <= DEFAULT_MAX_BATCH_BYTES);
            received.extend(batch);
        }
        assert_eq!(received, vec![b'a'; sent_full * full.len()]);

        raw_tx.send(b"tail".to_vec()).await.unwrap();
        drop(raw_tx);
        let mut tail = Vec::new();
        loop {
            match tokio::time::timeout(Duration::from_millis(500), batches.recv())
                .await
                .expect("tail flush timed out")
            {
                Some(batch) => {
                    assert!(batch.len() <= DEFAULT_MAX_BATCH_BYTES);
                    tail.extend(batch);
                }
                None => break,
            }
        }
        task.await.unwrap();
        assert_eq!(tail, b"tail");
    }
}
