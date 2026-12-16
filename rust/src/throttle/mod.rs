//! PTY byte stream backpressure coalescing (16-33ms throttled push).

use std::collections::VecDeque;
use std::time::Duration;

use tokio::sync::mpsc;
use tokio::time::{Instant, MissedTickBehavior};

pub const MIN_FLUSH_INTERVAL: Duration = Duration::from_millis(16);
pub const MAX_FLUSH_INTERVAL: Duration = Duration::from_millis(33);
pub const DEFAULT_FLUSH_INTERVAL: Duration = Duration::from_millis(24);
pub const DEFAULT_MAX_BATCH_BYTES: usize = 32 * 1024;
pub const DEFAULT_MAX_PENDING_BYTES: usize = 128 * 1024;

/// Synchronous byte coalescer used by the PTY raw track.
#[derive(Debug)]
pub struct ByteBatchBuffer {
    buffer: VecDeque<u8>,
    max_batch_bytes: usize,
}

impl ByteBatchBuffer {
    pub fn new(max_batch_bytes: usize) -> Self {
        Self {
            buffer: VecDeque::new(),
            max_batch_bytes: max_batch_bytes.max(1),
        }
    }

    pub fn push(&mut self, data: &[u8]) {
        self.buffer.extend(data.iter().copied());
    }

    pub fn is_empty(&self) -> bool {
        self.buffer.is_empty()
    }

    pub fn len(&self) -> usize {
        self.buffer.len()
    }

    pub fn take_batch(&mut self) -> Option<Vec<u8>> {
        if self.buffer.is_empty() {
            return None;
        }
        let take = self.buffer.len().min(self.max_batch_bytes);
        Some(self.buffer.drain(..take).collect())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ThrottleConfig {
    pub flush_interval: Duration,
    pub max_batch_bytes: usize,
}

impl ThrottleConfig {
    pub fn new(flush_interval: Duration, max_batch_bytes: usize) -> Self {
        Self {
            flush_interval: flush_interval.clamp(MIN_FLUSH_INTERVAL, MAX_FLUSH_INTERVAL),
            max_batch_bytes: max_batch_bytes.max(1),
        }
    }

    fn normalized(self) -> Self {
        Self::new(self.flush_interval, self.max_batch_bytes)
    }
}

impl Default for ThrottleConfig {
    fn default() -> Self {
        Self::new(DEFAULT_FLUSH_INTERVAL, DEFAULT_MAX_BATCH_BYTES)
    }
}

/// Coalesces incoming byte chunks into batches of at most `max_batch_bytes`.
///
/// Small chunks are flushed on each throttling window tick. A full batch is
/// emitted immediately to bound buffering under heavy output. When the input
/// channel closes, all remaining buffered bytes are flushed before returning.
pub async fn run_coalescer(
    mut input: mpsc::Receiver<Vec<u8>>,
    output: mpsc::Sender<Vec<u8>>,
    config: ThrottleConfig,
) {
    let config = config.normalized();
    let mut ticker = tokio::time::interval_at(
        Instant::now() + config.flush_interval,
        config.flush_interval,
    );
    ticker.set_missed_tick_behavior(MissedTickBehavior::Delay);
    let mut buffer: VecDeque<u8> = VecDeque::new();

    loop {
        tokio::select! {
            maybe_chunk = input.recv() => {
                match maybe_chunk {
                    Some(chunk) => {
                        if chunk.is_empty() {
                            continue;
                        }
                        buffer.extend(chunk);
                        while buffer.len() >= config.max_batch_bytes {
                            if !send_batch(&mut buffer, &output, config.max_batch_bytes).await {
                                return;
                            }
                        }
                    }
                    None => {
                        while !buffer.is_empty() {
                            if !send_batch(&mut buffer, &output, config.max_batch_bytes).await {
                                return;
                            }
                        }
                        return;
                    }
                }
            }
            _ = ticker.tick() => {
                while !buffer.is_empty() {
                    if !send_batch(&mut buffer, &output, config.max_batch_bytes).await {
                        return;
                    }
                }
            }
            _ = output.closed() => {
                return;
            }
        }
    }
}

async fn send_batch(
    buffer: &mut VecDeque<u8>,
    output: &mpsc::Sender<Vec<u8>>,
    max_batch_bytes: usize,
) -> bool {
    let take = buffer.len().min(max_batch_bytes);
    if take == 0 {
        return true;
    }
    let batch: Vec<u8> = buffer.drain(..take).collect();
    output.send(batch).await.is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn config_clamps_window_and_batch_size() {
        let too_small = ThrottleConfig::new(Duration::from_millis(1), 0);
        assert_eq!(too_small.flush_interval, MIN_FLUSH_INTERVAL);
        assert_eq!(too_small.max_batch_bytes, 1);

        let too_large = ThrottleConfig::new(Duration::from_millis(500), 4096);
        assert_eq!(too_large.flush_interval, MAX_FLUSH_INTERVAL);
        assert_eq!(too_large.max_batch_bytes, 4096);

        let default = ThrottleConfig::default();
        assert_eq!(default.flush_interval, DEFAULT_FLUSH_INTERVAL);
        assert_eq!(default.max_batch_bytes, DEFAULT_MAX_BATCH_BYTES);
    }

    #[tokio::test]
    async fn high_frequency_chunks_are_coalesced_and_flushed_on_close() {
        let (input_tx, input_rx) = mpsc::channel(128);
        let (output_tx, mut output_rx) = mpsc::channel(128);
        let handle = tokio::spawn(run_coalescer(
            input_rx,
            output_tx,
            ThrottleConfig::new(Duration::from_millis(33), 8),
        ));

        let expected: Vec<u8> = (0..20_u8).collect();
        for byte in &expected {
            input_tx.send(vec![*byte]).await.unwrap();
        }
        drop(input_tx);

        let mut received = Vec::new();
        let mut batch_count = 0_usize;
        while let Some(batch) = output_rx.recv().await {
            assert!(!batch.is_empty());
            assert!(batch.len() <= 8);
            batch_count += 1;
            received.extend(batch);
        }
        handle.await.unwrap();

        assert_eq!(received, expected);
        assert!(batch_count >= 3, "20 bytes with batch limit 8 needs >= 3 batches");
        assert!(
            batch_count < expected.len(),
            "chunks should be coalesced, got {batch_count} batches"
        );
    }

    #[tokio::test]
    async fn large_frame_is_split_at_max_batch_bytes() {
        let (input_tx, input_rx) = mpsc::channel(4);
        let (output_tx, mut output_rx) = mpsc::channel(32);
        let handle = tokio::spawn(run_coalescer(
            input_rx,
            output_tx,
            ThrottleConfig::new(Duration::from_millis(24), 16),
        ));

        input_tx.send(vec![7_u8; 100]).await.unwrap();
        drop(input_tx);

        let mut batches = Vec::new();
        while let Some(batch) = output_rx.recv().await {
            assert!(batch.len() <= 16);
            batches.push(batch);
        }
        handle.await.unwrap();

        let lengths: Vec<usize> = batches.iter().map(Vec::len).collect();
        assert_eq!(lengths, vec![16, 16, 16, 16, 16, 16, 4]);
        assert!(batches.iter().flatten().all(|byte| *byte == 7));
    }

    #[tokio::test]
    async fn window_tick_flushes_without_closing_input() {
        let (input_tx, input_rx) = mpsc::channel(8);
        let (output_tx, mut output_rx) = mpsc::channel(8);
        let handle = tokio::spawn(run_coalescer(
            input_rx,
            output_tx,
            ThrottleConfig::new(Duration::from_millis(16), 1024),
        ));

        input_tx.send(b"hello".to_vec()).await.unwrap();
        let first = tokio::time::timeout(Duration::from_millis(500), output_rx.recv())
            .await
            .expect("window flush timed out")
            .expect("output closed");
        assert_eq!(first, b"hello");

        input_tx.send(b"a".to_vec()).await.unwrap();
        input_tx.send(b"b".to_vec()).await.unwrap();
        let mut got = Vec::new();
        while got.len() < 2 {
            let batch = tokio::time::timeout(Duration::from_millis(500), output_rx.recv())
                .await
                .expect("window flush timed out")
                .expect("output closed");
            got.extend(batch);
        }
        assert_eq!(got, b"ab");

        drop(input_tx);
        handle.await.unwrap();
    }

    #[test]
    fn byte_batch_buffer_caps_each_batch() {
        let mut buffer = ByteBatchBuffer::new(4);
        buffer.push(b"abcdefghij");
        assert_eq!(buffer.len(), 10);
        assert_eq!(buffer.take_batch().unwrap(), b"abcd");
        assert_eq!(buffer.len(), 6);
        assert_eq!(buffer.take_batch().unwrap(), b"efgh");
        assert_eq!(buffer.take_batch().unwrap(), b"ij");
        assert!(buffer.take_batch().is_none());
        assert!(buffer.is_empty());
    }

    #[tokio::test]
    async fn closed_empty_input_ends_without_output() {
        let (input_tx, input_rx) = mpsc::channel::<Vec<u8>>(4);
        let (output_tx, mut output_rx) = mpsc::channel::<Vec<u8>>(4);
        let handle = tokio::spawn(run_coalescer(input_rx, output_tx, ThrottleConfig::default()));
        drop(input_tx);
        let next = tokio::time::timeout(Duration::from_millis(500), output_rx.recv())
            .await
            .expect("task should exit promptly");
        assert!(next.is_none());
        handle.await.unwrap();
    }
}
