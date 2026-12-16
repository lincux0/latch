//! SSH client, Actor-driven sessions, fingerprint verification and exec channels.

mod actor;
mod exec;
mod hostkey;
mod registry;
mod state;

pub use actor::{probe_host_key, spawn_session_actor, SessionHandle};
pub use exec::{execute_command, MAX_COMMAND_OUTPUT_BYTES};
pub use hostkey::{fingerprint_of, verify_host_key, HostKeyVerdict};
pub use registry::{global_registry, HostId, SessionRegistry};
pub use state::{ConnectionFsm, ReconnectGate, ReconnectPolicy};
