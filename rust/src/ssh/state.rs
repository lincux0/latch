use std::time::Duration;

use crate::api::types::ConnectionState;

#[derive(Debug, Clone)]
pub struct ReconnectPolicy {
    pub base_delay: Duration,
    pub max_delay: Duration,
    pub max_attempts: u32,
}

impl Default for ReconnectPolicy {
    fn default() -> Self {
        Self {
            base_delay: Duration::from_millis(500),
            max_delay: Duration::from_secs(30),
            max_attempts: 6,
        }
    }
}

impl ReconnectPolicy {
    pub fn delay_for_attempt(&self, attempt: u32) -> Duration {
        if attempt == 0 {
            return Duration::ZERO;
        }
        let shift = attempt.saturating_sub(1).min(31);
        let factor = 1_u128 << shift;
        let max_millis = self.max_delay.as_millis().max(1);
        let millis = (self.base_delay.as_millis().max(1) * factor).min(max_millis);
        Duration::from_millis(millis as u64)
    }
}

#[derive(Debug, Clone)]
pub struct ConnectionFsm {
    state: ConnectionState,
    attempt: u32,
}

impl Default for ConnectionFsm {
    fn default() -> Self {
        Self {
            state: ConnectionState::Disconnected,
            attempt: 0,
        }
    }
}

impl ConnectionFsm {
    pub fn state(&self) -> &ConnectionState {
        &self.state
    }

    pub fn attempt(&self) -> u32 {
        self.attempt
    }

    pub fn begin_connect(&mut self) {
        self.attempt = 0;
        self.state = ConnectionState::Connecting;
    }

    pub fn on_connected(&mut self) {
        self.attempt = 0;
        self.state = ConnectionState::Connected;
    }

    pub fn fail_initial(&mut self, reason: impl Into<String>) {
        self.attempt = 0;
        self.state = ConnectionState::Failed {
            reason: reason.into(),
        };
    }

    pub fn begin_reconnect(&mut self) {
        self.attempt = 1;
        self.state = ConnectionState::Reconnecting { attempt: 1 };
    }

    pub fn note_retry_failure(
        &mut self,
        policy: &ReconnectPolicy,
        reason: impl Into<String>,
    ) -> Option<Duration> {
        let max_attempts = policy.max_attempts.max(1);
        if self.attempt >= max_attempts {
            self.state = ConnectionState::Failed {
                reason: reason.into(),
            };
            None
        } else {
            self.attempt += 1;
            self.state = ConnectionState::Reconnecting {
                attempt: self.attempt,
            };
            Some(policy.delay_for_attempt(self.attempt))
        }
    }

    pub fn on_disconnect(&mut self) {
        self.attempt = 0;
        self.state = ConnectionState::Disconnected;
    }
}

/// Coalesces concurrent reconnect requests into one in-flight reconnect loop.
#[derive(Debug, Default)]
pub struct ReconnectGate {
    active: bool,
}

impl ReconnectGate {
    pub fn try_begin(&mut self) -> bool {
        if self.active {
            false
        } else {
            self.active = true;
            true
        }
    }

    pub fn is_active(&self) -> bool {
        self.active
    }

    pub fn finish(&mut self) {
        self.active = false;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn policy() -> ReconnectPolicy {
        ReconnectPolicy {
            base_delay: Duration::from_millis(100),
            max_delay: Duration::from_millis(350),
            max_attempts: 4,
        }
    }

    #[test]
    fn backoff_doubles_and_caps() {
        let policy = policy();
        assert_eq!(policy.delay_for_attempt(0), Duration::ZERO);
        assert_eq!(policy.delay_for_attempt(1), Duration::from_millis(100));
        assert_eq!(policy.delay_for_attempt(2), Duration::from_millis(200));
        assert_eq!(policy.delay_for_attempt(3), Duration::from_millis(350));
        assert_eq!(policy.delay_for_attempt(8), Duration::from_millis(350));
    }

    #[test]
    fn fsm_walks_disconnected_connecting_connected() {
        let mut fsm = ConnectionFsm::default();
        assert_eq!(fsm.state(), &ConnectionState::Disconnected);
        fsm.begin_connect();
        assert_eq!(fsm.state(), &ConnectionState::Connecting);
        fsm.on_connected();
        assert_eq!(fsm.state(), &ConnectionState::Connected);
        fsm.on_disconnect();
        assert_eq!(fsm.state(), &ConnectionState::Disconnected);
    }

    #[test]
    fn fsm_retries_with_backoff_until_failed() {
        let policy = policy();
        let mut fsm = ConnectionFsm::default();
        fsm.on_connected();
        fsm.begin_reconnect();
        assert_eq!(
            fsm.state(),
            &ConnectionState::Reconnecting { attempt: 1 }
        );

        assert_eq!(
            fsm.note_retry_failure(&policy, "attempt 1 failed"),
            Some(Duration::from_millis(200))
        );
        assert_eq!(
            fsm.state(),
            &ConnectionState::Reconnecting { attempt: 2 }
        );

        assert!(fsm
            .note_retry_failure(&policy, "attempt 2 failed")
            .is_some());
        assert!(fsm
            .note_retry_failure(&policy, "attempt 3 failed")
            .is_some());
        assert_eq!(
            fsm.note_retry_failure(&policy, "attempt 4 failed"),
            None
        );
        assert_eq!(
            fsm.state(),
            &ConnectionState::Failed {
                reason: "attempt 4 failed".to_owned()
            }
        );
    }

    #[test]
    fn initial_failure_goes_to_error_state() {
        let mut fsm = ConnectionFsm::default();
        fsm.begin_connect();
        fsm.fail_initial("auth rejected");
        assert_eq!(
            fsm.state(),
            &ConnectionState::Failed {
                reason: "auth rejected".to_owned()
            }
        );
    }

    #[test]
    fn reconnect_gate_coalesces_concurrent_requests() {
        let mut gate = ReconnectGate::default();
        assert!(gate.try_begin());
        assert!(!gate.try_begin());
        assert!(gate.is_active());
        gate.finish();
        assert!(!gate.is_active());
        assert!(gate.try_begin());
    }
}
