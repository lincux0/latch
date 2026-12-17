use sha2::{Digest, Sha256};

use crate::api::types::{
    AgentConversationMessage, AgentEnvironment, AgentSessionInfo, AgentToolCall, AgentWorkItem,
    TmuxSessionInfo,
};

/// Non-login exec shells do not source ~/.bashrc; always prepend user tool paths.
pub const AGENT_PATH_PRELUDE: &str = r#"export PATH="$HOME/.opencode/bin:$HOME/.bun/bin:$HOME/.npm-global/bin:$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.local/share/claude/bin:/usr/local/bin:/usr/bin:/bin:/snap/bin:$PATH";"#;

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

pub fn normalize_agent_source(source: &str) -> &'static str {
    match source.trim().to_ascii_lowercase().as_str() {
        "claude" | "claude_code" | "claude-code" => "claude",
        "codex" => "codex",
        "antigravity" | "agy" => "antigravity",
        _ => "opencode",
    }
}

pub fn agent_tmux_prefix(source: &str) -> &'static str {
    match normalize_agent_source(source) {
        "claude" => "latch-cc-",
        "codex" => "latch-cx-",
        "antigravity" => "latch-ag-",
        _ => "latch-oc-",
    }
}

pub fn build_list_agent_sessions_command(source: &str, limit: u32) -> String {
    let source = normalize_agent_source(source);
    let limit = limit.clamp(1, 500);
    let body = r##"cd "$HOME" 2>/dev/null || true
printf '@@LATCH_OPENCODE@@\n'
OPENCODE_OUT=""
if command -v python3 >/dev/null 2>&1; then
  OPENCODE_OUT=$(timeout 20 python3 - __SOURCE__ __LIMIT__ <<'LATCH_PY'
import datetime
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import urllib.parse

source = sys.argv[1]
limit = int(sys.argv[2])
home = os.path.expanduser("~")
sessions = []
errors = []


def add(sid, title, directory, updated, src):
    sid = str(sid or "").strip()
    if not sid:
        return
    title = str(title or "").strip() or sid
    directory = str(directory or "").strip()
    try:
        updated = int(updated or 0)
    except Exception:
        updated = 0
    sessions.append({
        "id": sid,
        "title": title[:200],
        "directory": directory,
        "updated": updated,
        "source": src,
    })


def parse_iso_ms(value):
    text = str(value or "").strip()
    if not text:
        return 0
    text = text.replace("Z", "+00:00")
    try:
        return int(datetime.datetime.fromisoformat(text).timestamp() * 1000)
    except Exception:
        pass
    try:
        text = re.sub(r"(\.\d{6})\d+", r"\1", text)
        if "T" not in text:
            text = text.replace(" ", "T", 1)
        return int(datetime.datetime.fromisoformat(text).timestamp() * 1000)
    except Exception:
        return 0


def open_sqlite_readonly(path):
    uri = "file:%s?mode=ro" % urllib.parse.quote(path, safe="/")
    return sqlite3.connect(uri, uri=True, timeout=3)


def iter_lines(path, max_lines=None):
    if path.endswith(".zst"):
        zstd = shutil.which("zstd")
        if not zstd:
            return
        try:
            proc = subprocess.Popen(
                [zstd, "-dc", path],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                encoding="utf-8",
                errors="ignore",
            )
        except Exception:
            return
        try:
            for idx, line in enumerate(proc.stdout):
                if max_lines is not None and idx >= max_lines:
                    break
                yield line
        finally:
            try:
                if proc.stdout is not None:
                    proc.stdout.close()
            except Exception:
                pass
            try:
                proc.terminate()
            except Exception:
                pass
            try:
                proc.wait(timeout=2)
            except Exception:
                try:
                    proc.kill()
                    proc.wait(timeout=1)
                except Exception:
                    pass
    else:
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as handle:
                for idx, line in enumerate(handle):
                    if max_lines is not None and idx >= max_lines:
                        break
                    yield line
        except Exception as exc:
            errors.append("read %s: %s" % (path, exc))
            return


if source == "opencode":
    db = ""
    for candidate in (
        os.path.join(
            os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share"),
            "opencode",
            "opencode.db",
        ),
        os.path.join(home, ".local", "share", "opencode", "opencode.db"),
        os.path.join(home, ".opencode", "opencode.db"),
    ):
        if os.path.isfile(candidate):
            db = candidate
            break
    if db:
        con = None
        try:
            con = open_sqlite_readonly(db)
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
                for sid, title, directory, updated in cur.execute(query, (limit,)):
                    add(sid, title, directory, updated, "opencode")
        except Exception as exc:
            errors.append("opencode: %s" % exc)
        finally:
            if con is not None:
                try:
                    con.close()
                except Exception:
                    pass
    else:
        # Leave stdout empty so the shell layer can fall back to `opencode session list`.
        sys.exit(0)
elif source == "claude":
    base = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(home, ".claude")
    projects = os.path.join(base, "projects")
    if os.path.isdir(projects):
        for project_dir in os.listdir(projects):
            pdir = os.path.join(projects, project_dir)
            if not os.path.isdir(pdir):
                continue
            try:
                names = os.listdir(pdir)
            except Exception as exc:
                errors.append("claude list %s: %s" % (pdir, exc))
                continue
            for name in names:
                if not name.endswith(".jsonl"):
                    continue
                path = os.path.join(pdir, name)
                if not os.path.isfile(path):
                    continue
                sid = name[:-6]
                try:
                    mtime_ms = int(os.path.getmtime(path) * 1000)
                except Exception:
                    mtime_ms = 0
                custom_title = ""
                summary_title = ""
                first_prompt = ""
                cwd = ""
                sidechain = False
                for line in iter_lines(path, 300):
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(obj, dict):
                        continue
                    if obj.get("isSidechain") is True:
                        sidechain = True
                        break
                    if not cwd:
                        value = obj.get("cwd")
                        if isinstance(value, str) and value:
                            cwd = value
                    if obj.get("type") == "custom-title":
                        value = obj.get("customTitle") or obj.get("title")
                        if isinstance(value, str) and value.strip():
                            custom_title = value.strip()
                    if not summary_title and isinstance(obj.get("summary"), str) and obj["summary"].strip():
                        summary_title = obj["summary"].strip()
                    if not first_prompt and obj.get("type") == "user" and not obj.get("isMeta") and not obj.get("isCompactSummary"):
                        msg = obj.get("message")
                        content = msg.get("content") if isinstance(msg, dict) else msg
                        texts = []
                        if isinstance(content, str):
                            texts = [content]
                        elif isinstance(content, list):
                            for block in content:
                                if isinstance(block, dict) and block.get("type") == "text" and isinstance(block.get("text"), str):
                                    texts.append(block["text"])
                        prompt = " ".join(t.strip() for t in texts if t.strip()).strip()
                        if prompt:
                            first_prompt = prompt[:200]
                if sidechain:
                    continue
                if not cwd:
                    slug = project_dir
                    if slug.startswith("-"):
                        cwd = "/" + slug[1:].replace("-", "/")
                    else:
                        cwd = "/" + slug.replace("-", "/")
                add(sid, custom_title or summary_title or first_prompt, cwd, mtime_ms, "claude")
elif source == "codex":
    codex_home = os.environ.get("CODEX_HOME") or os.path.join(home, ".codex")
    codex_titles = {}
    index_path = os.path.join(codex_home, "session_index.jsonl")
    if os.path.isfile(index_path):
        for line in iter_lines(index_path, 2000):
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if isinstance(obj, dict):
                sid = obj.get("id")
                name = obj.get("thread_name")
                if isinstance(sid, str) and isinstance(name, str) and name.strip():
                    codex_titles[sid] = name.strip()
    base = os.path.join(codex_home, "sessions")
    if os.path.isdir(base):
        for root, dirs, files in os.walk(
            base, onerror=lambda exc: errors.append("codex walk: %s" % exc)
        ):
            for name in files:
                if not name.startswith("rollout-"):
                    continue
                if not (name.endswith(".jsonl") or name.endswith(".jsonl.zst")):
                    continue
                path = os.path.join(root, name)
                stem = name
                for suffix in (".jsonl.zst", ".jsonl"):
                    if stem.endswith(suffix):
                        stem = stem[:-len(suffix)]
                        break
                fallback_id = stem[-36:] if len(stem) >= 36 else stem
                sid = ""
                cwd = ""
                first_prompt = ""
                try:
                    mtime_ms = int(os.path.getmtime(path) * 1000)
                except Exception:
                    mtime_ms = 0
                for line in iter_lines(path, 400):
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(obj, dict):
                        continue
                    if obj.get("type") == "session_meta":
                        payload = obj.get("payload") if isinstance(obj.get("payload"), dict) else {}
                        if not sid and isinstance(payload.get("id"), str) and payload["id"].strip():
                            sid = payload["id"].strip()
                        if not cwd and isinstance(payload.get("cwd"), str) and payload["cwd"].strip():
                            cwd = payload["cwd"].strip()
                        continue
                    if obj.get("type") == "response_item":
                        payload = obj.get("payload") if isinstance(obj.get("payload"), dict) else {}
                        if payload.get("type") == "message" and payload.get("role") == "user" and not first_prompt:
                            texts = []
                            for block in payload.get("content") or []:
                                if isinstance(block, dict) and isinstance(block.get("text"), str) and block["text"].strip():
                                    texts.append(block["text"].strip())
                            prompt = " ".join(texts).strip()
                            if prompt:
                                first_prompt = prompt[:200]
                if not sid:
                    sid = fallback_id
                add(sid, codex_titles.get(sid) or first_prompt, cwd, mtime_ms, "codex")
elif source == "antigravity":
    cli_dir = os.path.join(home, ".gemini", "antigravity-cli")
    db = os.path.join(cli_dir, "conversation_summaries.db")
    conv_dir = os.path.join(cli_dir, "conversations")
    if os.path.isfile(db):
        con = None
        try:
            con = open_sqlite_readonly(db)
            con.execute("PRAGMA busy_timeout = 2000")
            cur = con.cursor()
            rows = cur.execute(
                "SELECT conversation_id, title, preview, last_modified_time, workspace_uris "
                "FROM conversation_summaries WHERE parent_conversation_id = '' "
                "ORDER BY last_modified_time DESC LIMIT ?",
                (limit,),
            ).fetchall()
            for cid, title, preview, modified, workspaces in rows:
                cid = str(cid or "").strip()
                if not cid:
                    continue
                if os.path.isdir(conv_dir) and not os.path.isfile(os.path.join(conv_dir, cid + ".db")):
                    transcript = os.path.join(
                        cli_dir, "brain", cid, ".system_generated", "logs", "transcript_full.jsonl"
                    )
                    if not os.path.isfile(transcript):
                        continue
                directory = ""
                try:
                    parsed = json.loads(workspaces or "[]")
                    if isinstance(parsed, list):
                        for uri in parsed:
                            if not isinstance(uri, str):
                                continue
                            if uri.startswith("file://"):
                                parsed_uri = urllib.parse.urlparse(uri)
                                directory = urllib.parse.unquote(parsed_uri.path)
                                break
                            if uri.startswith("/"):
                                directory = uri
                                break
                except Exception:
                    pass
                add(cid, title or preview, directory, parse_iso_ms(modified), "antigravity")
        except Exception as exc:
            errors.append("antigravity: %s" % exc)
        finally:
            if con is not None:
                try:
                    con.close()
                except Exception:
                    pass

if errors:
    sys.stderr.write("; ".join(errors) + "\n")
    sys.exit(2)
sessions.sort(key=lambda item: item["updated"], reverse=True)
json.dump(sessions[:limit], sys.stdout, ensure_ascii=False)
LATCH_PY
)
  PYTHON_STATUS=$?
  if [ "$PYTHON_STATUS" -ne 0 ]; then
    if [ "__SOURCE__" = "opencode" ] && command -v opencode >/dev/null 2>&1; then
      OPENCODE_OUT=""
      PROBE_FAILED_STATUS="$PYTHON_STATUS"
    else
      printf '@@LATCH_ERROR@@agent session probe failed (python exit %s)\n' "$PYTHON_STATUS" >&2
      exit "$PYTHON_STATUS"
    fi
  fi
fi
DB=""
for candidate in "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db" "$HOME/.local/share/opencode/opencode.db" "$HOME/.opencode/opencode.db"; do
  if [ -f "$candidate" ]; then
    DB="$candidate"
    break
  fi
done
if [ -z "$OPENCODE_OUT" ] && [ -z "${PROBE_FAILED_STATUS:-}" ] && [ "__SOURCE__" = "opencode" ] && command -v sqlite3 >/dev/null 2>&1 && [ -n "$DB" ]; then
  TABLE=$(timeout 5 sqlite3 -readonly "$DB" "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('session_v2','session') ORDER BY CASE name WHEN 'session_v2' THEN 0 ELSE 1 END LIMIT 1;" 2>/dev/null)
  TABLE_STATUS=$?
  if [ "$TABLE_STATUS" -ne 0 ]; then
    if command -v opencode >/dev/null 2>&1; then
      PROBE_FAILED_STATUS="$TABLE_STATUS"
    else
      printf '@@LATCH_ERROR@@sqlite fallback probe failed (exit %s)\n' "$TABLE_STATUS" >&2
      exit "$TABLE_STATUS"
    fi
  elif [ "$TABLE" = "session_v2" ] || [ "$TABLE" = "session" ]; then
    OPENCODE_OUT=$(timeout 8 sqlite3 -readonly -json "$DB" "SELECT id, COALESCE(NULLIF(title,''), id) AS title, COALESCE(directory,'') AS directory, time_updated AS updated, 'opencode' AS source FROM $TABLE WHERE parent_id IS NULL ORDER BY time_updated DESC LIMIT __LIMIT__" 2>/dev/null)
    QUERY_STATUS=$?
    if [ "$QUERY_STATUS" -ne 0 ]; then
      if command -v opencode >/dev/null 2>&1; then
        OPENCODE_OUT=""
        PROBE_FAILED_STATUS="$QUERY_STATUS"
      else
        printf '@@LATCH_ERROR@@sqlite session query failed (exit %s)\n' "$QUERY_STATUS" >&2
        exit "$QUERY_STATUS"
      fi
    fi
  fi
fi
if [ -z "$OPENCODE_OUT" ] && [ "__SOURCE__" = "opencode" ] && command -v opencode >/dev/null 2>&1; then
  FALLBACK_OK=false
  OPENCODE_OUT=$(timeout 8 opencode session list --format json --max-count __LIMIT__ 2>/dev/null) && FALLBACK_OK=true
  if [ -z "$OPENCODE_OUT" ]; then
    OPENCODE_OUT=$(timeout 8 opencode session list --max-count __LIMIT__ 2>/dev/null) && FALLBACK_OK=true
  fi
  if [ -z "$OPENCODE_OUT" ]; then
    OPENCODE_OUT=$(timeout 8 opencode session list 2>/dev/null) && FALLBACK_OK=true
  fi
  if [ "$FALLBACK_OK" != "true" ]; then
    printf '@@LATCH_ERROR@@opencode session list failed\n' >&2
    exit "${PROBE_FAILED_STATUS:-1}"
  fi
  PROBE_FAILED_STATUS=""
fi
if [ -n "${PROBE_FAILED_STATUS:-}" ]; then
  printf '@@LATCH_ERROR@@agent session probe failed (exit %s)\n' "$PROBE_FAILED_STATUS" >&2
  exit "$PROBE_FAILED_STATUS"
fi
if [ -z "$OPENCODE_OUT" ]; then
  OPENCODE_OUT="[]"
fi
printf '%s\n' "$OPENCODE_OUT"
printf '@@LATCH_OPENCODE_END@@\n'
"##;
    format!(
        "{AGENT_PATH_PRELUDE}\n{}",
        body
            .replace("__SOURCE__", source)
            .replace("__LIMIT__", &limit.to_string())
    )
}

const CONVERSATION_START: &str = "@@LATCH_CONVERSATION@@";
const CONVERSATION_END: &str = "@@LATCH_CONVERSATION_END@@";

pub fn build_load_conversation_command(source: &str, session_id: &str, limit: u32) -> String {
    let source = normalize_agent_source(source);
    let limit = limit.clamp(1, 200);
    let body = r##"cd "$HOME" 2>/dev/null || true
printf '@@LATCH_CONVERSATION@@\n'
CONVERSATION_OUT=""
if ! command -v python3 >/dev/null 2>&1; then
  printf '@@LATCH_ERROR@@python3 is required for agent conversation loading\n' >&2
  exit 2
fi
if command -v python3 >/dev/null 2>&1; then
  CONVERSATION_OUT=$(timeout 18 python3 - __SOURCE__ __SESSION_ID__ __LIMIT__ <<'LATCH_PY'
import datetime
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import urllib.parse

source = sys.argv[1]
sid = sys.argv[2]
limit = int(sys.argv[3])
home = os.path.expanduser("~")
messages = []
errors = []


def parse_json(raw):
    try:
        value = json.loads(raw or "{}")
        return value if isinstance(value, dict) else {}
    except Exception:
        return {}


def parse_iso_ms(value):
    text = str(value or "").strip()
    if not text:
        return 0
    text = text.replace("Z", "+00:00")
    try:
        return int(datetime.datetime.fromisoformat(text).timestamp() * 1000)
    except Exception:
        pass
    try:
        text = re.sub(r"(\.\d{6})\d+", r"\1", text)
        if "T" not in text:
            text = text.replace(" ", "T", 1)
        return int(datetime.datetime.fromisoformat(text).timestamp() * 1000)
    except Exception:
        return 0


def text_from(value):
    if isinstance(value, str):
        return value
    if isinstance(value, list):
        parts = []
        for item in value:
            if isinstance(item, str) and item.strip():
                parts.append(item.strip())
            elif isinstance(item, dict):
                piece = item.get("text")
                if isinstance(piece, str) and piece.strip():
                    parts.append(piece.strip())
        return "\n".join(parts)
    if isinstance(value, dict):
        for key in ("text", "content", "response"):
            piece = value.get(key)
            if isinstance(piece, str):
                return piece
    return ""


def tool_detail(value):
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except Exception:
            parsed = value
    else:
        parsed = value
    if isinstance(parsed, dict):
        for key in (
            "command", "cmd", "CommandLine", "commandLine", "file_path", "filePath",
            "path", "Path", "query", "Query", "pattern", "Pattern", "url", "Url",
            "description", "prompt",
        ):
            item = parsed.get(key)
            if isinstance(item, list):
                item = " ".join(str(x) for x in item if isinstance(x, str))
            if isinstance(item, str) and item.strip():
                return item.strip().splitlines()[0][:180]
    if isinstance(parsed, str) and parsed.strip():
        return parsed.strip().splitlines()[0][:180]
    return ""


def open_sqlite_readonly(path):
    uri = "file:%s?mode=ro" % urllib.parse.quote(path, safe="/")
    return sqlite3.connect(uri, uri=True, timeout=3)


def iter_lines(path, max_lines=None):
    if path.endswith(".zst"):
        zstd = shutil.which("zstd")
        if not zstd:
            return
        try:
            proc = subprocess.Popen(
                [zstd, "-dc", path],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                encoding="utf-8",
                errors="ignore",
            )
        except Exception:
            return
        try:
            for idx, line in enumerate(proc.stdout):
                if max_lines is not None and idx >= max_lines:
                    break
                yield line
        finally:
            try:
                if proc.stdout is not None:
                    proc.stdout.close()
            except Exception:
                pass
            try:
                proc.terminate()
            except Exception:
                pass
            try:
                proc.wait(timeout=2)
            except Exception:
                try:
                    proc.kill()
                    proc.wait(timeout=1)
                except Exception:
                    pass
    else:
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as handle:
                for idx, line in enumerate(handle):
                    if max_lines is not None and idx >= max_lines:
                        break
                    yield line
        except Exception as exc:
            errors.append("read %s: %s" % (path, exc))
            return


def finalize(items):
    cleaned = []
    for item in items:
        text = str(item.get("text") or "").strip()
        reasoning = str(item.get("reasoning") or "").strip()
        tools = []
        for tool in item.get("tools") or []:
            if isinstance(tool, dict) and str(tool.get("name") or "").strip():
                tools.append({
                    "name": str(tool.get("name") or "tool"),
                    "status": str(tool.get("status") or "unknown"),
                    "detail": str(tool.get("detail") or ""),
                })
        work = []
        for entry in item.get("work") or []:
            if not isinstance(entry, dict):
                continue
            kind = str(entry.get("kind") or "").strip().lower()
            if kind in ("thought", "reasoning"):
                piece = str(entry.get("text") or "").strip()
                if piece:
                    work.append({"kind": "thought", "text": piece})
            elif kind == "tool":
                name = str(entry.get("name") or "").strip()
                if name:
                    work.append({
                        "kind": "tool",
                        "name": name,
                        "status": str(entry.get("status") or "unknown"),
                        "detail": str(entry.get("detail") or ""),
                    })
        if not text and not reasoning and not tools and not work:
            continue
        cleaned.append({
            "id": str(item.get("id") or len(cleaned)),
            "role": str(item.get("role") or "assistant"),
            "text": text,
            "reasoning": reasoning,
            "tools": tools,
            "work": work,
            "time": int(item.get("time") or 0),
        })
    return cleaned[-limit:]


def parse_opencode():
    db = ""
    for candidate in (
        os.path.join(
            os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share"),
            "opencode",
            "opencode.db",
        ),
        os.path.join(home, ".local", "share", "opencode", "opencode.db"),
        os.path.join(home, ".opencode", "opencode.db"),
    ):
        if os.path.isfile(candidate):
            db = candidate
            break
    if not db:
        errors.append("opencode database not found")
        return []
    result = []
    con = None
    try:
        con = open_sqlite_readonly(db)
        con.execute("PRAGMA busy_timeout = 2000")
        cur = con.cursor()
        tables = {row[0] for row in cur.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if "session_message" not in tables:
            return []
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
        for mid, mtype, raw, created in rows:
            data = parse_json(raw)
            timestamp = int(created or 0)
            time_obj = data.get("time")
            if isinstance(time_obj, dict) and isinstance(time_obj.get("created"), (int, float)):
                timestamp = int(time_obj["created"])
            if mtype == "user":
                text = str(data.get("text") or "").strip()
                if text:
                    result.append({
                        "id": str(mid),
                        "role": "user",
                        "text": text,
                        "reasoning": "",
                        "tools": [],
                        "time": timestamp,
                    })
            elif mtype == "assistant":
                texts = []
                reasonings = []
                tools = []
                work = []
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
                        elif ptype == "reasoning":
                            piece = str(pdata.get("text") or "").strip()
                            if piece:
                                reasonings.append(piece)
                                work.append({"kind": "thought", "text": piece})
                        elif ptype == "tool":
                            state = pdata.get("state")
                            status = "unknown"
                            detail = ""
                            if isinstance(state, dict):
                                status = str(state.get("status") or "unknown")
                                detail = tool_detail(state.get("input"))
                            tool = {
                                "kind": "tool",
                                "name": str(pdata.get("name") or "tool"),
                                "status": status,
                                "detail": detail,
                            }
                            tools.append(tool)
                            work.append(tool)
                if not texts and not reasonings:
                    for item in data.get("content") or []:
                        if isinstance(item, dict):
                            if item.get("type") == "text":
                                piece = str(item.get("text") or "").strip()
                                if piece:
                                    texts.append(piece)
                            elif item.get("type") == "reasoning":
                                piece = str(item.get("text") or "").strip()
                                if piece:
                                    reasonings.append(piece)
                                    work.append({"kind": "thought", "text": piece})
                if texts or reasonings or tools:
                    result.append({
                        "id": str(mid),
                        "role": "assistant",
                        "text": "\n\n".join(texts).strip(),
                        "reasoning": "\n\n".join(reasonings).strip(),
                        "tools": tools,
                        "work": work,
                        "time": timestamp,
                    })
    except Exception as exc:
        errors.append("opencode query: %s" % exc)
        return result
    finally:
        if con is not None:
            try:
                con.close()
            except Exception:
                pass
    return result


def parse_claude():
    base = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(home, ".claude")
    projects = os.path.join(base, "projects")
    transcript = ""
    if os.path.isdir(projects):
        for root, dirs, files in os.walk(projects):
            if sid + ".jsonl" in files:
                transcript = os.path.join(root, sid + ".jsonl")
                break
    if not transcript:
        errors.append("claude transcript not found for session")
        return []
    result = []
    pending_tools = {}
    counter = [0]

    for line in iter_lines(transcript):
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        typ = obj.get("type")
        ts = parse_iso_ms(obj.get("timestamp"))
        if typ == "user":
            if obj.get("isMeta") or obj.get("isCompactSummary"):
                continue
            msg = obj.get("message")
            content = msg.get("content") if isinstance(msg, dict) else msg
            text = ""
            if isinstance(content, str):
                text = content.strip()
            elif isinstance(content, list):
                parts = []
                for block in content:
                    if not isinstance(block, dict):
                        continue
                    if block.get("type") == "tool_result":
                        tool = pending_tools.get(str(block.get("tool_use_id") or ""))
                        if tool is not None:
                            tool["status"] = "error" if block.get("is_error") else "completed"
                    elif block.get("type") == "text":
                        piece = block.get("text")
                        if isinstance(piece, str) and piece.strip():
                            parts.append(piece.strip())
                text = "\n".join(parts).strip()
            if text:
                counter[0] += 1
                result.append({
                    "id": str(obj.get("uuid") or ("claude-u%d" % counter[0])),
                    "role": "user",
                    "text": text,
                    "reasoning": "",
                    "tools": [],
                    "time": ts,
                })
        elif typ == "assistant":
            if obj.get("isSidechain"):
                continue
            msg = obj.get("message")
            content = msg.get("content") if isinstance(msg, dict) else None
            if not isinstance(content, list):
                continue
            texts = []
            reasonings = []
            tools = []
            work = []
            for block in content:
                if not isinstance(block, dict):
                    continue
                btype = block.get("type")
                if btype == "text":
                    piece = block.get("text")
                    if isinstance(piece, str) and piece.strip():
                        texts.append(piece.strip())
                elif btype == "thinking":
                    piece = block.get("thinking")
                    if isinstance(piece, str) and piece.strip():
                        reasonings.append(piece.strip())
                        work.append({"kind": "thought", "text": piece.strip()})
                elif btype == "tool_use":
                    name = str(block.get("name") or "tool")
                    tool = {
                        "kind": "tool",
                        "name": name,
                        "status": "completed",
                        "detail": tool_detail(block.get("input")),
                    }
                    tools.append(tool)
                    work.append(tool)
                    tid = str(block.get("id") or "")
                    if tid:
                        pending_tools[tid] = tool
            if texts or reasonings or tools:
                counter[0] += 1
                uid = obj.get("uuid")
                message_id = ("%s-%d" % (uid, counter[0])) if uid else ("claude-a%d" % counter[0])
                result.append({
                    "id": message_id,
                    "role": "assistant",
                    "text": "\n\n".join(texts).strip(),
                    "reasoning": "\n\n".join(reasonings).strip(),
                    "tools": tools,
                    "work": work,
                    "time": ts,
                })
    return result


def parse_codex():
    codex_home = os.environ.get("CODEX_HOME") or os.path.join(home, ".codex")
    base = os.path.join(codex_home, "sessions")
    transcript = ""
    if os.path.isdir(base):
        candidates = []
        for root, dirs, files in os.walk(base):
            for name in files:
                if not name.startswith("rollout-"):
                    continue
                if not (name.endswith(".jsonl") or name.endswith(".jsonl.zst")):
                    continue
                path = os.path.join(root, name)
                stem = name
                for suffix in (".jsonl.zst", ".jsonl"):
                    if stem.endswith(suffix):
                        stem = stem[:-len(suffix)]
                        break
                if stem.endswith("-" + sid) or stem.endswith("." + sid):
                    transcript = path
                    break
                candidates.append(path)
            if transcript:
                break
        if not transcript:
            for path in candidates:
                for line in iter_lines(path, 20):
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if isinstance(obj, dict) and obj.get("type") == "session_meta":
                        payload = obj.get("payload") if isinstance(obj.get("payload"), dict) else {}
                        if str(payload.get("id") or "") == sid or str(payload.get("session_id") or "") == sid:
                            transcript = path
                        break
                if transcript:
                    break
    if not transcript:
        errors.append("codex transcript not found for session")
        return []
    result = []
    counter = [0]

    for line in iter_lines(transcript):
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict) or obj.get("type") != "response_item":
            continue
        payload = obj.get("payload")
        if not isinstance(payload, dict):
            continue
        ptype = payload.get("type")
        ts = parse_iso_ms(payload.get("timestamp") or obj.get("timestamp"))
        if ptype == "message":
            role = str(payload.get("role") or "").lower()
            content = payload.get("content")
            texts = []
            if isinstance(content, str) and content.strip():
                texts.append(content.strip())
            elif isinstance(content, list):
                for block in content:
                    if isinstance(block, dict):
                        piece = block.get("text")
                        if isinstance(piece, str) and piece.strip():
                            texts.append(piece.strip())
                    elif isinstance(block, str) and block.strip():
                        texts.append(block.strip())
            text = "\n".join(texts).strip()
            if not text:
                continue
            counter[0] += 1
            if role == "user":
                result.append({
                    "id": "codex-u%d" % counter[0],
                    "role": "user",
                    "text": text,
                    "reasoning": "",
                    "tools": [],
                    "time": ts,
                })
            elif role == "assistant":
                result.append({
                    "id": "codex-a%d" % counter[0],
                    "role": "assistant",
                    "text": text,
                    "reasoning": "",
                    "tools": [],
                    "time": ts,
                })
        elif ptype == "reasoning":
            chunks = []
            for key in ("summary", "content"):
                value = payload.get(key)
                if isinstance(value, list):
                    for item in value:
                        if isinstance(item, dict):
                            piece = item.get("text")
                            if isinstance(piece, str) and piece.strip():
                                chunks.append(piece.strip())
                        elif isinstance(item, str) and item.strip():
                            chunks.append(item.strip())
                elif isinstance(value, str) and value.strip():
                    chunks.append(value.strip())
            if chunks:
                counter[0] += 1
                reasoning_text = "\n".join(chunks)
                result.append({
                    "id": "codex-a%d" % counter[0],
                    "role": "assistant",
                    "text": "",
                    "reasoning": reasoning_text,
                    "tools": [],
                    "work": [{"kind": "thought", "text": reasoning_text}],
                    "time": ts,
                })
        elif ptype in ("function_call", "custom_tool_call", "local_shell_call", "web_search_call"):
            name = str(payload.get("name") or ptype)
            args = payload.get("arguments")
            if args is None:
                args = payload.get("input")
            if args is None:
                args = payload.get("action")
            counter[0] += 1
            tool = {
                "kind": "tool",
                "name": name,
                "status": "completed",
                "detail": tool_detail(args),
            }
            result.append({
                "id": "codex-a%d" % counter[0],
                "role": "assistant",
                "text": "",
                "reasoning": "",
                "tools": [tool],
                "work": [tool],
                "time": ts,
            })
    return result


def clean_agy_user_text(text):
    if not isinstance(text, str):
        return ""
    match = re.search(r"<USER_REQUEST>(.*?)</USER_REQUEST>", text, re.S | re.I)
    if match:
        text = match.group(1)
    return text.strip()


def parse_antigravity():
    transcript = ""
    for base in (
        os.path.join(home, ".gemini", "antigravity-cli"),
        os.path.join(home, ".gemini", "antigravity"),
    ):
        logs = os.path.join(base, "brain", sid, ".system_generated", "logs")
        for name in ("transcript_full.jsonl", "transcript.jsonl"):
            candidate = os.path.join(logs, name)
            if os.path.isfile(candidate):
                transcript = candidate
                break
        if transcript:
            break
    if not transcript:
        errors.append("antigravity transcript not found for session")
        return []
    steps = {}
    fallback = 0
    for line in iter_lines(transcript):
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        idx = obj.get("step_index")
        if isinstance(idx, int):
            steps[idx] = obj
        else:
            steps[fallback] = obj
            fallback += 1
    result = []
    counter = [0]

    for idx in sorted(steps):
        step = steps[idx]
        typ = step.get("type")
        ts = parse_iso_ms(step.get("created_at"))
        content_text = text_from(step.get("content"))
        if typ == "USER_INPUT":
            text = clean_agy_user_text(content_text)
            if text:
                counter[0] += 1
                result.append({
                    "id": "agy-u%s-%d" % (idx, counter[0]),
                    "role": "user",
                    "text": text,
                    "reasoning": "",
                    "tools": [],
                    "time": ts,
                })
        elif typ == "PLANNER_RESPONSE":
            texts = []
            reasonings = []
            tools = []
            work = []
            thinking = text_from(step.get("thinking"))
            if thinking.strip():
                reasonings.append(thinking.strip())
                work.append({"kind": "thought", "text": thinking.strip()})
            if content_text.strip():
                texts.append(content_text.strip())
            for call in step.get("tool_calls") or []:
                if isinstance(call, dict):
                    tool = {
                        "kind": "tool",
                        "name": str(call.get("name") or "tool"),
                        "status": "completed",
                        "detail": tool_detail(call.get("args")),
                    }
                    tools.append(tool)
                    work.append(tool)
            if texts or reasonings or tools:
                counter[0] += 1
                result.append({
                    "id": "agy-a%s-%d" % (idx, counter[0]),
                    "role": "assistant",
                    "text": "\n\n".join(texts).strip(),
                    "reasoning": "\n\n".join(reasonings).strip(),
                    "tools": tools,
                    "work": work,
                    "time": ts,
                })
    return result


if source == "claude":
    messages = parse_claude()
elif source == "codex":
    messages = parse_codex()
elif source == "antigravity":
    messages = parse_antigravity()
else:
    messages = parse_opencode()
if errors:
    sys.stderr.write("; ".join(errors) + "\n")
    sys.exit(2)
json.dump(finalize(messages), sys.stdout, ensure_ascii=False)
LATCH_PY
)
  PYTHON_STATUS=$?
  if [ "$PYTHON_STATUS" -ne 0 ]; then
    printf '@@LATCH_ERROR@@agent conversation load failed (python exit %s)\n' "$PYTHON_STATUS" >&2
    exit "$PYTHON_STATUS"
  fi
fi
printf '%s\n' "$CONVERSATION_OUT"
printf '@@LATCH_CONVERSATION_END@@\n'
"##;
    format!(
        "{AGENT_PATH_PRELUDE}\n{}",
        body
            .replace("__SOURCE__", source)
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
    reasoning: String,
    #[serde(default)]
    tools: Vec<OpenCodeToolJson>,
    #[serde(default)]
    work: Vec<OpenCodeWorkJson>,
    #[serde(default)]
    time: Option<serde_json::Value>,
}

#[derive(serde::Deserialize)]
struct OpenCodeToolJson {
    #[serde(default)]
    name: String,
    #[serde(default)]
    status: String,
    #[serde(default)]
    detail: String,
}

#[derive(serde::Deserialize)]
struct OpenCodeWorkJson {
    #[serde(default)]
    kind: String,
    #[serde(default)]
    text: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    status: String,
    #[serde(default)]
    detail: String,
}

pub fn parse_agent_conversation(
    output: &str,
    limit: u32,
) -> anyhow::Result<Vec<AgentConversationMessage>> {
    let limit = limit.clamp(1, 200) as usize;
    let start = output
        .find(CONVERSATION_START)
        .ok_or_else(|| anyhow::anyhow!("missing conversation start marker"))?;
    let rest = &output[start + CONVERSATION_START.len()..];
    let end = rest
        .find(CONVERSATION_END)
        .ok_or_else(|| anyhow::anyhow!("incomplete conversation output: missing end marker"))?;
    let body = rest[..end].trim();
    if body.is_empty() {
        anyhow::bail!("empty conversation output");
    }
    let parsed = serde_json::from_str::<Vec<OpenCodeConversationJson>>(body)
        .map_err(|error| anyhow::anyhow!("invalid conversation JSON: {error}"))?;
    let mut messages: Vec<AgentConversationMessage> = Vec::new();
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
        let reasoning = item.reasoning.trim().to_owned();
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
                    detail: tool.detail.trim().to_owned(),
                })
            })
            .collect::<Vec<_>>();
        let mut work_items = item
            .work
            .into_iter()
            .filter_map(|work| {
                let kind = work.kind.trim().to_ascii_lowercase();
                match kind.as_str() {
                    "thought" | "reasoning" => {
                        let text = work.text.trim();
                        if text.is_empty() {
                            None
                        } else {
                            Some(AgentWorkItem {
                                kind: "thought".to_owned(),
                                text: text.to_owned(),
                                tool_name: String::new(),
                                tool_status: String::new(),
                                tool_detail: String::new(),
                            })
                        }
                    }
                    "tool" => {
                        let name = work.name.trim();
                        if name.is_empty() {
                            None
                        } else {
                            let status = if work.status.trim().is_empty() {
                                "unknown".to_owned()
                            } else {
                                work.status.trim().to_owned()
                            };
                            Some(AgentWorkItem {
                                kind: "tool".to_owned(),
                                text: String::new(),
                                tool_name: name.to_owned(),
                                tool_status: status,
                                tool_detail: work.detail.trim().to_owned(),
                            })
                        }
                    }
                    _ => None,
                }
            })
            .collect::<Vec<_>>();
        if work_items.is_empty() {
            for thought in reasoning
                .split("\n\n")
                .map(str::trim)
                .filter(|value| !value.is_empty())
            {
                work_items.push(AgentWorkItem {
                    kind: "thought".to_owned(),
                    text: thought.to_owned(),
                    tool_name: String::new(),
                    tool_status: String::new(),
                    tool_detail: String::new(),
                });
            }
            for tool in &tool_calls {
                work_items.push(AgentWorkItem {
                    kind: "tool".to_owned(),
                    text: String::new(),
                    tool_name: tool.name.clone(),
                    tool_status: tool.status.clone(),
                    tool_detail: tool.detail.clone(),
                });
            }
        }
        if text.is_empty()
            && reasoning.is_empty()
            && tool_calls.is_empty()
            && work_items.is_empty()
        {
            continue;
        }
        let message = AgentConversationMessage {
            id: id.to_owned(),
            role,
            text,
            reasoning,
            tool_calls,
            work_items,
            timestamp_ms: timestamp_value(item.time.as_ref()),
        };
        if message.role == "assistant" {
            if let Some(last) = messages.last_mut() {
                if last.role == "assistant" && last.text.trim().is_empty() {
                    if !message.reasoning.is_empty() {
                        if !last.reasoning.is_empty() {
                            last.reasoning.push_str("\n\n");
                        }
                        last.reasoning.push_str(&message.reasoning);
                    }
                    if !message.text.is_empty() {
                        last.text = message.text;
                    }
                    last.tool_calls.extend(message.tool_calls);
                    last.work_items.extend(message.work_items);
                    if last.timestamp_ms == 0 {
                        last.timestamp_ms = message.timestamp_ms;
                    }
                    continue;
                }
            }
        }
        messages.push(message);
    }
    if messages.len() > limit {
        let skip = messages.len() - limit;
        messages.drain(0..skip);
    }
    Ok(messages)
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
    #[serde(default)]
    source: String,
}

pub fn parse_agent_sessions(output: &str, limit: u32) -> anyhow::Result<Vec<AgentSessionInfo>> {
    let limit = limit.clamp(1, 500) as usize;
    let start = output
        .find(OPENCODE_START)
        .ok_or_else(|| anyhow::anyhow!("missing agent session start marker"))?;
    let rest = &output[start + OPENCODE_START.len()..];
    let end = rest
        .find(OPENCODE_END)
        .ok_or_else(|| anyhow::anyhow!("incomplete agent session output: missing end marker"))?;
    let body = rest[..end].trim();
    if body.is_empty() {
        anyhow::bail!("empty agent session output");
    }
    if body.starts_with('[') || body.starts_with('{') {
        let parsed = serde_json::from_str::<Vec<OpenCodeSessionJson>>(body)
            .map_err(|error| anyhow::anyhow!("invalid agent session JSON: {error}"))?;
        let mut sessions = Vec::new();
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
                source: normalize_agent_source(&item.source).to_owned(),
            });
        }
        sort_agent_sessions(&mut sessions);
        sessions.truncate(limit);
        return Ok(sessions);
    }

    let mut sessions = Vec::new();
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
    if sessions.is_empty() {
        anyhow::bail!("unrecognized agent session output");
    }
    sort_agent_sessions(&mut sessions);
    sessions.truncate(limit);
    Ok(sessions)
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

pub fn agent_tmux_session_name(source: &str, session_id: &str) -> String {
    let normalized_source = normalize_agent_source(source);
    let mut hasher = Sha256::new();
    hasher.update(normalized_source.as_bytes());
    hasher.update([0]);
    hasher.update(session_id.as_bytes());
    let digest = hasher.finalize();
    let hash: String = digest.iter().map(|byte| format!("{byte:02x}")).collect();
    format!("{}{}", agent_tmux_prefix(normalized_source), &hash[..24])
}

pub fn build_ensure_agent_session_command(source: &str, session_id: &str, directory: &str) -> String {
    let source = normalize_agent_source(source);
    let tmux_name = shell_quote(&agent_tmux_session_name(source, session_id));
    let directory_set = if directory.trim().is_empty() {
        "AGENT_DIR=\"$HOME\"".to_owned()
    } else {
        format!("AGENT_DIR={}", shell_quote(directory))
    };
    let launch = match source {
        "claude" => format!(
            "{AGENT_PATH_PRELUDE} exec claude --resume {}",
            shell_quote(session_id)
        ),
        "codex" => format!(
            "{AGENT_PATH_PRELUDE} exec codex resume {}",
            shell_quote(session_id)
        ),
        "antigravity" => format!(
            "{AGENT_PATH_PRELUDE} exec agy --conversation {}",
            shell_quote(session_id)
        ),
        _ => format!(
            "{AGENT_PATH_PRELUDE} exec opencode -s {}",
            shell_quote(session_id)
        ),
    };
    let launch_arg = shell_quote(&launch);
    let source_arg = shell_quote(source);
    let session_arg = shell_quote(session_id);
    format!(
        "{AGENT_PATH_PRELUDE}\n\
         {directory_set}\n\
         [ -d \"$AGENT_DIR\" ] || AGENT_DIR=\"$HOME\"\n\
         if tmux has-session -t {tmux_name} 2>/dev/null; then\n\
           STORED_SOURCE=$(tmux show-options -t {tmux_name} -qv @latch_source 2>/dev/null || true)\n\
           STORED_SESSION=$(tmux show-options -t {tmux_name} -qv @latch_session_id 2>/dev/null || true)\n\
           if [ \"$STORED_SOURCE\" != {source_arg} ] || [ \"$STORED_SESSION\" != {session_arg} ]; then\n\
             echo '@@LATCH_TMUX_CONFLICT@@ existing tmux session source/session metadata mismatch' >&2\n\
             exit 3\n\
           fi\n\
         else\n\
           tmux new-session -d -s {tmux_name} -c \"$AGENT_DIR\" {launch_arg} || exit 4\n\
           tmux set-option -t {tmux_name} @latch_source {source_arg} || {{ tmux kill-session -t {tmux_name} 2>/dev/null || true; exit 4; }}\n\
           tmux set-option -t {tmux_name} @latch_session_id {session_arg} || {{ tmux kill-session -t {tmux_name} 2>/dev/null || true; exit 4; }}\n\
         fi"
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
    fn lists_supported_agent_sessions_with_source_specific_probes() {
        let opencode = build_list_agent_sessions_command("opencode", 200);
        assert!(opencode.contains("opencode.db"));
        assert!(opencode.contains("session_v2"));
        assert!(opencode.contains("parent_id IS NULL"));
        assert!(opencode.contains("LATCH_PY"));
        assert!(opencode.contains("opencode session list --format json --max-count 200"));
        assert!(opencode.contains("__SOURCE__") == false);
        assert!(opencode.contains("'opencode'"));
        assert!(opencode.contains("@@LATCH_ERROR@@"));
        assert!(!opencode.contains("2>/dev/null <<'LATCH_PY'"));
        assert!(opencode.contains("?mode=ro"));
        assert!(opencode.contains("uri=True"));
        assert!(opencode.contains("proc.wait(timeout=2)"));
        assert!(opencode.contains("sys.exit(0)"));
        assert!(opencode.contains("PROBE_FAILED_STATUS=\"$PYTHON_STATUS\""));

        let claude = build_list_agent_sessions_command("claude", 200);
        assert!(claude.contains(".claude"));
        assert!(claude.contains("custom-title"));
        assert!(claude.contains("isSidechain"));

        let codex = build_list_agent_sessions_command("codex", 200);
        assert!(codex.contains(".codex"));
        assert!(codex.contains("rollout-"));
        assert!(codex.contains("sessions"));

        let antigravity = build_list_agent_sessions_command("antigravity", 200);
        assert!(antigravity.contains("antigravity-cli"));
        assert!(antigravity.contains("conversation_summaries.db"));
        assert!(antigravity.contains("parent_conversation_id"));

        assert_eq!(normalize_agent_source("claude-code"), "claude");
        assert_eq!(normalize_agent_source("agy"), "antigravity");
        assert_eq!(normalize_agent_source("unknown"), "opencode");
    }

    #[test]
    fn loads_and_parses_conversation_messages_with_work_process() {
        let command = build_load_conversation_command("opencode", "ses_abc'; rm -rf /", 40);
        assert!(command.contains("session_message"));
        assert!(command.contains("session_part"));
        assert!(command.contains("@@LATCH_CONVERSATION@@"));
        assert!(command.contains("@@LATCH_CONVERSATION_END@@"));
        assert!(command.contains("40"));
        assert!(command.contains(r"'ses_abc'\''; rm -rf /'"));
        assert!(!command.contains("__SESSION_ID__"));
        assert!(!command.contains("__LIMIT__"));
        assert!(command.contains("@@LATCH_ERROR@@"));
        assert!(!command.contains("2>/dev/null <<'LATCH_PY'"));
        assert!(command.contains("?mode=ro"));
        assert!(command.contains("proc.wait(timeout=2)"));

        let output = "@@LATCH_CONVERSATION@@\n[{\"id\":\"m1\",\"role\":\"user\",\"text\":\"你好\",\"tools\":[],\"time\":100},{\"id\":\"m2\",\"role\":\"assistant\",\"text\":\"## 结果\\n完成\",\"reasoning\":\"先检查\",\"tools\":[{\"name\":\"shell\",\"status\":\"completed\",\"detail\":\"ls -la\"}],\"time\":200},{\"id\":\"m3\",\"role\":\"system\",\"text\":\"skip\"}]\n@@LATCH_CONVERSATION_END@@";
        let messages = parse_agent_conversation(output, 20).unwrap();
        assert_eq!(messages.len(), 2);
        assert_eq!(messages[0].role, "user");
        assert_eq!(messages[0].text, "你好");
        assert_eq!(messages[0].timestamp_ms, 100);
        assert_eq!(messages[1].role, "assistant");
        assert!(messages[1].text.contains("完成"));
        assert_eq!(messages[1].reasoning, "先检查");
        assert_eq!(messages[1].tool_calls.len(), 1);
        assert_eq!(messages[1].tool_calls[0].name, "shell");
        assert_eq!(messages[1].tool_calls[0].status, "completed");
        assert_eq!(messages[1].tool_calls[0].detail, "ls -la");
        assert_eq!(messages[1].work_items.len(), 2);
        assert_eq!(messages[1].work_items[0].kind, "thought");
        assert_eq!(messages[1].work_items[0].text, "先检查");
        assert_eq!(messages[1].work_items[1].kind, "tool");
        assert_eq!(messages[1].work_items[1].tool_name, "shell");
        assert!(parse_agent_conversation("no markers", 20).is_err());

        for source in ["claude", "codex", "antigravity"] {
            let command = build_load_conversation_command(source, "session-id", 30);
            assert!(command.contains("__SOURCE__") == false);
            assert!(command.contains("LATCH_PY"));
        }
    }

    #[test]
    fn groups_tool_rounds_with_following_summary_and_keeps_rounds_separate() {
        let output = "@@LATCH_CONVERSATION@@\n[\
{\"id\":\"u1\",\"role\":\"user\",\"text\":\"修复\",\"tools\":[],\"time\":100},\
{\"id\":\"a1\",\"role\":\"assistant\",\"text\":\"\",\"reasoning\":\"r1\",\"tools\":[{\"name\":\"shell1\",\"status\":\"completed\",\"detail\":\"ls\"}],\"time\":110},\
{\"id\":\"a2\",\"role\":\"assistant\",\"text\":\"\",\"reasoning\":\"r2\",\"tools\":[{\"name\":\"shell2\",\"status\":\"completed\",\"detail\":\"cat\"}],\"time\":120},\
{\"id\":\"a3\",\"role\":\"assistant\",\"text\":\"summary-one\",\"reasoning\":\"r3\",\"tools\":[{\"name\":\"shell3\",\"status\":\"completed\",\"detail\":\"pwd\"}],\"time\":130},\
{\"id\":\"a4\",\"role\":\"assistant\",\"text\":\"\",\"reasoning\":\"r4\",\"tools\":[{\"name\":\"shell4\",\"status\":\"completed\",\"detail\":\"tail\"}],\"time\":140},\
{\"id\":\"a5\",\"role\":\"assistant\",\"text\":\"summary-two\",\"reasoning\":\"r5\",\"tools\":[],\"time\":150}]\n@@LATCH_CONVERSATION_END@@";
        let messages = parse_agent_conversation(output, 20).unwrap();
        assert_eq!(messages.len(), 3);
        assert_eq!(messages[0].role, "user");
        let first = &messages[1];
        assert_eq!(first.role, "assistant");
        assert_eq!(first.text, "summary-one");
        assert_eq!(first.reasoning, "r1\n\nr2\n\nr3");
        assert_eq!(first.tool_calls.len(), 3);
        assert_eq!(first.tool_calls[0].name, "shell1");
        assert_eq!(first.tool_calls[2].name, "shell3");
        let second = &messages[2];
        assert_eq!(second.role, "assistant");
        assert_eq!(second.text, "summary-two");
        assert_eq!(second.reasoning, "r4\n\nr5");
        assert_eq!(second.tool_calls.len(), 1);
        assert_eq!(second.tool_calls[0].name, "shell4");
        let kinds: Vec<&str> = first
            .work_items
            .iter()
            .map(|item| item.kind.as_str())
            .collect();
        assert_eq!(
            kinds,
            vec!["thought", "tool", "thought", "tool", "thought", "tool"]
        );
    }

    #[test]
    fn preserves_interleaved_work_items_in_reported_order() {
        let output = "@@LATCH_CONVERSATION@@\n[{\"id\":\"a1\",\"role\":\"assistant\",\"text\":\"done\",\"reasoning\":\"legacy\",\"tools\":[],\"work\":[{\"kind\":\"thought\",\"text\":\"think-1\"},{\"kind\":\"tool\",\"name\":\"shell\",\"status\":\"completed\",\"detail\":\"ls\"},{\"kind\":\"thought\",\"text\":\"think-2\"}],\"time\":1}]\n@@LATCH_CONVERSATION_END@@";
        let messages = parse_agent_conversation(output, 10).unwrap();
        assert_eq!(messages.len(), 1);
        let work = &messages[0].work_items;
        assert_eq!(work.len(), 3);
        assert_eq!(work[0].kind, "thought");
        assert_eq!(work[0].text, "think-1");
        assert_eq!(work[1].kind, "tool");
        assert_eq!(work[1].tool_name, "shell");
        assert_eq!(work[2].kind, "thought");
        assert_eq!(work[2].text, "think-2");
    }

    #[test]
    fn parses_agent_sessions_json_and_tsv() {
        let json = "@@LATCH_OPENCODE@@\n[{\"id\":\"ses_abc\",\"title\":\"修复登录\",\"directory\":\"/srv/app\",\"updated\":123456,\"source\":\"opencode\"},{\"id\":\"uuid-1\",\"title\":\"Claude 任务\",\"directory\":\"/srv/web\",\"updated\":223456,\"source\":\"claude\"},{\"id\":\"codex-uuid\",\"title\":\"Codex 任务\",\"directory\":\"/srv/api\",\"updated\":323456,\"source\":\"codex\"},{\"id\":\"agy-uuid\",\"title\":\"Antigravity 任务\",\"directory\":\"/srv/agent\",\"updated\":423456,\"source\":\"antigravity\"}]\n@@LATCH_OPENCODE_END@@\n";
        let sessions = parse_agent_sessions(json, 20).unwrap();
        assert_eq!(sessions.len(), 4);
        assert_eq!(sessions[0].id, "agy-uuid");
        assert_eq!(sessions[0].source, "antigravity");
        assert_eq!(sessions[1].source, "codex");
        assert_eq!(sessions[2].source, "claude");
        assert_eq!(sessions[3].source, "opencode");
        assert_eq!(sessions[3].directory, "/srv/app");

        let tsv = "@@LATCH_OPENCODE@@\nses_def\t重构监控\t10:56\n@@LATCH_OPENCODE_END@@";
        let sessions = parse_agent_sessions(tsv, 20).unwrap();
        assert_eq!(sessions.len(), 1);
        assert_eq!(sessions[0].id, "ses_def");
        assert_eq!(sessions[0].title, "重构监控");
        assert_eq!(sessions[0].source, "opencode");
        assert!(parse_agent_sessions("no marker", 20).is_err());
    }

    #[test]
    fn agent_tmux_names_are_stable_unique_and_metadata_checked() {
        let name = agent_tmux_session_name("opencode", "ses_abc'; rm -rf /");
        assert!(name.starts_with("latch-oc-"));
        assert!(!name.contains(' '));

        let same_suffix_a = agent_tmux_session_name("opencode", "project-a-abcdef123456");
        let same_suffix_b = agent_tmux_session_name("opencode", "project-b-abcdef123456");
        assert_ne!(same_suffix_a, same_suffix_b);

        let sanitized_a = agent_tmux_session_name("opencode", "a/b:c?d");
        let sanitized_b = agent_tmux_session_name("opencode", "abcd");
        assert_ne!(sanitized_a, sanitized_b);

        let empty = agent_tmux_session_name("opencode", "");
        assert!(empty.starts_with("latch-oc-"));
        assert_ne!(empty, "latch-oc-session");
        assert_eq!(empty, agent_tmux_session_name("opencode", ""));
        assert_ne!(empty, agent_tmux_session_name("claude", ""));
        assert_eq!(agent_tmux_session_name("claude-code", "id"), agent_tmux_session_name("claude", "id"));

        let opencode = build_ensure_agent_session_command("opencode", "ses_abc", "/srv/my app");
        assert!(opencode.contains("new-session -d -s 'latch-oc-"));
        assert!(opencode.contains("-c \"$AGENT_DIR\""));
        assert!(opencode.contains("AGENT_DIR='/srv/my app'"));
        assert!(opencode.contains("exec opencode -s"));
        assert!(opencode.contains("$HOME/.opencode/bin"));
        assert!(opencode.contains("$HOME/.local/bin"));
        assert!(opencode.contains("@latch_source"));
        assert!(opencode.contains("@latch_session_id"));
        assert!(opencode.contains("exit 3"));
        assert!(opencode.contains("@@LATCH_TMUX_CONFLICT@@"));

        let claude = build_ensure_agent_session_command("claude", "uuid-1", "");
        assert!(claude.contains("new-session -d -s 'latch-cc-"));
        assert!(claude.contains("exec claude --resume"));
        assert!(claude.contains("uuid-1"));
        assert!(claude.contains("AGENT_DIR=\"$HOME\""));

        let codex = build_ensure_agent_session_command("codex", "uuid-2", "/srv/codex");
        assert!(codex.contains("new-session -d -s 'latch-cx-"));
        assert!(codex.contains("exec codex resume"));
        assert!(codex.contains("uuid-2"));

        let antigravity = build_ensure_agent_session_command("antigravity", "uuid-3", "/srv/agy");
        assert!(antigravity.contains("new-session -d -s 'latch-ag-"));
        assert!(antigravity.contains("exec agy --conversation"));
        assert!(antigravity.contains("uuid-3"));
    }

    #[test]
    fn agent_parsers_reject_missing_markers_truncation_and_bad_json() {
        assert!(parse_agent_sessions("@@LATCH_OPENCODE@@\n[]\n", 20).is_err());
        assert!(parse_agent_sessions("@@LATCH_OPENCODE@@\n[{\"id\":", 20).is_err());
        assert!(parse_agent_sessions("@@LATCH_OPENCODE@@\nnot-json\n@@LATCH_OPENCODE_END@@", 20).is_err());
        assert!(parse_agent_sessions("@@LATCH_OPENCODE@@\n[]\n@@LATCH_OPENCODE_END@@", 20)
            .unwrap()
            .is_empty());

        assert!(parse_agent_conversation("@@LATCH_CONVERSATION@@\n[]\n", 20).is_err());
        assert!(parse_agent_conversation("@@LATCH_CONVERSATION@@\n[]\n@@LATCH_CONVERSATION_END@@", 20)
            .unwrap()
            .is_empty());
        assert!(parse_agent_conversation("@@LATCH_CONVERSATION@@\n[{bad]\n@@LATCH_CONVERSATION_END@@", 20).is_err());
    }

    #[test]
    fn agent_sessions_sort_by_updated_desc_and_limit() {
        let json = "@@LATCH_OPENCODE@@\n[{\"id\":\"ses_old\",\"title\":\"旧会话\",\"updated\":100},{\"id\":\"ses_new\",\"title\":\"新会话\",\"updated\":300},{\"id\":\"ses_mid\",\"title\":\"中间\",\"updated\":200}]\n@@LATCH_OPENCODE_END@@";
        let sessions = parse_agent_sessions(json, 2).unwrap();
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
