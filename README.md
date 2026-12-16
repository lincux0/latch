# Latch

移动端 VPS 运维与 CLI Agent 控制台：基于 **Flutter + Rust（`flutter_rust_bridge` v2）** 的原生移动应用，聚焦「轻量性能监控 + 安全命令台 + CLI Agent 移动控制台」三大场景。

[Apache-2.0 许可](LICENSE) · Android 7.0+（API 24–36）· 仅 `arm64-v8a` · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [签名迁移](docs/SIGNING_MIGRATION.md) · [变更日志](CHANGELOG.md)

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

<sub>以上为实际应用截图，截图中公网主机地址已替换为文档示例地址 `203.0.113.10:30120`。更多截图见 [`docs/screenshots/`](docs/screenshots/)。</sub>

## 快速开始

### 支持范围与下载

- **平台与架构**：Android 7.0+（minSdk 24、targetSdk 36），仅支持 `arm64-v8a`；APK 不包含 `armeabi-v7a` / `x86` / `x86_64` 原生库，其他架构设备无法安装。
- **发布状态**：最新正式版 [`v1.2.0`](https://github.com/lincux0/latch/releases/tag/v1.2.0)（`com.latch.latch`，versionCode `1031`）已发布，资产为 `app-release.apk`（SHA-256 `05b525fc5f3b09762a34d5a7da3f841ac942adfa18ac922c6a5b6bb8b044b983`）与 `app-release.apk.sha256`。`v1.1.5` 及更早版本使用的共享签名已退役，所有历史 GitHub Release 资产已撤下；升级与迁移见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)。
- **最新下载**：
  - **正式发布版**：从 [GitHub Releases](https://github.com/lincux0/latch/releases/tag/v1.2.0) 下载 `app-release.apk` 与 `app-release.apk.sha256`（当前最新 `v1.2.0`，versionCode `1031`，仅 `arm64-v8a`）。
  - **验证构建（Artifact）**：在 [Android ARM64 CI](https://github.com/lincux0/latch/actions/workflows/build_android.yml) 手动运行 `workflow_dispatch`，在 `build-android` 下载 `latch-android-arm64-release`（内测包名 `com.latch.latch.internal`，保留 14 天，不发布正式 Release）。

### 校验安装包

```bash
# 1. 校验哈希（与 Release 的 app-release.apk.sha256 一致）
sha256sum -c app-release.apk.sha256

# 2. 校验 v2 签名证书（Android SDK build-tools）
apksigner verify --print-certs app-release.apk
```

- **正式签名证书 SHA-256**：`34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C`（包名 `com.latch.latch`）
- **内测签名证书 SHA-256**：`5B:11:59:99:CF:24:83:63:BD:24:F3:70:FA:FD:99:21:EE:A4:91:86:AB:AE:11:0D:D5:FF:F8:DB:D8:5D:7B:33`（包名 `com.latch.latch.internal`，不发布正式 Release）
- **旧共享签名已退役**：`v1.1.5` 及更早版本使用旧证书（`27:11:CC:…`），无法直接覆盖升级；请先记录需保留的主机配置（卸载会清除安全存储中的主机、指纹与凭证），再卸载旧版并安装新版本，详见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)。

### 首次连接

1. 准备可 SSH 登录的 Linux VPS 与密码或私钥；建议使用独立低权限账号，并预先安装 `tmux` 与所需 CLI Agent。
2. 打开首页，点击“添加第一台主机”或右下角“添加主机”，填写名称、地址、端口、用户名与凭证。
3. 点击连接按钮或右上角“连接全部 VPS”，按提示完成系统生物识别（未录入生物识别时回退到锁屏密码/PIN）。
4. 首次连接会弹出主机 SHA-256 指纹确认抽屉：核对服务器指纹并信任后才完成认证；拒绝会立即断开且不保存指纹与凭证；已知指纹变化会直接阻断。
5. 进入主机工作台后，通过底部导航在 **监控 / 命令台 / Agent** 间切换。命令台支持快捷键动作与三级风控；Agent 页支持 OpenCode、Claude Code、Codex、Antigravity 会话发现、对话浏览、恢复附着与审批。

## 核心能力

- **单 SSH 连接多路复用**：每个主机由独立 `SessionActor` 持有 `russh` 连接，通过 `mpsc` 驱动，统一承载监控 `exec`、命令块 `exec` 与 tmux PTY 通道。
- **纯 Rust SSH 栈**：`russh 0.66.1` + `ring` 后端，不依赖 OpenSSL / libssh2。
- **安全凭证**：凭证仅保存在 iOS Keychain / Android Keystore（`flutter_secure_storage`），连接读取前要求生物识别（`local_auth`）；`SecretAuth` 使用 `zeroize` 并在断开/替换时擦除。
- **主机指纹 TOFU**：首次连接展示 SHA-256 指纹确认抽屉；已知指纹不一致时直接阻断连接。
- **真实握手延迟**：Rust 记录每次 SSH 建立连接（TCP + SSH 握手 + 认证）耗时并回传，首页卡片展示最近一次握手延迟，重连期间不再包含退避等待时间。
- **命令风控**：Rust 词法级预检，识别 `sudo`、管道/串联、子 Shell、命令替换与常见高危模式；只读直发、变更轻确认、高危红色毛玻璃抽屉需滑动确认或生物识别放行。
- **Agent 辅助视图**：`vt100` 无头终端解析提取摘要/Diff 与审批提示（自动过滤 tmux 状态栏），仅保留对话式辅助视图，已移除“原始终端 / 辅助视图”切换按钮、终端画布与快捷键栏；原始 PTY 字节仍由后端节流处理但不渲染。
- **OpenCode 会话接入**：除 tmux 会话外，优先只读查询目标主机 `opencode.db`（兼容 `session_v2`/`session` 表），汇总所有项目的顶层会话，并在 Agent 页以可搜索列表展示、点击后在 tmux 中恢复附着；缺少 python3/sqlite3 时回退到 `opencode session list`。
- **关键服务探测**：检测 systemd、Docker 以及 xray、sing-box（systemd unit、运行进程或二进制安装均可识别）、nginx、caddy、SSH、fail2ban、MariaDB/MySQL、Redis、Hysteria、mihomo 等常用服务；未检测到的服务不显示；服务胶囊自动换行（最多 2 行），超出部分隐藏。
- **持续监控与动态时间轴**：主机控制台打开期间，无论停留在监控、命令台还是 Agent 页，监控采样持续运行；四个指标 Sparkline 使用真实时间戳绘制并按相邻采样间隔中位数自适应断线阈值（避免网络/SSH 抖动误切段），隐藏 X 轴坐标文字，卡片高度收紧为 144 且 GridView 清零内边距，“关键服务”与上方卡片间距压缩至 4；运行时间与最后采样动态占位、紧凑同一行展示。
- **可调采样与偏好设置**：设置页支持 0.5–3.0 秒监控采样间隔、“回车键发送命令”与“变更命令无需确认”合并同卡分组、“快捷动作”、“开启应用自动连接”以及 Agent“显示工作过程 / 默认折叠工作过程”开关（持久化到安全存储），并提供独立“外观”子页面（外观主题切换、5 种配色方案、配色深浅滑杆与液态玻璃效果开关）和“关于”子页面（应用图标、版本号、开发者 zavier）；“开启应用自动连接”默认关闭，开启后应用启动时自动验证并连接全部主机（首次连接仍逐个 TOFU 确认）；命令台使用普通键盘联想，仅最新命令结果默认展开、旧结果自动收起且可手动展开，搜索框默认隐藏并可右上角展开，输出限高滚动，无输出时不显示输出框。
- **品牌图标**：首页顶部与关于页使用去除背景、加大边距的透明应用内图标（`app_icon_mark.svg` → `app_icon.png`，展示尺寸 34 / 76），替代“Latch”标题与说明文字；Android/iOS 启动器图标使用带冷白圆角底板的完整品牌图标，核心图形由 72% 缩放生成（宽度约占画布 36.5%，自适应前景约占可见区域 55%），四周保留更宽边距；版本号由 CI `--dart-define=APP_VERSION` 注入。
- **统一视觉体系**：洁净室提炼 FlClash 的分层填充、弱边框、大圆角与紧凑字阶（规范见 `UI_SPEC.md`）；底部导航栏高度 72，并在底部导航、命令台/Agent 输入区与首页 VPS 卡片应用可开关、更通透的液态玻璃实时模糊（`BackdropFilter` + 半透明渐变 + 高光描边，`LiquidGlass`；亮色 0.66/0.44、暗色 0.58/0.36 透明度）；支持青黛、湖水蓝、紫罗兰、琥珀、玫瑰 5 种配色方案及 0–100% 配色深浅调节并持久化；强调文字与按钮前景按实际表面/背景计算对比度，5 套配色、明暗模式与 11 档深浅均满足 WCAG AA 4.5:1；命令台与 Agent 共用同一款圆角液态玻璃输入条与内嵌圆形发送按钮（`ConsoleInputBar`），Agent 键盘展开时输入区外边距与排版保持不变；主机工作台通过 `extendBody` + `Stack` 让底部输入框与导航栏直接悬浮在滚动内容之上，不再保留独立外侧背景条。
- **单次生物识别连接全部**：首页右上角“连接全部 VPS”按钮一次验证即可并发连接所有未连接主机，首次连接仍逐个进行 TOFU 指纹确认。
- **有界命令队列**：每台主机最多 4 个并发命令执行，待执行队列上限 16 个；队列已满时立即返回繁忙错误，命令总超时从收到请求起计算并包含排队等待时间。
- **多 Agent 对话式页面**：支持 **OpenCode、Claude Code、Codex、Antigravity** 四种 CLI Agent；顶部下拉切换 Agent、显示当前会话标题（点击标题打开该 Agent 会话列表），进入页面默认恢复上次查看的会话与 Agent。会话内容整理为用户/助手 Markdown 对话（标题、列表、引用、圆角高亮行内代码、代码块）；工作过程按真实时间顺序交错展示思考与工具调用（兼容旧数据回退），随会话输出自动刷新。
- **后台连接保活**：Android 在存在连接中/已连接/恢复中主机且设置页“后台保持连接”开启时启动 `dataSync` 前台服务（低优先级常驻通知 + `PARTIAL_WAKE_LOCK`），全部断开或关闭开关后自动停止；Android 13+ 启动时请求通知权限；Android 15+ 实现 `onTimeout(startId, fgsType)` 在系统时限到达时及时停止并释放唤醒锁，回前台提示超时状态并自动重试保活；切换后台期间保持 SSH 连接与监控采样不断开，回前台探测健康连接时不再闪烁切换为恢复中。
- **允许截屏**：Android `MainActivity` 显式清除 `FLAG_SECURE`，整个 App 内不限制截屏与录屏。

## 技术栈

| 层 | 版本 / 选型 |
|---|---|
| Flutter / Dart | 3.50.3 / 3.14.3 |
| 状态与界面 | `flutter_riverpod 3.5.0`、`material_ui 1.1.0`、`fl_chart 1.3.2` |
| 安全与系统 | `flutter_secure_storage 11.2.0`、`local_auth 3.0.3` |
| FFI | `flutter_rust_bridge 2.13.0`（codegen 同版本） |
| Rust 核心 | Rust stable（本机 1.100.0）、`tokio 1.54.2`、`russh 0.66.1`、`vt100 0.18.1`、`zeroize 1.9.2`、`dashmap 6.2.1` |
| Android 构建 | AGP 9.3.1、Gradle 9.5.0、Kotlin 2.4.20、JDK 17、compile/target SDK 36、minSdk 24、NDK r28c（`28.2.13676358`） |
| 主题 | 默认跟随系统明暗；提供 OLED 深色（`#0B0F14`）与高对比亮色两套主题，采用 FlClash 风格四级填充层级（见 `UI_SPEC.md`） |

## 项目架构

```text
lib/
├── main.dart                    # 初始化 RustLib + ProviderScope
├── app.dart                     # MaterialApp / 系统主题 / 生命周期重连 Scope
├── bridge/                      # frb 自动生成 Dart 绑定（禁止手改）
├── core/
│   ├── gateway/                 # HostConsoleGateway：监控/命令/服务/Agent 适配层
│   ├── lifecycle/               # 前台恢复探测重连 + Android 后台保活 Scope
│   ├── security/                # SecureKeyValueStore / Biometric / CredentialVault
│   ├── settings/                # AppSettings（采样间隔、回车发送）与持久化
│   └── theme/                   # Design Tokens、暗/亮主题、主题 Provider
├── features/
│   ├── hosts/                   # 主机 CRUD、凭证存储、TOFU 指纹抽屉、主机卡片
│   ├── workspace/               # 主机工作台（监控 / 命令台 / Agent 三页导航）
│   ├── monitor/                 # 2x2 Bento 监控卡片、服务胶囊、下钻抽屉
│   ├── command_deck/            # 命令块、Action Deck、三级风控、转交 Agent
│   ├── settings/                # 设置页与独立外观子页（主题/配色/深浅/液态玻璃）
│   └── agent_console/           # tmux + 多 Agent 会话、对话流、审批条、悬浮输入坞
└── widgets/                     # SurfaceCard / LiquidGlass / ConsoleInputBar / BottomSheet 等

rust/
├── Cargo.toml / Cargo.lock      # 纯 Rust SSH/解析/风控/节流核心
└── src/
    ├── api/                     # 暴露给 Dart 的 FFI 接口与类型（session.rs / types.rs）
    ├── ssh/                     # SessionRegistry / SessionActor / FSM / 指纹 / exec
    ├── monitor/                 # POSIX 聚合脚本、/proc 解析、差值状态机
    ├── security/                # 词法风控引擎、SecretAuth、执行门禁
    ├── agent/                   # tmux 管理、PTY 任务、vt100 解析、审批识别、粘贴转义
    ├── throttle/                # 16–33ms 字节背压合并器
    └── frb_generated.rs         # frb 自动生成 Rust 绑定（禁止手改）

rust_builder/                    # Cargokit 构建粘合层（frb 生成）
.github/workflows/build_android.yml
```

### 数据流

```text
Flutter UI / Riverpod
        │  strong-typed FFI (flutter_rust_bridge v2 Async + StreamSink)
        ▼
HostConsoleGateway / HostSessionGateway
        │
        ▼
Global SessionRegistry (DashMap<HostId, SessionHandle>)
        │  mpsc commands (无跨 .await std::sync::Mutex)
        ▼
Per-host SessionActor (tokio::spawn)
  ├── Monitor: 单次 exec 聚合脚本 → /proc 解析 → Stream<SystemMetrics>
  ├── Command: security 预检 → 复用 exec 通道 → 512KB 截断
  └── Agent: tmux PTY → throttle 原始字节轨 + vt100 语义轨（摘要/Diff/审批）
        │
        ▼
Single SSHv2 connection (russh 0.66.1 + ring)
```

## 本地开发指南

### 前置工具

- Flutter **3.50.3**（Dart 3.14.3）
- Rust stable（建议 1.100.0）+ `cargo` / `rustup`
- `flutter_rust_bridge_codegen` **2.13.0**：`cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked`
- Android 构建另需：JDK 17、Android SDK（platform 36 / build-tools）、NDK `28.2.13676358`、`cargo-ndk`、Rust target `aarch64-linux-android`

> 本地开发机如为低配虚拟机，请优先依赖测试与 `analyze`，将 Gradle/APK 构建交给 GitHub Actions（见下文）。

### 常用命令

```bash
# Flutter 依赖与静态检查
flutter pub get --enforce-lockfile
flutter analyze
flutter test

# Rust 纯逻辑核心测试与检查（无需 Android 工具链）
cargo test --manifest-path rust/Cargo.toml
cargo check --manifest-path rust/Cargo.toml

# 重新生成 FFI 绑定（仅修改 rust/src/api/ 签名后执行；禁止手改生成文件）
flutter_rust_bridge_codegen generate
```

`lib/bridge/` 与 `rust/src/frb_generated.rs` 均由 `flutter_rust_bridge_codegen` 生成，不要手工编辑。

### 真机 / 模拟器运行（需 Android 环境）

```bash
# 需要本机已配置 Android SDK、NDK 28.2.13676358、JDK 17
flutter run
# 内测渠道（独立包名 com.latch.latch.internal，签名密钥从受保护环境注入）
LATCH_INTERNAL_BUILD=true \
LATCH_INTERNAL_KEYSTORE=/secure/latch-internal.p12 \
LATCH_INTERNAL_STORE_PASSWORD=... \
LATCH_INTERNAL_KEY_ALIAS=... \
LATCH_INTERNAL_KEY_PASSWORD=... \
[LATCH_INTERNAL_STORE_TYPE=PKCS12] \
flutter build apk --release --target-platform android-arm64

# 正式渠道（必须注入受保护的生产签名环境，缺失会直接失败）
LATCH_RELEASE_KEYSTORE=/secure/latch-release.jks \
LATCH_RELEASE_STORE_PASSWORD=... \
LATCH_RELEASE_KEY_ALIAS=... \
LATCH_RELEASE_KEY_PASSWORD=... \
[LATCH_RELEASE_STORE_TYPE=PKCS12|JKS] \
flutter build apk --release --target-platform android-arm64
```

正式 release 签名缺失时 Gradle 会拒绝构建，不再回退 debug 签名。

Cargokit 会在 Gradle 构建阶段自动调用 Cargo 编译 `rust/` 并打包 `liblatch_core.so`。

## 测试覆盖

| 套件 | 数量 | 覆盖重点 |
|---|---:|---|
| Rust `cargo test` | 83 | monitor `/proc` 解析与差值/回绕/Swap=0、采样错误透传；security 多行命令/参数识别/复合绕过/高危规则/确认门禁；凭证与失败清理；host key TOFU 探测与端点校验；host repository 损坏隔离；throttle/PTY 管线批处理、背压与关闭 flush；ssh FSM/退避/去重/指纹/超时、Actor 非阻塞断开、命令待执行队列上限与排队计入超时；registry 移除身份与监控退订；agent Bracketed Paste/ANSI/spinner/审批提示/tmux 注入与稳定 SHA-256 会话名/元数据冲突拒绝/四类 Agent 探测与对话解析错误/截断标记/工作时间顺序保留/分钟级监控间隔 |
| Flutter `flutter test` | 129 | 设计 Token/主题跟随系统与设置页切换、5 套配色×明暗×11 档深浅的 WCAG AA 对比度矩阵；凭证访问与生物识别（仅存在性检查/失败清理）；主机 CRUD/损坏存储拒绝覆盖/删除主机回收原生会话；真实握手延迟；连接代次取消/TOFU 确认/解析失败与端点校验/批量单次生物识别连接全部主机与拒绝；生命周期恢复不覆盖手动断开且健康连接探测期间保持在线；Android 后台保活前台服务随活跃连接启停、超时优雅停止/回前台重启/失败重试与 Manifest 声明；设置持久化与设置页（含后台保持连接开关）（回车发送与变更免确认同卡分组、工作过程分组、外观子页/5 种配色/深浅调节与持久化、主题切换、液态玻璃开关与关于页/版本号与 pubspec 一致）；首页透明图标与尺寸/液态玻璃 VPS 卡片与开关/对称卡片边距/空列表仅保留最终添加入口/恢复横幅不遮挡首卡/启动自动连接；监控运行时间与最后采样同一行同字体且动态宽度/旧样本保留并显示最后采样/采样错误显示/时间轴按真实时间戳自适应分段且隐藏坐标文字/卡片高度 144 与关键服务紧凑间距；命令块悬浮于滚动列表之上只展开最新结果、搜索默认隐藏并可右上角展开、限高滚动/空输出隐藏/普通键盘/回车发送/快捷动作无图标且开关可用/输入条液态玻璃与圆形发送按钮/执行中修改草稿保留/历史条数与 2MB 预算淘汰提示；Agent 已移除原始终端与快捷键栏/附着确认/切换显式解除/断线恢复/发送失败与审批失败保留状态/发送与审批防重复提交/旧会话回执隔离/附着失败重试入口/跨批 UTF-8/探测与对话刷新失败保留内容/紧凑键盘审批可点/键盘展开保持输入区排版与玻璃占比/输入条悬浮于对话之上/工作过程按思考与工具真实先后顺序展示/输入条液态玻璃与圆形发送按钮；主机配置/凭证并发串行、列表写失败回滚、删除凭证失败清理重试与旧凭证自动迁移；设置页自动连接与液态玻璃开关持久化；底部导航 72 高、悬浮覆盖内容与液态玻璃开关；表单修正后错误即时清除/横屏键盘抽屉聚焦字段可见；跨模块转交闭环 |

## GitHub Actions 云端打包

工作流：`.github/workflows/build_android.yml`

触发条件：

- `push` 到 `master` / `main`
- 指向 `master` / `main` 的 Pull Request
- 手动 `workflow_dispatch`

任务流程：

1. **`test`（Rust + Flutter tests）**
   - 安装 Rust stable，运行 `cargo test --locked` 与 `cargo check --locked`
   - 安装 Flutter 3.50.3，执行 `flutter pub get --enforce-lockfile`、`flutter analyze`、`flutter test`
2. **`build-android`（needs: test）**
   - 安装 JDK 17、Android SDK，并通过 `sdkmanager` 安装 NDK r28c（`28.2.13676358`）
   - 安装 Rust `aarch64-linux-android` target 与 `cargo-ndk`
   - 从 `pubspec.yaml` 解析 `versionName`；`flutter build apk` 仅通过 `--build-number` 覆盖构建号，并注入同源 `APP_VERSION` 给关于页
   - `cargo ndk --target arm64-v8a --platform 24 build --release --locked` 交叉编译 Rust 核心
   - 根据受保护签名配置选择渠道：非 PR 的 `master`/`main` 必须配置生产签名 Secrets 才能构建正式包（`com.latch.latch`），缺失直接失败；PR 与内测构建使用受保护的内测签名 Secrets（PR 无 Secrets 时使用临时一次性签名），均不会发布正式资产
   - 打包阶段限定/过滤为 `arm64-v8a`；运行 `tool/verify_apk_native_libs.sh` 枚举并校验 APK 中只存在 `lib/arm64-v8a/`，且 `libflutter.so`、`libapp.so`、`liblatch_core.so`、`libdartjni.so` 均存在且非空；再用 `aapt dump badging` 校验包名、versionName、versionCode 与 `native-code: 'arm64-v8a'`，并用 `apksigner` 校验签名证书指纹
   - `test` job 会先用完整 ABI、混合残缺 ABI、缺失库三个合成样本验证 ABI 门禁脚本会正确放行/拒绝
   - 在 Android 16 / API 36 x86_64 模拟器上按系统默认 ABI 安装 APK、冷启动并观察 20 秒，核对首页文本可见、进程存活、Activity 处于前台且日志无致命异常/缺库/Rust panic/Flutter 布局溢出（`tool/smoke_test_android_apk.sh`）；日志与截图作为 `android-smoke-evidence` Artifact 上传
   - 上传 Artifact：`latch-android-arm64-release`（`build/app/outputs/flutter-apk/app-release.apk`，保留 14 天）
   - 生成 `app-release.apk.sha256`；只有生产签名渠道构建成功后才自动发布 GitHub Release，未配置生产密钥时跳过发布并给出警告；发布前若同标签已指向不同提交则拒绝覆盖

### 自动发布 GitHub Release

每次完整 CI 成功（非 Pull Request，且分支为 `master`/`main`）后，工作流自动执行：

- 版本规则：`versionName` 取 `pubspec.yaml` 的 `version:`（当前 `1.2.0`），`versionCode = 1000 + <github.run_number>`（每次 CI 严格递增，保障覆盖安装）；`AppInfo` 默认版本与 `pubspec.yaml` 由单元测试校验一致，CI 仅覆盖 `--build-number` 并通过 `--dart-define=APP_VERSION` 注入同源版本
- Tag：`v${VERSION_NAME}`（当前 `v1.2.0`）；若同名标签已指向不同 commit，发布步骤直接失败，避免同版本覆盖错配；同一 commit 重跑才允许刷新资产
- Release 标题：`Latch Android arm64 · v${VERSION_NAME}`
- 资产：`app-release.apk`、`app-release.apk.sha256`
- 说明：包含触发 commit SHA、版本号、versionCode 与对应 Actions Run 链接
- 签名：仓库不保存任何签名密钥。正式渠道要求通过 GitHub Actions Secrets 注入 `LATCH_RELEASE_KEYSTORE_BASE64`、`LATCH_RELEASE_STORE_PASSWORD`、`LATCH_RELEASE_KEY_ALIAS`、`LATCH_RELEASE_KEY_PASSWORD`（可选 `LATCH_RELEASE_STORE_TYPE`），使用正式包名 `com.latch.latch`；内测渠道使用独立密钥 Secrets `LATCH_INTERNAL_KEYSTORE_BASE64`、`LATCH_INTERNAL_STORE_PASSWORD`、`LATCH_INTERNAL_KEY_ALIAS`、`LATCH_INTERNAL_KEY_PASSWORD`（可选 `LATCH_INTERNAL_STORE_TYPE`）与包名 `com.latch.latch.internal`。缺少正式签名材料时正式发布构建直接失败，不再回退共享/调试签名。旧版签名迁移见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)

Pull Request 构建只运行测试与打包，不发布 Release。

### 构建产物与历史记录

- **正式发布**：验收通过后由 `master`/`main` 的正式签名流程发布 GitHub Release，资产为 `app-release.apk` 与 `app-release.apk.sha256`；缺少生产签名 Secrets 时直接失败，不发布资产。
- **验证构建**：Actions 运行记录中的 `latch-android-arm64-release` Artifact 供内测/复验使用；模拟器烟雾证据在 `android-smoke-evidence` Artifact。
- **历史版本**：各历史版本的构建号、commit 与 APK SHA-256 已移至 [`CHANGELOG.md`](CHANGELOG.md)；历史 Release 资产因旧签名退役已撤下，请按 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md) 迁移。

## 贡献、安全与历史记录

- 开发环境、提交前检查、PR 规范见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。
- 漏洞报告渠道、支持版本与敏感信息说明见 [`SECURITY.md`](SECURITY.md)。
- 版本变更、历史构建哈希与迁移记录见 [`CHANGELOG.md`](CHANGELOG.md) 与 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)。
- 代码审查历史快照见 [`CODE_REVIEW.md`](CODE_REVIEW.md)（历史基线）与 [`CODE_REVIEW2.md`](CODE_REVIEW2.md)；其中第一轮报告的本机日志/截图路径仅存在于审查者本机，未随仓库公开，当前可访问的脱敏界面截图见 [`docs/screenshots/`](docs/screenshots/)。

## 许可证与版权

- 项目代码、文档及 `assets/branding` 下的产品图标/SVG 等原创资产采用 **Apache License 2.0** 开源，版权归 **赵泽玮（2026）** 所有；详见根目录 [`LICENSE`](LICENSE) 与 [`NOTICE`](NOTICE)。
- `rust_builder/cargokit` 为第三方组件，遵循其自带 `rust_builder/cargokit/LICENSE` 中的 MIT/Apache-2.0 声明；Flutter/Dart/Rust 依赖遵循各自许可证。

## 安全边界与已知限制

- 凭证不落盘明文：仅通过系统安全存储保存；Rust 侧 `SecretAuth` 实现 `ZeroizeOnDrop`，不打印凭证日志。
- Android 身份验证使用 `FlutterFragmentActivity` + `Theme.AppCompat.DayNight.NoActionBar` 并声明 `USE_BIOMETRIC`；优先指纹/面容，设备未录入生物识别时回退到系统锁屏密码/PIN/图案。
- 首次连接采用 TOFU（握手后展示指纹，拒绝会立即断开且不持久化指纹）；已知主机指纹变更直接阻断。
- 高危命令未显式确认（`confirmed=true`）时 Backend 直接拒绝执行。
- 单次命令输出最多保留 512KB，超出截断并标记 `truncated`；工作区命令历史最多保留 20 条、累计 2MB，超出后淘汰最旧条目并显示清理提示；每台主机最多 4 个并发执行任务与 16 个待执行排队任务，队列满时返回繁忙错误，命令总超时包含排队时间。
- 当前未做真实 VPS 端到端集成测试；移动端断线重连后需要上层重新附着 tmux 会话。
- OpenCode 会话发现优先通过目标主机的 `python3` 或 `sqlite3` 只读查询 `opencode.db`（`~/.local/share/opencode/opencode.db` 等路径），汇总所有项目的顶层会话（上限 200 条，不含子会话）；两者都不可用时回退 `opencode session list`，此时仅能列出 `$HOME` 当前项目的会话。若会话目录已不存在则回退到 `$HOME`。Claude Code / Codex 等其他 CLI Agent 若未运行在 tmux 会话中，暂不会出现在会话列表。
- 关键服务探测通过一次 SSH `exec` 查询 systemd unit 与 Docker 状态；sing-box 额外支持运行进程名与常见二进制路径检测（systemd 未托管时显示 `active` 或 `installed`）；未安装或未加载的服务不会显示。监控页服务胶囊最多显示 2 行，超出上限的服务会被隐藏。
- 握手延迟在 Rust `attempt_connect` 中按 `establish_connection`（TCP + SSH 握手 + 认证）实际耗时统计，通过 `host_handshake_latency_ms` FFI 返回；仅展示最近一次成功握手的耗时，不包含断线退避时间。
- 多 Agent 会话探测与对话解析依赖目标主机 `python3` 只读扫描本地数据：OpenCode 读取 `opencode.db`（`session_message`/`session_part`）；Claude Code 读取 `~/.claude/projects/**/*.jsonl`（支持 `CLAUDE_CONFIG_DIR`）；Codex 读取 `~/.codex/sessions/**/rollout-*.jsonl[.zst]`（`CODEX_HOME`，`.zst` 需系统有 `zstd`）；Antigravity 读取 `~/.gemini/antigravity-cli/conversation_summaries.db` 与 `brain/<id>/.system_generated/logs/transcript_full.jsonl`。各 Agent 会话通过各自 CLI 恢复命令在 tmux 中打开（`opencode -s`、`claude --resume`、`codex resume`、`agy --conversation`）。
- 上次查看的 Agent 与会话 ID 按主机保存在安全存储 `latch.agent.last_viewed.v1.<hostId>`；工作过程（推理与工具调用）默认折叠，可在设置页管理显示与默认折叠状态。Agent 探测/对话输出超过 512KB 时会自动降低条数重试；脚本错误、缺失结束标记或坏 JSON 会报错并在界面保留已有内容。
- 每台主机的 Agent tmux 会话名使用来源与完整会话 ID 的稳定 SHA-256 摘要，并在 tmux 会话元数据中保存源与完整会话 ID；复用前若元数据不匹配则拒绝附着。
- 监控采样间隔可设为 0.5–3.0 秒，较短的间隔会增加 SSH `exec` 频率与设备耗电。
- 设置项与主机配置保存在系统安全存储（`latch.settings.v1`）；“回车键发送命令”“快捷动作”“液态玻璃效果”默认开启，“变更命令无需确认”“开启应用自动连接”默认关闭；配色默认“青黛”、深浅默认 50%，可选 5 种配色并实时重算强调色与按钮前景对比度；开启变更免确认后仅跳过变更类命令的轻确认，高危命令仍拦截并要求滑动或生物识别放行；开启应用自动连接后在主机列表页首次加载完成时自动验证并并发连接全部未连接主机，首次连接仍需逐个确认 TOFU 指纹，指纹拒绝或生物识别失败会终止并提示。
- 仓库不再包含任何 keystore/签名口令：`android/app/ci-debug.p12` 已从历史中清除，旧共享签名已退役（见 [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md)）。正式与内测签名均通过受保护的 GitHub Actions Secrets 注入；历史 GitHub Release 的旧 APK/校验资产已撤下。
- 后台保活仅适用于 Android：存在连接中/已连接/恢复中主机且设置页“后台保持连接”开启时，通过 `ConnectionKeepAliveService`（`dataSync` 前台服务 + 低优先级常驻通知 + `PARTIAL_WAKE_LOCK`）保持进程存活与网络/定时器运行，全部断开、关闭设置或划掉任务后停止；Android 13+ 启动保活时会请求通知权限（拒绝后服务仍运行但通知可能仅在任务管理器可见）；Android 15+ 对 `dataSync` 前台服务有 6 小时/24 小时累计限制，服务已实现 `onTimeout(int, int)` 及时停止并释放唤醒锁，回前台时查询并提示超时状态、在仍有活跃连接时重新启动保活；iOS 未实现无限后台网络保活，系统仍可能挂起后台连接。
- Android CI 仅构建 `arm64-v8a` APK，并在打包阶段排除/校验非 arm64 ABI 残缺库（见 `tool/verify_apk_native_libs.sh` 与 `.github/workflows/build_android.yml` 负样本门禁）；CI 另在 Android 16 / API 36 x86_64 模拟器上以默认 ABI 选择安装并冷启动 20 秒进行烟雾测试（`tool/smoke_test_android_apk.sh`），但真实 ARM64 真机与真实 VPS 端到端验收仍需单独执行；iOS 构建尚未纳入自动化。正式 Release 发布依赖生产签名 secrets 已配置；Android/iOS 启动器与启动画面使用 `assets/branding/app_icon.svg` / `app_icon_foreground.svg` 生成的 72% 缩放产品图标（核心图形 36.5% 画布宽度）；应用内图标使用去除背景并加大边距的 `assets/branding/app_icon_mark.svg` 生成的透明 PNG（`assets/branding/app_icon.png`），不再使用 Flutter 默认标志。
- 主机配置保存/指纹更新/删除通过串行队列执行；凭证使用 `latch.credential.v2.<hostId>.<ref>` 版本化引用，主机列表保存失败会清理新凭证并保持旧状态，删除凭证失败进入待清理队列在下次加载重试；旧 `latch.credential.v1.<hostId>` 数据首次加载时自动复制迁移到版本化引用并保留迁移前主机列表备份，迁移失败时继续使用旧凭证。
- Agent PTY 输入/尺寸写入带回执与 15 秒超时，写入失败会保留草稿/审批状态并向 UI 报错；附着与输入在后台任务中执行，断线/切换会话会取消挂起任务并忽略旧代次/旧附着回执；Agent 页提供“重试附着”入口；成功回执表示已写入 PTY 通道，不代表远端命令执行结束。
