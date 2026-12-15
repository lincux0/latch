use crate::api::types::{AgentEnvironment, TmuxSessionInfo};

/// Non-login exec shells do not source ~/.bashrc; always prepend user tool paths.
pub const AGENT_PATH_PRELUDE: &str = r#"export PATH="$HOME/.local/bin:$HOME/.cargo/bin:/usr/local/bin:/usr/bin:/bin:$PATH";"#;

pub fn shell_quote(value: &str) -> String {
    if value.is_empty() {
        return "''".to_owned();
    }
    format!("'{}'", value.replace('\'', "'\\''"))
}

pub fn build_list_sessions_command() -> String {
    format!(
        "{AGENT_PATH_PRELUDE}\n\
         tmux list-sessions -F '#{{session_name}}\t#{{session_attached}}\t#{{session_windows}}' 2>/dev/null || true"
    )
}

pub fn parse_list_sessions(output: &str) -> Vec<TmuxSessionInfo> {
    let mut sessions = Vec::new();
    for line in output.lines() {
        let mut fields = line.split('\t');
        let Some(name) = fields.next() else {
            continue;
        };
        let Some(attached) = fields.next() else {
            continue;
        };
        let Some(windows) = fields.next() else {
            continue;
        };
        let name = name.trim();
        if name.is_empty() {
            continue;
        }
        sessions.push(TmuxSessionInfo {
            name: name.to_owned(),
            attached: matches!(attached.trim(), "1" | "true" | "yes"),
            windows: windows.trim().parse::<u32>().unwrap_or(0),
        });
    }
    sessions
}

pub fn build_ensure_session_command(session_name: &str, workdir: &str) -> String {
    let session = shell_quote(session_name);
    let directory = if workdir.trim().is_empty() {
        String::new()
    } else {
        format!(" -c {}", shell_quote(workdir))
    };
    format!(
        "{AGENT_PATH_PRELUDE}\n\
         tmux has-session -t {session} 2>/dev/null || tmux new-session -d -s {session}{directory}"
    )
}

pub fn build_attach_command(session_name: &str) -> String {
    // -A attaches to the named session or creates it when absent.
    format!("{AGENT_PATH_PRELUDE}\nexec tmux new-session -A -s {}", shell_quote(session_name))
}

pub fn build_probe_environment_command() -> String {
    format!(
        "{AGENT_PATH_PRELUDE}\n\
         printf '__LATCH_TMUX__%s\\n' \"$(command -v tmux 2>/dev/null || true)\"\n\
         printf '__LATCH_SHELL__%s\\n' \"${{SHELL:-/bin/sh}}\"\n\
         printf '__LATCH_PATH__%s\\n' \"$PATH\""
    )
}

pub fn parse_environment(output: &str) -> AgentEnvironment {
    let mut tmux_path = None;
    let mut shell = "/bin/sh".to_owned();
    let mut path = String::new();
    for line in output.lines() {
        if let Some(value) = line.strip_prefix("__LATCH_TMUX__") {
            let value = value.trim();
            if !value.is_empty() {
                tmux_path = Some(value.to_owned());
            }
        } else if let Some(value) = line.strip_prefix("__LATCH_SHELL__") {
            let value = value.trim();
            if !value.is_empty() {
                shell = value.to_owned();
            }
        } else if let Some(value) = line.strip_prefix("__LATCH_PATH__") {
            path = value.trim().to_owned();
        }
    }
    AgentEnvironment {
        tmux_path,
        shell,
        path,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shell_quote_neutralizes_tmux_and_shell_injection() {
        assert_eq!(shell_quote("agent-1"), "'agent-1'");
        assert_eq!(shell_quote("a'b"), "'a'\\''b'");
        let malicious = "agent'; rm -rf /; echo pwned #";
        let quoted = shell_quote(malicious);
        assert!(quoted.starts_with('\''));
        assert!(quoted.ends_with('\''));
        assert!(quoted.contains("'\\''"));
        assert_eq!(
            quoted,
            format!("'{}'", malicious.replace('\'', "'\\''"))
        );
    }

    #[test]
    fn ensure_session_command_quotes_name_and_workdir() {
        let command = build_ensure_session_command("agent; touch /tmp/pwn", "/srv/my app; rm -rf /");
        assert!(command.contains("tmux has-session -t 'agent; touch /tmp/pwn'"));
        assert!(command.contains("-s 'agent; touch /tmp/pwn'"));
        assert!(command.contains("-c '/srv/my app; rm -rf /'"));
        assert!(command.contains("$HOME/.local/bin"));
        assert!(command.contains("$HOME/.cargo/bin"));
    }

    #[test]
    fn attach_command_creates_or_attaches_safely() {
        let command = build_attach_command("agent-1");
        assert!(command.contains("new-session -A -s 'agent-1'"));
        assert!(command.contains(AGENT_PATH_PRELUDE));
    }

    #[test]
    fn parses_tmux_session_list() {
        let output = "agent-1\t1\t3\nwork\t0\t1\n";
        let sessions = parse_list_sessions(output);
        assert_eq!(sessions.len(), 2);
        assert_eq!(sessions[0].name, "agent-1");
        assert!(sessions[0].attached);
        assert_eq!(sessions[0].windows, 3);
        assert!(!sessions[1].attached);
        assert_eq!(sessions[1].windows, 1);
    }

    #[test]
    fn parses_agent_environment_markers() {
        let output = "__LATCH_TMUX__/home/me/.local/bin/tmux\n__LATCH_SHELL__/bin/bash\n__LATCH_PATH__/home/me/.local/bin:/usr/bin\n";
        let env = parse_environment(output);
        assert_eq!(env.tmux_path.as_deref(), Some("/home/me/.local/bin/tmux"));
        assert_eq!(env.shell, "/bin/bash");
        assert!(env.path.contains("/home/me/.local/bin"));
    }
}
