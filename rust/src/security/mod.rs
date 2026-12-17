//! Command risk rule engine and zeroize memory wrapper.
//!
//! Internal levels map to the FFI contract:
//! `SafeReadOnly` == Safe, `StateMutating` == Mutating, `HighDanger` == HighRisk.

use zeroize::{Zeroize, ZeroizeOnDrop};

use crate::api::types::{AuthPayload, RiskCheckResult, RiskLevel};

const MAX_NESTING_DEPTH: u8 = 16;

#[derive(Zeroize, ZeroizeOnDrop)]
pub struct SecretAuth {
    password: Option<String>,
    private_key_pem: Option<String>,
    passphrase: Option<String>,
}

impl From<AuthPayload> for SecretAuth {
    fn from(payload: AuthPayload) -> Self {
        // Pure ownership transfer: fields are moved, never cloned.
        Self {
            password: payload.password,
            private_key_pem: payload.private_key_pem,
            passphrase: payload.passphrase,
        }
    }
}

impl SecretAuth {
    pub(crate) fn password(&self) -> Option<&str> {
        self.password.as_deref()
    }

    pub(crate) fn private_key_pem(&self) -> Option<&str> {
        self.private_key_pem.as_deref()
    }

    pub(crate) fn passphrase(&self) -> Option<&str> {
        self.passphrase.as_deref()
    }
}

/// Safety gate used by the FFI command execution path.
///
/// `HighDanger` commands are rejected unless the caller explicitly confirms.
pub fn ensure_execution_allowed(
    command: &str,
    confirmed: bool,
) -> anyhow::Result<RiskCheckResult> {
    let result = evaluate_command(command);
    if !confirmed && matches!(&result.level, RiskLevel::HighDanger) {
        anyhow::bail!(
            "high-risk command requires explicit confirmation: {}",
            result.reason
        );
    }
    Ok(result)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Severity {
    Mutating,
    High,
}

impl Severity {
    fn rank(self) -> u8 {
        match self {
            Self::Mutating => 1,
            Self::High => 2,
        }
    }
}

struct Finding {
    severity: Severity,
    rule: &'static str,
    reason: String,
}

#[derive(Default)]
struct Analyzer {
    best: Option<Finding>,
}

impl Analyzer {
    fn record(&mut self, severity: Severity, rule: &'static str, reason: impl Into<String>) {
        let replace = self
            .best
            .as_ref()
            .map_or(true, |existing| severity.rank() > existing.severity.rank());
        if replace {
            self.best = Some(Finding {
                severity,
                rule,
                reason: reason.into(),
            });
        }
    }

    fn analyze(&mut self, raw: &str, depth: u8) {
        if depth > MAX_NESTING_DEPTH {
            self.record(
                Severity::Mutating,
                "mutating.nesting_limit",
                "命令嵌套层级过深，无法完成静态预检",
            );
            return;
        }

        let compact: String = raw.chars().filter(|c| !c.is_whitespace()).collect();
        if compact.contains(":(){:|:&};:") {
            self.record(
                Severity::High,
                "high.fork_bomb",
                "检测到 fork bomb 递归进程炸弹",
            );
            return;
        }

        let nested = match extract_nested_commands(raw) {
            Ok(nested) => nested,
            Err(_) => {
                self.record(
                    Severity::Mutating,
                    "mutating.parse_error",
                    "命令包含未闭合的引号或命令替换表达式",
                );
                return;
            }
        };
        for inner in nested {
            self.analyze(&inner, depth + 1);
        }

        let items = match lex(raw) {
            Ok(items) => items,
            Err(_) => {
                self.record(
                    Severity::Mutating,
                    "mutating.parse_error",
                    "命令包含未闭合的引号或命令替换表达式",
                );
                return;
            }
        };
        let segments = parse_segments(items);

        for (separator, segment) in &segments {
            if matches!(separator, Some(ControlOp::Pipe)) {
                let effective = unwrap_command(&segment.words);
                if let Some(first) = effective.first() {
                    if is_shell(basename(first)) {
                        self.record(
                            Severity::High,
                            "high.pipe_to_shell",
                            "管道输出直接交给 shell 解释执行",
                        );
                    }
                }
            }
            self.evaluate_segment(segment, depth);
        }
    }

    fn evaluate_segment(&mut self, segment: &Segment, depth: u8) {
        for target in &segment.write_targets {
            self.check_write_target(target);
        }

        let effective = unwrap_command(&segment.words);
        if effective.is_empty() {
            return;
        }
        let cmd = basename(&effective[0]);
        let args = &effective[1..];

        if is_shell(cmd) {
            if let Some(script) = find_shell_script(args) {
                self.analyze(&script, depth + 1);
            } else {
                self.record(
                    Severity::Mutating,
                    "mutating.shell",
                    format!("执行 shell 脚本或交互式 shell: {cmd}"),
                );
            }
            return;
        }

        if cmd == "eval" {
            let script = args.join(" ");
            if script.trim().is_empty() {
                self.record(Severity::Mutating, "mutating.eval", "eval 缺少脚本参数");
            } else {
                self.analyze(&script, depth + 1);
            }
            return;
        }

        if cmd == "su" {
            if let Some(script) = find_option_value(args, &["-c", "--command"]) {
                self.analyze(&script, depth + 1);
            } else {
                self.record(Severity::Mutating, "mutating.su", "切换用户需要确认");
            }
            return;
        }

        if cmd == "watch" {
            let rest = strip_watch_options(args);
            if rest.is_empty() {
                self.record(Severity::Mutating, "mutating.watch", "watch 缺少命令参数");
            } else {
                let script = rest.join(" ");
                self.analyze(&script, depth + 1);
            }
            return;
        }

        if cmd == "xargs" {
            let rest = strip_xargs_options(args);
            if !rest.is_empty() {
                let script = rest.join(" ");
                self.analyze(&script, depth + 1);
            }
            return;
        }

        if cmd == "find" {
            let mut i = 0;
            while i < args.len() {
                match args[i].as_str() {
                    "-delete" => {
                        self.record(
                            Severity::Mutating,
                            "mutating.find_delete",
                            "find -delete 会删除匹配的文件",
                        );
                    }
                    "-exec" | "-execdir" | "-ok" | "-okdir" => {
                        let start = i + 1;
                        let mut end = start;
                        while end < args.len() && args[end] != ";" && args[end] != "+" {
                            end += 1;
                        }
                        if start < end {
                            let script = args[start..end].join(" ");
                            self.analyze(&script, depth + 1);
                        }
                        i = end;
                    }
                    _ => {}
                }
                i += 1;
            }
            return;
        }

        match classify_basic(cmd, args) {
            Some(CommandVerdict::Safe) => {}
            Some(CommandVerdict::Risk(severity, rule, reason)) => {
                self.record(severity, rule, reason);
            }
            None => {
                self.record(
                    Severity::Mutating,
                    "mutating.unknown",
                    format!("未列入白名单的命令需要确认: {cmd}"),
                );
            }
        }
    }

    fn check_write_target(&mut self, target: &str) {
        let target = target.trim();
        if target.is_empty() {
            return;
        }
        if target.contains("sshd_config") {
            self.record(
                Severity::High,
                "high.sshd_config",
                format!("重定向修改 SSH 配置: {target}"),
            );
            return;
        }
        if is_block_or_raw_device(target) {
            self.record(
                Severity::High,
                "high.device_write",
                format!("直接写入块设备或敏感设备: {target}"),
            );
            return;
        }
        if is_safe_dev_target(target) {
            return;
        }
        self.record(
            Severity::Mutating,
            "mutating.redirect",
            format!("输出重定向写入文件: {target}"),
        );
    }

    fn finish(self) -> RiskCheckResult {
        match self.best {
            Some(finding) => RiskCheckResult {
                level: match finding.severity {
                    Severity::Mutating => RiskLevel::StateMutating,
                    Severity::High => RiskLevel::HighDanger,
                },
                reason: finding.reason,
                matched_rule: Some(finding.rule.to_owned()),
            },
            None => RiskCheckResult {
                level: RiskLevel::SafeReadOnly,
                reason: "只读或白名单命令，直接放行".to_owned(),
                matched_rule: Some("safe.readonly".to_owned()),
            },
        }
    }
}

pub fn evaluate_command(command: &str) -> RiskCheckResult {
    let mut analyzer = Analyzer::default();
    analyzer.analyze(command, 0);
    analyzer.finish()
}

#[derive(Debug, Clone, PartialEq)]
enum LexItem {
    Word(String),
    Control(ControlOp),
    LParen,
    RParen,
    RedirectOut,
    RedirectIn,
    RedirectDup,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ControlOp {
    Semi,
    And,
    Or,
    Pipe,
    Amp,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum LexError {
    UnterminatedQuote,
    UnterminatedSubstitution,
}

fn find_matching_paren(chars: &[char], open_idx: usize) -> Result<usize, LexError> {
    let mut depth = 1_usize;
    let mut in_single = false;
    let mut in_double = false;
    let mut i = open_idx + 1;
    while i < chars.len() {
        let c = chars[i];
        if in_single {
            if c == '\'' {
                in_single = false;
            }
            i += 1;
            continue;
        }
        if in_double {
            match c {
                '\\' => i += if i + 1 < chars.len() { 2 } else { 1 },
                '"' => {
                    in_double = false;
                    i += 1;
                }
                _ => i += 1,
            }
            continue;
        }
        match c {
            '\\' => i += if i + 1 < chars.len() { 2 } else { 1 },
            '\'' => {
                in_single = true;
                i += 1;
            }
            '"' => {
                in_double = true;
                i += 1;
            }
            '(' => {
                depth += 1;
                i += 1;
            }
            ')' => {
                depth -= 1;
                if depth == 0 {
                    return Ok(i + 1);
                }
                i += 1;
            }
            _ => i += 1,
        }
    }
    Err(LexError::UnterminatedSubstitution)
}

fn find_matching_backtick(chars: &[char], start: usize) -> Result<usize, LexError> {
    let mut i = start + 1;
    while i < chars.len() {
        match chars[i] {
            '\\' => i += if i + 1 < chars.len() { 2 } else { 1 },
            '`' => return Ok(i + 1),
            _ => i += 1,
        }
    }
    Err(LexError::UnterminatedSubstitution)
}

fn skip_single_quote(chars: &[char], start: usize) -> Result<usize, LexError> {
    let mut i = start + 1;
    while i < chars.len() {
        if chars[i] == '\'' {
            return Ok(i + 1);
        }
        i += 1;
    }
    Err(LexError::UnterminatedQuote)
}

fn extract_nested_commands(input: &str) -> Result<Vec<String>, LexError> {
    let chars: Vec<char> = input.chars().collect();
    let mut nested = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        match c {
            '\\' => i += if i + 1 < chars.len() { 2 } else { 1 },
            '\'' => i = skip_single_quote(&chars, i)?,
            '"' => {
                i += 1;
                while i < chars.len() {
                    match chars[i] {
                        '\\' => i += if i + 1 < chars.len() { 2 } else { 1 },
                        '"' => {
                            i += 1;
                            break;
                        }
                        '$' if i + 1 < chars.len() && chars[i + 1] == '(' => {
                            let end = find_matching_paren(&chars, i + 1)?;
                            if chars.get(i + 2) != Some(&'(') {
                                nested.push(chars[i + 2..end - 1].iter().collect());
                            }
                            i = end;
                        }
                        '`' => {
                            let end = find_matching_backtick(&chars, i)?;
                            nested.push(chars[i + 1..end - 1].iter().collect());
                            i = end;
                        }
                        _ => i += 1,
                    }
                }
            }
            '$' if i + 1 < chars.len() && chars[i + 1] == '(' => {
                let end = find_matching_paren(&chars, i + 1)?;
                if chars.get(i + 2) != Some(&'(') {
                    nested.push(chars[i + 2..end - 1].iter().collect());
                }
                i = end;
            }
            '`' => {
                let end = find_matching_backtick(&chars, i)?;
                nested.push(chars[i + 1..end - 1].iter().collect());
                i = end;
            }
            '<' | '>' if i + 1 < chars.len() && chars[i + 1] == '(' => {
                let end = find_matching_paren(&chars, i + 1)?;
                nested.push(chars[i + 2..end - 1].iter().collect());
                i = end;
            }
            _ => i += 1,
        }
    }
    Ok(nested)
}

fn lex(input: &str) -> Result<Vec<LexItem>, LexError> {
    let chars: Vec<char> = input.chars().collect();
    let mut items = Vec::new();
    let mut current = String::new();
    let mut i = 0;
    let n = chars.len();

    let flush = |items: &mut Vec<LexItem>, current: &mut String| {
        if !current.is_empty() {
            items.push(LexItem::Word(std::mem::take(current)));
        }
    };

    while i < n {
        let c = chars[i];
        if c == '\n' || c == '\r' {
            flush(&mut items, &mut current);
            items.push(LexItem::Control(ControlOp::Semi));
            if c == '\r' && i + 1 < n && chars[i + 1] == '\n' {
                i += 2;
            } else {
                i += 1;
            }
            continue;
        }
        if c.is_whitespace() {
            flush(&mut items, &mut current);
            i += 1;
            continue;
        }
        if c == '#' && current.is_empty() {
            while i < n && chars[i] != '\n' && chars[i] != '\r' {
                i += 1;
            }
            continue;
        }
        if current.is_empty() && c.is_ascii_digit() {
            let mut j = i;
            while j < n && chars[j].is_ascii_digit() {
                j += 1;
            }
            if j < n && chars[j] == '>' {
                i = j;
                continue;
            }
        }

        match c {
            '\'' => {
                i += 1;
                let mut closed = false;
                while i < n {
                    if chars[i] == '\'' {
                        i += 1;
                        closed = true;
                        break;
                    }
                    current.push(chars[i]);
                    i += 1;
                }
                if !closed {
                    return Err(LexError::UnterminatedQuote);
                }
            }
            '"' => {
                i += 1;
                let mut closed = false;
                while i < n {
                    let ch = chars[i];
                    if ch == '"' {
                        i += 1;
                        closed = true;
                        break;
                    }
                    if ch == '\\' {
                        if i + 1 < n {
                            let next = chars[i + 1];
                            if next == '\n' {
                                i += 2;
                            } else if next == '\r' {
                                i += if i + 2 < n && chars[i + 2] == '\n' {
                                    3
                                } else {
                                    2
                                };
                            } else {
                                current.push(next);
                                i += 2;
                            }
                        } else {
                            i += 1;
                        }
                    } else if ch == '$' && i + 1 < n && chars[i + 1] == '(' {
                        let end = find_matching_paren(&chars, i + 1)?;
                        current.extend(chars[i..end].iter().copied());
                        i = end;
                    } else if ch == '`' {
                        let end = find_matching_backtick(&chars, i)?;
                        current.extend(chars[i..end].iter().copied());
                        i = end;
                    } else {
                        current.push(ch);
                        i += 1;
                    }
                }
                if !closed {
                    return Err(LexError::UnterminatedQuote);
                }
            }
            '\\' => {
                if i + 1 < n {
                    let next = chars[i + 1];
                    if next == '\n' {
                        i += 2;
                    } else if next == '\r' {
                        i += if i + 2 < n && chars[i + 2] == '\n' {
                            3
                        } else {
                            2
                        };
                    } else {
                        current.push(next);
                        i += 2;
                    }
                } else {
                    i += 1;
                }
            }
            '>' => {
                flush(&mut items, &mut current);
                let consumed = if i + 1 < n && chars[i + 1] == '>' {
                    2
                } else {
                    1
                };
                if i + consumed < n && chars[i + consumed] == '&' {
                    let after = i + consumed + 1;
                    if after < n && (chars[after].is_ascii_digit() || chars[after] == '-') {
                        i = after + 1;
                        while i < n && chars[i].is_ascii_digit() {
                            i += 1;
                        }
                        items.push(LexItem::RedirectDup);
                    } else {
                        items.push(LexItem::RedirectOut);
                        i += consumed + 1;
                    }
                } else {
                    items.push(LexItem::RedirectOut);
                    i += consumed;
                }
            }
            '<' => {
                flush(&mut items, &mut current);
                let mut consumed = 1;
                if i + 1 < n && chars[i + 1] == '<' {
                    consumed = if i + 2 < n && chars[i + 2] == '<' {
                        3
                    } else {
                        2
                    };
                    if consumed == 2 && i + 2 < n && chars[i + 2] == '-' {
                        consumed = 3;
                    }
                }
                items.push(LexItem::RedirectIn);
                i += consumed;
            }
            '|' => {
                flush(&mut items, &mut current);
                if i + 1 < n && chars[i + 1] == '|' {
                    items.push(LexItem::Control(ControlOp::Or));
                    i += 2;
                } else {
                    if i + 1 < n && chars[i + 1] == '&' {
                        i += 2;
                    } else {
                        i += 1;
                    }
                    items.push(LexItem::Control(ControlOp::Pipe));
                }
            }
            '&' => {
                flush(&mut items, &mut current);
                if i + 1 < n && chars[i + 1] == '&' {
                    items.push(LexItem::Control(ControlOp::And));
                    i += 2;
                } else if i + 1 < n && chars[i + 1] == '>' {
                    items.push(LexItem::RedirectOut);
                    i += 2;
                } else {
                    items.push(LexItem::Control(ControlOp::Amp));
                    i += 1;
                }
            }
            ';' => {
                flush(&mut items, &mut current);
                items.push(LexItem::Control(ControlOp::Semi));
                i += 1;
            }
            '(' => {
                flush(&mut items, &mut current);
                items.push(LexItem::LParen);
                i += 1;
            }
            ')' => {
                flush(&mut items, &mut current);
                items.push(LexItem::RParen);
                i += 1;
            }
            '$' if i + 1 < n && chars[i + 1] == '(' => {
                let end = find_matching_paren(&chars, i + 1)?;
                current.extend(chars[i..end].iter().copied());
                i = end;
            }
            '`' => {
                let end = find_matching_backtick(&chars, i)?;
                current.extend(chars[i..end].iter().copied());
                i = end;
            }
            _ => {
                current.push(c);
                i += 1;
            }
        }
    }
    flush(&mut items, &mut current);
    Ok(items)
}

#[derive(Default)]
struct Segment {
    words: Vec<String>,
    write_targets: Vec<String>,
}

enum ExpectTarget {
    Write,
    Read,
}

fn parse_segments(items: Vec<LexItem>) -> Vec<(Option<ControlOp>, Segment)> {
    let mut segments = Vec::new();
    let mut current = Segment::default();
    let mut expecting: Option<ExpectTarget> = None;
    let mut pending_op: Option<ControlOp> = None;

    let finalize = |segments: &mut Vec<(Option<ControlOp>, Segment)>,
                    current: &mut Segment,
                    pending_op: Option<ControlOp>| {
        if !current.words.is_empty() || !current.write_targets.is_empty() {
            segments.push((pending_op, std::mem::take(current)));
        }
    };

    for item in items {
        let item = match item {
            LexItem::Word(ref word) if word == "{" => LexItem::LParen,
            LexItem::Word(ref word) if word == "}" => LexItem::RParen,
            other => other,
        };
        match item {
            LexItem::Word(word) => match expecting.take() {
                Some(ExpectTarget::Write) => current.write_targets.push(word),
                Some(ExpectTarget::Read) => {}
                None => current.words.push(word),
            },
            LexItem::RedirectOut => expecting = Some(ExpectTarget::Write),
            LexItem::RedirectIn => expecting = Some(ExpectTarget::Read),
            LexItem::RedirectDup => expecting = None,
            LexItem::Control(op) => {
                expecting = None;
                finalize(&mut segments, &mut current, pending_op);
                pending_op = Some(op);
            }
            LexItem::LParen => {
                expecting = None;
                let had_content =
                    !current.words.is_empty() || !current.write_targets.is_empty();
                finalize(&mut segments, &mut current, pending_op);
                if had_content {
                    pending_op = None;
                }
            }
            LexItem::RParen => {
                expecting = None;
                finalize(&mut segments, &mut current, pending_op);
                pending_op = None;
            }
        }
    }
    finalize(&mut segments, &mut current, pending_op);
    segments
}

fn unwrap_command<'a>(mut words: &'a [String]) -> &'a [String] {
    loop {
        while let Some(first) = words.first() {
            if is_env_assignment(first) {
                words = &words[1..];
            } else {
                break;
            }
        }
        let Some(first) = words.first() else {
            return words;
        };
        let cmd = basename(first);
        let next = match cmd {
            "sudo" => skip_sudo(&words[1..]),
            "doas" => skip_doas(&words[1..]),
            "env" => skip_env(&words[1..]),
            "nice" => skip_nice(&words[1..]),
            "timeout" => skip_timeout(&words[1..]),
            "nohup" | "command" | "builtin" | "time" | "exec" | "setsid" | "stdbuf" => {
                skip_leading_options(&words[1..])
            }
            _ => return words,
        };
        words = next;
    }
}

fn basename(token: &str) -> &str {
    token.rsplit('/').next().unwrap_or(token)
}

fn is_env_assignment(token: &str) -> bool {
    let Some((name, _)) = token.split_once('=') else {
        return false;
    };
    let mut chars = name.chars();
    let Some(first) = chars.next() else {
        return false;
    };
    (first.is_ascii_alphabetic() || first == '_')
        && chars.all(|c| c.is_ascii_alphanumeric() || c == '_')
}

fn skip_leading_options(args: &[String]) -> &[String] {
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if arg.starts_with('-') && arg != "-" {
            i += 1;
        } else {
            break;
        }
    }
    &args[i..]
}

fn skip_sudo(args: &[String]) -> &[String] {
    const OPTIONS_WITH_ARG: &[&str] = &[
        "-u",
        "--user",
        "-g",
        "--group",
        "-h",
        "--host",
        "-p",
        "--prompt",
        "-C",
        "--close-from",
        "-T",
        "--command-timeout",
        "-R",
        "--chroot",
        "-D",
        "--chdir",
        "-r",
        "--role",
        "-t",
        "--type",
        "-a",
        "--auth-type",
    ];
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if !arg.starts_with('-') {
            break;
        }
        if OPTIONS_WITH_ARG.contains(&arg) && i + 1 < args.len() {
            i += 2;
        } else {
            i += 1;
        }
    }
    &args[i..]
}

fn skip_doas(args: &[String]) -> &[String] {
    const OPTIONS_WITH_ARG: &[&str] = &["-u", "-C"];
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if !arg.starts_with('-') {
            break;
        }
        if OPTIONS_WITH_ARG.contains(&arg) && i + 1 < args.len() {
            i += 2;
        } else {
            i += 1;
        }
    }
    &args[i..]
}

fn skip_env(args: &[String]) -> &[String] {
    const OPTIONS_WITH_ARG: &[&str] = &["-u", "-C", "--unset", "--chdir"];
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if arg.starts_with('-') {
            if OPTIONS_WITH_ARG.contains(&arg) && i + 1 < args.len() {
                i += 2;
            } else {
                i += 1;
            }
        } else if is_env_assignment(arg) {
            i += 1;
        } else {
            break;
        }
    }
    &args[i..]
}

fn skip_nice(args: &[String]) -> &[String] {
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if arg == "-n" && i + 1 < args.len() {
            i += 2;
        } else if arg.starts_with('-') {
            i += 1;
        } else {
            break;
        }
    }
    &args[i..]
}

fn skip_timeout(args: &[String]) -> &[String] {
    const OPTIONS_WITH_ARG: &[&str] = &["-s", "--signal", "-k", "--kill-after"];
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if !arg.starts_with('-') {
            break;
        }
        if OPTIONS_WITH_ARG.contains(&arg) && i + 1 < args.len() {
            i += 2;
        } else {
            i += 1;
        }
    }
    if i < args.len() {
        i += 1; // timeout duration
    }
    &args[i..]
}

fn is_shell(cmd: &str) -> bool {
    matches!(cmd, "sh" | "bash" | "zsh" | "dash" | "ksh" | "ash" | "fish")
}

fn find_shell_script(args: &[String]) -> Option<String> {
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            break;
        }
        if matches!(
            arg,
            "-o" | "+o" | "-O" | "+O" | "--rcfile" | "--init-file"
        ) {
            i += 2;
            continue;
        }
        if arg.starts_with('-') || arg.starts_with('+') {
            if !arg.starts_with("--")
                && arg.len() > 1
                && arg[1..].chars().any(|c| c == 'c')
            {
                return args.get(i + 1).cloned();
            }
            i += 1;
            continue;
        }
        break;
    }
    None
}

fn find_option_value(args: &[String], names: &[&str]) -> Option<String> {
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            break;
        }
        if names.contains(&arg) {
            return args.get(i + 1).cloned();
        }
        if let Some((name, value)) = arg.split_once('=') {
            if names.contains(&name) {
                return Some(value.to_owned());
            }
        }
        if names.contains(&"-c")
            && arg.starts_with('-')
            && !arg.starts_with("--")
            && arg.len() > 1
            && arg[1..].chars().any(|c| c == 'c')
        {
            return args.get(i + 1).cloned();
        }
        i += 1;
    }
    None
}

fn strip_watch_options(args: &[String]) -> &[String] {
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if !arg.starts_with('-') {
            break;
        }
        if matches!(arg, "-n" | "--interval") && i + 1 < args.len() {
            i += 2;
        } else {
            i += 1;
        }
    }
    &args[i..]
}

fn strip_xargs_options(args: &[String]) -> &[String] {
    const OPTIONS_WITH_ARG: &[&str] = &[
        "-I",
        "-L",
        "-n",
        "-P",
        "-s",
        "-d",
        "-E",
        "-a",
        "-e",
        "--replace",
        "--max-lines",
        "--max-args",
        "--max-procs",
        "--max-chars",
        "--delimiter",
        "--eof",
        "--arg-file",
    ];
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].as_str();
        if arg == "--" {
            i += 1;
            break;
        }
        if !arg.starts_with('-') {
            break;
        }
        if OPTIONS_WITH_ARG.contains(&arg) && i + 1 < args.len() {
            i += 2;
        } else {
            i += 1;
        }
    }
    &args[i..]
}

fn is_info_only(args: &[String]) -> bool {
    !args.is_empty()
        && args
            .iter()
            .all(|arg| matches!(arg.as_str(), "--version" | "-V" | "-v" | "-h" | "--help"))
}

fn first_non_flag(args: &[String]) -> Option<&str> {
    args.iter()
        .find(|arg| !arg.starts_with('-'))
        .map(String::as_str)
}

fn first_positional(args: &[String]) -> Option<(usize, &str)> {
    args.iter()
        .enumerate()
        .find(|(_, arg)| !arg.starts_with('-'))
        .map(|(idx, arg)| (idx, arg.as_str()))
}

fn args_mention_sshd_config(args: &[String]) -> bool {
    args.iter().any(|arg| arg.contains("sshd_config"))
}

fn is_config_editor(cmd: &str) -> bool {
    matches!(
        cmd,
        "tee"
            | "cp"
            | "mv"
            | "rm"
            | "ln"
            | "install"
            | "truncate"
            | "vi"
            | "vim"
            | "nvim"
            | "nano"
            | "emacs"
            | "ed"
            | "chmod"
            | "chown"
            | "chgrp"
            | "touch"
            | "unlink"
    )
}

fn has_recurse_and_force(args: &[String]) -> bool {
    let mut recursive = false;
    let mut force = false;
    for arg in args {
        if arg == "--" {
            break;
        }
        if let Some(long) = arg.strip_prefix("--") {
            match long {
                "recursive" => recursive = true,
                "force" => force = true,
                _ => {}
            }
        } else if let Some(short) = arg.strip_prefix('-') {
            if short.contains('r') || short.contains('R') {
                recursive = true;
            }
            if short.contains('f') {
                force = true;
            }
        }
    }
    recursive && force
}

fn in_place_flag(args: &[String]) -> bool {
    args.iter().any(|arg| {
        arg == "--in-place"
            || arg.starts_with("--in-place=")
            || arg
                .strip_prefix('-')
                .map_or(false, |short| !short.starts_with('-') && short.contains('i'))
    })
}

fn is_safe_dev_target(target: &str) -> bool {
    matches!(
        target,
        "/dev/null" | "/dev/zero" | "/dev/stdout" | "/dev/stderr" | "/dev/tty"
    ) || target.starts_with("/dev/fd/")
        || target.starts_with("/proc/self/fd/")
}

fn is_block_or_raw_device(target: &str) -> bool {
    if !target.starts_with("/dev/") || is_safe_dev_target(target) {
        return false;
    }
    if target.starts_with("/dev/shm/")
        || target.starts_with("/dev/pts/")
        || target.starts_with("/dev/mqueue/")
    {
        return false;
    }
    true
}

enum CommandVerdict {
    Safe,
    Risk(Severity, &'static str, String),
}

fn verdict_risk(
    severity: Severity,
    rule: &'static str,
    reason: impl Into<String>,
) -> Option<CommandVerdict> {
    Some(CommandVerdict::Risk(severity, rule, reason.into()))
}

fn classify_basic(cmd: &str, args: &[String]) -> Option<CommandVerdict> {
    if args_mention_sshd_config(args) && is_config_editor(cmd) {
        return verdict_risk(
            Severity::High,
            "high.sshd_config",
            "修改 SSH 服务配置 sshd_config",
        );
    }

    if cmd == "mkfs" || cmd.starts_with("mkfs.") || cmd == "mke2fs" || cmd == "mkswap" {
        return verdict_risk(
            Severity::High,
            "high.mkfs",
            format!("格式化文件系统或交换分区: {cmd}"),
        );
    }

    match cmd {
        "rm" => {
            if has_recurse_and_force(args) {
                verdict_risk(
                    Severity::High,
                    "high.rm_recursive_force",
                    "rm 同时使用递归与强制参数，可能造成不可恢复的数据删除",
                )
            } else {
                verdict_risk(Severity::Mutating, "mutating.rm", "rm 会删除文件")
            }
        }
        "rmdir" | "unlink" => {
            verdict_risk(Severity::Mutating, "mutating.remove", "删除文件或目录")
        }
        "shred" | "wipefs" | "fdisk" | "parted" | "sfdisk" | "gdisk" | "sgdisk"
        | "blkdiscard" => verdict_risk(
            Severity::High,
            "high.disk_tool",
            format!("磁盘擦除或分区工具: {cmd}"),
        ),
        "dd" => {
            for arg in args {
                if let Some(target) = arg.strip_prefix("of=") {
                    if target.contains("sshd_config") {
                        return verdict_risk(
                            Severity::High,
                            "high.sshd_config",
                            "dd 写入 SSH 服务配置 sshd_config",
                        );
                    }
                    if is_block_or_raw_device(target) {
                        return verdict_risk(
                            Severity::High,
                            "high.dd_device",
                            format!("dd 直接写入设备: {target}"),
                        );
                    }
                    return verdict_risk(Severity::Mutating, "mutating.dd", "dd 写入文件");
                }
            }
            Some(CommandVerdict::Safe)
        }
        "iptables" | "ip6tables" => {
            let flush = args.iter().any(|arg| {
                arg == "--flush"
                    || arg
                        .strip_prefix('-')
                        .map_or(false, |rest| !rest.starts_with('-') && rest.contains('F'))
            });
            if flush {
                return verdict_risk(
                    Severity::High,
                    "high.iptables_flush",
                    "iptables 清空规则可能导致远程失联",
                );
            }
            let mutating = args.iter().any(|arg| {
                matches!(
                    arg.as_str(),
                    "--append"
                        | "--insert"
                        | "--delete"
                        | "--replace"
                        | "--policy"
                        | "--new-chain"
                        | "--delete-chain"
                ) || arg.strip_prefix('-').map_or(false, |rest| {
                    !rest.starts_with('-')
                        && rest
                            .chars()
                            .any(|c| matches!(c, 'A' | 'I' | 'D' | 'R' | 'P' | 'N' | 'X'))
                })
            });
            let listing = args.iter().any(|arg| {
                arg == "--list"
                    || arg == "--list-rules"
                    || arg.strip_prefix('-').map_or(false, |rest| {
                        !rest.starts_with('-')
                            && (rest.contains('L') || rest.contains('S'))
                    })
            });
            if mutating {
                verdict_risk(Severity::Mutating, "mutating.iptables", "修改防火墙规则")
            } else if listing {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.iptables", "修改防火墙规则")
            }
        }
        "nft" => match first_non_flag(args) {
            Some("list") => Some(CommandVerdict::Safe),
            Some("flush") => verdict_risk(
                Severity::High,
                "high.iptables_flush",
                "nft 清空防火墙规则可能导致远程失联",
            ),
            _ => verdict_risk(Severity::Mutating, "mutating.nft", "修改 nftables 规则"),
        },
        "ufw" => match first_non_flag(args) {
            Some("status") | Some("version") | Some("show") => Some(CommandVerdict::Safe),
            Some("disable") | Some("reset") => verdict_risk(
                Severity::High,
                "high.ufw_disable_reset",
                "关闭或重置 ufw 防火墙可能导致远程失联",
            ),
            _ => verdict_risk(Severity::Mutating, "mutating.ufw", "修改 ufw 防火墙配置"),
        },
        "systemctl" => {
            if args.iter().any(|arg| arg == "--version" || arg == "version") {
                return Some(CommandVerdict::Safe);
            }
            match first_non_flag(args) {
                Some("poweroff") | Some("reboot") | Some("halt") | Some("suspend")
                | Some("hibernate") | Some("kexec") => verdict_risk(
                    Severity::High,
                    "high.power_control",
                    "重启或关闭主机会中断所有会话",
                ),
                Some("status") | Some("is-active") | Some("is-enabled") | Some("is-failed")
                | Some("show") | Some("cat") | Some("list-units") | Some("list-unit-files")
                | Some("list-timers") | Some("list-sockets") | Some("list-jobs")
                | Some("show-environment") | Some("list-dependencies") => {
                    Some(CommandVerdict::Safe)
                }
                _ => verdict_risk(Severity::Mutating, "mutating.systemctl", "变更系统服务状态"),
            }
        }
        "service" => {
            if args.iter().any(|arg| arg == "status") {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.service", "变更系统服务状态")
            }
        }
        "shutdown" | "reboot" | "poweroff" | "halt" => verdict_risk(
            Severity::High,
            "high.power_control",
            "重启或关闭主机会中断所有会话",
        ),
        "init" => {
            if args.first().map_or(false, |arg| arg.as_str() == "0" || arg.as_str() == "6") {
                verdict_risk(
                    Severity::High,
                    "high.power_control",
                    "切换运行级别将关机或重启主机",
                )
            } else {
                verdict_risk(Severity::Mutating, "mutating.init", "变更系统运行级别")
            }
        }
        "sed" => {
            if in_place_flag(args) {
                if args_mention_sshd_config(args) {
                    verdict_risk(
                        Severity::High,
                        "high.sshd_config",
                        "sed -i 修改 SSH 服务配置 sshd_config",
                    )
                } else {
                    verdict_risk(Severity::Mutating, "mutating.sed_inplace", "sed -i 原地修改文件")
                }
            } else {
                match inspect_sed_scripts(args) {
                    SedScriptRisk::Exec => verdict_risk(
                        Severity::High,
                        "high.sed_exec",
                        "sed 脚本包含 e 执行外部命令能力",
                    ),
                    SedScriptRisk::WriteSshdConfig => verdict_risk(
                        Severity::High,
                        "high.sshd_config",
                        "sed 脚本写入 SSH 服务配置 sshd_config",
                    ),
                    SedScriptRisk::WriteFile => verdict_risk(
                        Severity::Mutating,
                        "mutating.sed_write",
                        "sed 脚本通过 w/W 命令写入文件",
                    ),
                    SedScriptRisk::ScriptFile => verdict_risk(
                        Severity::Mutating,
                        "mutating.sed_script_file",
                        "sed 从外部脚本文件加载命令",
                    ),
                    SedScriptRisk::Safe => Some(CommandVerdict::Safe),
                }
            }
        }
        "perl" => {
            if in_place_flag(args) {
                if args_mention_sshd_config(args) {
                    verdict_risk(
                        Severity::High,
                        "high.sshd_config",
                        "perl -i 修改 SSH 服务配置 sshd_config",
                    )
                } else {
                    verdict_risk(Severity::Mutating, "mutating.sed_inplace", "perl 原地修改文件")
                }
            } else if is_info_only(args) {
                Some(CommandVerdict::Safe)
            } else if args.iter().any(|arg| {
                arg.strip_prefix('-').map_or(false, |rest| {
                    !rest.starts_with('-') && rest.chars().any(|c| c == 'e' || c == 'E')
                })
            }) {
                verdict_risk(Severity::Mutating, "mutating.perl_eval", "perl 动态执行内联代码")
            } else {
                verdict_risk(Severity::Mutating, "mutating.perl_exec", "perl 执行脚本或代码")
            }
        }
        "awk" | "gawk" | "mawk" => {
            if is_info_only(args) {
                Some(CommandVerdict::Safe)
            } else {
                match inspect_awk_scripts(args) {
                    AwkScriptRisk::Exec => verdict_risk(
                        Severity::High,
                        "high.awk_system",
                        "awk 脚本包含 system() 或管道执行能力",
                    ),
                    AwkScriptRisk::Redirect => {
                        verdict_risk(Severity::Mutating, "mutating.awk_redirect", "awk 脚本写入文件")
                    }
                    AwkScriptRisk::ScriptFile => verdict_risk(
                        Severity::Mutating,
                        "mutating.awk_script_file",
                        "awk 从外部脚本文件加载程序",
                    ),
                    AwkScriptRisk::Safe => Some(CommandVerdict::Safe),
                }
            }
        }
        "tee" => {
            if args
                .iter()
                .any(|arg| !arg.starts_with('-') && is_block_or_raw_device(arg))
            {
                verdict_risk(
                    Severity::High,
                    "high.device_write",
                    "tee 直接写入块设备或敏感设备",
                )
            } else {
                verdict_risk(Severity::Mutating, "mutating.tee", "tee 写入文件")
            }
        }
        "cp" | "mv" | "install" | "rsync"
            if args.iter().skip(1).any(|arg| is_block_or_raw_device(arg)) =>
        {
            verdict_risk(
                Severity::High,
                "high.device_write",
                format!("{cmd} 直接写入块设备或敏感设备"),
            )
        }
        "cp" | "mv" | "touch" | "mkdir" | "chmod" | "chown" | "chgrp" | "ln"
        | "truncate" | "install" | "rsync" | "scp" => {
            verdict_risk(Severity::Mutating, "mutating.file_op", format!("{cmd} 会修改文件系统"))
        }
        "vi" | "vim" | "nvim" | "nano" | "emacs" | "ed" => {
            verdict_risk(Severity::Mutating, "mutating.editor", format!("启动编辑器: {cmd}"))
        }
        "kill" | "pkill" | "killall" => {
            verdict_risk(Severity::Mutating, "mutating.process_signal", "向进程发送信号")
        }
        "crontab" => {
            if args.iter().any(|arg| arg == "-l") {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.crontab", "修改计划任务")
            }
        }
        "useradd" | "usermod" | "userdel" | "groupadd" | "groupmod" | "groupdel"
        | "passwd" | "chpasswd" | "visudo" => {
            verdict_risk(Severity::Mutating, "mutating.account", "修改用户或权限配置")
        }
        "apt" | "apt-get" | "yum" | "dnf" | "apk" | "zypper" | "pacman" => {
            let read_only = matches!(
                first_non_flag(args),
                Some("list")
                    | Some("show")
                    | Some("search")
                    | Some("info")
                    | Some("policy")
                    | Some("query")
                    | Some("depends")
                    | Some("rdepends")
            ) || is_info_only(args)
                || (cmd == "pacman"
                    && args.iter().any(|arg| {
                        arg.starts_with("-Q") || arg.starts_with("-Ss") || arg.starts_with("-Si")
                    }));
            if read_only {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.package", "安装、升级或删除软件包")
            }
        }
        "pip" | "pip3" | "npm" | "yarn" | "pnpm" => {
            let read_only = matches!(
                first_non_flag(args),
                Some("list")
                    | Some("show")
                    | Some("view")
                    | Some("search")
                    | Some("info")
                    | Some("outdated")
                    | Some("version")
                    | Some("help")
            ) || is_info_only(args);
            if read_only {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.package", "安装、升级或删除软件包")
            }
        }
        "docker" => {
            let first_positional_arg = first_positional(args);
            let has_global_info_flag = args.iter().enumerate().any(|(index, arg)| {
                matches!(arg.as_str(), "--version" | "-v" | "--help")
                    && first_positional_arg.map_or(true, |(position, _)| index < position)
            });
            if has_global_info_flag {
                return Some(CommandVerdict::Safe);
            }
            match first_positional_arg {
                Some((idx, sub)) => {
                    let rest = &args[idx + 1..];
                    match sub {
                        "ps" | "images" | "logs" | "inspect" | "stats" | "version" | "info"
                        | "top" | "port" | "diff" | "history" => Some(CommandVerdict::Safe),
                        "compose" => match first_positional(rest).map(|(_, s)| s) {
                            Some("ps") | Some("logs") | Some("config") | Some("ls")
                            | Some("top") | Some("images") => Some(CommandVerdict::Safe),
                            _ => verdict_risk(
                                Severity::Mutating,
                                "mutating.docker",
                                "变更 Docker Compose 状态",
                            ),
                        },
                        "network" | "volume" | "image" | "container" | "system" => {
                            match first_positional(rest).map(|(_, s)| s) {
                                Some("ls") | Some("list") | Some("inspect") | Some("df")
                                | Some("info") => Some(CommandVerdict::Safe),
                                _ => verdict_risk(
                                    Severity::Mutating,
                                    "mutating.docker",
                                    "变更 Docker 资源状态",
                                ),
                            }
                        }
                        _ => verdict_risk(
                            Severity::Mutating,
                            "mutating.docker",
                            "变更 Docker 容器或镜像状态",
                        ),
                    }
                }
                None => verdict_risk(Severity::Mutating, "mutating.docker", "Docker 命令缺少子命令"),
            }
        }
        "curl" => {
            let writes = args.iter().any(|arg| {
                arg == "--output"
                    || arg == "--remote-name"
                    || arg.starts_with("--output=")
                    || arg.strip_prefix('-').map_or(false, |rest| {
                        !rest.starts_with('-') && (rest.contains('o') || rest.contains('O'))
                    })
            });
            if writes {
                verdict_risk(Severity::Mutating, "mutating.download", "curl 写入本地文件")
            } else {
                Some(CommandVerdict::Safe)
            }
        }
        "wget" => {
            if args.iter().any(|arg| arg == "--spider" || arg == "-O-") {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.download", "wget 下载并写入本地文件")
            }
        }
        "date" => {
            if args
                .iter()
                .any(|arg| arg == "-s" || arg == "--set" || arg.starts_with("--set="))
            {
                verdict_risk(Severity::Mutating, "mutating.date", "修改系统时间")
            } else {
                Some(CommandVerdict::Safe)
            }
        }
        "hostname" => {
            if args.iter().any(|arg| !arg.starts_with('-')) {
                verdict_risk(Severity::Mutating, "mutating.hostname", "修改主机名")
            } else {
                Some(CommandVerdict::Safe)
            }
        }
        "ifconfig" => {
            if args.len() <= 1 {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.network", "修改网卡配置")
            }
        }
        "ip" => {
            if args.iter().any(|arg| arg == "flush") {
                return verdict_risk(
                    Severity::High,
                    "high.network_flush",
                    "ip flush 会清空地址或路由配置，可能导致远程失联",
                );
            }
            let mut i = 0;
            while i < args.len() {
                let arg = args[i].as_str();
                if matches!(arg, "-n" | "-netns") {
                    i += 2;
                } else if arg.starts_with('-') {
                    i += 1;
                } else {
                    break;
                }
            }
            let Some(sub) = args.get(i).map(String::as_str) else {
                return verdict_risk(Severity::Mutating, "mutating.network", "ip 缺少子命令");
            };
            let action = args.get(i + 1).map(String::as_str);
            let read_only_sub = matches!(
                sub,
                "addr" | "address" | "a" | "route" | "r" | "neigh" | "neighbor" | "rule" | "link" | "l"
            );
            if read_only_sub
                && matches!(
                    action,
                    None | Some("show") | Some("list") | Some("get") | Some("ls")
                )
            {
                Some(CommandVerdict::Safe)
            } else {
                verdict_risk(Severity::Mutating, "mutating.network", "修改网络配置")
            }
        }
        "sort" => {
            let writes_output = args.iter().any(|arg| {
                arg == "-o"
                    || arg.starts_with("--output")
                    || (arg.starts_with('-')
                        && !arg.starts_with("--")
                        && arg[1..].chars().any(|character| character == 'o'))
            });
            let runs_program = args.iter().any(|arg| {
                arg == "--compress-program" || arg.starts_with("--compress-program=")
            });
            if runs_program {
                verdict_risk(
                    Severity::Mutating,
                    "mutating.sort_program",
                    "sort 使用外部压缩程序",
                )
            } else if writes_output {
                verdict_risk(
                    Severity::Mutating,
                    "mutating.sort_output",
                    "sort 写入输出文件",
                )
            } else {
                Some(CommandVerdict::Safe)
            }
        }
        "journalctl" => {
            if args
                .iter()
                .any(|arg| arg.starts_with("--vacuum") || arg == "--rotate")
            {
                verdict_risk(Severity::Mutating, "mutating.journal", "清理或轮转系统日志")
            } else {
                Some(CommandVerdict::Safe)
            }
        }
        _ if is_safe_command(cmd) => Some(CommandVerdict::Safe),
        _ => None,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum SedScriptRisk {
    Safe,
    ScriptFile,
    WriteFile,
    WriteSshdConfig,
    Exec,
}

fn inspect_sed_scripts(args: &[String]) -> SedScriptRisk {
    let mut scripts: Vec<&str> = Vec::new();
    let mut has_script_file = false;
    let mut after_double_dash = false;
    let mut i = 0;

    while i < args.len() {
        let arg = args[i].as_str();
        if !after_double_dash && arg == "--" {
            after_double_dash = true;
            i += 1;
            continue;
        }
        if !after_double_dash && arg.starts_with("--") {
            if let Some(expr) = arg.strip_prefix("--expression=") {
                scripts.push(expr);
            } else if arg == "--expression" {
                if let Some(next) = args.get(i + 1) {
                    scripts.push(next.as_str());
                    i += 1;
                }
            } else if arg == "--file" {
                has_script_file = true;
                if i + 1 < args.len() {
                    i += 1;
                }
            } else if arg.starts_with("--file=") {
                has_script_file = true;
            }
            i += 1;
            continue;
        }
        if !after_double_dash && arg.starts_with('-') && arg.len() > 1 {
            let mut chars = arg[1..].char_indices();
            while let Some((offset, ch)) = chars.next() {
                match ch {
                    'e' => {
                        let rest = &arg[1 + offset + ch.len_utf8()..];
                        if !rest.is_empty() {
                            scripts.push(rest);
                        } else if let Some(next) = args.get(i + 1) {
                            scripts.push(next.as_str());
                            i += 1;
                        }
                        break;
                    }
                    'f' => {
                        has_script_file = true;
                        let rest = &arg[1 + offset + ch.len_utf8()..];
                        if rest.is_empty() && i + 1 < args.len() {
                            i += 1;
                        }
                        break;
                    }
                    _ => {}
                }
            }
            i += 1;
            continue;
        }
        if scripts.is_empty() && !has_script_file {
            scripts.push(arg);
        }
        i += 1;
    }

    let mut highest = if has_script_file {
        SedScriptRisk::ScriptFile
    } else {
        SedScriptRisk::Safe
    };
    for script in scripts {
        highest = highest.max(scan_sed_script(script));
        if highest == SedScriptRisk::Exec {
            return SedScriptRisk::Exec;
        }
    }
    highest
}

fn scan_sed_script(script: &str) -> SedScriptRisk {
    let chars: Vec<char> = script.chars().collect();
    let len = chars.len();
    let mut i = 0;
    let mut highest = SedScriptRisk::Safe;

    while i < len {
        while i < len
            && (chars[i].is_whitespace() || matches!(chars[i], ';' | '{' | '}' | '!'))
        {
            i += 1;
        }
        if i >= len {
            break;
        }

        // Skip optional address range: numbers, $, ~, +, comma, /regex/, or \<delim>regex<delim>.
        while i < len {
            let ch = chars[i];
            if ch.is_whitespace() || ch.is_ascii_digit() || matches!(ch, '$' | '~' | ',' | '+') {
                i += 1;
                continue;
            }
            if ch == '/' {
                i += 1;
                skip_sed_delimited(&chars, &mut i, '/', true);
                while i < len && matches!(chars[i], 'I' | 'i' | 'M' | 'm') {
                    i += 1;
                }
                continue;
            }
            if ch == '\\' && i + 1 < len {
                let delim = chars[i + 1];
                i += 2;
                skip_sed_delimited(&chars, &mut i, delim, true);
                while i < len && matches!(chars[i], 'I' | 'i' | 'M' | 'm') {
                    i += 1;
                }
                continue;
            }
            break;
        }

        while i < len && (chars[i].is_whitespace() || chars[i] == '!') {
            i += 1;
        }
        if i >= len {
            break;
        }
        if matches!(chars[i], ';' | '{' | '}') {
            i += 1;
            continue;
        }

        let cmd = chars[i];
        i += 1;
        match cmd {
            'e' => return SedScriptRisk::Exec,
            'w' | 'W' => {
                let start = i;
                while i < len && chars[i] != '\n' {
                    i += 1;
                }
                let target: String = chars[start..i].iter().collect();
                let risk = if target.contains("sshd_config") {
                    SedScriptRisk::WriteSshdConfig
                } else {
                    SedScriptRisk::WriteFile
                };
                highest = highest.max(risk);
            }
            's' => {
                if i >= len {
                    break;
                }
                let delim = chars[i];
                i += 1;
                skip_sed_delimited(&chars, &mut i, delim, true);
                skip_sed_delimited(&chars, &mut i, delim, false);
                while i < len && !matches!(chars[i], ';' | '}' | '\n') {
                    let flag = chars[i];
                    if flag.is_whitespace() {
                        i += 1;
                        continue;
                    }
                    i += 1;
                    if flag == 'e' {
                        return SedScriptRisk::Exec;
                    }
                    if flag == 'w' {
                        let start = i;
                        while i < len && chars[i] != '\n' {
                            i += 1;
                        }
                        let target: String = chars[start..i].iter().collect();
                        let risk = if target.contains("sshd_config") {
                            SedScriptRisk::WriteSshdConfig
                        } else {
                            SedScriptRisk::WriteFile
                        };
                        highest = highest.max(risk);
                        break;
                    }
                }
            }
            'y' => {
                if i >= len {
                    break;
                }
                let delim = chars[i];
                i += 1;
                skip_sed_delimited(&chars, &mut i, delim, false);
                skip_sed_delimited(&chars, &mut i, delim, false);
            }
            '#' | 'a' | 'i' | 'c' | 'r' | 'R' => {
                while i < len {
                    if chars[i] == '\\' && i + 1 < len && chars[i + 1] == '\n' {
                        i += 2;
                        continue;
                    }
                    if chars[i] == '\n' {
                        i += 1;
                        break;
                    }
                    i += 1;
                }
            }
            _ => {
                while i < len && !matches!(chars[i], ';' | '}' | '\n') {
                    i += 1;
                }
            }
        }
    }

    highest
}

fn skip_sed_delimited(chars: &[char], i: &mut usize, delim: char, allow_brackets: bool) {
    let mut in_bracket = false;
    while *i < chars.len() {
        let ch = chars[*i];
        if ch == '\\' {
            *i = (*i + 2).min(chars.len());
            continue;
        }
        if allow_brackets {
            if !in_bracket && ch == '[' {
                in_bracket = true;
                *i += 1;
                continue;
            }
            if in_bracket && ch == ']' {
                in_bracket = false;
                *i += 1;
                continue;
            }
        }
        if !in_bracket && ch == delim {
            *i += 1;
            break;
        }
        *i += 1;
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum AwkScriptRisk {
    Safe,
    ScriptFile,
    Redirect,
    Exec,
}

fn inspect_awk_scripts(args: &[String]) -> AwkScriptRisk {
    let mut scripts: Vec<&str> = Vec::new();
    let mut has_script_file = false;
    let mut after_double_dash = false;
    let mut i = 0;

    while i < args.len() {
        let arg = args[i].as_str();
        if !after_double_dash && arg == "--" {
            after_double_dash = true;
            i += 1;
            continue;
        }
        if !after_double_dash && arg.starts_with("--") {
            if let Some(src) = arg.strip_prefix("--source=") {
                scripts.push(src);
            } else if arg == "--source" {
                if let Some(next) = args.get(i + 1) {
                    scripts.push(next.as_str());
                    i += 1;
                }
            } else if arg == "--file" {
                has_script_file = true;
                if i + 1 < args.len() {
                    i += 1;
                }
            } else if arg.starts_with("--file=") {
                has_script_file = true;
            } else if matches!(arg, "--field-separator" | "--assign") && i + 1 < args.len() {
                i += 1;
            }
            i += 1;
            continue;
        }
        if !after_double_dash && arg.starts_with('-') && arg.len() > 1 {
            if arg == "-f" {
                has_script_file = true;
                if i + 1 < args.len() {
                    i += 1;
                }
            } else if arg.starts_with("-f") {
                has_script_file = true;
            } else if arg == "-e" {
                if let Some(next) = args.get(i + 1) {
                    scripts.push(next.as_str());
                    i += 1;
                }
            } else if let Some(src) = arg.strip_prefix("-e") {
                scripts.push(src);
            } else if matches!(arg, "-F" | "-v") && i + 1 < args.len() {
                i += 1;
            }
            i += 1;
            continue;
        }
        if scripts.is_empty() && !has_script_file {
            scripts.push(arg);
        }
        i += 1;
    }

    let mut highest = if has_script_file {
        AwkScriptRisk::ScriptFile
    } else {
        AwkScriptRisk::Safe
    };
    for script in scripts {
        if awk_script_has_exec(script) {
            return AwkScriptRisk::Exec;
        }
        if script.contains('>') {
            highest = highest.max(AwkScriptRisk::Redirect);
        }
    }
    highest
}

fn awk_script_has_exec(script: &str) -> bool {
    let chars: Vec<char> = script.chars().collect();
    let len = chars.len();
    let mut i = 0;
    let mut prev_sig: Option<char> = None;

    while i < len {
        let ch = chars[i];
        if ch.is_whitespace() {
            i += 1;
            continue;
        }
        if ch == '#' {
            while i < len && chars[i] != '\n' {
                i += 1;
            }
            continue;
        }
        if ch == '"' {
            i += 1;
            while i < len {
                if chars[i] == '\\' {
                    i = (i + 2).min(len);
                    continue;
                }
                if chars[i] == '"' {
                    i += 1;
                    break;
                }
                i += 1;
            }
            prev_sig = Some('"');
            continue;
        }
        if ch == '/'
            && matches!(
                prev_sig,
                None | Some(
                    '~' | '!' | '(' | ',' | ';' | '{' | '}' | '\n' | '&' | '|' | '?' | ':' | '='
                )
            )
        {
            i += 1;
            skip_sed_delimited(&chars, &mut i, '/', true);
            prev_sig = Some('/');
            continue;
        }
        if ch == '|' {
            if i + 1 < len && chars[i + 1] == '|' {
                i += 2;
                prev_sig = Some('|');
                continue;
            }
            // Any single `|` outside strings/regexes in awk is a command pipe (`|`, `| getline`, `|&`).
            return true;
        }
        if ch.is_ascii_alphabetic() || ch == '_' {
            let start = i;
            while i < len && (chars[i].is_ascii_alphanumeric() || chars[i] == '_') {
                i += 1;
            }
            let ident: String = chars[start..i].iter().collect();
            if ident == "system" {
                let mut lookahead = i;
                while lookahead < len && chars[lookahead].is_whitespace() {
                    lookahead += 1;
                }
                if lookahead < len && chars[lookahead] == '(' {
                    return true;
                }
            }
            prev_sig = Some('a');
            continue;
        }
        prev_sig = Some(ch);
        i += 1;
    }

    false
}

fn is_safe_command(cmd: &str) -> bool {
    matches!(
        cmd,
        "ls" | "ll"
            | "cat"
            | "tac"
            | "head"
            | "tail"
            | "less"
            | "more"
            | "grep"
            | "egrep"
            | "fgrep"
            | "rg"
            | "df"
            | "du"
            | "free"
            | "uptime"
            | "ps"
            | "pgrep"
            | "top"
            | "htop"
            | "vmstat"
            | "iostat"
            | "mpstat"
            | "sar"
            | "ss"
            | "netstat"
            | "dmesg"
            | "uname"
            | "whoami"
            | "id"
            | "groups"
            | "pwd"
            | "echo"
            | "printf"
            | "which"
            | "whereis"
            | "type"
            | "printenv"
            | "wc"
            | "uniq"
            | "cut"
            | "tr"
            | "rev"
            | "nl"
            | "stat"
            | "file"
            | "readlink"
            | "realpath"
            | "basename"
            | "dirname"
            | "md5sum"
            | "sha1sum"
            | "sha256sum"
            | "sha512sum"
            | "cmp"
            | "diff"
            | "tree"
            | "lscpu"
            | "lsblk"
            | "lspci"
            | "lsusb"
            | "lsmem"
            | "nproc"
            | "nslookup"
            | "dig"
            | "host"
            | "ping"
            | "ping6"
            | "traceroute"
            | "tracepath"
            | "ethtool"
            | "cksum"
            | "base64"
            | "xxd"
            | "od"
            | "hexdump"
            | "strings"
            | "zcat"
            | "zgrep"
            | "who"
            | "w"
            | "last"
            | "lastlog"
            | "lsof"
            | "env"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn level_of(result: &RiskCheckResult) -> &'static str {
        match result.level {
            RiskLevel::SafeReadOnly => "safe",
            RiskLevel::StateMutating => "mutating",
            RiskLevel::HighDanger => "high",
        }
    }

    fn assert_level(command: &str, expected: &str) -> RiskCheckResult {
        let result = evaluate_command(command);
        assert_eq!(
            level_of(&result),
            expected,
            "command={command:?}, rule={:?}, reason={}",
            result.matched_rule,
            result.reason
        );
        result
    }

    #[test]
    fn safe_readonly_commands_pass() {
        for command in [
            "ls -la /var/log",
            "cat /etc/os-release",
            "df -P",
            "ss -tulpn",
            "journalctl -u nginx -n 100 --no-pager",
            "docker ps -a",
            "grep -n Port /etc/ssh/sshd_config",
            "echo ok >/dev/null",
        ] {
            let result = assert_level(command, "safe");
            assert_eq!(result.matched_rule.as_deref(), Some("safe.readonly"));
        }
    }

    #[test]
    fn mutating_commands_require_confirmation() {
        for command in [
            "systemctl restart nginx",
            "touch /tmp/flag",
            "echo trace > /tmp/out.log",
            "docker compose up -d",
            "sed -i 's/a/b/' /tmp/file",
            "ufw allow 22/tcp",
            "iptables -A INPUT -p tcp --dport 22 -j ACCEPT",
            "custom_tool --apply",
        ] {
            assert_level(command, "mutating");
        }
    }

    #[test]
    fn rm_requires_both_recursive_and_force_for_high_risk() {
        for command in [
            "rm -rf /tmp/build",
            "rm -r -f /var/log/old",
            "rm --recursive --force /srv/data",
            "sudo rm -Rf /opt/app",
        ] {
            let result = assert_level(command, "high");
            assert_eq!(
                result.matched_rule.as_deref(),
                Some("high.rm_recursive_force")
            );
        }
        assert_level("rm -r /tmp/dir", "mutating");
        assert_level("rm -f /tmp/file", "mutating");
        assert_level("rm -- -rf", "mutating");
    }

    #[test]
    fn disk_and_filesystem_destruction_is_high_risk() {
        for command in [
            "mkfs.ext4 /dev/sdb1",
            "sudo mkfs -t ext4 /dev/sdb1",
            "dd if=/dev/zero of=/dev/sda bs=1M",
            "shred -n 3 /dev/sda",
            "wipefs -a /dev/sdb",
        ] {
            assert_level(command, "high");
        }
        assert_level("dd if=/dev/zero of=/tmp/disk.img bs=1M count=1", "mutating");
        assert_level("dd if=/dev/sda of=/tmp/backup.img", "mutating");
    }

    #[test]
    fn firewall_and_network_disconnect_patterns_are_detected() {
        for command in [
            "iptables -F",
            "sudo iptables -t nat -F",
            "ip6tables --flush",
            "ufw disable",
            "sudo ufw --force reset",
            "nft flush ruleset",
            "ip addr flush dev eth0",
        ] {
            assert_level(command, "high");
        }
        assert_level("iptables -L -n -v", "safe");
        assert_level("ufw status verbose", "safe");
        assert_level("ip addr show eth0", "safe");
    }

    #[test]
    fn sshd_config_writes_are_high_risk_but_reads_are_safe() {
        for command in [
            "sed -i 's/PermitRootLogin no/PermitRootLogin yes/' /etc/ssh/sshd_config",
            "echo 'PermitRootLogin yes' >> /etc/ssh/sshd_config",
            "sudo tee /etc/ssh/sshd_config < /tmp/sshd",
            "vim /etc/ssh/sshd_config",
            "cp /tmp/sshd_config /etc/ssh/sshd_config",
            "dd if=/tmp/sshd of=/etc/ssh/sshd_config",
        ] {
            let result = assert_level(command, "high");
            assert_eq!(result.matched_rule.as_deref(), Some("high.sshd_config"));
        }
        assert_level("sed -n '1,20p' /etc/ssh/sshd_config", "safe");
        assert_level("cat /etc/ssh/sshd_config", "safe");
    }

    #[test]
    fn fork_bomb_variants_are_detected() {
        for command in [
            ":(){ :|:& };:",
            ":() { :|: & } ; :",
            "bash -c ':(){ :|:& };:'",
        ] {
            let result = assert_level(command, "high");
            assert_eq!(result.matched_rule.as_deref(), Some("high.fork_bomb"));
        }
    }

    #[test]
    fn sudo_env_and_wrapper_prefixes_do_not_bypass_rules() {
        for command in [
            "sudo -u root rm -rf /srv",
            "sudo --user=root mkfs.ext4 /dev/sdc",
            "sudo -E FOO=1 dd if=/dev/zero of=/dev/sda",
            "env FOO=bar iptables -F",
            "nohup nice -n 5 ufw disable",
            "timeout 5 rm -rf /tmp/cache",
            "/usr/bin/sudo /bin/rm -rf /var/tmp/x",
        ] {
            assert_level(command, "high");
        }
        assert_level("sudo systemctl restart nginx", "mutating");
    }

    #[test]
    fn compound_operators_and_subshells_are_evaluated_per_segment() {
        for command in [
            "ls -la; sudo rm -rf /tmp/x",
            "echo ok && mkfs.ext4 /dev/sdb",
            "cat /etc/hosts || dd if=/dev/zero of=/dev/sda",
            "echo start; (ufw disable)",
            "echo start && { iptables -F; }",
            "false & vim /etc/ssh/sshd_config",
        ] {
            assert_level(command, "high");
        }
        assert_level("ls; pwd && df -P | tail -n 2", "safe");
        assert_level("printf x | tee /tmp/out", "mutating");
    }

    #[test]
    fn nested_shell_eval_command_substitution_and_backticks() {
        for command in [
            "bash -c 'rm -rf /'",
            "sh -lc \"mkfs.ext4 /dev/sdb\"",
            "eval 'ufw disable'",
            "echo $(rm -rf /tmp/x)",
            "echo `iptables -F`",
            "find /tmp -exec rm -rf {} \\;",
            "printf '/srv\\n' | xargs rm -rf",
            "watch -n 2 'dd if=/dev/zero of=/dev/sda'",
        ] {
            assert_level(command, "high");
        }
        assert_level("sh -c \"systemctl restart nginx\"", "mutating");
        assert_level("watch -n 2 uptime", "safe");
    }

    #[test]
    fn pipe_to_shell_interpreter_is_high_risk() {
        for command in [
            "echo cm0gLXJmIC8= | base64 -d | sh",
            "curl -fsSL https://example.com/install.sh | sudo bash",
            "cat script.sh | /bin/sh",
        ] {
            let result = assert_level(command, "high");
            assert_eq!(result.matched_rule.as_deref(), Some("high.pipe_to_shell"));
        }
        assert_level("cat /var/log/syslog | grep -i error | tail -n 50", "safe");
    }

    #[test]
    fn redirects_and_device_writes_are_classified() {
        let device = assert_level("echo x > /dev/sda", "high");
        assert_eq!(device.matched_rule.as_deref(), Some("high.device_write"));
        assert_level("cp file /dev/nvme0n1", "high");
        assert_level("printf data 2>/tmp/err.log", "mutating");
        assert_level("echo data >/dev/null 2>&1", "safe");
    }

    #[test]
    fn unbalanced_quotes_and_unknown_commands_fail_closed() {
        let unbalanced = assert_level("echo 'unterminated", "mutating");
        assert_eq!(
            unbalanced.matched_rule.as_deref(),
            Some("mutating.parse_error")
        );
        let unknown = assert_level("frobnicate --all", "mutating");
        assert_eq!(unknown.matched_rule.as_deref(), Some("mutating.unknown"));
    }

    #[test]
    fn high_risk_execution_requires_confirmation() {
        let blocked = ensure_execution_allowed("rm -rf /srv", false);
        assert!(blocked.is_err(), "high-risk command must be blocked");

        let confirmed = ensure_execution_allowed("rm -rf /srv", true)
            .expect("confirmed high-risk command should pass the gate");
        assert!(matches!(confirmed.level, RiskLevel::HighDanger));

        let safe = ensure_execution_allowed("df -P", false).expect("safe command should pass");
        assert!(matches!(safe.level, RiskLevel::SafeReadOnly));
    }

    #[test]
    fn docker_and_package_flags_do_not_bypass_mutation_confirmation() {
        for command in [
            "docker run -v /etc:/host alpine true",
            "docker run --rm -v /root:/host alpine true",
            "docker compose up -v",
            "apt-get install -v nginx",
            "pip install -v requests",
            "pip3 install -v --upgrade requests",
            "npm install -v lodash",
        ] {
            assert_level(command, "mutating");
        }
        assert_level("docker --version", "safe");
        assert_level("docker -v", "safe");
        assert_level("docker ps -v", "safe");
        assert_level("pip --version", "safe");
        assert_level("pip list -v", "safe");
        assert_level("apt-get --version", "safe");
        assert_level("apt-get install nginx", "mutating");
    }

    #[test]
    fn sort_write_and_program_options_require_confirmation() {
        for command in [
            "sort -o /tmp/out /etc/hosts",
            "sort -o/tmp/out /etc/hosts",
            "sort -uo /tmp/out /etc/hosts",
            "sort --output /tmp/out /etc/hosts",
            "sort --output=/tmp/out /etc/hosts",
            "sort --compress-program=sh /tmp/input",
        ] {
            assert_level(command, "mutating");
        }
        assert_level("sort -n /etc/hosts", "safe");
        assert_level("sort -k2,2 -r /tmp/input", "safe");
    }

    #[test]
    fn multiline_commands_split_and_keep_highest_risk() {
        for command in [
            "echo ok\nrm -rf /tmp/x",
            "echo ok\r\nrm -rf /tmp/x",
            "ls\nmkfs.ext4 /dev/sdb1",
            "echo ok # comment\nrm -rf /tmp/x",
            "true\n# comment\nrm -rf /tmp/x",
            "rm \\\n-rf /tmp/x",
            "rm \\\r\n-rf /tmp/x",
        ] {
            assert_level(command, "high");
        }
        assert_level("echo 'line1\nline2'\nls -la", "safe");
        assert_level("echo ok\r\nls -la", "safe");

        let blocked = ensure_execution_allowed("echo ok\nrm -rf /srv", false);
        assert!(blocked.is_err(), "multiline high-risk command must require confirmation");
        let confirmed = ensure_execution_allowed("echo ok\nrm -rf /srv", true)
            .expect("confirmed multiline high-risk command should pass the gate");
        assert!(matches!(confirmed.level, RiskLevel::HighDanger));
    }

    #[test]
    fn sed_perl_and_awk_bypass_vectors_are_detected() {
        for command in [
            "sed '1e rm -rf /' /etc/hosts",
            "sed -e 's/.*/id/e' /etc/hosts",
            "sed -ne '1p; e uname -a' /etc/hosts",
            "sed -n 'w /etc/ssh/sshd_config' /tmp/in",
            "sed 's/a/b/w /etc/ssh/sshd_config' /tmp/in",
            "awk 'BEGIN{system (\"rm -rf /\")}'",
            "awk 'BEGIN{\"rm -rf /\" |getline}'",
            "awk 'BEGIN{print \"id\" | \"sh\"}'",
            "gawk 'BEGIN{\"id\" |& getline}'",
            "awk 'BEGIN{cmd=\"sh\"; print \"id\" | cmd}'",
        ] {
            assert_level(command, "high");
        }

        for command in [
            "sed -n 'w /tmp/out' /etc/hosts",
            "sed 's/a/b/gw /tmp/out' /etc/hosts",
            "sed -f /tmp/script.sed /etc/hosts",
            "perl /tmp/script.pl",
            "perl -MFile::Path -e '1'",
            "awk -f /tmp/script.awk /etc/hosts",
        ] {
            assert_level(command, "mutating");
        }

        for command in [
            "sed -n '1,20p' /etc/ssh/sshd_config",
            "sed 's/hello/world/g' /tmp/file",
            "sed -E 's|echo|warn|gp' /tmp/file",
            "sed '/error/d' /var/log/syslog",
            "perl --version",
            "perl -v",
            "awk '{print $1}' /etc/hosts",
            "awk -F'|' '{print $2}' /etc/hosts",
            "awk '/error|warn/ {print $0}' /var/log/syslog",
            "awk '$1 == \"a\" || $2 == \"b\" {print $1}' /etc/hosts",
        ] {
            assert_level(command, "safe");
        }
    }

    #[test]
    fn mutating_command_passes_without_high_risk_confirmation() {
        let result = ensure_execution_allowed("systemctl restart nginx", false)
            .expect("mutating command should be confirmed by the UI layer, not blocked here");
        assert!(matches!(result.level, RiskLevel::StateMutating));
    }
}
