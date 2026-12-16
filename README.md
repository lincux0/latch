# Latch

**把服务器装进口袋。** Latch 是基于 Flutter + Rust（`flutter_rust_bridge` v2）的 Android 原生 VPS 运维与 CLI Agent 控制台，将实时监控、安全命令台和远程 AI 编程会话集中在一个移动工作台。

[![CI](https://github.com/lincux0/latch/actions/workflows/build_android.yml/badge.svg?branch=master)](https://github.com/lincux0/latch/actions/workflows/build_android.yml)
[![Release](https://img.shields.io/github/v/release/lincux0/latch?style=flat-square&label=release)](https://github.com/lincux0/latch/releases/latest)
[![License](https://img.shields.io/github/license/lincux0/latch?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/Android-7.0%2B%20%C2%B7%20arm64--v8a-3DDC84?style=flat-square&logo=android&logoColor=white)](#下载与安装)
[![Website](https://img.shields.io/badge/website-latchapp.top-0F766E?style=flat-square)](https://latchapp.top)

**官网**：[latchapp.top](https://latchapp.top) · **下载**：[最新正式版](https://github.com/lincux0/latch/releases/latest) · **文档**：[变更日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [安全策略](SECURITY.md)

## 界面截图

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/hosts.jpg" alt="主机列表：多台在线 VPS 与延迟" width="100%"></td>
    <td width="50%"><img src="docs/screenshots/monitor.jpg" alt="监控仪表盘：CPU、内存、磁盘、网络与关键服务" width="100%"></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/command-deck.jpg" alt="命令台：快捷动作与命令输出" width="100%"></td>
    <td width="50%"><img src="docs/screenshots/agent-console.jpg" alt="Agent 控制台：多 Agent 对话与工作过程" width="100%"></td>
  </tr>
</table>

<sub>实际应用截图，公网主机地址已替换为文档示例地址 `203.0.113.10:30120`；更多截图见 [`docs/screenshots/`](docs/screenshots/)。</sub>

## 核心特性

- **一体化 VPS 工作台**：单条 SSH 连接承载主动监控、命令执行与 tmux PTY；在同一个主机工作台内切换 **监控 / 命令台 / Agent** 三个页面，持续采样不中断。
- **实时性能监控**：2×2 指标卡展示 CPU/负载、内存/Swap、磁盘与网络吞吐，基于真实采样时间戳绘制趋势与断线；自动探测 systemd / Docker 及常见 VPS 服务，点击指标卡可下钻进程与监听端口。
- **安全命令台**：Rust 词法级风险分析识别只读、变更与高危命令；只读直发、变更轻确认、高危需滑动或生物识别放行。失败结果可一键转交 Agent 分析，命令历史按条数与内存预算清理。
- **多 Agent 移动控制台**：支持 **OpenCode、Claude Code、Codex、Antigravity**。对话式展示用户/助手 Markdown 消息与按时间顺序交错的工作过程（思考、工具调用），支持恢复附着、审批与“重试附着”。
- **安全设计**：凭证保存在系统安全存储（Android Keystore），读取前要求生物识别或设备锁屏凭据；首次连接采用 TOFU 展示 SHA-256 主机指纹，已知指纹变化直接阻断；Rust 侧 `SecretAuth` 使用 `zeroize` 并在断开/替换时擦除。
- **可靠的 Rust 内核**：`russh` + `ring` 纯 Rust SSH 栈；每台主机独立 `SessionActor` 异步处理长命令、监控与 PTY；并发命令、待执行队列（上限 16）、总超时（含排队时间）与 PTY 背压均有界。
- **精致移动端体验**：支持系统/浅色/深色主题、5 套配色方案与 0–100% 深浅调节，所有配色组合满足 WCAG AA 4.5:1；可开关的液态玻璃效果、悬浮输入区与导航栏；Android 后台连接保活服务在系统超时后优雅退出并在回前台时自动重试。

## 下载与安装

当前最新正式版为 **[v1.2.0](https://github.com/lincux0/latch/releases/tag/v1.2.0)**：

| 项目 | 说明 |
|---|---|
| 安装包 | [`app-release.apk`](https://github.com/lincux0/latch/releases/latest/download/app-release.apk) / [`app-release.apk.sha256`](https://github.com/lincux0/latch/releases/latest/download/app-release.apk.sha256) |
| 版本 / 构建号 | `1.2.0` / `1031` |
| 包名 | `com.latch.latch` |
| 系统 / 架构 | Android 7.0+（minSdk 24，targetSdk 36），**仅 `arm64-v8a`** |
| APK SHA-256 | `05b525fc5f3b09762a34d5a7da3f841ac942adfa18ac922c6a5b6bb8b044b983` |

> **仅支持 64 位 ARM（arm64-v8a）。** APK 不包含 `armeabi-v7a`、`x86` 或 `x86_64` 原生库，其他架构设备无法安装。暂未提供 iOS 安装包。

### 校验安装包

```bash
# 校验文件哈希
sha256sum -c app-release.apk.sha256

# 校验 v2 签名证书（需 Android SDK build-tools）
apksigner verify --print-certs app-release.apk
```

- **正式签名证书 SHA-256**（`com.latch.latch`）：`34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C`
- **内测签名证书 SHA-256**（`com.latch.latch.internal`，仅用于验证 Artifact，不发布正式 Release）：`5B:11:59:99:CF:24:83:63:BD:24:F3:70:FA:FD:99:21:EE:A4:91:86:AB:AE:11:0D:D5:FF:F8:DB:D8:5D:7B:33`
- **旧共享签名已退役**：`v1.1.5` 及更早版本无法直接覆盖升级，请先备份需保留的主机配置，卸载旧版后安装新版本。详见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)。

未发布/历史 Release 的旧签名资产均已撤下。验证构建可在 [Android ARM64 CI](https://github.com/lincux0/latch/actions/workflows/build_android.yml) 手动运行 `workflow_dispatch`，下载 `latch-android-arm64-release` Artifact（保留 14 天）。

## 快速开始

1. 准备可 SSH 登录的 Linux VPS 与密码/私钥；建议使用独立低权限账号。Agent 会话需要主机预装 `tmux` 及对应的 CLI Agent。
2. 安装 APK，打开首页点击“添加第一台主机”（已有主机时使用右下角“添加主机”），填写名称、地址、端口、用户名与凭证。
3. 点击连接按钮或右上角“连接全部 VPS”，按提示完成系统生物识别（未录入生物识别时回退锁屏密码/PIN）。
4. 首次连接会弹出主机 SHA-256 指纹确认抽屉：核对并信任后才完成认证；拒绝会立即断开且不保存指纹/凭证；已知主机指纹变化会直接阻断。
5. 进入主机工作台后，在底部导航切换 **监控 / 命令台 / Agent**。命令台默认回车发送、支持快捷动作与三级风控；Agent 页可浏览、恢复和审批远程会话。

### CLI Agent 支持

| Agent | 会话发现 | 恢复方式 | 主机依赖 |
|---|---|---|---|
| OpenCode | 只读查询 `opencode.db`（`session_v2`/`session`），不可用时回退 `opencode session list` | `opencode -s` | `python3` 或 `sqlite3`（可选） |
| Claude Code | 扫描 `~/.claude/projects/**/*.jsonl`（支持 `CLAUDE_CONFIG_DIR`） | `claude --resume` | `python3` |
| Codex | 扫描 `~/.codex/sessions/**/rollout-*.jsonl[.zst]`（支持 `CODEX_HOME`） | `codex resume` | `python3`，`.zst` 需 `zstd` |
| Antigravity | 读取 `~/.gemini/antigravity-cli/conversation_summaries.db` 与 transcript | `agy --conversation` | `python3`、`sqlite3` |

所有 Agent 均需先在主机上安装并登录对应 CLI；会话恢复会创建或复用 tmux 会话，并通过 PTY 回执确认输入已写入通道（不代表远端命令执行完成）。会话探测/解析输出超过 512KB 时会自动降载重试，错误会保留界面已有内容并提示。

## 系统架构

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

| 目录 | 职责 |
|---|---|
| `lib/core/` | Gateway 适配、前台恢复与后台保活、凭证安全存储、设置、设计 Token 与主题 |
| `lib/features/` | 主机管理、工作台、监控、命令台、Agent 控制台、设置与外观 |
| `rust/src/ssh/` | SessionRegistry、SessionActor、连接状态机、主机指纹校验、exec 通道 |
| `rust/src/security/` | 命令风险词法分析、确认门禁与 `SecretAuth` |
| `rust/src/agent/` | tmux 管理、PTY 任务、vt100 解析、审批识别、多 Agent 探测与对话解析 |
| `rust/src/monitor/` | POSIX 聚合脚本、`/proc` 解析与差值计算 |
| `rust/src/throttle/` | 16–33ms 字节背压合并器 |
| `tool/`、`.github/workflows/` | APK ABI 校验、模拟器烟雾测试与签名/发布流程 |

## 开发

### 环境要求

- Flutter **3.50.3** / Dart **3.14.3**
- Rust stable（建议 1.100.0）+ `cargo` / `rustup`
- `flutter_rust_bridge_codegen` **2.13.0**：`cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked`
- Android 构建另需：JDK 17、Android SDK（platform 36）、NDK `28.2.13676358`、`cargo-ndk`、Rust target `aarch64-linux-android`

### 常用命令

```bash
# 依赖还原与 Flutter 检查
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub

# Rust 纯逻辑核心测试与检查（无需 Android 工具链）
cargo test --manifest-path rust/Cargo.toml --locked
cargo check --manifest-path rust/Cargo.toml --locked

# 仅修改 rust/src/api/ 签名后重新生成 FFI 绑定
flutter_rust_bridge_codegen generate
```

`lib/bridge/` 与 `rust/src/frb_generated.rs` 为生成文件，请勿手工修改。完整贡献流程、分支与 PR 要求见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。

### 构建与发布

- 本地开发机优先运行测试与静态检查；Gradle/APK 构建推荐由 [Android ARM64 CI](https://github.com/lincux0/latch/actions/workflows/build_android.yml) 完成。
- CI 包含两个 Job：`test`（Rust 83 项测试、`cargo check`、Flutter 129 项测试、`analyze`）与 `build-android`（生产/内测签名渠道选择、Rust arm64 交叉编译、ABI 完整库校验、Android 16 / API 36 模拟器默认安装与 20 秒冷启动烟雾测试、Artifact 上传及正式渠道自动发布 GitHub Release）。
- 正式发布要求通过受保护的 GitHub Actions Secrets 注入生产签名材料；仓库不包含任何 keystore 或口令。正式渠道缺少签名配置时构建直接失败，PR 使用一次性临时签名。签名迁移见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)。
- 版本号统一来自 `pubspec.yaml`，`versionCode = 1000 + run_number`，发布前会校验包名、版本、ABI 与签名证书指纹。

## 安全与已知限制

- **信任模型**：首次连接采用 TOFU，用户必须在认证前确认主机 SHA-256 指纹；已知指纹变化或端点不匹配时阻断连接。卸载应用会清除安全存储中的主机配置、固定指纹与凭证，请提前备份。
- **命令与超时**：单次命令输出最多保留 512KB 并标记截断；工作区历史保留 20 条、累计 2MB；每台主机最多 4 个并发执行任务与 16 个待执行排队任务，队列满时返回繁忙错误；命令总超时从接收请求起计算并包含排队等待时间。
- **后台保活**：仅 Android；设置页“后台保持连接”开启时使用 `dataSync` 前台服务 + 常驻通知 + `PARTIAL_WAKE_LOCK`，全部断开或关闭开关后停止。Android 13+ 会请求通知权限；Android 15+ 受系统 6 小时/24 小时累计限制，超时会停止服务并释放唤醒锁，回前台提示并重试。iOS 未实现无限后台保活；持续监控会增加 SSH 频率与设备耗电（采样间隔 0.5–3.0 秒）。
- **设备与架构**：Android 7.0+、仅 `arm64-v8a`；CI 覆盖纯逻辑测试与 Android 16 模拟器烟雾测试，真实设备与真实 VPS 环境的验收需按实际部署条件执行。
- **凭证与配置一致性**：主机凭证使用版本化引用 `latch.credential.v2.<hostId>.<ref>`，保存/删除/指纹更新串行执行；旧 `latch.credential.v1` 首次加载自动迁移并保留迁移备份，删除凭证失败会进入清理重试队列。
- **Agent 边界**：会话探测与对话解析为只读扫描目标主机本地数据；需要主机具备相应 CLI、`python3`/`sqlite3` 等依赖。tmux 会话名使用来源与完整会话 ID 的稳定 SHA-256 摘要，复用前校验元数据。

## 文档

| 文档 | 内容 |
|---|---|
| [latchapp.top](https://latchapp.top) | 产品官网与交互演示 |
| [CHANGELOG.md](CHANGELOG.md) | 版本变更、历史构建与资产记录 |
| [docs/SIGNING_MIGRATION.md](docs/SIGNING_MIGRATION.md) | 旧签名迁移、卸载重装与新证书核验 |
| [CONTRIBUTING.md](CONTRIBUTING.md) | 开发环境、测试门禁与 PR 规范 |
| [SECURITY.md](SECURITY.md) | 支持版本、私密漏洞报告渠道与敏感信息要求 |
| [UI_SPEC.md](UI_SPEC.md) | 视觉设计规范与主题 Token |
| [CODE_REVIEW.md](CODE_REVIEW.md) / [CODE_REVIEW2.md](CODE_REVIEW2.md) | 历史代码审查快照与 v1.2.0 验收清单 |

## 许可证与版权

项目代码、文档及 `assets/branding` 下的产品图标/SVG 等原创资产采用 **Apache License 2.0** 开源，版权归 **赵泽玮（2026）** 所有；详见 [`LICENSE`](LICENSE) 与 [`NOTICE`](NOTICE)。

`rust_builder/cargokit` 等第三方组件遵循其自带许可证（MIT/Apache-2.0），详见 `rust_builder/cargokit/LICENSE`；Flutter/Dart/Rust 依赖遵循各自许可证。
