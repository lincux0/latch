//! tmux controller, vt100 screen parser and approval prompt detection.

mod input;
mod pty;
mod screen;
mod tmux;

pub use input::{clamp_rows, clamp_virtual_width, encode_bracketed_paste};
pub use pty::{spawn_agent_pty, AgentPtyCommand};
pub use screen::{PromptMatch, ScreenAnalyzer, ScreenSummary};
pub use tmux::{
    agent_tmux_session_name, build_attach_command, build_ensure_agent_session_command,
    build_ensure_session_command, build_list_agent_sessions_command, build_list_sessions_command,
    build_load_conversation_command, build_probe_environment_command, normalize_agent_source,
    parse_agent_conversation, parse_agent_sessions, parse_environment, parse_list_sessions,
    shell_quote,
};
