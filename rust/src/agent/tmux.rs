use crate::api::types::{
    AgentConversationMessage, AgentEnvironment, AgentSessionInfo, AgentToolCall, TmuxSessionInfo,
};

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
    let limit = limit.clamp(1, 500);
    let body = r#"cd "$HOME" 2>/dev/null || true
printf '@@LATCH_OPENCODE@@\n'
OPENCODE_OUT=""
DB=""
for candidate in "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db" "$HOME/.local/share/opencode/opencode.db" "$HOME/.opencode/opencode.db"; do
  if [ -f "$candidate" ]; then
    DB="$candidate"
    break
  fi
done
if command -v python3 >/dev/null 2>&1 && [ -n "$DB" ]; then
  OPENCODE_OUT=$(timeout 8 python3 - "$DB" "__LIMIT__" 2>/dev/null <<'LATCH_PY'
import json
import sqlite3
import sys

try:
    db = sys.argv[1]
    limit = int(sys.argv[2])
    con = sqlite3.connect(db, timeout=3)
    con.execute("PRAGMA busy_timeout = 2000")
    cur = con.cursor()
    tables = {row[0] for row in cur.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    table = "session_v2" if "session_v2" in tables else ("session" if "session" in tables else None)
    if table is not None:
        cols = {row[1] for row in cur.execute("PRAGMA table_info(" + table + ")")}
        title_expr = "title" if "title" in cols else "''"
        if "directory" in cols:
            directory_expr = "directory"
        elif "project_id" in cols and "project" in tables:
            directory_expr = "(SELECT worktree FROM project WHERE project.id = " + table + ".project_id)"
        else:
            directory_expr = "''"
        updated_col = "time_updated" if "time_updated" in cols else ("updated" if "updated" in cols else None)
        updated_expr = updated_col if updated_col is not None else "0"
        where = "WHERE parent_id IS NULL" if "parent_id" in cols else ""
        order = ("ORDER BY " + updated_expr + " DESC") if updated_col is not None else ""
        query = (
            "SELECT id, " + title_expr + ", " + directory_expr + ", " + updated_expr +
            " FROM " + table + " " + where + " " + order + " LIMIT ?"
        )
        sessions = []
        for sid, title, directory, updated in cur.execute(query, (limit,)):
            sid = str(sid or "").strip()
            if not sid:
                continue
            title = str(title or "").strip() or sid
            directory = str(directory or "").strip()
            try:
                updated = int(updated or 0)
            except Exception:
                updated = 0
            sessions.append({
                "id": sid,
                "title": title,
                "directory": directory,
                "updated": updated,
            })
        json.dump(sessions, sys.stdout, ensure_ascii=False)
except Exception:
    pass
LATCH_PY
)
fi
if [ -z "$OPENCODE_OUT" ] && command -v sqlite3 >/dev/null 2>&1 && [ -n "$DB" ]; then
  TABLE=$(timeout 5 sqlite3 -readonly "$DB" "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('session_v2','session') ORDER BY CASE name WHEN 'session_v2' THEN 0 ELSE 1 END LIMIT 1;" 2>/dev/null || true)
  if [ "$TABLE" = "session_v2" ] || [ "$TABLE" = "session" ]; then
    OPENCODE_OUT=$(timeout 8 sqlite3 -readonly -json "$DB" "SELECT id, COALESCE(NULLIF(title,''), id) AS title, COALESCE(directory,'') AS directory, time_updated AS updated FROM $TABLE WHERE parent_id IS NULL ORDER BY time_updated DESC LIMIT __LIMIT__" 2>/dev/null || true)
  fi
fi
if [ -z "$OPENCODE_OUT" ] && command -v opencode >/dev/null 2>&1; then
  OPENCODE_OUT=$(timeout 8 opencode session list --format json --max-count __LIMIT__ 2>/dev/null || true)
  [ -z "$OPENCODE_OUT" ] && OPENCODE_OUT=$(timeout 8 opencode session list --max-count __LIMIT__ 2>/dev/null || true)
  [ -z "$OPENCODE_OUT" ] && OPENCODE_OUT=$(timeout 8 opencode session list 2>/dev/null || true)
fi
printf '%s\n' "$OPENCODE_OUT"
printf '@@LATCH_OPENCODE_END@@\n'
"#;
    format!(
        "{AGENT_PATH_PRELUDE}\n{}",
        body.replace("__LIMIT__", &limit.to_string())
    )
}

const CONVERSATION_START: &str = "@@LATCH_CONVERSATION@@";
const CONVERSATION_END: &str = "@@LATCH_CONVERSATION_END@@";

pub fn build_load_conversation_command(session_id: &str, limit: u32) -> String {
    let limit = limit.clamp(1, 200);
    let body = r#"cd "$HOME" 2>/dev/null || true
printf '@@LATCH_CONVERSATION@@\n'
CONVERSATION_OUT=""
DB=""
for candidate in "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db" "$HOME/.local/share/opencode/opencode.db" "$HOME/.opencode/opencode.db"; do
  if [ -f "$candidate" ]; then
    DB="$candidate"
    break
  fi
done
if command -v python3 >/dev/null 2>&1 && [ -n "$DB" ]; then
  CONVERSATION_OUT=$(timeout 10 python3 - "$DB" __SESSION_ID__ __LIMIT__ 2>/dev/null <<'LATCH_PY'
import json
import sqlite3
import sys

def parse_json(raw):
    try:
        value = json.loads(raw or "{}")
        return value if isinstance(value, dict) else {}
    except Exception:
        return {}

try:
    db = sys.argv[1]
    sid = sys.argv[2]
    limit = int(sys.argv[3])
    con = sqlite3.connect(db, timeout=3)
    con.execute("PRAGMA busy_timeout = 2000")
    cur = con.cursor()
    tables = {row[0] for row in cur.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    if "session_message" in tables:
        columns = {row[1] for row in cur.execute("PRAGMA table_info(session_message)")}
        time_col = "time_created" if "time_created" in columns else "0"
        order = ("seq DESC, " if "seq" in columns else "") + time_col + " DESC"
        rows = cur.execute(
            "SELECT id, type, data, " + time_col + " FROM session_message "
            "WHERE session_id = ? AND type IN ('user', 'assistant') "
            "ORDER BY " + order + " LIMIT ?",
            (sid, limit),
        ).fetchall()
        rows.reverse()
        has_parts = "session_part" in tables
        messages = []
        for mid, mtype, raw, created in rows:
            data = parse_json(raw)
            timestamp = int(created or 0)
            time_obj = data.get("time")
            if isinstance(time_obj, dict) and isinstance(time_obj.get("created"), (int, float)):
                timestamp = int(time_obj["created"])
            if mtype == "user":
                text = str(data.get("text") or "").strip()
                if not text:
                    continue
                messages.append({"id": str(mid), "role": "user", "text": text, "tools": [], "time": timestamp})
            elif mtype == "assistant":
                texts = []
                tools = []
                if has_parts:
                    parts = cur.execute(
                        "SELECT type, data FROM session_part WHERE message_id = ? ORDER BY ordinal",
                        (mid,),
                    ).fetchall()
                    for ptype, praw in parts:
                        pdata = parse_json(praw)
                        if ptype == "text":
                            piece = str(pdata.get("text") or "").strip()
                            if piece:
                                texts.append(piece)
                        elif ptype == "tool":
                            state = pdata.get("state")
                            status = state.get("status") if isinstance(state, dict) else ""
                            tools.append({
                                "name": str(pdata.get("name") or "tool"),
                                "status": str(status or "unknown"),
                            })
                if not texts:
                    for item in data.get("content") or []:
                        if isinstance(item, dict) and item.get("type") == "text":
                            piece = str(item.get("text") or "").strip()
                            if piece:
                                texts.append(piece)
                text = "\n\n".join(texts).strip()
                active_tools = [
                    tool for tool in tools
                    if str(tool.get("status") or "").lower()
                    not in ("completed", "success", "done", "succeeded")
                ]
                if text or active_tools:
                    messages.append({
                        "id": str(mid),
                        "role": "assistant",
                        "text": text,
                        "tools": active_tools,
                        "time": timestamp,
                    })
        json.dump(messages, sys.stdout, ensure_ascii=False)
except Exception:
    pass
LATCH_PY
)
fi
printf '%s\n' "$CONVERSATION_OUT"
printf '@@LATCH_CONVERSATION_END@@\n'
"#;
    format!(
        "{AGENT_PATH_PRELUDE}\n{}",
        body
            .replace("__SESSION_ID__", &shell_quote(session_id))
            .replace("__LIMIT__", &limit.to_string())
    )
}

#[derive(serde::Deserialize)]
struct OpenCodeConversationJson {
    #[serde(default)]
    id: String,
    #[serde(default)]
    role: String,
    #[serde(default)]
    text: String,
    #[serde(default)]
    tools: Vec<OpenCodeToolJson>,
    #[serde(default)]
    time: Option<serde_json::Value>,
}

#[derive(serde::Deserialize)]
struct OpenCodeToolJson {
    #[serde(default)]
    name: String,
    #[serde(default)]
    status: String,
}

pub fn parse_agent_conversation(output: &str, limit: u32) -> Vec<AgentConversationMessage> {
    let limit = limit.clamp(1, 200) as usize;
    let Some(start) = output.find(CONVERSATION_START) else {
        return Vec::new();
    };
    let rest = &output[start + CONVERSATION_START.len()..];
    let Some(end) = rest.find(CONVERSATION_END) else {
        return Vec::new();
    };
    let body = rest[..end].trim();
    if body.is_empty() {
        return Vec::new();
    }
    let json_text = match (body.find('['), body.rfind(']')) {
        (Some(left), Some(right)) if right > left => &body[left..=right],
        _ => body,
    };
    let Ok(parsed) = serde_json::from_str::<Vec<OpenCodeConversationJson>>(json_text) else {
        return Vec::new();
    };
    let mut messages = Vec::new();
    for item in parsed {
        let id = item.id.trim();
        if id.is_empty() {
            continue;
        }
        let role = item.role.trim().to_ascii_lowercase();
        if role != "user" && role != "assistant" {
            continue;
        }
        let text = item.text.trim().to_owned();
        let tool_calls = item
            .tools
            .into_iter()
            .filter_map(|tool| {
                let name = tool.name.trim();
                if name.is_empty() {
                    return None;
                }
                let status = if tool.status.trim().is_empty() {
                    "unknown".to_owned()
                } else {
                    tool.status.trim().to_owned()
                };
                Some(AgentToolCall {
                    name: name.to_owned(),
                    status,
                })
            })
            .collect::<Vec<_>>();
        if text.is_empty() && tool_calls.is_empty() {
            continue;
        }
        messages.push(AgentConversationMessage {
            id: id.to_owned(),
            role,
            text,
            tool_calls,
            timestamp_ms: timestamp_value(item.time.as_ref()),
        });
    }
    if messages.len() > limit {
        let skip = messages.len() - limit;
        messages.drain(0..skip);
    }
    messages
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
    let limit = limit.clamp(1, 500) as usize;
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
    fn lists_opencode_sessions_from_all_projects_before_cli_fallback() {
        let command = build_list_agent_sessions_command(200);
        assert!(command.contains("opencode.db"));
        assert!(command.contains("session_v2"));
        assert!(command.contains("parent_id IS NULL"));
        assert!(command.contains("LATCH_PY"));
        assert!(command.contains("opencode session list --format json --max-count 200"));
        assert!(command.contains("@@LATCH_OPENCODE@@"));
        assert!(command.contains("@@LATCH_OPENCODE_END@@"));
        assert!(!command.contains("--all"));
    }

    #[test]
    fn loads_and_parses_opencode_conversation_messages() {
        let command = build_load_conversation_command("ses_abc'; rm -rf /", 40);
        assert!(command.contains("session_message"));
        assert!(command.contains("session_part"));
        assert!(command.contains("@@LATCH_CONVERSATION@@"));
        assert!(command.contains("@@LATCH_CONVERSATION_END@@"));
        assert!(command.contains("40"));
        assert!(command.contains(r"'ses_abc'\''; rm -rf /'"));
        assert!(!command.contains("__SESSION_ID__"));
        assert!(!command.contains("__LIMIT__"));

        let output = "@@LATCH_CONVERSATION@@\n[{\"id\":\"m1\",\"role\":\"user\",\"text\":\"你好\",\"tools\":[],\"time\":100},{\"id\":\"m2\",\"role\":\"assistant\",\"text\":\"## 结果\\n完成\",\"tools\":[{\"name\":\"shell\",\"status\":\"completed\"}],\"time\":200},{\"id\":\"m3\",\"role\":\"system\",\"text\":\"skip\"}]\n@@LATCH_CONVERSATION_END@@";
        let messages = parse_agent_conversation(output, 20);
        assert_eq!(messages.len(), 2);
        assert_eq!(messages[0].role, "user");
        assert_eq!(messages[0].text, "你好");
        assert_eq!(messages[0].timestamp_ms, 100);
        assert_eq!(messages[1].role, "assistant");
        assert!(messages[1].text.contains("完成"));
        assert_eq!(messages[1].tool_calls.len(), 1);
        assert_eq!(messages[1].tool_calls[0].name, "shell");
        assert_eq!(messages[1].tool_calls[0].status, "completed");
        assert_eq!(parse_agent_conversation("no markers", 20).len(), 0);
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
