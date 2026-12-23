<p align="center">
  <img src="assets/branding/app_icon.png" alt="Latch app icon" width="120" height="120" />
</p>

<h1 align="center">Latch</h1>

<p align="center"><strong>简体中文</strong> · <a href="README.en.md">English</a></p>

<p align="center">
  <a href="https://github.com/lincux0/latch/actions/workflows/build_android.yml"><img src="https://github.com/lincux0/latch/actions/workflows/build_android.yml/badge.svg?branch=master" alt="CI" /></a>
  <a href="https://github.com/lincux0/latch/releases/latest"><img src="https://img.shields.io/github/v/release/lincux0/latch?style=flat-square&amp;label=release" alt="Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/lincux0/latch?style=flat-square" alt="License" /></a>
  <a href="#下载与校验"><img src="https://img.shields.io/badge/Android-7.0%2B%20%C2%B7%20arm64--v8a-3DDC84?style=flat-square&amp;logo=android&amp;logoColor=white" alt="Platform" /></a>
  <a href="https://latchapp.top"><img src="https://img.shields.io/badge/website-latchapp.top-0F766E?style=flat-square" alt="Website" /></a>
</p>

<p align="center"><strong>把服务器装进口袋。</strong> Latch 是基于 Flutter + Rust（<code>flutter_rust_bridge</code> v2）的 VPS 运维与 CLI Agent 控制台，提供 Android 原生应用与 <a href="https://apps.microsoft.com/detail/9N8H6G669D70">Windows 桌面版（Microsoft Store）</a>，将实时监控、安全命令台和远程 AI 编程会话集中在一个工作台。</p>

<p align="center"><strong>官网</strong>：<a href="https://latchapp.top">latchapp.top</a>（<a href="https://latchapp.top/en/">English</a>） · <strong>下载</strong>：<a href="https://github.com/lincux0/latch/releases/latest">最新正式版</a> · <strong>文档</strong>：<a href="docs/">docs/</a></p>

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

- **一体化 VPS 工作台**：单条 SSH 连接复用监控、命令执行与 tmux PTY，在同一个主机工作台内切换 **监控 / 命令台 / Agent**。
- **实时性能监控**：2×2 指标卡展示 CPU/负载、内存/Swap、磁盘与网络吞吐，基于真实采样时间戳绘制趋势与断线；自动探测常见 VPS 服务并支持下钻进程与监听端口。
- **安全命令台**：Rust 词法级风险分析区分只读、变更与高危命令；只读直发、变更轻确认、高危需滑动或生物识别放行；命令实时流式输出并清洗 ANSI/进度条控制序列，过程输出清晰可读；失败结果可一键转交 Agent 分析。
- **多 Agent 移动控制台**：支持 **OpenCode、Claude Code、Codex、Antigravity**，以对话式消息和工作过程时间线展示会话，支持恢复附着、审批与“重试附着”。
- **安全设计**：凭证保存在系统安全存储，读取前要求生物识别或设备锁屏凭据；首次连接使用 TOFU 确认 SHA-256 主机指纹，已知指纹变化直接阻断；Rust 侧 `SecretAuth` 使用 `zeroize` 并在断开/替换时擦除。
- **可靠且精致的移动体验**：纯 Rust SSH 内核（`russh` + `ring`）采用独立异步 Actor、有界命令队列与超时控制；支持系统/浅色/深色主题、5 套配色与 WCAG AA 对比度保障、液态玻璃效果、可选的主机公网 IP 属地国旗（默认关闭）、关于页检查更新及 Android 后台连接保活。

## 下载与校验

**Windows 桌面版**：通过 Microsoft Store 获取 [Latch VPS](https://apps.microsoft.com/detail/9N8H6G669D70)（免费，Windows 10 版本 1809 及以上 / Windows 11 x64，由 Microsoft Store 自动更新；不提供独立 exe 下载）。

Android 当前最新正式版为 **[v1.2.9](https://github.com/lincux0/latch/releases/tag/v1.2.9)**：

| 项目 | 内容 |
|---|---|
| 安装包 | [`app-release.apk`](https://github.com/lincux0/latch/releases/latest/download/app-release.apk) / [`app-release.apk.sha256`](https://github.com/lincux0/latch/releases/latest/download/app-release.apk.sha256) |
| 国内镜像 | [AtomGit Releases](https://atomgit.com/qq_47968354/latch/releases/tag/v1.2.9)（与官方主源文件一致，可核对 SHA-256） |
| 版本 / 构建号 | `1.2.9` / `1040` |
| 包名 / 架构 | `com.latch.latch` / 仅 `arm64-v8a`（Android 7.0+） |
| APK SHA-256 | `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee` |

> **仅支持 64 位 ARM（arm64-v8a）**，其他架构设备无法安装；暂未提供 iOS 安装包。

```bash
sha256sum -c app-release.apk.sha256
apksigner verify --print-certs app-release.apk   # 需 Android SDK build-tools
```

- **正式签名证书 SHA-256**（`com.latch.latch`）：`34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C`
- **旧共享签名已退役**：`v1.1.5` 及更早版本无法直接覆盖升级，请先备份需保留的主机配置，卸载旧版后安装新版本；详见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)。
- **验证构建**：可在 [Android ARM64 CI](https://github.com/lincux0/latch/actions/workflows/build_android.yml) 手动运行 `workflow_dispatch`，下载 `latch-android-arm64-release` 与 `android-smoke-evidence` Artifacts。

## 快速开始

1. 准备可 SSH 登录的 Linux VPS 与密码/私钥；建议使用独立低权限账号。Agent 会话需预装 `tmux` 与对应 CLI（详见 [Agent 支持矩阵](docs/ARCHITECTURE.md#cli-agent-支持)）。
2. 安装 APK，打开首页点击“添加第一台主机”（已有主机时进入右上角“设置”→“添加主机”），填写名称、地址、端口、用户名与凭证。
3. 点击连接按钮或右上角“连接全部 VPS”，按提示完成系统生物识别（未录入时回退锁屏密码/PIN）。
4. 首次连接核对并信任主机 SHA-256 指纹后进入工作台；在底部导航切换 **监控 / 命令台 / Agent**。

## 文档

| 文档 | 内容 |
|---|---|
| [latchapp.top](https://latchapp.top) | 产品官网与交互演示（[English](https://latchapp.top/en/)） |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 系统架构、模块职责、技术栈与 CLI Agent 支持矩阵 |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | 开发环境、本地命令、测试、CI 构建与发布流程 |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | 版本变更与历史构建记录 |
| [docs/SIGNING_MIGRATION.md](docs/SIGNING_MIGRATION.md) | 旧签名迁移、卸载重装与新证书核验 |
| [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) | 贡献流程、PR 规范与安全红线 |
| [docs/SECURITY.md](docs/SECURITY.md) | 漏洞报告渠道、安全模型与已知限制 |
| [PRIVACY.md](PRIVACY.md) | 隐私说明：凭证存储、直连通信、数据收集、AI 对话与卸载处理 |
| [docs/UI_SPEC.md](docs/UI_SPEC.md) | 视觉设计规范与主题 Token |
| [docs/PROGRESS.md](docs/PROGRESS.md) / [docs/reviews/](docs/reviews/) | 开发进度记录与历史代码审查快照 |

## 许可证与版权

项目代码、文档及 `assets/branding` 下的原创图标/SVG 等资产采用 **Apache License 2.0** 开源，版权归 **赵泽玮（2026）** 所有；详见 [`LICENSE`](LICENSE) 与 [`NOTICE`](NOTICE)。`rust_builder/cargokit` 等第三方组件遵循其自带许可证（MIT/Apache-2.0）。
