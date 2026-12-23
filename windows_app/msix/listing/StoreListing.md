# Latch VPS · Microsoft Store Listing

Partner Center Product ID: `9N8H6G669D70`

- `listingData-9N8H6G669D70-filled.csv`：按 Partner Center 导出模板填充的 CSV，`default` 列为英文，所有 `zh*` 列为简体中文。**图片路径字段已留空**（Partner Center 导入 CSV 无法从本地相对路径读取图片，会报“您提供的值无效”）；导入文字后请在 Store 一览页面手动上传本目录的 `StoreLogo300x300.png` 与 `DesktopScreenshot1.png`–`DesktopScreenshot5.png`。截图说明已保留在 CSV 文本列中。
- 如果 Partner Center 当前只配置了中文列表语言，可先在 **Store listing → Manage listing languages** 添加 English，再导入 CSV；也可以在 Partner Center 页面直接粘贴下面文案。

## English (default)

**Title**: `Latch VPS`

**Short title**: `Latch VPS`

**Sort title**: `Latch VPS`

**Voice title**: `Latch VPS`

**Short description**:

> Manage Linux VPS over SSH with live monitoring, a risk-aware command deck, Windows Hello credential protection, and remote CLI Agent sessions.

**Description**:

```text
Latch VPS is a local-first Windows console for VPS operations and remote CLI agents. Use a direct SSH connection from one desktop workspace to monitor your server, run commands with risk-aware safeguards, and resume remote AI coding sessions — with no developer account or cloud relay.

Features:
• Live monitoring: real-time CPU/load, memory/swap, root disk, and network trends, plus process, listening port, and key service details.
• Safer command deck: Rust-based lexical risk analysis distinguishes read-only, mutating, and high-risk commands. Read-only commands run directly, mutating commands require a light confirmation, and high-risk commands require slide-to-confirm or Windows Hello. Streaming output strips terminal control sequences, and failed results can be handed off to an Agent for analysis.
• Remote CLI Agent console: works with OpenCode, Claude Code, Codex, and Antigravity sessions, with conversation view, work-process timeline, approvals, session resume, and reattach retry.
• Host and credential protection: confirm the SHA-256 host fingerprint on first connection and block connections when a known fingerprint changes. Credentials are stored in Windows protected secure storage and require Windows Hello before retrieval; the Rust core zeroizes in-memory credentials on disconnect.
• Desktop experience: Chinese UI, multiple color palettes and dark/light themes, resizable window, and high-DPI scaling. App updates are delivered automatically by Microsoft Store.
• Local-first privacy: no developer account, no cloud backend, no analytics, ads, or crash-reporting SDK. Network access outside your SSH connection only happens when you explicitly enable the optional host-region lookup or open an external link.

Requirements:
A Linux VPS reachable over SSH with valid login credentials (password or private key). Agent sessions require tmux and the corresponding CLI on the remote host. Latch does not provide VPN, proxy, SSH server, or cloud hosting services.
```

**Release notes**:

```text
Windows widescreen update:
• New desktop widescreen layout with sidebar navigation, multi-column host cards, workspace side navigation, and four-column monitoring metrics.
• Fixed Windows typography with Segoe UI / Microsoft YaHei UI and Consolas monospace fonts.
• Removed the hover halo on toggle switches.
• Removed the in-app Check for updates button on Windows; Microsoft Store builds continue to update through the Store.
```

**Development studio**: `zavier`

**Copyright / trademark**: `© 2026 赵泽玮 (zavier)`

**Additional license terms**:

> This app is released under the Apache License 2.0. See https://github.com/lincux0/latch/blob/master/LICENSE

**Screenshot captions**:

1. Online VPS hosts with SSH handshake latency
2. Live monitoring dashboard and key services
3. Risk-aware command deck and command output
4. Remote CLI Agent conversations and work timeline
5. Real-time metric trends and server details

**Product features** (Store listing features, up to 20):

1. Live CPU, memory, disk, and network monitoring
2. Rust-based command risk analysis with tiered confirmations
3. Slide-to-confirm or Windows Hello for high-risk commands
4. Works with OpenCode, Claude Code, Codex, and Antigravity
5. Session resume, work timeline, and approval handling
6. Windows protected storage and SHA-256 host key checks
7. Light and dark themes, multiple palettes, high-DPI support
8. No account, no cloud backend, no telemetry SDK
9. Automatic updates delivered by Microsoft Store
10. Direct SSH connection; no server agent required

**Search terms**: `VPS`, `SSH client`, `server monitor`, `remote terminal`, `CLI agent`, `Linux operations`, `DevOps`

## 简体中文

**标题**: `Latch VPS`

**简短标题**: `Latch VPS`

**排序标题**: `Latch VPS`

**语音标题**: `Latch VPS`

**简短描述**:

> 通过 SSH 管理 Linux VPS：实时监控、安全命令台、Windows Hello 凭证保护与远程 CLI Agent 会话。

**完整说明**:

```text
Latch VPS 是一款本地优先的 Windows VPS 运维与远程 CLI Agent 控制台。通过一条直连 SSH 会话，在同一个桌面工作台中完成实时监控、安全命令执行与远程编程会话管理，无需开发者账号或云端中转。

主要功能：
• 实时性能监控：查看 CPU/负载、内存/Swap、根分区磁盘与网络吞吐的实时趋势，支持进程、监听端口与关键服务状态下钻。
• 安全命令台：Rust 词法级风险分析区分只读、变更与高危命令；只读命令直接执行，变更命令轻确认，高危命令需要滑动确认或 Windows Hello 验证。命令输出流式展示并清理控制序列，失败结果可转交 Agent 分析。
• 远程 CLI Agent 控制台：支持 OpenCode、Claude Code、Codex 与 Antigravity 会话，提供对话视图、工作过程时间线、审批操作、会话恢复与重试附着。
• 主机与凭证保护：首次连接确认 SHA-256 主机指纹，已知指纹变化时阻断连接；主机凭证保存在 Windows 受保护的系统安全存储中，读取前通过 Windows Hello 验证，Rust 内核在断开连接时擦除内存凭证。
• 桌面体验：支持中文界面、多套配色与深浅主题、可调整窗口尺寸及高 DPI 缩放；应用更新由 Microsoft Store 自动提供。
• 本地优先与隐私：无开发者账号、无云端后端、无统计/广告/崩溃上报 SDK；仅在你主动开启“显示主机地区”时查询公网 IP 的国家/地区，或在你明确操作时访问外部链接。

使用要求：
需要一台可通过 SSH 访问的 Linux VPS，以及有效的登录凭证（密码或私钥）。Agent 会话需要远程主机安装 tmux 与对应的 CLI。Latch 不提供 VPN、代理、SSH 服务器或云端主机服务。
```

**更新说明**:

```text
Windows 宽屏版本更新：
• 全新桌面宽屏布局：左侧导航栏、多列主机卡片、工作区侧边导航与四列监控指标。
• 修复 Windows 字体显示，使用 Segoe UI / Microsoft YaHei UI 与 Consolas 等宽字体。
• 移除开关按钮悬停时的半透明虚影。
• 移除 Windows 应用内“检查更新”按钮，Microsoft Store 版继续由 Store 自动更新。
```

**开发工作室**: `zavier`

**版权/商标信息**: `© 2026 赵泽玮 (zavier)`

**附加许可条款**:

> 本应用以 Apache License 2.0 许可发布，详见 https://github.com/lincux0/latch/blob/master/LICENSE

**截图说明**:

1. 多台 VPS 在线状态与 SSH 握手延迟
2. 实时监控仪表盘与关键服务
3. 安全命令台与命令输出
4. 远程 CLI Agent 会话与工作过程
5. 实时指标趋势与服务器详情

**产品功能**:

1. 实时监控 CPU、内存、磁盘与网络
2. Rust 词法级命令风险分析与分级确认
3. 高危命令滑动确认或 Windows Hello 放行
4. 支持 OpenCode、Claude Code、Codex、Antigravity
5. 会话恢复、工作过程时间线与审批
6. Windows 受保护存储与 SHA-256 主机指纹校验
7. 浅色/深色主题、多套配色与高 DPI 缩放
8. 无账号、无云端后端、无遥测 SDK
9. 由 Microsoft Store 自动提供应用更新
10. 直连 SSH，无需在 VPS 安装服务端

**搜索词**: `VPS`, `SSH 客户端`, `服务器监控`, `远程终端`, `CLI Agent`, `Linux 运维`, `DevOps`

## 图片素材

| 文件 | 尺寸 | 用途 |
|---|---|---|
| `StoreLogo300x300.png` | 300×300 | Store 列表 Logo |
| `DesktopScreenshot1.png` | 1920×1080 | 主机列表 |
| `DesktopScreenshot2.png` | 1920×1080 | 实时监控 |
| `DesktopScreenshot3.png` | 1920×1080 | 命令台 |
| `DesktopScreenshot4.png` | 1920×1080 | Agent 控制台 |
| `DesktopScreenshot5.png` | 1920×1080 | 监控指标详情 |

截图由 `docs/screenshots/` 中的脱敏实际应用截图裁去 Android 状态栏后合成，公网主机地址已替换为文档示例地址 `203.0.113.10:30120` 与示例主机名。
