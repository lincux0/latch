use std::num::NonZeroU16;

use vt100::Parser;

use super::input::{clamp_rows, clamp_virtual_width};

pub const BOTTOM_LINES: usize = 5;
pub const SUMMARY_LINES: usize = 8;

const SPINNER_CHARS: &str = "|/-\\⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏⣾⣽⣻⢿⡿⣟⣯⣷";
const SPINNER_PREFIX_CHARS: &str = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏⣾⣽⣻⢿⡿⣟⣯⣷✻✶✳✢✽∗";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PromptMatch {
    pub prompt_type: String,
    pub summary: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScreenSummary {
    pub summary: String,
    pub diff: String,
}

pub struct ScreenAnalyzer {
    parser: Parser,
    previous_summary: String,
}

impl ScreenAnalyzer {
    pub fn new(cols: u16, rows: u16) -> Self {
        let cols = NonZeroU16::new(clamp_virtual_width(cols)).unwrap();
        let rows = NonZeroU16::new(clamp_rows(rows)).unwrap();
        Self {
            parser: Parser::new(rows, cols, 200),
            previous_summary: String::new(),
        }
    }

    pub fn process(&mut self, bytes: &[u8]) {
        self.parser.process(bytes);
    }

    pub fn resize(&mut self, cols: u16, rows: u16) {
        let cols = NonZeroU16::new(clamp_virtual_width(cols)).unwrap();
        let rows = NonZeroU16::new(clamp_rows(rows)).unwrap();
        self.parser.set_size(rows, cols);
    }

    pub fn bottom_lines(&self, count: usize) -> Vec<String> {
        let (_, cols) = self.parser.screen().size();
        let mut rows: Vec<String> = self
            .parser
            .screen()
            .rows(0, cols.get())
            .map(|line| line.trim_end().to_owned())
            .collect();
        // tmux draws its status bar on the last screen row; keep it out of summaries.
        if rows.last().is_some_and(|line| is_tmux_status_line(line)) {
            rows.pop();
        }
        let end = rows
            .iter()
            .rposition(|line| !line.trim().is_empty())
            .map(|index| index + 1)
            .unwrap_or(0);
        let start = end.saturating_sub(count);
        rows[start..end].to_vec()
    }

    pub fn detect_prompt(&self) -> Option<PromptMatch> {
        detect_prompt_in_lines(&self.bottom_lines(BOTTOM_LINES))
    }

    /// Returns a changed screen summary and a line diff, or `None` when quiet
    /// output did not change the visible summary.
    pub fn summary_update(&mut self) -> Option<ScreenSummary> {
        let lines = clean_lines(&self.bottom_lines(SUMMARY_LINES));
        if lines.is_empty() {
            return None;
        }
        let summary = truncate_chars(&lines.join("\n"), 1500);
        if summary == self.previous_summary {
            return None;
        }
        let diff = diff_summary(&self.previous_summary, &summary);
        self.previous_summary = summary.clone();
        Some(ScreenSummary { summary, diff })
    }
}

fn is_tmux_status_line(line: &str) -> bool {
    let trimmed = line.trim();
    if trimmed.len() < 8 {
        return false;
    }
    let bytes = trimmed.as_bytes();
    let has_clock = bytes.windows(5).any(|window| {
        window[0].is_ascii_digit()
            && window[1].is_ascii_digit()
            && window[2] == b':'
            && window[3].is_ascii_digit()
            && window[4].is_ascii_digit()
    });
    let has_date = bytes.windows(7).any(|window| {
        window[0] == b'-'
            && window[1..4].iter().all(u8::is_ascii_alphabetic)
            && window[4] == b'-'
            && window[5].is_ascii_digit()
            && window[6].is_ascii_digit()
    });
    let has_window = has_window_segment(bytes);
    has_clock && (has_window || has_date)
}

fn has_window_segment(bytes: &[u8]) -> bool {
    let mut index = 0;
    while index < bytes.len() {
        if !bytes[index].is_ascii_digit() {
            index += 1;
            continue;
        }
        let mut cursor = index;
        while cursor < bytes.len() && bytes[cursor].is_ascii_digit() {
            cursor += 1;
        }
        if cursor < bytes.len() && bytes[cursor] == b':' {
            let start = cursor + 1;
            let mut end = start;
            while end < bytes.len() && !bytes[end].is_ascii_whitespace() {
                end += 1;
            }
            if end > start {
                let token = &bytes[start..end];
                let flagged = token.iter().any(|byte| matches!(byte, b'*' | b'#' | b'-'));
                let named = token
                    .iter()
                    .any(u8::is_ascii_alphabetic)
                    && token.iter().all(|byte| {
                        byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'-' | b'*' | b'#')
                    });
                if flagged || named {
                    return true;
                }
            }
        }
        index = cursor.max(index + 1);
    }
    false
}

fn clean_lines(lines: &[String]) -> Vec<String> {
    lines
        .iter()
        .map(|line| {
            line.chars()
                .filter(|character| !character.is_control())
                .collect::<String>()
                .trim_end()
                .to_owned()
        })
        .filter(|line| !is_noise_line(line))
        .collect()
}

fn is_noise_line(line: &str) -> bool {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return true;
    }
    if trimmed
        .chars()
        .next()
        .map_or(false, |character| SPINNER_PREFIX_CHARS.contains(character))
    {
        return true;
    }
    let meaningful = trimmed
        .chars()
        .filter(|character| {
            !character.is_whitespace()
                && !SPINNER_CHARS.contains(*character)
                && !character.is_ascii_digit()
                && *character != '%'
                && *character != '.'
        })
        .count();
    meaningful == 0
}

fn detect_prompt_in_lines(lines: &[String]) -> Option<PromptMatch> {
    let lines = clean_lines(lines);
    if lines.is_empty() {
        return None;
    }
    let text = lines.join("\n");
    let lower = text.to_ascii_lowercase();
    let summary = prompt_summary(&lines);

    let menu = lower.contains("1.") && lower.contains("yes") && lower.contains("2.") && lower.contains("no");
    let yes_no = lower.contains("[y/n]")
        || lower.contains("(y/n)")
        || lower.contains("yes/no")
        || lower.contains("yes or no");
    let permission = lower.contains("approve")
        || lower.contains("approval")
        || lower.contains("permission request")
        || lower.contains("permission to")
        || lower.contains("requesting permission")
        || lower.contains("requires permission")
        || lower.contains("permission required")
        || lower.contains("grant permission")
        || lower.contains("do you want to proceed")
        || lower.contains("do you want to continue")
        || lower.contains("would you like to")
        || lower.contains("proceed?")
        || lower.contains("continue?")
        || lower.contains("run this command")
        || lower.contains("execute this command")
        || ((lower.contains("allow") || lower.contains("grant"))
            && (lower.contains("tool")
                || lower.contains("command")
                || lower.contains("access")
                || lower.contains("network")
                || lower.contains("file")));
    if permission {
        return Some(PromptMatch {
            prompt_type: "permission_confirm".to_owned(),
            summary,
        });
    }
    if menu || yes_no {
        return Some(PromptMatch {
            prompt_type: if menu { "selection" } else { "yes_no" }.to_owned(),
            summary,
        });
    }

    if lower.contains("press enter") || lower.contains("[enter]") || lower.contains("confirm?") {
        return Some(PromptMatch {
            prompt_type: "confirm".to_owned(),
            summary,
        });
    }

    None
}

fn prompt_summary(lines: &[String]) -> String {
    let tail: Vec<&str> = lines
        .iter()
        .rev()
        .take(3)
        .map(String::as_str)
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect();
    truncate_chars(&tail.join("\n"), 400)
}

fn diff_summary(previous: &str, current: &str) -> String {
    let old_lines: Vec<&str> = previous.lines().collect();
    let new_lines: Vec<&str> = current.lines().collect();
    let mut diff = Vec::new();
    for line in &old_lines {
        if !new_lines.contains(line) {
            diff.push(format!("- {line}"));
        }
    }
    for line in &new_lines {
        if !old_lines.contains(line) {
            diff.push(format!("+ {line}"));
        }
    }
    truncate_chars(&diff.join("\n"), 1200)
}

fn truncate_chars(value: &str, limit: usize) -> String {
    value.chars().take(limit).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ansi_is_removed_by_headless_terminal_and_summary_skips_spinner_noise() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"\x1b[31mred line\x1b[0m\r\n");
        analyzer.process("⠋ working...\r\n".as_bytes());
        analyzer.process(b"\x1b[32mgreen line\x1b[0m\r\n");
        let update = analyzer.summary_update().expect("summary should update");
        assert!(update.summary.contains("red line"));
        assert!(update.summary.contains("green line"));
        assert!(!update.summary.contains('\x1b'));
        assert!(!update.summary.contains("working"));
        assert!(update.diff.contains("+ red line"));
    }

    #[test]
    fn repeated_quiet_summary_is_not_emitted_twice() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"one\r\n");
        assert!(analyzer.summary_update().is_some());
        assert!(analyzer.summary_update().is_none());
        analyzer.process(b"two\r\n");
        let update = analyzer.summary_update().unwrap();
        assert!(update.summary.contains("one"));
        assert!(update.summary.contains("two"));
        assert!(update.diff.contains("+ two"));
    }

    #[test]
    fn detects_yes_no_prompt() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"Overwrite existing config? [y/N]\r\n");
        let prompt = analyzer.detect_prompt().expect("yes/no prompt");
        assert_eq!(prompt.prompt_type, "yes_no");
        assert!(prompt.summary.contains("y/N"));
    }

    #[test]
    fn detects_permission_approval_prompt() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(
            b"Claude wants to run a command.\r\n\
              Do you want to proceed?\r\n\
              \xe2\x9d\xaf 1. Yes\r\n  2. No\r\n",
        );
        let prompt = analyzer.detect_prompt().expect("permission prompt");
        assert_eq!(prompt.prompt_type, "permission_confirm");
        assert!(prompt.summary.contains("1. Yes"));
    }

    #[test]
    fn detects_text_permission_prompt() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"Allow this tool to access the network? (y/n)\r\n");
        let prompt = analyzer.detect_prompt().expect("permission prompt");
        assert_eq!(prompt.prompt_type, "permission_confirm");
    }

    #[test]
    fn ordinary_permission_denied_error_is_not_a_prompt() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"bash: /root/secret: Permission denied\r\n");
        assert!(analyzer.detect_prompt().is_none());
    }

    #[test]
    fn clear_screen_clears_prompt_and_spinner_only_screen_has_no_summary() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"[y/N]\r\n");
        assert!(analyzer.detect_prompt().is_some());
        analyzer.process(b"\x1b[2J\x1b[H");
        assert!(analyzer.detect_prompt().is_none());

        let mut spinner = ScreenAnalyzer::new(90, 24);
        spinner.process(b"|/-\r\n");
        assert!(spinner.summary_update().is_none());
    }

    #[test]
    fn tmux_status_bar_is_excluded_from_summary() {
        let mut analyzer = ScreenAnalyzer::new(90, 24);
        analyzer.process(b"\x1b[20;1Hcompiler finished\r\n");
        analyzer.process(b"\x1b[24;1H[latch-agent] 0:bash* \"dev-agent-01\" 10:56 15-Dec-26");
        let update = analyzer.summary_update().expect("summary should update");
        assert!(update.summary.contains("compiler finished"));
        assert!(!update.summary.contains("bash*"));
        assert!(!update.summary.contains("10:56"));
    }

    #[test]
    fn terminal_resize_clamps_virtual_width() {
        let mut analyzer = ScreenAnalyzer::new(70, 2);
        let (_, cols) = analyzer.parser.screen().size();
        assert_eq!(cols.get(), 80);
        analyzer.resize(140, 0);
        let (rows, cols) = analyzer.parser.screen().size();
        assert_eq!(cols.get(), 100);
        assert_eq!(rows.get(), 10);
    }
}
