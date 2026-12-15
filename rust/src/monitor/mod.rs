//! POSIX aggregation script, /proc parser and metrics diff state machine.

use std::collections::HashMap;
use std::fmt;

use crate::api::types::SystemMetrics;

pub const SECTION_STAT: &str = "@@LATCH:STAT@@";
pub const SECTION_MEMINFO: &str = "@@LATCH:MEMINFO@@";
pub const SECTION_LOADAVG: &str = "@@LATCH:LOADAVG@@";
pub const SECTION_NETDEV: &str = "@@LATCH:NETDEV@@";
pub const SECTION_DF: &str = "@@LATCH:DF@@";
pub const SECTION_END: &str = "@@LATCH:END@@";

/// Single-round-trip POSIX (BusyBox compatible) sampling script.
pub const MONITOR_SAMPLE_SCRIPT: &str = r#"echo '@@LATCH:STAT@@'
cat /proc/stat
echo '@@LATCH:MEMINFO@@'
cat /proc/meminfo
echo '@@LATCH:LOADAVG@@'
cat /proc/loadavg
echo '@@LATCH:NETDEV@@'
cat /proc/net/dev
echo '@@LATCH:DF@@'
df -P
echo '@@LATCH:END@@'
"#;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MonitorParseError {
    MissingSection(&'static str),
    InvalidValue {
        section: &'static str,
        detail: String,
    },
}

impl fmt::Display for MonitorParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::MissingSection(section) => {
                write!(f, "missing monitor output section: {section}")
            }
            Self::InvalidValue { section, detail } => {
                write!(f, "invalid value in section {section}: {detail}")
            }
        }
    }
}

impl std::error::Error for MonitorParseError {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CpuCounters {
    pub total: u64,
    pub idle: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetCounters {
    pub name: String,
    pub rx_bytes: u64,
    pub tx_bytes: u64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct RawMonitorSample {
    pub cpu: CpuCounters,
    pub mem_total_kb: u64,
    pub mem_available_kb: u64,
    pub swap_total_kb: u64,
    pub swap_free_kb: u64,
    pub load_avg_1m: f32,
    pub interfaces: Vec<NetCounters>,
    pub disk_root_percent: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
struct NetIo {
    rx_bytes: u64,
    tx_bytes: u64,
}

/// Stateful calculator turning raw `/proc` counters into rates and gauges.
#[derive(Debug, Default)]
pub struct MonitorCalculator {
    prev_cpu: Option<CpuCounters>,
    prev_interfaces: HashMap<String, NetIo>,
    prev_timestamp_ms: Option<i64>,
}

impl MonitorCalculator {
    pub fn new() -> Self {
        Self::default()
    }

    /// Ingest one raw sample and compute a structured metrics frame.
    ///
    /// First sample (or non-increasing counters/timestamps) yields zero rates
    /// instead of underflowing or producing a synthetic spike.
    pub fn ingest(&mut self, timestamp_ms: i64, sample: &RawMonitorSample) -> SystemMetrics {
        let cpu_usage_percent = self
            .prev_cpu
            .and_then(|prev| {
                let total_delta = sample.cpu.total.checked_sub(prev.total)?;
                if total_delta == 0 {
                    return Some(0.0_f32);
                }
                let idle_delta = sample.cpu.idle.saturating_sub(prev.idle).min(total_delta);
                let busy_delta = total_delta - idle_delta;
                Some(((busy_delta as f64 / total_delta as f64) * 100.0) as f32)
            })
            .unwrap_or(0.0);

        let mut rx_delta: u128 = 0;
        let mut tx_delta: u128 = 0;
        for iface in &sample.interfaces {
            if let Some(prev) = self.prev_interfaces.get(&iface.name) {
                rx_delta += iface.rx_bytes.checked_sub(prev.rx_bytes).unwrap_or(0) as u128;
                tx_delta += iface.tx_bytes.checked_sub(prev.tx_bytes).unwrap_or(0) as u128;
            }
        }

        let dt_ms = self
            .prev_timestamp_ms
            .and_then(|prev_ts| timestamp_ms.checked_sub(prev_ts))
            .filter(|&delta| delta > 0);

        // bytes * 8 / milliseconds == kilobits per second.
        let (net_rx_kbps, net_tx_kbps) = match dt_ms {
            Some(dt) => (
                (rx_delta as f64 * 8.0 / dt as f64) as f32,
                (tx_delta as f64 * 8.0 / dt as f64) as f32,
            ),
            None => (0.0, 0.0),
        };

        self.prev_cpu = Some(sample.cpu);
        self.prev_interfaces = sample
            .interfaces
            .iter()
            .map(|iface| {
                (
                    iface.name.clone(),
                    NetIo {
                        rx_bytes: iface.rx_bytes,
                        tx_bytes: iface.tx_bytes,
                    },
                )
            })
            .collect();
        self.prev_timestamp_ms = Some(timestamp_ms);

        let mem_total_mb = sample.mem_total_kb / 1024;
        let mem_used_mb = sample
            .mem_total_kb
            .saturating_sub(sample.mem_available_kb)
            / 1024;
        let swap_used_mb = sample.swap_total_kb.saturating_sub(sample.swap_free_kb) / 1024;

        SystemMetrics {
            timestamp_ms,
            cpu_usage_percent,
            load_avg_1m: sample.load_avg_1m,
            mem_used_mb,
            mem_total_mb,
            swap_used_mb,
            disk_root_percent: sample.disk_root_percent,
            net_rx_kbps,
            net_tx_kbps,
        }
    }
}

enum Section {
    None,
    Stat,
    Meminfo,
    Loadavg,
    Netdev,
    Df,
    End,
}

pub fn parse_sample(raw: &str) -> Result<RawMonitorSample, MonitorParseError> {
    let mut section = Section::None;
    let mut stat_lines = Vec::new();
    let mut meminfo_lines = Vec::new();
    let mut loadavg_lines = Vec::new();
    let mut netdev_lines = Vec::new();
    let mut df_lines = Vec::new();
    let mut seen_stat = false;
    let mut seen_meminfo = false;
    let mut seen_loadavg = false;
    let mut seen_netdev = false;
    let mut seen_df = false;
    let mut seen_end = false;

    for line in raw.lines() {
        match line.trim() {
            SECTION_STAT => {
                section = Section::Stat;
                seen_stat = true;
                continue;
            }
            SECTION_MEMINFO => {
                section = Section::Meminfo;
                seen_meminfo = true;
                continue;
            }
            SECTION_LOADAVG => {
                section = Section::Loadavg;
                seen_loadavg = true;
                continue;
            }
            SECTION_NETDEV => {
                section = Section::Netdev;
                seen_netdev = true;
                continue;
            }
            SECTION_DF => {
                section = Section::Df;
                seen_df = true;
                continue;
            }
            SECTION_END => {
                section = Section::End;
                seen_end = true;
                continue;
            }
            _ => {}
        }
        match section {
            Section::Stat => stat_lines.push(line),
            Section::Meminfo => meminfo_lines.push(line),
            Section::Loadavg => loadavg_lines.push(line),
            Section::Netdev => netdev_lines.push(line),
            Section::Df => df_lines.push(line),
            Section::None | Section::End => {}
        }
    }

    if !seen_stat {
        return Err(MonitorParseError::MissingSection("stat"));
    }
    if !seen_meminfo {
        return Err(MonitorParseError::MissingSection("meminfo"));
    }
    if !seen_loadavg {
        return Err(MonitorParseError::MissingSection("loadavg"));
    }
    if !seen_netdev {
        return Err(MonitorParseError::MissingSection("netdev"));
    }
    if !seen_df {
        return Err(MonitorParseError::MissingSection("df"));
    }
    if !seen_end {
        return Err(MonitorParseError::MissingSection("end"));
    }

    let cpu = parse_cpu(&stat_lines)?;
    let memory = parse_meminfo(&meminfo_lines)?;
    let load_avg_1m = parse_loadavg(&loadavg_lines)?;
    let interfaces = parse_netdev(&netdev_lines)?;
    let disk_root_percent = parse_df(&df_lines);

    Ok(RawMonitorSample {
        cpu,
        mem_total_kb: memory.mem_total_kb,
        mem_available_kb: memory.mem_available_kb,
        swap_total_kb: memory.swap_total_kb,
        swap_free_kb: memory.swap_free_kb,
        load_avg_1m,
        interfaces,
        disk_root_percent,
    })
}

fn parse_cpu(lines: &[&str]) -> Result<CpuCounters, MonitorParseError> {
    let line = lines
        .iter()
        .find(|line| {
            let trimmed = line.trim_start();
            trimmed == "cpu" || trimmed.starts_with("cpu ") || trimmed.starts_with("cpu\t")
        })
        .ok_or_else(|| MonitorParseError::InvalidValue {
            section: "stat",
            detail: "missing aggregate cpu line".to_owned(),
        })?;

    let mut values = Vec::new();
    for token in line.split_whitespace().skip(1).take(8) {
        let value = token.parse::<u64>().map_err(|_| MonitorParseError::InvalidValue {
            section: "stat",
            detail: format!("bad cpu counter: {token}"),
        })?;
        values.push(value);
    }
    if values.len() < 4 {
        return Err(MonitorParseError::InvalidValue {
            section: "stat",
            detail: "cpu line has fewer than 4 counters".to_owned(),
        });
    }

    let idle = values[3].saturating_add(values.get(4).copied().unwrap_or(0));
    let total = values
        .iter()
        .fold(0_u64, |acc, value| acc.saturating_add(*value));
    Ok(CpuCounters { total, idle })
}

struct RawMemory {
    mem_total_kb: u64,
    mem_available_kb: u64,
    swap_total_kb: u64,
    swap_free_kb: u64,
}

fn parse_meminfo(lines: &[&str]) -> Result<RawMemory, MonitorParseError> {
    let mut mem_total = None;
    let mut mem_free = None;
    let mut mem_available = None;
    let mut buffers = None;
    let mut cached = None;
    let mut sreclaimable = None;
    let mut shmem = None;
    let mut swap_total = None;
    let mut swap_free = None;

    for line in lines {
        let Some((key, rest)) = line.split_once(':') else {
            continue;
        };
        let key = key.trim();
        let Some(raw_value) = rest.split_whitespace().next() else {
            continue;
        };
        let value = raw_value
            .parse::<u64>()
            .map_err(|_| MonitorParseError::InvalidValue {
                section: "meminfo",
                detail: format!("bad value for {key}: {raw_value}"),
            })?;
        match key {
            "MemTotal" => mem_total = Some(value),
            "MemFree" => mem_free = Some(value),
            "MemAvailable" => mem_available = Some(value),
            "Buffers" => buffers = Some(value),
            "Cached" => cached = Some(value),
            "SReclaimable" => sreclaimable = Some(value),
            "Shmem" => shmem = Some(value),
            "SwapTotal" => swap_total = Some(value),
            "SwapFree" => swap_free = Some(value),
            _ => {}
        }
    }

    let mem_total_kb = mem_total.ok_or_else(|| MonitorParseError::InvalidValue {
        section: "meminfo",
        detail: "missing MemTotal".to_owned(),
    })?;
    let mem_available_kb = match mem_available {
        Some(value) => value,
        None => mem_free
            .unwrap_or(0)
            .saturating_add(buffers.unwrap_or(0))
            .saturating_add(cached.unwrap_or(0))
            .saturating_add(sreclaimable.unwrap_or(0))
            .saturating_sub(shmem.unwrap_or(0)),
    }
    .min(mem_total_kb);

    let swap_total_kb = swap_total.unwrap_or(0);
    let swap_free_kb = swap_free.unwrap_or(0).min(swap_total_kb);

    Ok(RawMemory {
        mem_total_kb,
        mem_available_kb,
        swap_total_kb,
        swap_free_kb,
    })
}

fn parse_loadavg(lines: &[&str]) -> Result<f32, MonitorParseError> {
    let raw = lines
        .iter()
        .find_map(|line| line.split_whitespace().next())
        .ok_or_else(|| MonitorParseError::InvalidValue {
            section: "loadavg",
            detail: "missing load average".to_owned(),
        })?;
    let value = raw
        .parse::<f32>()
        .map_err(|_| MonitorParseError::InvalidValue {
            section: "loadavg",
            detail: format!("bad load average: {raw}"),
        })?;
    if !value.is_finite() || value < 0.0 {
        return Err(MonitorParseError::InvalidValue {
            section: "loadavg",
            detail: format!("invalid load average: {raw}"),
        });
    }
    Ok(value)
}

fn parse_netdev(lines: &[&str]) -> Result<Vec<NetCounters>, MonitorParseError> {
    let mut interfaces = Vec::new();
    for line in lines {
        let Some((name_raw, rest)) = line.rsplit_once(':') else {
            continue;
        };
        let name = name_raw.trim();
        if name.is_empty() || name == "lo" {
            continue;
        }
        let fields: Vec<&str> = rest.split_whitespace().collect();
        if fields.len() < 16 {
            continue;
        }
        let rx_bytes = fields[0]
            .parse::<u64>()
            .map_err(|_| MonitorParseError::InvalidValue {
                section: "netdev",
                detail: format!("bad rx bytes for {name}: {}", fields[0]),
            })?;
        let tx_bytes = fields[8]
            .parse::<u64>()
            .map_err(|_| MonitorParseError::InvalidValue {
                section: "netdev",
                detail: format!("bad tx bytes for {name}: {}", fields[8]),
            })?;
        interfaces.push(NetCounters {
            name: name.to_owned(),
            rx_bytes,
            tx_bytes,
        });
    }
    Ok(interfaces)
}

fn parse_df(lines: &[&str]) -> f32 {
    let mut root = None;
    let mut first_valid = None;
    for line in lines {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with("Filesystem") {
            continue;
        }
        let mut parts = trimmed.split_whitespace();
        let _filesystem = parts.next();
        let _blocks = parts.next();
        let _used = parts.next();
        let _available = parts.next();
        let Some(capacity) = parts.next() else {
            continue;
        };
        let Some(mount_start) = parts.next() else {
            continue;
        };
        let Ok(percent) = capacity
            .trim_end_matches('%')
            .parse::<f32>()
            .map(|value| value.clamp(0.0, 100.0))
        else {
            continue;
        };
        if first_valid.is_none() {
            first_valid = Some(percent);
        }
        if mount_start == "/" {
            root = Some(percent);
            break;
        }
    }
    root.or(first_valid).unwrap_or(0.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"@@LATCH:STAT@@
cpu  100 0 50 850 50 0 0 0 0 0
cpu0 50 0 25 425 25 0 0 0 0 0
intr 12345 0 0 0
ctxt 67890
btime 1700000000
@@LATCH:MEMINFO@@
MemTotal:        2048000 kB
MemFree:          512000 kB
MemAvailable:    1024000 kB
Buffers:           64000 kB
Cached:           384000 kB
SwapCached:            0 kB
SwapTotal:       1048576 kB
SwapFree:         524288 kB
@@LATCH:LOADAVG@@
0.42 0.31 0.25 1/234 5678
@@LATCH:NETDEV@@
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 1000 10 0 0 0 0 0 0 1000 10 0 0 0 0 0 0
  eth0: 102400 100 0 0 0 0 0 0 204800 200 0 0 0 0 0 0
 docker0: 500 5 0 0 0 0 0 0 600 6 0 0 0 0 0 0
@@LATCH:DF@@
Filesystem     1024-blocks    Used Available Capacity Mounted on
/dev/vda1        41152736 12345678  26748978      32% /
tmpfs             1024000        0   1024000       0% /dev/shm
/dev/vda2        1000000      100    999900       1% /mnt/data with space
@@LATCH:END@@
"#;

    fn build_sample(cpu_line: &str, meminfo: &str, netdev: &str, df: &str) -> String {
        format!(
            "{SECTION_STAT}\n{cpu_line}\n{SECTION_MEMINFO}\n{meminfo}\n{SECTION_LOADAVG}\n1.00 0.50 0.25 1/100 1234\n{SECTION_NETDEV}\n{netdev}\n{SECTION_DF}\n{df}\n{SECTION_END}\n"
        )
    }

    fn approx(actual: f32, expected: f32) {
        assert!(
            (actual - expected).abs() < 1e-3,
            "expected {expected}, got {actual}"
        );
    }

    #[test]
    fn script_is_single_roundtrip_posix_sampling() {
        for needle in [
            "/proc/stat",
            "/proc/meminfo",
            "/proc/loadavg",
            "/proc/net/dev",
            "df -P",
        ] {
            assert!(MONITOR_SAMPLE_SCRIPT.contains(needle), "missing {needle}");
        }
        for marker in [
            SECTION_STAT,
            SECTION_MEMINFO,
            SECTION_LOADAVG,
            SECTION_NETDEV,
            SECTION_DF,
            SECTION_END,
        ] {
            assert!(MONITOR_SAMPLE_SCRIPT.contains(marker));
        }
        assert!(!MONITOR_SAMPLE_SCRIPT.contains("--output"));
        assert!(!MONITOR_SAMPLE_SCRIPT.contains("free -m"));
    }

    #[test]
    fn parses_full_proc_sample() {
        let parsed = parse_sample(SAMPLE).expect("sample should parse");
        assert_eq!(parsed.cpu, CpuCounters { total: 1050, idle: 900 });
        assert_eq!(parsed.mem_total_kb, 2_048_000);
        assert_eq!(parsed.mem_available_kb, 1_024_000);
        assert_eq!(parsed.swap_total_kb, 1_048_576);
        assert_eq!(parsed.swap_free_kb, 524_288);
        approx(parsed.load_avg_1m, 0.42);
        approx(parsed.disk_root_percent, 32.0);
        assert_eq!(parsed.interfaces.len(), 2);
        assert_eq!(parsed.interfaces[0].name, "eth0");
        assert_eq!(parsed.interfaces[0].rx_bytes, 102_400);
        assert_eq!(parsed.interfaces[0].tx_bytes, 204_800);
        assert_eq!(parsed.interfaces[1].name, "docker0");
    }

    #[test]
    fn mem_available_fallback_and_zero_swap() {
        let raw = build_sample(
            "cpu  10 0 0 90",
            "MemTotal: 1024000 kB\nMemFree: 256000 kB\nBuffers: 32000 kB\nCached: 192000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n",
            "  eth0: 1 0 0 0 0 0 0 0 2 0 0 0 0 0 0 0\n",
            "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/root 1000 10 990 1% /\n",
        );
        let parsed = parse_sample(&raw).unwrap();
        assert_eq!(parsed.cpu, CpuCounters { total: 100, idle: 90 });
        assert_eq!(parsed.mem_available_kb, 480_000);
        assert_eq!(parsed.swap_total_kb, 0);
        assert_eq!(parsed.swap_free_kb, 0);
        let mut calc = MonitorCalculator::new();
        let metrics = calc.ingest(1_000, &parsed);
        assert_eq!(metrics.mem_total_mb, 1000);
        assert_eq!(metrics.mem_used_mb, 531);
        assert_eq!(metrics.swap_used_mb, 0);
    }

    #[test]
    fn finds_root_mount_after_long_and_spaced_mount_points() {
        let raw = build_sample(
            "cpu  1 0 0 1",
            "MemTotal: 1024 kB\nMemAvailable: 512 kB\n",
            "  eth0: 1 0 0 0 0 0 0 0 2 0 0 0 0 0 0 0\n",
            "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vdb1 100 50 50 50% /mnt/disk with spaces\n/dev/vda1 100 77 23 77% /\n",
        );
        let parsed = parse_sample(&raw).unwrap();
        approx(parsed.disk_root_percent, 77.0);
    }

    #[test]
    fn rejects_truncated_or_missing_sections() {
        let without_end = SAMPLE.replace(SECTION_END, "");
        assert_eq!(
            parse_sample(&without_end),
            Err(MonitorParseError::MissingSection("end"))
        );
        let without_df = SAMPLE.replace(SECTION_DF, "@@NOT_A_MARKER@@");
        assert!(matches!(
            parse_sample(&without_df),
            Err(MonitorParseError::MissingSection("df"))
        ));
        assert!(matches!(
            parse_sample("@@LATCH:STAT@@\ncpu 1 2 3 4\n"),
            Err(MonitorParseError::MissingSection("meminfo"))
        ));
    }

    #[test]
    fn first_sample_has_zero_rates_but_populates_gauges() {
        let parsed = parse_sample(SAMPLE).unwrap();
        let mut calc = MonitorCalculator::new();
        let metrics = calc.ingest(5_000, &parsed);
        assert_eq!(metrics.timestamp_ms, 5_000);
        assert_eq!(metrics.cpu_usage_percent, 0.0);
        assert_eq!(metrics.net_rx_kbps, 0.0);
        assert_eq!(metrics.net_tx_kbps, 0.0);
        assert_eq!(metrics.mem_total_mb, 2000);
        assert_eq!(metrics.mem_used_mb, 1000);
        assert_eq!(metrics.swap_used_mb, 512);
        assert_eq!(metrics.disk_root_percent, 32.0);
        assert_eq!(metrics.load_avg_1m, 0.42);
    }

    #[test]
    fn second_sample_computes_cpu_memory_disk_and_network_rates() {
        let first = parse_sample(SAMPLE).unwrap();
        let second_raw = build_sample(
            "cpu  200 0 100 1300 50 0 0 0 0 0",
            "MemTotal: 2048000 kB\nMemAvailable: 512000 kB\nSwapTotal: 1048576 kB\nSwapFree: 0 kB\n",
            "  eth0: 104448 200 0 0 0 0 0 0 208896 300 0 0 0 0 0 0\n docker0: 500 5 0 0 0 0 0 0 600 6 0 0 0 0 0 0\n",
            "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vda1 100 40 60 40% /\n",
        );
        let second = parse_sample(&second_raw).unwrap();
        let mut calc = MonitorCalculator::new();
        let _ = calc.ingest(1_000, &first);
        let metrics = calc.ingest(3_000, &second);
        approx(metrics.cpu_usage_percent, 25.0);
        approx(metrics.net_rx_kbps, 8.192);
        approx(metrics.net_tx_kbps, 16.384);
        assert_eq!(metrics.mem_used_mb, 1500);
        assert_eq!(metrics.swap_used_mb, 1024);
        assert_eq!(metrics.disk_root_percent, 40.0);
    }

    #[test]
    fn counter_reset_new_interface_and_bad_timestamp_do_not_underflow() {
        let first = parse_sample(SAMPLE).unwrap();
        let reset_raw = build_sample(
            "cpu  10 0 0 90",
            "MemTotal: 2048000 kB\nMemAvailable: 1024000 kB\n",
            "  eth0: 100 10 0 0 0 0 0 0 50 10 0 0 0 0 0 0\n  eth1: 9999 1 0 0 0 0 0 0 8888 1 0 0 0 0 0 0\n",
            "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/vda1 100 32 68 32% /\n",
        );
        let reset = parse_sample(&reset_raw).unwrap();
        let mut calc = MonitorCalculator::new();
        let _ = calc.ingest(1_000, &first);
        let metrics = calc.ingest(2_000, &reset);
        assert_eq!(metrics.cpu_usage_percent, 0.0);
        assert_eq!(metrics.net_rx_kbps, 0.0);
        assert_eq!(metrics.net_tx_kbps, 0.0);
        // Non-positive delta timestamp also yields zero rates and no panic.
        let metrics_same_ts = calc.ingest(2_000, &reset);
        assert_eq!(metrics_same_ts.net_rx_kbps, 0.0);
        assert_eq!(metrics_same_ts.net_tx_kbps, 0.0);
    }

    #[test]
    fn malformed_cpu_or_memory_is_reported() {
        let bad_cpu = build_sample(
            "cpu  a 0 0 1",
            "MemTotal: 1024 kB\n",
            "",
            "",
        );
        assert!(matches!(
            parse_sample(&bad_cpu),
            Err(MonitorParseError::InvalidValue { section: "stat", .. })
        ));
        let missing_mem_total = build_sample("cpu 1 2 3 4", "MemFree: 1024 kB\n", "", "");
        assert!(matches!(
            parse_sample(&missing_mem_total),
            Err(MonitorParseError::InvalidValue { section: "meminfo", .. })
        ));
    }
}
