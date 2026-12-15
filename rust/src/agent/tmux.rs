use crate::api::types::{AgentEnvironment, AgentSessionInfo, TmuxSessionInfo};

/// Non-login exec shells do not source ~/.bashrc; always prepend user tool paths.
pub const AGENT_PATH_PRELUDE: &str = r#"export PATH="$HOME/.opencode/bin:$HOME/.bun/bin:$HOME/.local/bin:$HOME/.cargo/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin:$PATH";"#;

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

const OPENCODE_START: &str = "@@LATCH_OPENCODE@@";
const OPENCODE_END: &str = "@@LATCH_OPENCODE_END@@";

pub fn build_list_agent_sessions_command(limit: u32) -> String {
    let limit = limit.clamp(1, 200);
    format!(
        "{AGENT_PATH_PRELUDE}\n\
         cd \"$HOME\" 2>/dev/null || true\n\
         if command -v opencode >/dev/null 2>&1; then\n\
         \x20 printf '{OPENCODE_START}\\n'\n\
         \x20 OPENCODE_OUT=$(timeout 8 opencode session list --all --format json --max-count {limit} 2>/dev/null) || OPENCODE_OUT=\n\
         \x20 [ -z \"$OPENCODE_OUT\" ] && OPENCODE_OUT=$(timeout 8 opencode session list --format json --max-count {limit} 2>/dev/null)\n\
         \x20 [ -z \"$OPENCODE_OUT\" ] && OPENCODE_OUT=$(timeout 8 opencode session list --all --max-count {limit} 2>/dev/null)\n\
         \x20 [ -z \"$OPENCODE_OUT\" ] && OPENCODE_OUT=$(timeout 8 opencode session list --max-count {limit} 2>/dev/null)\n\
         \x20 [ -z \"$OPENCODE_OUT\" ] && OPENCODE_OUT=$(timeout 8 opencode session list 2>/dev/null)\n\
         \x20 printf '%s\\n' \"$OPENCODE_OUT\"\n\
         \x20 printf '{OPENCODE_END}\\n'\n\
         fi"
    )
}

#[derive(serde::Deserialize)]
struct OpenCodeSessionJson {
    #[serde(default)]
    id: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    directory: String,
    #[serde(default)]
    updated: Option<serde_json::Value>,
}

pub fn parse_agent_sessions(output: &str, limit: u32) -> Vec<AgentSessionInfo> {
    let limit = limit.clamp(1, 200) as usize;
    let Some(start) = output.find(OPENCODE_START) else {
        return Vec::new();
    };
    let rest = &output[start + OPENCODE_START.len()..];
    let Some(end) = rest.find(OPENCODE_END) else {
        return Vec::new();
    };
    let body = rest[..end].trim();
    if body.is_empty() {
        return Vec::new();
    }

    let mut sessions = Vec::new();
    let json_text = match (body.find('['), body.rfind(']')) {
        (Some(left), Some(right)) if right > left => &body[left..=right],
        _ => body,
    };
    if let Ok(parsed) = serde_json::from_str::<Vec<OpenCodeSessionJson>>(json_text) {
        for item in parsed {
            let id = item.id.trim();
            if id.is_empty() {
                continue;
            }
            let title = if item.title.trim().is_empty() {
                id.to_owned()
            } else {
                item.title.trim().to_owned()
            };
            sessions.push(AgentSessionInfo {
                id: id.to_owned(),
                title,
                directory: item.directory.trim().to_owned(),
                updated_at_ms: timestamp_value(item.updated.as_ref()),
                source: "opencode".to_owned(),
            });
        }
        sort_agent_sessions(&mut sessions);
        sessions.truncate(limit);
        return sessions;
    }

    for line in body.lines() {
        let fields: Vec<&str> = line.split('\t').collect();
        let Some(id) = fields.first().map(|value| value.trim()) else {
            continue;
        };
        if !id.starts_with("ses_") {
            continue;
        }
        let title = fields
            .get(1)
            .map(|value| value.trim())
            .filter(|value| !value.is_empty())
            .unwrap_or(id);
        sessions.push(AgentSessionInfo {
            id: id.to_owned(),
            title: title.to_owned(),
            directory: String::new(),
            updated_at_ms: 0,
            source: "opencode".to_owned(),
        });
    }
    sort_agent_sessions(&mut sessions);
    sessions.truncate(limit);
    sessions
}

fn sort_agent_sessions(sessions: &mut [AgentSessionInfo]) {
    sessions.sort_by(|left, right| {
        right
            .updated_at_ms
            .cmp(&left.updated_at_ms)
            .then_with(|| left.title.cmp(&right.title))
    });
}

fn timestamp_value(value: Option<&serde_json::Value>) -> i64 {
    match value {
        Some(serde_json::Value::Number(number)) => number.as_i64().unwrap_or(0),
        Some(serde_json::Value::String(text)) => text.trim().parse::<i64>().unwrap_or(0),
        _ => 0,
    }
}

pub fn opencode_tmux_session_name(session_id: &str) -> String {
    let cleaned: String = session_id
        .chars()
        .filter(|character| character.is_ascii_alphanumeric() || *character == '_' || *character == '-')
        .collect();
    let suffix: String = cleaned
        .chars()
        .rev()
        .take(12)
        .collect::<String>()
        .chars()
        .rev()
        .collect();
    if suffix.is_empty() {
        "latch-opencode".to_owned()
    } else {
        format!("latch-oc-{suffix}")
    }
}

pub fn build_ensure_opencode_session_command(session_id: &str, directory: &str) -> String {
    let tmux_name = shell_quote(&opencode_tmux_session_name(session_id));
    let directory_set = if directory.trim().is_empty() {
        "OC_DIR=\"$HOME\"".to_owned()
    } else {
        format!("OC_DIR={}", shell_quote(directory))
    };
    let launch = format!(
        "{AGENT_PATH_PRELUDE} exec opencode -s {}",
        shell_quote(session_id)
    );
    let launch_arg = shell_quote(&launch);
    format!(
        "{AGENT_PATH_PRELUDE}\n\
         {directory_set}\n\
         [ -d \"$OC_DIR\" ] || OC_DIR=\"$HOME\"\n\
         tmux has-session -t {tmux_name} 2>/dev/null || tmux new-session -d -s {tmux_name} -c \"$OC_DIR\" {launch_arg}"
    )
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
    fn parses_opencode_sessions_json_and_tsv() {
        let json = "@@LATCH_OPENCODE@@\n[{\"id\":\"ses_abc\",\"title\":\"修复登录\",\"directory\":\"/srv/app\",\"updated\":123456}]\n@@LATCH_OPENCODE_END@@\n";
        let sessions = parse_agent_sessions(json, 20);
        assert_eq!(sessions.len(), 1);
        assert_eq!(sessions[0].id, "ses_abc");
        assert_eq!(sessions[0].title, "修复登录");
        assert_eq!(sessions[0].directory, "/srv/app");
        assert_eq!(sessions[0].updated_at_ms, 123456);
        assert_eq!(sessions[0].source, "opencode");

        let tsv = "@@LATCH_OPENCODE@@\nses_def\t重构监控\t10:56\n@@LATCH_OPENCODE_END@@";
        let sessions = parse_agent_sessions(tsv, 20);
        assert_eq!(sessions.len(), 1);
        assert_eq!(sessions[0].id, "ses_def");
        assert_eq!(sessions[0].title, "重构监控");
        assert!(parse_agent_sessions("no marker", 20).is_empty());
    }

    #[test]
    fn opencode_launch_command_quotes_and_restores_session() {
        let name = opencode_tmux_session_name("ses_abc'; rm -rf /");
        assert!(name.starts_with("latch-oc-"));
        assert!(!name.contains(' '));
        let command = build_ensure_opencode_session_command("ses_abc", "/srv/my app");
        assert!(command.contains("new-session -d -s 'latch-oc-"));
        assert!(command.contains("-c \"$OC_DIR\""));
        assert!(command.contains("OC_DIR='/srv/my app'"));
        assert!(command.contains("exec opencode -s"));
        assert!(command.contains("ses_abc"));
        assert!(command.contains("$HOME/.opencode/bin"));
    }

    #[test]
    fn opencode_sessions_sort_by_updated_desc_and_limit() {
        let json = "@@LATCH_OPENCODE@@\n[{\"id\":\"ses_old\",\"title\":\"旧会话\",\"updated\":100},{\"id\":\"ses_new\",\"title\":\"新会话\",\"updated\":300},{\"id\":\"ses_mid\",\"title\":\"中间\",\"updated\":200}]\n@@LATCH_OPENCODE_END@@";
        let sessions = parse_agent_sessions(json, 2);
        assert_eq!(sessions.len(), 2);
        assert_eq!(sessions[0].id, "ses_new");
        assert_eq!(sessions[1].id, "ses_mid");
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
