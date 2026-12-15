use std::time::{Duration, Instant};

use anyhow::{anyhow, bail};
use russh::client::{Handle, Handler};
use russh::ChannelMsg;

use crate::api::types::CommandBlockResult;

pub const MAX_COMMAND_OUTPUT_BYTES: usize = 512 * 1024;

pub async fn execute_command<H: Handler>(
    handle: &Handle<H>,
    command: String,
    timeout: Duration,
) -> anyhow::Result<CommandBlockResult> {
    let started = Instant::now();
    let mut channel = handle
        .channel_open_session()
        .await
        .map_err(|error| anyhow!("failed to open exec channel: {error:?}"))?;

    if let Err(error) = channel.exec(true, command.as_bytes().to_vec()).await {
        let _ = tokio::time::timeout(Duration::from_millis(500), channel.close()).await;
        return Err(anyhow!("failed to start remote command: {error:?}"));
    }

    let mut collector = OutputCollector::new(MAX_COMMAND_OUTPUT_BYTES);
    let mut exit_code = None;
    let read = async {
        loop {
            match channel.wait().await {
                Some(ChannelMsg::Data { data }) => collector.push_stdout(&data),
                Some(ChannelMsg::ExtendedData { data, ext }) if ext == 1 => {
                    collector.push_stderr(&data)
                }
                Some(ChannelMsg::ExitStatus { exit_status }) => {
                    exit_code = Some(i32::try_from(exit_status).unwrap_or(255));
                }
                Some(ChannelMsg::ExitSignal { .. }) => {
                    exit_code.get_or_insert(255);
                }
                Some(ChannelMsg::Failure) => {
                    return Err(anyhow!("remote rejected the exec request"));
                }
                Some(ChannelMsg::Close) | None => break,
                _ => {}
            }
        }
        Ok(())
    };

    let read_result = tokio::time::timeout(timeout, read).await;
    let _ = tokio::time::timeout(Duration::from_millis(500), channel.close()).await;

    match read_result {
        Err(_) => bail!(
            "command timed out after {} ms",
            started.elapsed().as_millis()
        ),
        Ok(Err(error)) => Err(error),
        Ok(Ok(())) => Ok(collector.finish(
            command,
            exit_code.unwrap_or(255),
            started.elapsed().as_millis() as u64,
        )),
    }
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
