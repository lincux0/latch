# 系统架构与 Agent 支持

Latch 采用 **Flutter UI + Rust 核心** 的分层结构，通过 `flutter_rust_bridge` v2 的 Async / StreamSink 连接。每台主机由独立的 `SessionActor` 持有 SSHv2 连接，统一复用监控采样、命令执行与 tmux PTY 通道。

## 数据流

```text
Flutter UI / Riverpod
        │  flutter_rust_bridge v2 (Async + StreamSink)
        ▼
HostConsoleGateway / HostSessionGateway
        │
        ▼
Global SessionRegistry (DashMap<HostId, SessionHandle>)
        │  mpsc commands（无跨 .await 同步锁）
        ▼
Per-host SessionActor (tokio::spawn)
  ├── Monitor  单次 exec 聚合脚本 → /proc 解析 → Stream<SystemMetrics>
  ├── Command  security 词法预检 → 复用 exec 通道 → 512KB 截断
  └── Agent    tmux PTY → throttle 原始字节轨 + vt100 语义轨（摘要/Diff/审批）
        │
        ▼
Single SSHv2 connection (russh + ring)
```

## 模块职责

| 目录 | 职责 |
|---|---|
| `lib/core/` | Gateway 适配、前台恢复与后台保活、检查更新（`update/`）、凭证安全存储、设置、设计 Token 与主题 |
| `lib/features/` | 主机管理（含公网 IP 属地查询）、工作台、监控、命令台（流式输出与终端序列清洗）、Agent 控制台、设置与外观（检查更新集成在关于页） |
| `rust/src/ssh/` | SessionRegistry、SessionActor、连接状态机、主机指纹校验、exec 通道（含流式输出事件） |
| `rust/src/security/` | 命令风险词法分析、确认门禁与 `SecretAuth` |
| `rust/src/agent/` | tmux 管理、PTY 任务、vt100 解析、审批识别、多 Agent 探测与对话解析 |
| `rust/src/monitor/` | POSIX 聚合脚本、`/proc` 解析与差值计算 |
| `rust/src/throttle/` | 16–33ms 字节背压合并器 |
| `tool/`、`.github/workflows/` | APK ABI 校验、模拟器烟雾测试与签名/发布流程 |

- 每台主机仅建立一条 SSH 连接，监控、命令和 Agent 通道共用；长时间执行的命令和监控循环都在可取消的后台任务中运行，不阻塞 Actor 的断开、重连和输入调度。
- 主机状态通过 5 态重连状态机与指数退避协调，连接代次用于隔离旧结果；PTY 附着与输入在超时/断线/切换会话时取消并忽略迟到结果。
- 凭证使用版本化引用 `latch.credential.v2.<hostId>.<ref>`，主机列表写入失败会清理新凭证并回滚；删除失败进入待清理重试队列。旧 `latch.credential.v1` 首次加载自动迁移并保留迁移前备份。
- 主机卡片地区展示由“设置 → 显示主机地区”开关控制（默认关闭）；开启后通过 `HostGeoLookup` 过滤非公网地址，仅对公网 IP 异步查询 `ipwho.is` 属地并在内存缓存（不落盘、失败静默隐藏），卡片左上角以无背景国旗 emoji 替代服务器图标；关闭开关或解析失败时仍显示服务器图标，原状态行地区标签已移除。
- 主机列表每 2 秒读取已连接主机的最后一次 SSH 握手延迟（`host_handshake_latency_ms`）并更新状态胶囊，延迟标签按 >5000ms 橙色、2500–5000ms 灰色、≤2500ms 绿色区分状态。
- 首页为已连接主机订阅监控指标并基于 `HostHealth` 综合判断健康状态：CPU >95%、内存 >95% 或根分区 >90% 视为异常，卡片状态行中与系统标签、延迟标签同行显示绿色“运行正常”或红色“状态异常”；`MonitorPage` 对超阈值的 CPU/内存/磁盘指标卡片使用淡红色背景。
- 首页主机列表使用 `ReorderableListView` 与长按拖动监听器支持排序，`HostListController.reorderHosts` 乐观更新界面并持久化顺序（保存失败回滚）。
- 监控轮询单次执行超时 10s，连续 3 次失败才向 UI 推送错误；连接关闭时仅触发重连、不推送原始超时错误。前台恢复探测超时 3s，`MonitorPage` 在前台恢复且监控流过期或出错时自动重新订阅；Android 后台保活服务持有 `PARTIAL_WAKE_LOCK` 并在 `onStartCommand` 再次确保持有，降低后台监控中断。
- 命令台通过 `execute_command_stream`（FRB `StreamSink<CommandStreamEvent>`）实时接收 stdout/stderr 增量与最终 `CommandBlockResult`：Rust 在 SSH exec 读取循环中按 512KB 总上限分块推送，Dart 使用增量 UTF-8 解码与 `TerminalOutputBuffer` 清洗 ANSI/回车覆盖/退格/清行等控制序列后渲染，原始结果仍保留用于搜索与转交 Agent。
- 关于页提供检查更新入口，读取 `https://latchapp.top/version.json`（强制要求有效 SHA-256），下载 APK 到应用缓存并在原生后台线程核对 SHA-256 后通过 Android `FileProvider` + 系统安装器安装。

## CLI Agent 支持

| Agent | 会话发现 | 恢复方式 | 主机依赖 |
|---|---|---|---|
| OpenCode | 只读查询 `opencode.db`（`session_v2`/`session`），不可用时回退 `opencode session list` | `opencode -s` | `python3` 或 `sqlite3`（可选） |
| Claude Code | 扫描 `~/.claude/projects/**/*.jsonl`（支持 `CLAUDE_CONFIG_DIR`） | `claude --resume` | `python3` |
| Codex | 扫描 `~/.codex/sessions/**/rollout-*.jsonl[.zst]`（支持 `CODEX_HOME`） | `codex resume` | `python3`，`.zst` 需 `zstd` |
| Antigravity | 读取 `~/.gemini/antigravity-cli/conversation_summaries.db` 与 transcript | `agy --conversation` | `python3`、`sqlite3` |

- 所有 Agent 均需先在目标主机安装并登录对应 CLI；会话恢复会创建或复用 tmux 会话，并在 tmux 元数据中保存来源与完整会话 ID，复用时校验元数据，不匹配时拒绝附着。
- Agent 会话名使用来源与完整会话 ID 的稳定 SHA-256 摘要，避免同后缀或清洗后重名造成串会话。
- 会话探测与对话解析输出超过 512KB 时会自动降低条数重试；脚本错误、缺失结束标记或坏 JSON 会报错并保留界面已有内容。
- PTY 输入/尺寸写入带回执与 15 秒总超时。成功回执仅表示已写入 SSH PTY 通道，不代表远端命令执行完成；写入失败会保留草稿或审批状态。
- Agent 对话在客户端解析常用 Markdown（标题、列表/任务列表、引用、行内代码、围栏代码块、表格、删除线/强调），不依赖额外渲染库。
- 后台保持连接开启时，Agent 页面在应用恢复前台后等待 `reconnectActiveHosts` 完成，再自动重新附着当前会话；关闭时不触发。

## 技术栈

| 层 | 版本 / 选型 |
|---|---|
| Flutter / Dart | 3.50.3 / 3.14.3 |
| 状态与界面 | `flutter_riverpod 3.5.0`、`material_ui 1.1.0`、`fl_chart 1.3.2` |
| 安全与系统 | `flutter_secure_storage 11.2.0`、`local_auth 3.0.3` |
| FFI | `flutter_rust_bridge 2.13.0`（codegen 同版本） |
| Rust 核心 | Rust 1.100.0（`rust-toolchain.toml` 固定）、`tokio 1.54.2`、`russh 0.66.1`、`vt100 0.18.1`、`zeroize 1.9.2`、`dashmap 6.2.1` |
| Android 构建 | AGP 9.3.1、Gradle 9.5.0、Kotlin 2.4.20、JDK 17、compile/target SDK 36、minSdk 24、NDK r28c（`28.2.13676358`） |
| 主题 | 默认跟随系统明暗；提供 OLED 深色（`#0B0F14`）与高对比亮色主题，采用 FlClash 风格四级填充层级（见 `UI_SPEC.md`） |

## 相关文档

- [开发、测试与发布](DEVELOPMENT.md)
- [安全策略与已知限制](SECURITY.md)
- [旧版签名迁移与核验](SIGNING_MIGRATION.md)
- [UI 设计规范](UI_SPEC.md)
