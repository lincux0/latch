use std::time::Duration;

use anyhow::{anyhow, bail};
use russh::client::{Handle, Handler};
use russh::ChannelMsg;
use tokio::time::{timeout_at, Instant};

use crate::api::types::CommandBlockResult;

pub const MAX_COMMAND_OUTPUT_BYTES: usize = 512 * 1024;

pub async fn execute_command<H: Handler>(
    handle: &Handle<H>,
    command: String,
    timeout: Duration,
) -> anyhow::Result<CommandBlockResult> {
    let started = Instant::now();
    execute_command_until(handle, command, started, started + timeout).await
}

pub async fn execute_command_until<H: Handler>(
    handle: &Handle<H>,
    command: String,
    started: Instant,
    deadline: Instant,
) -> anyhow::Result<CommandBlockResult> {
    let mut channel = match timeout_at(deadline, handle.channel_open_session()).await {
        Err(_) => bail!(
            "command timed out after {} ms",
            started.elapsed().as_millis()
        ),
        Ok(Err(error)) => bail!("failed to open exec channel: {error:?}"),
        Ok(Ok(channel)) => channel,
    };

    match timeout_at(deadline, channel.exec(true, command.as_bytes().to_vec())).await {
        Err(_) => {
            let _ = tokio::time::timeout(Duration::from_millis(500), channel.close()).await;
            bail!(
                "command timed out after {} ms",
                started.elapsed().as_millis()
            );
        }
        Ok(Err(error)) => {
            let _ = tokio::time::timeout(Duration::from_millis(500), channel.close()).await;
            bail!("failed to start remote command: {error:?}");
        }
        Ok(Ok(())) => {}
    }

    let mut collector = OutputCollector::new(MAX_COMMAND_OUTPUT_BYTES);
    let mut exit_code = None;
    let read_result: anyhow::Result<()> = loop {
        match timeout_at(deadline, channel.wait()).await {
            Err(_) => {
                break Err(anyhow!(
                    "command timed out after {} ms",
                    started.elapsed().as_millis()
                ));
            }
            Ok(Some(ChannelMsg::Data { data })) => collector.push_stdout(&data),
            Ok(Some(ChannelMsg::ExtendedData { data, ext })) if ext == 1 => {
                collector.push_stderr(&data)
            }
            Ok(Some(ChannelMsg::ExitStatus { exit_status })) => {
                exit_code = Some(i32::try_from(exit_status).unwrap_or(255));
            }
            Ok(Some(ChannelMsg::ExitSignal { .. })) => {
                exit_code.get_or_insert(255);
            }
            Ok(Some(ChannelMsg::Failure)) => {
                break Err(anyhow!("remote rejected the exec request"));
            }
            Ok(Some(ChannelMsg::Close)) | Ok(None) => break Ok(()),
            Ok(Some(_)) => {}
        }
    };
    let _ = tokio::time::timeout(Duration::from_millis(500), channel.close()).await;
    read_result?;
    Ok(collector.finish(
        command,
        exit_code.unwrap_or(255),
        started.elapsed().as_millis() as u64,
    ))
}

struct OutputCollector {
    stdout: Vec<u8>,
    stderr: Vec<u8>,
    truncated: bool,
    limit: usize,
}

impl OutputCollector {
    fn new(limit: usize) -> Self {
        Self {
            stdout: Vec::new(),
            stderr: Vec::new(),
            truncated: false,
            limit,
        }
    }

    fn push_stdout(&mut self, data: &[u8]) {
        self.push(false, data);
    }

    fn push_stderr(&mut self, data: &[u8]) {
        self.push(true, data);
    }

    fn push(&mut self, stderr: bool, data: &[u8]) {
        let used = self.stdout.len() + self.stderr.len();
        let remaining = self.limit.saturating_sub(used);
        if data.len() > remaining {
            self.truncated = true;
        }
        let slice = &data[..data.len().min(remaining)];
        if stderr {
            self.stderr.extend_from_slice(slice);
        } else {
            self.stdout.extend_from_slice(slice);
        }
    }

    fn finish(self, command: String, exit_code: i32, duration_ms: u64) -> CommandBlockResult {
        CommandBlockResult {
            command,
            exit_code,
            stdout: String::from_utf8_lossy(&self.stdout).into_owned(),
            stderr: String::from_utf8_lossy(&self.stderr).into_owned(),
            duration_ms,
            truncated: self.truncated,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn output_is_capped_and_marks_truncated() {
        let mut collector = OutputCollector::new(10);
        collector.push_stdout(b"12345678");
        collector.push_stderr(b"abcde");
        let result = collector.finish("cmd".to_owned(), 0, 1);
        assert_eq!(result.stdout, "12345678");
        assert_eq!(result.stderr, "ab");
        assert!(result.truncated);
    }

    #[test]
    fn exact_limit_is_not_marked_truncated() {
        let mut collector = OutputCollector::new(5);
        collector.push_stdout(b"12345");
        let result = collector.finish("cmd".to_owned(), 0, 1);
        assert_eq!(result.stdout, "12345");
        assert!(!result.truncated);
    }
}
