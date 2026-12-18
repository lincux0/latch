# 项目开发进度追踪（PROGRESS.md）

> **使用说明（致 AI 编码代理）**：每完成一个子任务，立即将 `- [ ]` 更新为 `- [x]` 并补充简短说明；每次通过阶段门禁并 `git commit` 后，更新对应阶段状态与 Commit Hash。若上下文发生压缩，请先阅读本文件与最新 `git log` 再继续推进。

## 当前总览

- **当前所处阶段**：`Step 34`（v1.2.9 已发布；主机健康标签同行、发送按钮缩小、导航胶囊突出、详情页状态图标化与设置开关恢复默认；F-Droid MR !62769 待 2027-06-15 后重提）
- **核心技术栈锁定**：Flutter `3.50.3` / Dart `3.14.3` / `flutter_rust_bridge 2.13.0` / `russh 0.66.1`（`ring` 后端）/ `tokio 1.54.2` / `vt100 0.18.1`
- **环境红线提醒**：
  - 严禁执行 `flutter build apk` 或任何会拉起 Gradle 的命令（2 vCPU / 6GB 虚拟机保护）。
  - 严禁引入 `openssl` / `libssh2` / `ssh2` / `aws-lc-rs`；严禁手改 `frb_generated.*`。
  - 同一报错连续修复 **3 轮** 仍未收敛时，立刻停机并写入 `BLOCKERS.md`。

---

## 基线阶段（已完成）

- [x] **Step 0**：Flutter + `flutter_rust_bridge v2` + Rust 工程骨架初始化、纯 Rust 依赖锁定、空壳 FFI 绑定生成、`cargo check` & `flutter analyze` 通过。
- [x] **Step 1**：清理 `material_ui`、确认 `AuthPayload -> SecretAuth` 纯 move 无明文残留；完成 `monitor`、`security`、`throttle` 纯逻辑模块与 27 个单元测试全绿通过。
- [x] **Git 基线提交**：已初始化 Git 仓库并提交 Step 0–1 基线（Commit: `e4b5db6`）。

---

## Step 2：SSH 单连接 Actor 与监控/命令接线

**目标目录**：`rust/src/ssh/`、`rust/src/api/`

- [x] 前置检查：查阅本地 `~/.cargo/registry/src/` 中 `russh-0.66.1` 的真实 API 签名（`client::connect` / `Handler::check_server_key` / `Channel::exec` / `ChannelMsg`）。
- [x] 实现全局 `SessionRegistry`（`DashMap<HostId, SessionHandle>`）与独立 `tokio::spawn` `SessionActor`（`mpsc` 驱动，无跨 `.await` `Mutex`）。
- [x] 实现主机指纹校验钩子（TOFU / 已知指纹比对，变更即阻断）；`HostConfig.known_host_fingerprint` 已接入。
- [x] 实现 5 态重连状态机（`Disconnected` / `Connecting` / `Connected` / `Reconnecting` / `Failed`，指数退避 + 心跳探测 + `ReconnectGate` 并发去重）。
- [x] 封装复用 `exec` 通道（超时控制、收集 `stdout`/`stderr`/`exit_code`、显式关通道、512KB 截断）。
- [x] 打通 FFI：`connect` / `disconnect` / `reconnect`、按需订阅式性能监控流、带 `security` 前置拦截的安全命令执行接口（新增 `confirmed` 参数与 `host_fingerprint`）。
- [x] 编写单元测试：状态机流转、并发重连去重、指纹变更阻断、`HighRisk` 未确认直接拦截（新增 16 个，总计 43 个）。
- [x] **Step 2 门禁验收**：`cargo test`（43 passed）/ `cargo check` / `flutter analyze` 全绿通过。
- [x] **Git 检查点**：`feat(step-2): SSH session actor, host key trust and secure exec wiring`（Commit: `a3b4b7d`）

---

## Step 3：CLI Agent 后端引擎

**目标目录**：`rust/src/agent/`、`rust/src/api/`

- [x] 前置检查：查阅本地 `vt100-0.18.1` 真实 API 签名（`Parser::process` / `Screen::rows` / `Screen::contents_diff`）。
- [x] 实现 `tmux` 会话管理：`list_tmux_sessions` / `ensure_tmux_session` / `probe_agent_environment`，自动附着或按工作目录新建；PATH 前置兼容 `~/.local/bin`、`~/.cargo/bin`。
- [x] 封装交互式 PTY 通道：80–100 列虚拟宽屏、Resize、Bracketed Paste（自动追加单独 `\r`）、UTF-8 多行/中文安全写入。
- [x] 基于 `vt100` 实现无头终端解析：过滤 spinner/ANSI 噪声，输出 `OutputSummary { summary, diff }`，识别 `[y/N]`、审批菜单与权限提示并发出 `PromptDetected` / `PromptCleared`。
- [x] 接入 `throttle` 模块实现双轨输出流：24ms/32KB 原始字节合并发给 `xterm`，同步输出结构化审批/摘要事件，FFI 已暴露。
- [x] 编写单元测试：Bracketed Paste/中文、ANSI 去噪、spinner 过滤、典型审批提示、`Permission denied` 反例、tmux 防注入、会话/环境解析、批处理上限（新增 17 个，总计 60 个）。
- [x] **Step 3 门禁验收**：`cargo test`（60 passed）/ `cargo check` / `flutter analyze` 全绿通过。
- [x] **Git 检查点**：`feat(step-3): tmux agent engine, PTY dual-track stream and prompt detection`（Commit: `ff6e702`）

---

## Step 4：Flutter 底座与安全凭证管理

**目标目录**：`lib/core/`、`lib/features/hosts/`

- [x] 前置检查：查阅本地 `flutter_riverpod 3.5.0`、`flutter_secure_storage 11.2.0`、`local_auth 3.0.3` 真实 API。
- [x] **建立统一设计系统（`lib/core/theme/`）**：完成 `app_tokens.dart` / `app_theme.dart` / `theme_provider.dart`。
  - 打造现代专业开发者工具美学（参考 Linear / Raycast / Warp），默认提供深邃 OLED 暗色主题（主背景 `#0B0F14`、卡片层级 `#121821` / `#18202C`、`1px` 极细半透明描边、柔和强调色与语义状态色）及高对比度亮色主题。
  - 统一规范圆角层级（卡片 `14–16dp`、按钮/输入框 `10–12dp`、胶囊徽章全圆角）、4/8pt 间距网格、数字等宽对齐（`tabularFigures`）与代码/终端等宽字体排版，**严禁直接套用默认紫色 Material 3 样板样式或廉价高饱和纯色渐变**。
  - 封装统一的基础组件（`SurfaceCard`、呼吸感连接状态灯 `StatusPulseDot`、优雅骨架屏/空状态页与底部安全区 BottomSheet）。
- [x] 实现本地凭证库（`flutter_secure_storage`）与生物识别鉴权封装（`local_auth`，支持测试 Mock 注入）；凭证按主机独立加密存储，读取前校验生物识别。
- [x] 实现主机配置 CRUD（卡片化主机列表展示延迟/在线状态/系统标签/快捷连接）、已知指纹持久化、TOFU 首次信任安全抽屉弹窗（信任即写入，拒绝即断开且不落盘）。
- [x] 实现 `AppLifecycleListener` 切回前台自动重连（并发调用合并），断线期间顶部非遮挡式状态条提示。
- [x] 编写 Riverpod 状态流转测试（CRUD/连接/失败/生物识别拒绝/重连去重/状态映射）与主机/TOFU/生命周期/主题 Widget 测试（Flutter 测试 13 个）。
- [x] **Step 4 门禁验收**：`cargo test`（60 passed）/ `cargo check` / `flutter analyze` / `flutter test`（13 passed）全绿通过。
- [x] **Git 检查点**：`feat(step-4): Flutter host management, design system and secure credentials`（Commit: `ef3982e`）

---

## Step 5：三大核心页面与排障闭环

**目标目录**：`lib/features/{monitor,command_deck,agent_console}/`、`lib/widgets/`

- [x] 前置检查：查阅本地 `xterm 4.0.0`、`fl_chart 1.3.2` 真实 API。
- [x] **UI 品质通用约束（贯穿三页）**：180–250ms `easeOutCubic` 过渡、指标平滑切换、`SafeArea` 与软键盘避让、无溢出布局。
  - 信息层级清晰、留白克制、单手拇指热区友好；过渡动画细腻克制（`180–250ms` `Curves.easeOutCubic`），数字刷新使用平滑过渡，避免生硬闪烁与视觉堆砌。
  - 严格适配移动端口袋/刘海安全区（`SafeArea`）与软键盘弹出高度（`viewInsets.bottom`），防止输入框遮挡或溢出报错（`RenderFlex overflow`）。
- [x] **性能监控页（`monitor`）**：概览头（主机/运行时长/在线呼吸灯）、2x2 Bento 指标卡（CPU/内存/磁盘/网络 + fl_chart 渐变微图）、横滑服务胶囊、点击下钻 Top 进程与监听端口抽屉；后台 Tab 自动退订。
  - 顶部紧凑服务器概览头（主机名、运行时长、在线呼吸灯）；下方 2x2 精致 Bento 网格卡片（CPU/负载、内存/Swap、磁盘、网络吞吐），核心指标采用大号等宽粗体数字配合低饱和渐变面积微图（`fl_chart`，隐藏杂乱网格线，仅保留柔和基线与最新值高亮）。
  - 中部横滑 systemd / Docker 服务状态胶囊徽章（绿/琥珀/红语义点缀）；点击任意卡片平滑弹出下钻详情抽屉（Top 进程与监听端口列表）。
- [x] **安全命令台（`command_deck`）**：Warp 风格命令块（状态色条/耗时/退出码/折叠输出/复制/展开/搜索）、Action Deck 参数化表单、三级风控（轻确认条 + 高危红色毛玻璃抽屉滑动/生物识别放行）、非零退出码一键转交 Agent。
  - 仿 Warp 现代卡片式命令流：每条命令块带左侧状态色条、指令标题、耗时胶囊、退出码徽章与默认折叠的等宽终端输出区（支持一键复制、展开与搜索）。
  - 顶部横滑参数化快捷动作（Action Deck）精选卡片，点击弹出紧凑表单抽屉单手执行。
  - 三级风控分级视觉反馈（只读直发 / 变更轻确认条 / 高危红色警示毛玻璃抽屉 + 滑动确认或生物识别放行）。
  - **跨模块闭环**：当命令块退出码非零时，卡片底部高亮呈现精致的“转交 CLI Agent 排查”主操作条，一键携带报错上下文跳转至 Agent 控制台。
- [x] **CLI Agent 移动控制台（`agent_console`）**：tmux 会话胶囊 + 辅助/终端分段切换；辅助视图摘要与 Diff 高亮；审批悬浮条；xterm 兜底（90 列虚拟宽屏横向滚动 + 毛玻璃快捷按键栏）；IM 风格多行输入坞与 Bracketed Paste。
  - 顶部精简状态栏（`tmux` 会话切换胶囊 + “辅助视图 / 原始终端”分段滑块切换器）。
  - **默认辅助视图**：高可读性的气泡/事件流卡片（清晰区分用户输入、Agent 思考/输出摘要与语法高亮代码 Diff 块）；检测到审批请求时，输入框上方平滑浮出高对比度原生悬浮审批条（“批准 / 拒绝 / 终止”）。
  - **兜底完整终端视图**：与暗色主题融为一体的 `xterm` 画布，支持虚拟宽屏横向平滑滚动，并在软键盘上方固定一层半透明毛玻璃紧凑快捷按键栏（`Esc`、`Ctrl+C`、`Tab`、`Shift+Tab`、方向键）。
  - **底部固定原生输入坞**：现代 IM 风格自适应高度多行输入框，带清空/粘贴/发送动效按钮，通过 Bracketed Paste 安全发送。
- [x] 编写三大模块核心交互逻辑与关键状态 Widget 测试：网关解析、监控订阅/下钻、命令块/风控/滑动确认/转交、Approval/终端/输入坞、工作台跨模块闭环（Flutter 测试 35 个）。
- [x] **Step 5 门禁验收**：`cargo test`（60 passed）/ `cargo check` / `flutter analyze` / `flutter test`（35 passed）全绿通过。
- [x] **Git 检查点**：`feat(step-5): monitor, command deck and agent console pages`（Commit: `8af244d`）

---

## Step 6：云端 CI 打包与交付收尾

**目标目录**：`.github/workflows/`、`README.md`

- [x] 编写 `.github/workflows/build_android.yml`：`test` job 跑 Rust test/check + Flutter analyze/test；`build-android` job 配置 JDK 17、Flutter 3.50.3、NDK r28c、`cargo-ndk` 交叉编译 arm64，并构建上传 `android-arm64` release APK Artifact。
- [x] 编写完整 `README.md`（项目架构图、技术栈、目录结构、本地开发命令、测试矩阵、GitHub Actions 云端打包与 Artifact 下载说明、安全边界与已知限制）。
- [x] 全库扫描清理遗留待办注释 / 占位桩代码（仅保留 frb 生成文件内部生成逻辑与 iOS storyboard 系统 placeholder）；执行全量门禁回归验证。
- [x] **Git 检查点**：`feat(step-6): GitHub Actions Android build and project documentation`（Commit: `ebcc420`）
- [x] **云端构建验收**：GitHub Actions Run `49506825127`（HEAD `bbd40dc`）全绿通过（test 1m36s / build-android 12m25s）；Artifact `latch-android-arm64-release` 已下载验证，含 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`（APK 约 22MB，SHA-256 `9fb67215070da2b254f1edefcbf9c98f4c64af3a27315e2e582789fd40a1a9d2`）。
- [x] **CI 修复记录**：`bf360fc`（cargo-ndk 在 rust/ 目录执行）、`1fe006d`（cargo-ndk 4.x `--platform` 参数）、`bbd40dc`（sdkmanager 安装 NDK r28c 到标准 SDK 路径）
- [x] **自动 GitHub Release**：非 PR 的 `master`/`main` 完整 CI 成功后自动发布 Tag `v1.0.0-build.<run_number>`，上传 `app-release.apk` 与 `app-release.apk.sha256`；已发布 `v1.0.0-build.4`（回填）与 `v1.0.0-build.5`（Run `49510069501` 自动发布，SHA-256 校验通过）
- [x] **真机问题修复**：Android `MainActivity` 改为 `FlutterFragmentActivity`、AppCompat DayNight 主题 + `USE_BIOMETRIC`，生物识别鉴权支持锁屏密码/PIN 回退；BottomSheet 改为仅顶部圆角并在键盘弹出时取消底部安全区留白；主页标题移除左侧图标。
- [x] **Release 网络修复**：主 `AndroidManifest.xml` 增加 `android.permission.INTERNET`（Flutter 模板仅 debug/profile 声明，导致 release 包 SSH 连接 `PermissionDenied`）。
- [x] **覆盖安装与认证修复**：CI 改由 `--build-name 1.0.<run_number>` / `--build-number 1000+run_number` 动态递增版本，并使用仓库固定调试签名 `android/app/ci-debug.p12`（仅内测；替换随机 debug 签名后需一次性卸载旧版）；SSH 密码认证失败时回退 keyboard-interactive（PAM），修复 `v1.0.0-build.7` 旧签名不可覆盖问题。
- [x] **v1.0.8 验证**：Run `49522734218` 成功发布 `v1.0.8`（versionCode 1008）；下载 APK 校验 SHA-256 通过，签名指纹 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与固定密钥一致；后续版本可覆盖安装。

---

## Step 7：移动端体验修复（截屏、采样设置、命令台与 OpenCode 会话）

**目标目录**：`android/app/src/main/kotlin/`、`lib/core/settings/`、`lib/features/{settings,monitor,command_deck,agent_console}/`、`rust/src/agent/`

- [x] 取消整个 App 截屏限制：`MainActivity.onCreate` 显式 `window.clearFlags(FLAG_SECURE)`；全库确认无其他 `FLAG_SECURE` / 防截屏逻辑。
- [x] 监控页顶部主机状态卡重排：主机名 + 在线徽章首行；`user@host:port` 与运行时长左对齐分列下方，修复窄屏拥挤与错位。
- [x] 设置页与持久化：新增 `AppSettings`（`latch.settings.v1`），支持 0.5–3.0 秒设备状态采样间隔；Rust 新增 `start_monitor_stream_ms` FFI（原秒接口保留兼容），监控页随设置变化自动重订阅；主页新增设置入口。
- [x] 命令台输入体验：移除 `autocorrect: false` / `enableSuggestions: false` 恢复普通键盘；新增“回车键发送命令”设置开关（默认开启，开启时单行回车发送，关闭时多行回车换行）。
- [x] 命令块输出体验：默认展开输出；输出区域限制为约 12 行高度并支持横向/纵向滚动（超长行数显示滚动条）；命令无输出时隐藏搜索框、输出框与折叠按钮。
- [x] Agent 页 OpenCode 会话：tmux 会话之外新增 `opencode session list` 探测（JSON/TSV 兼容、按更新时间排序、`--all`/`--format json` 多级回退、8 秒超时与失败输出丢弃），Agent 页新增 `OpenCode N` 会话入口、搜索弹层与恢复附着（tmux `latch-oc-*`，工作目录失效回退 `$HOME`）；`PATH` 前置补充 `~/.opencode/bin`、`~/.bun/bin`、`/snap/bin`；vt100 摘要过滤 tmux 状态栏，避免状态栏文本污染辅助视图。
- [x] 新增/更新测试：Rust 65 passed（OpenCode 会话解析/排序/恢复命令、tmux 状态栏过滤）；Flutter 49 passed（设置持久化与设置页、采样间隔重订阅、监控窄屏头部、命令块展开/空输出/限高滚动/普通键盘/回车发送、OpenCode 会话发现与选择）；`flutter analyze` 无问题。
- [x] **发布验收**：Run `49530858510` 全绿（test 2m18s / build-android 7m52s），自动发布 `v1.0.9`（commit `cde8bf6`，versionCode 1009）；下载 APK 校验 SHA-256 `0e6bf48cc66a4f5135d8ea2746b34fca5238898b7495b9dd97a4be008ca09e61` 通过，签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与 v1.0.8 一致；APK 含 `INTERNET`、`USE_BIOMETRIC` 与 `lib/arm64-v8a/liblatch_core.so`，可直接覆盖安装。

---

## Step 8：1.1.0 体验修复与发布会话完善

**目标目录**：`lib/features/{monitor,command_deck,agent_console,settings,hosts}/`、`lib/core/{settings,gateway}/`、`rust/src/agent/`、`.github/workflows/`

- [x] 关键服务探测扩展：新增 xray、sing-box（兼容 singbox）、nginx、caddy、sshd/ssh、fail2ban、mariadb/mysql、redis-server/redis、hysteria-server/hysteria、mihomo/clash；解析跳过 `absent`/`not-found`/`unknown`/`offline` 等服务，未检测到不显示且移除“探测中”占位。
- [x] 设置项扩展：新增“快捷动作”开关（默认开启）与“变更命令无需确认”开关（默认关闭），持久化到 `latch.settings.v1` 并兼容旧配置；设置页新增对应开关。
- [x] 命令台：关闭快捷动作时隐藏顶部 Action Deck；开启“变更命令无需确认”时变更类命令直接执行（高危命令仍需滑动/生物识别）；移除空状态“从上方快捷动作开始……”提示文案。
- [x] 首页与监控页：移除首页卡片“指纹已固定”徽章与 `user@host:port` 解释信息；监控页顶部状态卡仅保留主机名、在线徽章与运行时长。
- [x] 监控页内存卡片：`used / total MB` 与 `Swap xx MB` 分两行显示，修复 Swap 文本被省略截断。
- [x] Agent 页布局：`OpenCode N` 入口移至 tmux 会话行，`辅助视图 / 原始终端` 分段按钮独占一行并禁止换行，修复窄屏文字换行。
- [x] OpenCode 会话检测修复：`opencode session list` 仅列当前项目顶层会话且不支持 `--all`；改为优先通过 python3/sqlite3 只读查询 `opencode.db`（兼容 `session_v2`/`session` 表、所有项目顶层会话、按更新时间倒序、上限 200），保留 sqlite3 CLI 与 `opencode session list` 回退；`list_agent_sessions` exec 超时调整至 35s；本机真实 DB 验证列出 12 个项目 16 个会话。
- [x] CI 版本：工作流新增 `APP_VERSION_NAME: "1.1.0"`，versionCode 继续 `1000 + GITHUB_RUN_NUMBER`（本次 1010）自动递增，Tag/Release 使用 `v1.1.0`。
- [x] 新增/更新测试：Rust 66 passed；Flutter 55 passed；`flutter analyze` 无问题。
- [x] **发布验收**：Run `49535782703`（run #10）全绿（test 1m48s / build-android 9m14s），自动发布 `v1.1.0`（commit `0ef1c65`，versionCode 1010）；下载 APK 校验 SHA-256 `63263a744d42a9992bf3a03fa32daa1fca5cb6b32f690c5293f5d7f4a103331a` 通过，签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与 v1.0.9 一致；APK 含 versionName `1.1.0`、`INTERNET`、`USE_BIOMETRIC` 与 `lib/arm64-v8a/liblatch_core.so`，可直接覆盖安装。

---

## Step 9：布局优化、批量连接与对话式 Agent 页面

**目标目录**：`lib/features/{hosts,monitor,settings,agent_console}/`、`lib/core/{gateway,security}/`、`rust/src/{agent,api}/`、`.github/workflows/`

- [x] 首页 VPS 卡片排版：压缩右上角菜单按钮为 32×32，移除名称下方多余高度，缩小徽章与操作按钮间距，减少卡片空白。
- [x] 主题切换移入设置页（外观主题卡片，保留主题切换按钮与状态文案）；首页右上角原位置改为仅图标的“连接全部 VPS”按钮。
- [x] 批量连接：`CredentialVault.readCredentials` 支持一次生物识别读取多台主机凭证；`HostConnectionController.connectAll` 并发连接所有未连接主机（已在连接/连接中主机跳过），单次生物验证失败时全部拒绝；首页对首次连接主机逐个弹出 TOFU 指纹确认并显示结果汇总。
- [x] 监控页顶部状态卡：主机名与运行时间改为紧凑 Column 排布（间距 2px），右侧在线徽章，修复名称与“运行时间”间距过大。
- [x] sing-box 探测增强：systemd 支持 `sing-box`/`singbox`/`sing-box-server`/`singbox-server`，未托管时检测运行进程（`ps comm`）和常见二进制路径，显示 `active` 或 `installed`；解析 `installed` 为 warning 状态。
- [x] Agent 页对话式界面：新增 Rust FFI `load_agent_conversation`（读取 `opencode.db` 的 `session_message` / `session_part`，支持 user/assistant 文本与工具调用，旧消息回退 `data.content`，过滤已完成工具调用保持整洁）；新增 `AgentConversationMessage`/`AgentToolCall` 类型并重新生成 FFI；Flutter 端为 OpenCode 会话渲染用户气泡、助手 Markdown 卡片（标题/列表/引用/行内代码/代码块/粗体/链接）与工具状态标签，随 PTY 摘要事件防抖自动刷新并在发送消息后刷新，非 OpenCode tmux 会话保留原有摘要视图。
- [x] 测试：Rust 67 passed（新增对话命令构建/解析测试）；Flutter 60 passed（首页批量连接、设置页主题切换、监控间距、sing-box installed、对话渲染与自动刷新等）；`flutter analyze` 无问题；真实 `opencode.db` 验证对话命令可读取 20 条消息。
- [x] CI 版本：`APP_VERSION_NAME` 更新为 `1.1.1`（下次 run #11，versionCode 1011，Tag `v1.1.1`）。
- [x] **发布验收**：Run `49544270039`（run #11）全绿（test 2m5s / build-android 8m3s），自动发布 `v1.1.1`（commit `a27310c`，versionCode 1011）；下载 APK 校验 SHA-256 `acefdf048a8fbf8ef402dea89cbe3ee4970bcc056d3b4788b80326b20438d6f1` 通过，签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与 v1.1.0 一致；APK 含 versionName `1.1.1`、`INTERNET`、`USE_BIOMETRIC` 与 `lib/arm64-v8a/liblatch_core.so`，可直接覆盖安装。

---

## Step 10：多 Agent 会话接入与 Agent 界面重构

**目标目录**：`lib/features/{agent_console,settings}/`、`lib/core/{gateway,settings}/`、`rust/src/{agent,api}/`、`.github/workflows/`

- [x] 多 Agent 后端：`list_agent_sessions` 增加 `source` 参数并支持 OpenCode（`opencode.db` 跨项目）、Claude Code（`~/.claude/projects/**/*.jsonl`，`custom-title` / `summary` / 首条用户消息作为标题）、Codex（`~/.codex/sessions/**/rollout-*.jsonl[.zst]`，`session_meta` 提取 ID/cwd/首条用户消息）、Antigravity（`conversation_summaries.db` + `conversations/<id>.db` 存在性校验，解析 `workspace_uris` 与时间）。
- [x] 多 Agent 对话解析：`load_agent_conversation` 增加 `source` 参数，统一输出用户/助手文本、`reasoning` 与工具调用（名称/状态/详情）；支持 Claude JSONL（thinking/tool_use/tool_result）、Codex rollout（message/reasoning/function_call）、Antigravity transcript（USER_INPUT/PLANNER_RESPONSE，`<USER_REQUEST>` 解包并按 `step_index` 去重）以及 OpenCode 消息/parts（旧消息回退 `data.content`）。
- [x] 通用恢复命令：`ensure_agent_tmux_session` 按 Agent 生成 `latch-oc/cc/cx/ag-*` tmux 会话并分别执行 `opencode -s`、`claude --resume`、`codex resume`、`agy --conversation`；`AGENT_PATH_PRELUDE` 扩展 npm/claude 路径。
- [x] Agent 界面重构：移除多会话 tmux 胶囊选择，上方显示左上 Agent 下拉选择器（OpenCode / Claude Code / Codex / Antigravity）与当前会话标题（点击标题打开该 Agent 的会话选择抽屉）；进入页面默认恢复上次查看的 Agent 与会话（`latch.agent.last_viewed.v1.<hostId>`）；聊天视图继续自动刷新。
- [x] 工作过程展示与折叠：聊天助手消息新增可折叠“工作过程”区（推理文本 + 工具调用名称/状态/详情），设置页新增“显示工作过程”与“默认折叠工作过程”开关并持久化，默认显示且默认折叠。
- [x] 行内代码高亮样式：Markdown 行内代码由方块底色改为圆角高亮块，背景透明度降低（亮色 10% / 暗色 16% accent），文字加粗提高对比度。
- [x] 测试：Rust 67 passed；Flutter 63 passed（多 Agent 切换与恢复、上次会话记忆、会话选择、工作过程设置/折叠、圆角行内代码等）；`flutter analyze` 无问题；合成 Claude Code / Codex / Antigravity 数据与真实 OpenCode 数据验证四类探测与对话命令。
- [x] CI 版本：`APP_VERSION_NAME` 更新为 `1.1.2`（下次 run #12，versionCode 1012，Tag `v1.1.2`）。
- [x] **发布验收**：Run `49554307515`（run #12）全绿（test 2m4s / build-android 9m4s），自动发布 `v1.1.2`（commit `77e8a81`，versionCode 1012）；下载 APK 校验 SHA-256 `e81816d87a969f8a941d0161f318c4942543cf3c774accce7aff3a04fa065ee8` 通过，签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与 v1.1.1 一致；APK 含 versionName `1.1.2`、`INTERNET`、`USE_BIOMETRIC` 与 `lib/arm64-v8a/liblatch_core.so`，可直接覆盖安装。

---

## Step 11：握手延迟、关于页、图标与细节优化

**目标目录**：`lib/core/`、`lib/features/{hosts,monitor,settings,agent_console}/`、`rust/src/{ssh,api,agent}/`、`assets/branding/`、`.github/workflows/`

- [x] 真实握手延迟：Rust `SessionActor` 在 `attempt_connect` 中测量 `establish_connection` 耗时并保存，新增 `host_handshake_latency_ms` FFI；Dart `HostSessionGateway.handshakeLatency` 在连接/重连完成后读取并更新 `HostRuntime.latencyMs`，移除原先基于 `startedAt` 的总耗时计算（不再包含退避等待）。
- [x] 关于页与图标：新增 `AppInfo`（版本来自 `--dart-define=APP_VERSION`，fallback `1.1.3`；开发者 `zavier`）与 `AboutPage`；设置页新增“关于”入口；首页 AppBar 以透明背景应用图标（`assets/branding/app_icon.png`）替代“Latch”标题与说明文字；关于页展示同一图标、版本号与开发者。
- [x] 首页卡片边距：`HostCard` 水平内边距改为左右一致 `AppSpacing.md`，使底部“进入控制台/断开连接”按钮与右上角操作按钮左右边距一致。
- [x] 关键服务多行：服务胶囊由横向单行列表改为 `Wrap` 自动多行（最多 2 行），通过 `TextPainter` 预估胶囊宽度，超出 2 行的服务不渲染（隐藏）。
- [x] Agent 工具调用合并：OpenCode 对话解析按用户轮次聚合连续助手消息，将连续多个工具调用合并进同一助手消息/同一“工作过程”块（Claude/Codex/Antigravity 已按轮次聚合）；补充多工具调用单块展示测试。
- [x] CI：`APP_VERSION_NAME` 更新为 `1.1.3`，构建参数新增 `--dart-define=APP_VERSION="$VERSION_NAME"`（下次 run #13，versionCode 1013，Tag `v1.1.3`）。
- [x] 测试：Rust 67 passed；Flutter 66 passed；`flutter analyze` 无问题；真实 OpenCode 会话验证连续工具调用聚合（单轮 19 个工具调用合并到一条助手消息）。
- [x] **发布验收**：Run `49565080061`（run #13）全绿（test 2m15s / build-android 9m36s），自动发布 `v1.1.3`（commit `525e465`，versionCode 1013）；下载 APK 校验 SHA-256 `c94b902b7e7a87e6562864bc2fa6e19425047798da17b9a4e1d398284645eec6` 通过，签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与 v1.1.2 一致；APK 含 versionName `1.1.3`、应用图标 `assets/branding/app_icon.png`、`INTERNET`、`USE_BIOMETRIC` 与 `lib/arm64-v8a/liblatch_core.so`，可直接覆盖安装。

---

## Step 12：FlClash 风格零回归 UI 重构（v1.1.4 特性构建，已合并 master）

**目标目录**：`UI_SPEC.md`、`lib/core/theme/`、`lib/widgets/`、`lib/features/{workspace,hosts,monitor,command_deck,agent_console}/presentation/`、`.github/workflows/`、`lib/core/app_info.dart`

- [x] **Phase 1 设计规范**：洁净室提炼 FlClash 的分层填充、圆角、字阶与页面映射（不复制任何源码/Widget/图标/资源），新增根目录 `UI_SPEC.md`；Commit `41317ed`。
- [x] **Phase 2 主题与共享组件**：扩展 `AppRadii/AppSpacing/AppShadows/AppTextStyles` 与 `LatchColors` 语义扩展（保留测试固定色值与默认跟随系统），重写 light/dark `ThemeData`，升级 `SurfaceCard/PillBadge/AppBottomSheet/EmptyState/ConnectionStatusBanner/SkeletonBlock/MetricSparkline` 为无描边填充、柔和阴影与大圆角；Commit `4b4f476`。
- [x] **Phase 3.1 导航与主机列表**：工作台底部导航改为浮动圆角 Dock，AppBar 操作按钮中性填充，主机卡片/菜单/失败提示/主机表单/TOFU 抽屉统一填充层级与圆角；保留全部 Key 与逻辑；Commit `453cbf9`。
- [x] **Phase 3.2 监控仪表盘**：状态摘要、Bento 指标卡、服务区刷新按钮与详情抽屉（进程列表/监听端口）统一卡片层级，图表线条/渐变/末点与内存 Swap 两行布局保持兼容；Commit `70117cc`。
- [x] **Phase 3.3 安全命令台**：Action Deck 卡片、命令块与搜索/输出区、底部浮动输入坞、轻确认与高危风控抽屉/滑动确认样式升级；保留三级风控、生物识别放行与转交 Agent 逻辑；Commit `6d7b313`。
- [x] **Phase 3.4 Agent 控制台**：顶部 Agent 选择器/会话标题/分段模式切换、用户气泡（20 圆角）/助手卡片/工作过程 inset 区/代码块、审批悬浮条、快捷按键栏与浮动输入坞统一视觉；保留多 Agent 切换、会话记忆、审批与 Bracketed Paste/xterm 逻辑；Commit `f3bb8db`。
- [x] **版本配置**：经确认将 `.github/workflows/build_android.yml` 的 `APP_VERSION_NAME` 与 `lib/core/app_info.dart` fallback 更新为 `1.1.4`；Commit `9880a3b`。
- [x] **本地验证**：`flutter analyze` 无问题；`flutter test` 66 passed（各页面专项测试及全量测试）；未修改 `rust/`、`lib/bridge/`、`android/`、`ios/`、`rust_builder/`。
- [x] **云端构建**：推送 `feat/ui-polish-flclash` 并触发 Run `49685232165`（run #14）全绿（test 2m4s / build-android 8m26s）；特性分支 Release 步骤按规则跳过，未合并 `master`。
- [x] **Artifact 验收**：下载 `latch-android-arm64-release`，APK SHA-256 `6d1cef7dbf5c5f2f2542f545695a96353c6ecfeb55c2523d07e7bf6a837f5767`；解析 manifest 得 versionName `1.1.4` / versionCode `1014` / minSdk 24 / targetSdk 36；包含 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`、`assets/flutter_assets/assets/branding/app_icon.png` 及 `INTERNET`/`USE_BIOMETRIC` 权限；v2 签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与固定 keystore 一致。
- [x] **合并**：`feat/ui-polish-flclash` 已快进合并到 `master`（commit `4e39fb4`），随后在 `master` 上完成 Step 13 并发布 `v1.1.5`。

---

## Step 13：Agent 交互精修、持续监控与 1.1.5 发布

**目标目录**：`rust/src/agent/`、`lib/features/agent_console/`、`lib/features/monitor/`、`lib/features/workspace/`、`lib/widgets/`、`.github/workflows/`、`lib/core/app_info.dart`

- [x] **Agent 下拉阴影**：`PopupMenuButton` 关闭 elevation/shadowColor/surfaceTintColor，去除下拉菜单左右上角虚影；Commit `45c8068`。
- [x] **持续监控与动态 X 轴**：控制台 `IndexedStack` 中监控页保持 `isActive: true`（命令台/Agent 页切换不停止采样）；`MetricSparkline` 按已有采样点数量动态计算 X 轴上限与底部时间刻度分度（0–4 档，间隔随采样周期换算）；Commit `2a87954`。
- [x] **Agent 分段切换**：移除“辅助视图/原始终端”外层底色容器与边框，未选中透明、选中项使用主色填充；Commit `45c8068`。
- [x] **Agent 输入坞**：移除输入框内的清空与粘贴按钮，仅保留输入框与发送按钮；保留键盘安全区、多行输入、回车/发送语义与 Bracketed Paste；Commit `45c8068`。
- [x] **Agent 会话分块**：Rust 解析脚本按每个 assistant step 输出，公共解析层按“连续工具/思考步骤 + 后续文本摘要”分组，下一轮工具调用开始新块；覆盖 OpenCode/Claude/Codex/Antigravity；Commit `1f47128`。
- [x] **Agent 工作过程列表**：展开后思考与工具调用分开逐条列出、无分隔线、点击逐条展开；思考默认单行摘要预览、展开用 Markdown 可读渲染，工具调用展示图标井/状态色/详情代码块；Commit `45c8068`。
- [x] **版本配置**：`APP_VERSION_NAME` 与 `AppInfo.version` fallback 更新为 `1.1.5`；Commit `d764729`。
- [x] **本地验证**：`flutter analyze` 无问题；Rust 68 passed；Flutter 68 passed；真实 OpenCode 数据库与 Claude/Codex/Antigravity 临时夹具验证分块输出。
- [x] **云端构建与发布**：Run `49693769376`（run #15）全绿（test 2m1s / build-android 9m7s），自动发布 GitHub Release `v1.1.5`（commit `d764729`，versionCode 1015）。
- [x] **Release 验收**：下载 `app-release.apk`，SHA-256 `883ed14012d065f40b87b764331d6a25c50f67dffdbae5b5a7383e893e8656b6`；manifest 为 versionName `1.1.5` / versionCode `1015` / minSdk 24 / targetSdk 36；包含 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`、`assets/flutter_assets/assets/branding/app_icon.png` 与 `INTERNET`/`USE_BIOMETRIC` 权限；v2 签名证书 SHA-256 `27:11:CC:52:84:11:28:B1:70:0A:FD:E0:3C:BA:F7:FD:12:89:4D:13:D9:36:1F:79:FF:79:25:FE:95:08:40:0F` 与固定 keystore 一致。

---

## Step 14：代码审查 P0/P1 修复与 1.1.6 正式签名发布

**目标目录**：`rust/src/{ssh,agent,throttle,api,security}/`、`lib/core/{gateway,security,lifecycle}/`、`lib/features/{hosts,agent_console,monitor}/`、`android/`、`rust_builder/`、`.github/workflows/`、`test/`

- [x] **P0 01 TOFU**：新增 `probe_host_key` / `HostKeyProbe`，连接前先无认证探测指纹并确认持久化；`check_server_key` 仅接受已知匹配指纹，拒绝、异常、端点不匹配与页面销毁均 fail-closed（`23e883f`）。
- [x] **P0 02 命令风险**：改为分词级 Linux shell 词法分析，LF/CRLF 分段、反斜杠续行与注释换行均处理，多段命令取最高风险（`f570ac3`）。
- [x] **P1 03/04/12 连接代次与恢复**：连接/重连/断开/删除引入 per-host generation 与 pending completer 取消；编辑端点和凭证前强制断开，仅改名保留会话；TOFU 持久化校验 `expectedEndpoint`；前台恢复按代次复核，不覆盖用户主动断开（`793e380`）。
- [x] **P1 05 凭证安全**：`containsKey` 先检查且不解锁读取；生物识别通过后才读取；批量凭证单次校验；重试耗尽清理 `SecretAuth`；键盘交互仅对 password/passcode 提示填密码（`7bb15e1`）。
- [x] **P1 06 风险分类**：Docker/包管理器仅明确位置的信息参数放行；`sort -o/--output/--compress-program` 判为变更；补安全测试（`a826481`）。
- [x] **P1 07/08/10 Agent 会话**：附着引入 `attachmentId` 与 `Attached` 确认、显式 `detachAgentTmux`；切换选择递增代次隔离旧事件；仅附着确认后启用输入/快捷键/审批；发送成功才清理对应草稿并保留期间新增输入；流结束进入待重附着，连接恢复后自动附着一次并保留手动重试；PTY 输出统一走 `run_coalescer` 有界管线（满队列暂停读取背压并排空尾部），Dart 使用增量 UTF-8 解码器跨批拼接并在附着时重置（`732011f`）。
- [x] **P1 09/11 Actor 与主机回收**：长命令与监控采样移出 Actor 循环，统一截止时间覆盖开通道/exec/读取，并发受信号量限制，断开/删除/换代取消旧任务并关闭通道；增加监控 `subscriptionId` 与 `stopMonitorStream`，最后订阅退出停止任务；新增 `remove_host_session` 按注册句柄原子移除并关闭 Actor，删除主机时同步清理 Dart 订阅与运行时（`732011f`、`dfc1c63`）。
- [x] **P1 13 存储损坏**：主机列表损坏/类型异常不再当空列表；坏记录隔离并备份原始数据到 `latch.hosts.v1.recovery`；控制器只在 `AsyncData` 时允许写入，首页加载/错误期间隐藏 FAB（`4e9ab99`）。
- [x] **P1 14a 构建门禁**：Windows `run_build_tool.cmd` 显式捕获并回传 Dart 工具退出码；`plugin.gradle` 校验目标 ABI 的 `liblatch_core.so` 存在且非空；CI 构建后解包复核 APK 原生库（`1d7da42`）。
- [x] **P1 14 签名隔离**：内测必须显式 `LATCH_INTERNAL_BUILD=true`，使用 `com.latch.latch.internal` + 固定内测签名；正式 release 需受保护环境变量提供生产 keystore，缺失直接失败不再回退 debug；CI 未配置生产 secrets 时只产内测包并跳过 GitHub Release，配置后才构建并发布正式包。正式 release 校验改为任务级 `tasks.matching(...).configureEach { doFirst { ... } }`，避免 Gradle 9 Kotlin DSL 下 `taskGraph.whenReady` Closure 不兼容（`71dab80`、`b4f95cf`）。
- [x] **生产密钥与 Secrets**：本机 OpenSSL 生成 RSA 4096 / SHA-256 / PKCS12 正式 keystore（别名 `latch-release`，证书 SHA-256 `34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C`），主目录与独立备份目录均保存 keystore、口令文件、公开证书与说明；通过 `gh secret set` 写入仓库 `LATCH_RELEASE_KEYSTORE_BASE64` / `LATCH_RELEASE_STORE_PASSWORD` / `LATCH_RELEASE_KEY_ALIAS` / `LATCH_RELEASE_KEY_PASSWORD` / `LATCH_RELEASE_STORE_TYPE`，未打印或提交密钥内容。
- [x] **版本配置**：`APP_VERSION_NAME` 与 `AppInfo.version` fallback 更新为 `1.1.6`；Commit `6c44c88`。
- [x] **本地验证**：`flutter analyze` 无问题；`flutter test` 92 passed；`cargo test --manifest-path rust/Cargo.toml --locked` 77 passed；`cargo check --locked` 无警告。未执行 `flutter build apk`/Gradle。
- [x] **发布验收**：Run `49726019735`（run #18，commit `b4f95cf`）全绿（test 2m7s / build-android 约 14m）；自动发布 GitHub Release `v1.1.6`。下载 APK 验证 SHA-256 `000d3ca54004ac0a9d483366636f4abc16495bb91be7a75b5c1ef993a91f36b1` 与 `app-release.apk.sha256` 及 GitHub asset digest 一致；manifest 为 versionName `1.1.6` / versionCode `1018` / 包名 `com.latch.latch`；APK v2 签名证书 SHA-256 与生产证书一致；含 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。
- [x] **文档同步**：更新 `README.md` 测试数量、签名渠道、迁移说明、安全边界与 `v1.1.6` 发布记录；本文件记录 Step 14 决策与验证结果。

---

## Step 15：代码审查 P2 修复与 1.1.7 发布

**目标目录**：`rust/src/{ssh,agent,api}/`、`lib/core/gateway/`、`lib/widgets/`、`lib/features/{monitor,agent_console,command_deck,hosts,workspace,settings}/`、`assets/branding/`、`android/app/src/main/res/`、`.github/workflows/`、`test/`

- [x] **P2 15 监控状态与时间轴**：监控在线状态统一取 `HostConnectionProvider`，旧样本保留并显示最后采样时间；Rust 采样失败/解析错误通过流错误透传；`SystemMetricsView` 使用 Rust `timestampMs`；`MetricSparkline` 使用真实时间戳绘制横轴、长空档分段断线、0.5 秒保留小数，窄卡减少刻度并提升字号至 10.5（`0185ea8`、`814fc03`）。
- [x] **P2 16 Agent 探测错误与截断**：Rust 脚本移除 Python 静默错误、区分成功空集与失败并传递退出码；新增 `@@LATCH_ERROR@@` 与解析器 Result 校验缺失标记/坏 JSON；`list_agent_sessions`/`load_agent_conversation` 在输出截断时自动减半条数重试，仍超限则报错；Flutter 刷新失败保留已有会话/对话并显示重试条（`0185ea8`、`814fc03`）。
- [x] **P2 17 tmux 唯一标识**：`agent_tmux_session_name` 使用来源与完整会话 ID 的 SHA-256 前 24 位十六进制摘要（同后缀/清洗后相同/空值均不再冲突）；创建 tmux 时写入 `@latch_source` 与 `@latch_session_id`，复用前核验元数据，不匹配返回冲突并拒绝附着（`0185ea8`）。
- [x] **P2 18 Agent 紧凑布局**：按可用高度进入紧凑模式，折叠为单行顶部（极矮时隐藏顶部）、隐藏快捷键栏、审批栏改为单行紧凑按钮、输入框限高 2 行内部滚动；补 800×300 紧凑审批与工作区横屏键盘测试（`814fc03`）。
- [x] **P2 19 首页横幅与快捷键**：恢复横幅移入正常布局，不再覆盖首卡；终端快捷键改为横向滚动并保持 56×42 触控区（`e508809`）。
- [x] **P2 20 命令草稿与历史**：执行时记录草稿版本，仅当输入未变且来自输入框才清空；新增 `CommandHistory` 限制 20 条/累计 2MB，淘汰最旧输出并显示清理提示（`814fc03`）。
- [x] **P2 21 版本来源与发布一致性**：`pubspec.yaml` 成为唯一版本来源（`1.1.7+1019`），CI 从 `pubspec.yaml` 解析 versionName，仅覆盖 `--build-number` 并校验 APK 包名/versionName/versionCode；`AppInfo` 默认版本由测试校验与 pubspec 一致；PR/发布前校验同名标签提交，不一致拒绝覆盖（`c844b9a`）。
- [x] **P2 22/23 表单与横屏键盘**：主机表单首次校验失败后启用 `AutovalidateMode.onUserInteraction`，修正字段后错误即时消失；`AppBottomSheet` 在可用高度不足 360 时隐藏说明并将紧凑标题放入滚动区、保持子树 keyed 稳定以保留焦点，旋转后 `ensureVisible` 聚焦字段滚入视口（`e508809`）。
- [x] **P2 24 首屏入口与品牌图标**：空主机列表隐藏右下角 FAB，仅保留中央添加入口；重绘产品图标（锁体 + 终端提示符，墨色圆角底 + 青绿图形），替换 `assets/branding/app_icon.png`、Android 各密度 `ic_launcher.png`，新增自适应图标 `mipmap-anydpi-v26/ic_launcher.xml`、矢量前景 `drawable/ic_latch_mark.xml`、主题色与启动图（`e508809`）。
- [x] **本地验证**：`flutter analyze` 无问题；Rust `cargo test --locked` 78 passed；`cargo check --locked` 通过；Flutter `flutter test` 107 passed；YAML/Android XML 解析通过。未执行本地 `flutter build apk`/Gradle。
- [x] **发布验收**：Run `49732770762`（run #19，commit `c844b9a`）全绿（test 3m / build-android 约 10m30s）；自动发布 GitHub Release `v1.1.7`。下载 APK 验证 SHA-256 `b42cbc0c147d032b644f5926fcee4b1d5cbac004d3ee323433d780fdb8aead3f` 与 `app-release.apk.sha256` 及 GitHub asset digest 一致；manifest 为 versionName `1.1.7` / versionCode `1019` / 包名 `com.latch.latch`；APK v2 签名证书 SHA-256 `34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C` 与生产证书一致；含 `assets/flutter_assets/assets/branding/app_icon.png`（SHA-256 `de7433b6a648358c4d0843813fb805d7510129376ee6661d7885f0e1d6de83fc`）与 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。
- [x] **文档同步**：更新 `README.md` 测试数量、P2 行为与限制、版本来源规则及 `v1.1.7` 发布记录；本文件记录 Step 15 修复与验收结果。

---

## Step 16：图标、监控、命令台与 Agent 体验优化与 1.1.8 发布

- [x] **品牌图标统一**：以用户提供的 SVG 作为唯一源（`assets/branding/app_icon.svg`），重新生成 `assets/branding/app_icon.png`、Android 5 密度传统图标与自适应前景/背景 PNG、启动图 `launch_logo.png`、iOS 全部 AppIcon 与 LaunchImage；移除旧矢量前景，adaptive XML 改为引用前景/背景位图（`29cf678`）。
- [x] **监控摘要行**：运行时间与最后采样置于同一 Row，统一 11.5 号等宽字体，单行不换行/可省略；四个状态图移除 X 轴坐标文字（`c83e48b`）。
- [x] **命令台精简**：快捷动作卡片移除图标；新命令完成后仅最新结果默认展开、上一条自动收起；搜索输出框默认隐藏，可在命令块右上角按钮展开/收起（`c83e48b`）。
- [x] **Agent 工作过程时序**：FFI 新增 `AgentWorkItem` 与 `work_items`，Python 探测脚本按实际块/步骤顺序输出 work，Rust 解析与跨消息合并保持顺序，Flutter 工作过程按“思考/工具”交替的真实顺序渲染；旧数据为空时兼容回退（`c3f5a8a`）。
- [x] **原始终端长时间空白根因**：`Utf8Decoder.startChunkedConversion` 在 Dart 中会缓冲到 `close()` 才回调，导致 PTY 增量数据从不显示；改为自实现增量 UTF-8 尾部缓存解码，跨块中文与 emoji 即时输出，并补解码器及 Terminal 缓冲 Widget 回归测试（`c3f5a8a`）。
- [x] **版本配置**：`pubspec.yaml` 更新为 `1.1.8+1020`，`AppInfo.version` fallback 同步为 `1.1.8`；Commit `1c396a3`。
- [x] **本地验证**：`flutter analyze` 无问题；Flutter `flutter test` 113 passed；Rust `cargo test --locked` 79 passed；`cargo check --locked` 通过；Android XML 与 iOS 图标尺寸校验通过。未执行本地 `flutter build apk`/Gradle。
- [x] **发布验收**：Run `49757865760`（run #20，commit `1c396a3`）全绿（test 约 2m30s / build-android 约 10m30s）；自动发布 GitHub Release `v1.1.8`。下载 APK 验证 SHA-256 `23bcb0f409908647eef76bb084d38e6aa20b9ec3a9f9b39e6959dbaae1aaaad1` 与 `app-release.apk.sha256` 及 GitHub asset digest 一致；manifest 为 versionName `1.1.8` / versionCode `1020` / 包名 `com.latch.latch`；APK v2 签名证书 SHA-256 与生产证书一致；包含新 SVG 应用图标（SHA-256 `d47d2fedcb98eafa8b6a2a913944e9508868bfd59c78b497d43c9ae253e13825`）与 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。

---

## Step 17：1.1.9 视觉与体验优化发布

- [x] **应用内透明图标**：新增 `assets/branding/app_icon_mark.svg`（仅保留 L 锁扣与终端提示符，核心图形约占画布 56% 并居中，四角透明），用无头 Chromium 渲染为 512×512 RGBA `assets/branding/app_icon.png`；首页图标 38→34、关于页 88→76，边距更大；Android/iOS 启动器图标保持原完整背景图标（`3fcb867`）。
- [x] **开启应用自动连接**：`AppSettings` 新增持久化 `autoConnect`（默认关闭）；`AppSettingsController` 暴露 `loaded` Future，主机页启动完成后在开关开启时自动执行 `connectAll` 一次（仍逐个确认未知指纹并一次生物识别读取全部凭证），未开启时保持原手动连接。`HostsPage` 新增加载态测试与设置项测试（`b7a1c95`）。
- [x] **监控图断线修复与卡片收紧**：Sparkline 断线阈值从固定 `sampleInterval * 2.5` 改为 `max(sampleInterval * 4, 3s)` 并以不超过基线的相邻间隔中位数自适应放大（避免 0.5/3 秒采样下 SSH 探测耗时与网络抖动误判断线），保留真正长空档断线；四张指标卡改 `mainAxisExtent: 174`、内边距 12、间距收紧；运行时间/最后采样改为 `Flexible` 内容宽度动态占位并同行紧凑展示（`071a790`）。
- [x] **底部导航与液态玻璃**：导航栏高度 64→72（页面与主题同步）；新增 `LiquidGlass`（可开关的 `BackdropFilter` 实时模糊 + 半透明渐变 + 高光描边）应用于底部导航、命令台/Agent 输入条与 Agent 快捷键栏；设置页新增“液态玻璃效果”开关（默认开启）持久化，关闭后无模糊纯色表面（`fd3139a`、`b7a1c95`）。
- [x] **输入区统一与 Agent 键盘稳定性**：新增 `ConsoleInputBar` 供命令台与 Agent 共用，改为大圆角液态玻璃输入条 + 内嵌 44×44 圆形发送按钮（无双重白卡/独立方形按钮）；Agent 输入坞移除紧凑模式下的外边距/内边距/高度差异，键盘弹起（即使触发紧凑顶栏）时外侧留白比例与输入区整体排版与收起时一致（`fd3139a`）。
- [x] **版本配置**：`pubspec.yaml` 更新为 `1.1.9+1021`，`AppInfo.version` fallback 同步为 `1.1.9`；Commit `41dff7e`。
- [x] **本地验证**：`flutter analyze` 无问题；Flutter `flutter test` 119 passed；Rust `cargo test --locked` 79 passed；`cargo check --locked` 通过；`git diff --check` 干净；图标校验 512×512 RGBA 四角透明。未执行本地 `flutter build apk`/Gradle，未涉及 Rust/FFI 变更。
- [x] **发布验收**：Run `49766141080`（run #21，commit `41dff7e`）全绿；自动发布 GitHub Release `v1.1.9`。下载 APK 验证 SHA-256 `d4b63761441b572615287e6c4c59918ab622a8398349786ec3e4f4db157d3d49` 与 `app-release.apk.sha256` 及 GitHub asset digest 一致；manifest 为 versionName `1.1.9` / versionCode `1021` / 包名 `com.latch.latch`；APK v2 签名证书 SHA-256 `34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C` 与生产证书一致；含透明应用内图标（SHA-256 `942ffefb501c535f6bd4d4828421ae6e12ec9b1ca3dc53202b957e0468075cd6`）与 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。

---

## Step 18：1.1.10 悬浮布局、后台保活与图标边距发布

- [x] **悬浮输入区与导航栏**：主机工作台 `Scaffold` 启用 `extendBody`，监控列表底部增加悬浮导航安全间距；命令台改为 `Stack` + `Positioned.fill` 滚动内容 + 底部悬浮输入条，Agent 页改为 `Stack` + `Positioned.fill` 顶部/对话 + 底部悬浮审批条与输入条（列表底部按输入区/导航高度留白）；去掉原底部独立区域的外侧背景，输入条与导航栏直接覆盖在滚动内容之上，液态玻璃可实时模糊背后内容（`5a86a7e`）。
- [x] **移除原始终端**：删除 `agent-view-segmented` 分段按钮、“辅助视图 / 原始终端”文案、`TerminalView` 终端视图、快捷键栏、`PtyUtf8Decoder` 及 `xterm` 依赖；`rawPtyChunk` 事件在 UI 侧忽略，仅保留对话式辅助视图、审批与 Bracketed Paste 输入；删除对应解码器与终端测试并补“无切换器/无快捷键/无终端”断言（`5a86a7e`）。
- [x] **首页 VPS 卡片液态玻璃**：`HostCard` 改由 `LiquidGlass` 提供可开关的实时模糊背景（禁用时回退纯色表面），并补默认开启模糊与设置关闭后无 `BackdropFilter` 测试（`5a86a7e`、`a0a055c`）。
- [x] **Android 后台连接/监控保活**：新增 `ConnectionKeepAliveService`（`dataSync` 前台服务、低优先级常驻通知、`PARTIAL_WAKE_LOCK`、`stopWithTask`）与 `MainActivity` 的 `com.latch.latch/keep_alive` MethodChannel；Dart 新增 `ConnectionKeepAliveScope` 监听活跃连接状态（connecting/connected/reconnecting）启停服务；Manifest 声明 `FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_DATA_SYNC`、`WAKE_LOCK`、`POST_NOTIFICATIONS` 与服务类型（`a0a055c`）。
- [x] **回前台探测不误中断**：`HostConnectionController._reconnectActiveHosts` 不再在探测健康连接前预置 `reconnecting`，保持在线状态直到网关返回非健康状态或连接流推送异常；仅在非健康结果/异常时更新恢复中或失败，并补回前台保持在线与异常状态更新测试（`a0a055c`）。
- [x] **启动器图标加大边距**：`assets/branding/app_icon.svg` 核心图形缩放 0.72（画布宽度 51%→36.5%），新增透明 `app_icon_foreground.svg`；重新生成 Android 5 密度传统图标/自适应前景、启动图与 iOS 19 个 AppIcon/LaunchImage；应用内透明图标保持不变（`3d50c62`）。
- [x] **版本配置**：`pubspec.yaml` 更新为 `1.1.10+1022`，`AppInfo.version` fallback 同步为 `1.1.10`；Commit `8090321`。
- [x] **本地验证**：`flutter analyze` 无问题；Flutter `flutter test` 117 passed；Rust `cargo test --locked` 79 passed；`cargo check --locked` 通过；Android XML 解析通过；图标尺寸/透明度与边缘占比校验通过。未执行本地 `flutter build apk`/Gradle。
- [x] **发布验收**：Run `49775809409`（run #22，commit `8090321`）全绿（Rust + Flutter tests 通过，Android Kotlin 前台服务随 APK 成功编译）；自动发布 GitHub Release `v1.1.10`。下载 APK 验证 SHA-256 `f61770363996ff6b370c3c34c1729a6d50b8496ea0ca8297287a5c1beb036103` 与 `app-release.apk.sha256` 及 GitHub asset digest 一致；manifest 为 versionName `1.1.10` / versionCode `1022` / 包名 `com.latch.latch`；APK v2 签名证书 SHA-256 与生产证书一致；APK 包含 `ConnectionKeepAliveService`、前台服务/WAKE_LOCK 权限、透明应用内图标（SHA-256 `942ffefb501c535f6bd4d4828421ae6e12ec9b1ca3dc53202b957e0468075cd6`）与 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。

---

## Step 19：外观配色、设置分组、玻璃透明度与监控紧凑化与 1.1.11 发布

- [x] **玻璃更通透**：`LiquidGlass` 渐变透明度下调（暗色 0.76/0.58 → 0.58/0.36，亮色 0.82/0.64 → 0.66/0.44），底部导航、输入区与 VPS 卡片背景更透出实时模糊内容（`49e35e2`）。
- [x] **监控紧凑化**：修复嵌套 `GridView` 在 `extendBody` 下未清零 padding 导致继承底部导航高度空白的问题（`primary: false`、`padding: EdgeInsets.zero`）；四张指标卡 `mainAxisExtent` 174→144、内边距 12→10、字号/间距收紧；网格与“关键服务”间距 `md(16)`→`xxs(4)`，测试断言卡片高度 144 且服务标题距卡片底部 <24（`49e35e2`）。
- [x] **设置分组**：将“回车键发送命令”与“变更命令无需确认”合并至同一 `SurfaceCard`（中间加 `Divider`），与“显示工作过程 / 默认折叠工作过程”分组形态一致（`3c9d29a`）。
- [x] **多配色与深浅调节**：`LatchPalette` 新增青黛（默认）、湖水蓝、紫罗兰、琥珀、玫瑰 5 套配色；`LatchColors.resolve(brightness, palette, depth)` 按 0–100% 深浅（默认 50%）调整 HSL 明度并自动选择高对比前景色；`AppSettings` 持久化 `palette`/`paletteDepth`，`LatchApp` 按设置实时构建明暗主题；深浅滑杆 10 档并同步配色色板与主题（`3c9d29a`）。
- [x] **独立“外观”子页面**：新增 `AppearancePage`，集中放置外观主题切换、配色方案选择、配色深浅滑杆与液态玻璃开关；设置主页增加“外观”入口并从主页移除主题切换与液态玻璃卡片；更新设置/宿主/外观/主题测试（`3c9d29a`）。
- [x] **版本配置**：`pubspec.yaml` 更新为 `1.1.11+1023`，`AppInfo.version` fallback 同步为 `1.1.11`；Commit `7ccda9a`。
- [x] **本地验证**：`flutter analyze` 无问题；Flutter `flutter test` 119 passed；Rust `cargo test --locked` 79 passed；`cargo check --locked` 通过；`git diff --check` 干净。未执行本地 `flutter build apk`/Gradle。
- [x] **发布验收**：Run `49783354392`（run #23，commit `7ccda9a`）全绿；自动发布 GitHub Release `v1.1.11`。下载 APK 验证 SHA-256 `eea140259b8ffe2d4a7857130069408ffa1ec161ffb8a89492968a081ca68630` 与 `app-release.apk.sha256` 及 GitHub asset digest 一致；manifest 为 versionName `1.1.11` / versionCode `1023` / 包名 `com.latch.latch`；APK v2 签名证书 SHA-256 与生产证书一致；包含 `ConnectionKeepAliveService`、前台服务/WAKE_LOCK 权限、透明应用内图标（SHA-256 `942ffefb501c535f6bd4d4828421ae6e12ec9b1ca3dc53202b957e0468075cd6`）与 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。

---

## Step 20：v1.2.0 开源发布前 P0/P1/P2 修复

- [x] **P0-01 许可证**：新增根目录 `LICENSE`（Apache License 2.0，Copyright 2026 赵泽玮）与 `NOTICE`（声明 Cargokit 第三方 MIT/Apache-2.0 及原创品牌资产范围），README 增加许可证与版权章节。
- [x] **P0-02 旧签名与历史清理**：生成仓库外新内测签名密钥（PKCS12，SHA-256 指纹 `5B:11:59:99:CF:24:83:63:BD:24:F3:70:FA:FD:99:21:EE:A4:91:86:AB:AE:11:0D:D5:FF:F8:DB:D8:5D:7B:33`），私钥与口令保存于 `/home/ubuntu/secure/latch-internal-signing/` 及备份，写入 GitHub Actions Secrets（`LATCH_INTERNAL_*`）；删除 `android/app/ci-debug.p12`；Gradle 与 CI 改为从 Secrets 注入内测/正式签名，正式分支缺少生产签名直接失败，PR 使用一次性临时签名；新增 `docs/SIGNING_MIGRATION.md` 说明旧共享签名（`v1.1.5` 及更早）风险与卸载重装迁移步骤；使用 `git filter-branch` 重写全部历史（含 `master`、全部标签、`feat/product-website`、`feat/ui-polish-flclash` 分支），所有本地/远端分支与标签验证不含旧签名对象；强制推送 `master`、全部标签及历史分支；撤下全部 17 个历史 Release 的 34 个 APK/校验资产并追加安全/迁移提示；重写前完整仓库 bundle 备份保存在 `/home/ubuntu/latch-pre-history-rewrite-20261216.bundle`。
- [x] **P1-01 APK ABI 与安装崩溃**：Gradle `defaultConfig.ndk.abiFilters` 限定 `arm64-v8a` 且 `packaging.jniLibs.excludes` 排除其他 ABI 目录；新增 `tool/verify_apk_native_libs.sh` 校验 ABI 目录集合仅 `arm64-v8a` 且 `libflutter.so`/`libapp.so`/`liblatch_core.so`/`libdartjni.so` 齐全非空；CI `test` job 增加完整/混合/缺失 ABI 三个合成样本的负向门禁，`build-android` 使用脚本校验正式 APK 并 `aapt` 核对 `native-code: 'arm64-v8a'`。
- [x] **P1-02 / P2-02 后台保活超时与状态同步**：`ConnectionKeepAliveService` 实现 Android 15+ `onTimeout(startId, fgsType)`，记录超时标记并 `stopSelf()` 释放唤醒锁/移除通知；`MainActivity` 增加 `getStatus`/`clearTimeout`、Android 13+ `POST_NOTIFICATIONS` 权限请求与前台服务启动异常回传；`ConnectionKeepAliveScope` 区分 `MissingPluginException` 与真实失败（失败不确认、提示并在状态变化/回前台重试）、回前台查询超时并提示、自动重启保活；新增设置页“后台保持连接”开关（默认开启并持久化），README 注明 Android 15+ `dataSync` 6 小时限制。
- [x] **P1-03 Agent 写回执与防重**：`AgentPtyCommand::Input/Resize` 携带 `oneshot` 回执，PTY 实际写入/窗口调整成功或失败回传；`SessionActor` 对输入/尺寸等待回执并设 15 秒总超时；Dart 发送与审批记录附着内请求状态、禁止重复提交（允许编辑草稿）、仅在同代次/同附着/同文本条件下清理草稿或审批，失败保留状态并提示，旧回执不影响新会话；成功语义为“写入 PTY 通道”而非远端执行完成。
- [x] **P1-04 PTY 附着/输入非阻塞与超时**：`AttachAgent` 改为后台任务 + 请求 ID/代次事件回传，整个开通道/PTY/exec 流程 15 秒超时；`SendAgentInput`/`ResizeAgent` 移出 Actor 主循环并支持超时/取消；投递/附着/切换/断线时中止 pending 任务并回复错误，迟到结果按 generation/attachmentId 丢弃；Agent 页错误条新增“重试附着”入口。
- [x] **P1-05 主机配置/指纹/凭证一致性**：`HostListController` 所有保存/删除/指纹更新进入串行队列并基于最新列表操作；`HostProfile` 增加 `credentialRef`，凭证写入 `latch.credential.v2.<hostId>.<ref>` 版本化键，先写新凭证再写主机列表、列表失败清理新凭证回滚；删除先写主机列表再清理凭证（删除失败进入 `latch.credential.cleanup.v1` 队列下次加载重试）；旧 `latch.credential.v1` 自动复制迁移为新引用并保留 `latch.hosts.v1.migration-backup` 备份；`HostConnectionController` 连接时解析最新持久化主机配置并使用对应 credentialRef；HostsPage 在保存/删除期间禁用对应主机按钮与批量连接入口。
- [x] **P2-01 配色可读性**：`LatchColors.resolve` 改为按实际前景/背景计算 WCAG 对比度（`onAccent` 取更高对比色，强调色 HSL 明度在失败时按明暗方向二分收敛至 4.55:1 安全阈值），覆盖 `background/surface/surfaceRaised/accentSoft` 与按钮前景；新增矩阵测试遍历 5 套配色×明暗模式×11 档深浅（0–100%），全部满足 WCAG AA 4.5:1 且保留配色差异。
- [x] **P2-03 命令排队上限与总超时**：新增 `MAX_PENDING_EXEC_TASKS = 16` 待执行队列信号量；`acquire_exec_slot` 在并发槽满时申请队列许可，超限返回 `command queue is busy; retry later`；命令请求在 `spawn_exec` 接收时生成 `started/deadline`，`execute_command_until` 与排队等待共用该截止时间，排队超时返回明确超时错误；新增队列上限/释放与排队计入超时测试。
- [x] **P2-04 README 首屏重构与实际截图**：5 张实际应用截图脱敏公网主机地址为文档示例 `203.0.113.10:30120` 后保存于 `docs/screenshots/`；README 首屏新增截图、支持平台/仅 `arm64-v8a`、发布状态与最新下载、`sha256sum`/`apksigner` 校验、首次连接步骤、已知限制；历次构建号/commit/APK SHA-256 迁移记录移至 `CHANGELOG.md`，README 链接贡献/安全/变更日志/迁移说明。
- [x] **P2-05 贡献与安全入口**：新增 `CONTRIBUTING.md`（开发环境、本地检查、PR/提交规范、生成文件与签名密钥红线）与 `SECURITY.md`（支持版本、私密漏洞报告渠道、敏感信息要求、重点范围、已知限制与处理方式）。
- [x] **P2-06 历史审查证据范围**：`CODE_REVIEW.md` 顶部标注历史快照、基线为 Git 历史重写前哈希；24 处本机 `../Android/LatchReview/...` 链接转换为纯文本路径并标注“本机证据”，不发布本机日志/原始截图，当前脱敏截图链接至 `docs/screenshots/` 与 README。
- [x] **P1-01 补充 Android 模拟器默认安装/冷启动烟雾测试**：CI `build-android` 在构建前释放 NDK/Gradle/Cargo/Pub 缓存磁盘空间，启用 KVM 并使用 `reactivecircus/android-emulator-runner@v2`（Android 16 / API 36、x86_64、google_apis、pixel_6）；新增 `tool/smoke_test_android_apk.sh` 以系统默认 ABI 安装（不传 `--abi`）、冷启动 `am start -W -S`、校验首页 UI 文本、20 秒后核对 PID 存活与 Activity 前台、检查 logcat/crash buffer 无致命异常/缺库/Rust panic/RenderFlex 溢出；日志与截图上传 `android-smoke-evidence` Artifact，CI 依赖使用 `flutter pub get --enforce-lockfile`。
- [x] **测试与本地验证**：新增/更新 Flutter 测试覆盖保活超时/重试/开关/权限策略、凭证迁移/故障注入/并发写入、Agent 回执/防重/失败保留/旧回执隔离/重试附着、5 套配色×明暗×11 档深浅 WCAG AA 对比度矩阵；`flutter pub get --enforce-lockfile`、`flutter analyze` 无问题；Flutter `flutter test` 129 passed；Rust `cargo test --locked` 83 passed；`cargo check --locked` 通过；Android XML 与 workflow YAML 解析、`bash -n` 脚本检查通过；`git diff --check` 干净；干净副本克隆验证通过。未执行本地 Gradle 构建。
- [x] **云端模拟器烟雾测试验证**：临时分支 `v1.2.0-prep` 通过 `workflow_dispatch` 触发 CI Run `49820515621` 全绿（`Rust + Flutter tests` 与 `Build Android arm64 release APK` 均 success）；Android 16 / API 36 x86_64 模拟器按系统默认 ABI 安装内测包 `com.latch.latch.internal`，冷启动 `Status: ok`，首页文本可见，20 秒后 PID 2371 存活且日志无致命异常；上传 `android-smoke-evidence` 与 `latch-android-arm64-release` Artifacts。期间定位并修复 runner 根分区不足与模拟器 hardcoded 7372.80 MB userdata 空间要求：构建后清理 NDK/Gradle/Cargo/Pub/build 及托管 runner 预装 dotnet/ghc/CodeQL 等工具链（可用空间 4.1G→23G），显式设置 `disk-size: 2048M`、`emulator-boot-timeout: 300`，并将清理改为容忍 Gradle 守护进程占用。临时分支随后删除；`master` 推送均为 `[skip ci]`，未触发发布。
- [x] **云端构建与签名验证**：在临时分支 `v1.2.0-prep` 通过 `workflow_dispatch` 触发 CI Run `49800551563`：Rust + Flutter tests 与 Build Android arm64 release APK 均成功（首次 Run `49797843266` 仅因新增 `aapt` 校验只读取首行而失败，已改为读取完整 badging 并增加证书指纹核对）；CI 证明新内测签名 Secrets 注入、新内测证书指纹校验、Kotlin 前台服务 `onTimeout` 编译与 `tool/verify_apk_native_libs.sh` 校验均通过；临时分支已删除且 `master` 推送因 HEAD `[skip ci]` 未触发误发布。
- [x] **v1.2.0 正式发布与验收**：`pubspec.yaml` 升级为 `1.2.0+1031`、`AppInfo` fallback 同步为 `1.2.0`（Commit `876f542`），本地 `flutter pub get --enforce-lockfile`/`flutter analyze`/`flutter test` 129 passed/`cargo test --locked` 83 passed/`cargo check --locked` 通过；推送 `master` 触发 CI Run `49825746934`（#31）全绿，`Configure signing channel` 选择 `production`，`aapt` 核对 `com.latch.latch` / versionCode `1031` / versionName `1.2.0` / `native-code: arm64-v8a`，`apksigner` 证书指纹与生产证书一致；Android 16 / API 36 模拟器默认安装冷启动烟雾测试通过（PID `2306` 存活 20 秒、首页可见、无致命日志）；自动创建 GitHub Release `v1.2.0`（资产 `app-release.apk` SHA-256 `05b525fc5f3b09762a34d5a7da3f841ac942adfa18ac922c6a5b6bb8b044b983` 与 `app-release.apk.sha256`），下载校验通过；Tag `v1.2.0` 指向 `876f542`；用户确认真机验收已完成，仓库已开源（PUBLIC、Apache-2.0）；历史 Release 资产仍为 0。

## Step 21：合并官网与工作台 UI 分支，发布 v1.2.1

- [x] **分支合并**：检查 `feat/product-website`（仅新增 `website/`）与 `codex/app-ui`（工作台 UI、测试与文档）改动无文件重叠后，分别通过 `--no-ff` 干净合并到 `master`（合并提交 `f38387d`、`36187d0`）。
- [x] **本地验证**：`flutter pub get --enforce-lockfile` 通过；`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 131 passed；`cargo test --manifest-path rust/Cargo.toml --locked` 83 passed；`cargo check --manifest-path rust/Cargo.toml --locked` 通过；`git diff --check` 干净。
- [x] **v1.2.1 正式发布**：`pubspec.yaml` 升级为 `1.2.1+1032`、`AppInfo` fallback 同步为 `1.2.1`（Commit `35b1309`），推送 `master` 触发 CI Run `49957988662`（#32）全绿；`Configure signing channel` 选择 `production`，`aapt` 核对 `com.latch.latch` / versionCode `1032` / versionName `1.2.1` / `native-code: arm64-v8a`；Android 16 / API 36 模拟器默认安装冷启动烟雾测试通过（PID `2254` 存活 20 秒、首页可见、无致命日志）；自动创建 GitHub Release `v1.2.1`（资产 `app-release.apk` SHA-256 `73ac8f44b6d4dbe3995b953a645e0207383ba359895f60cffda0c0dbbf0a4093` 与 `app-release.apk.sha256`），下载校验通过；Tag `v1.2.1` 指向 `35b1309`。

## Step 22：F-Droid 提交前准备（方案 A 可复现构建）

- [x] **版本号单一来源**：`pubspec.yaml` 的 `version: <versionName>+<versionCode>` 同时提供 versionName 与数值 versionCode；Android ARM64 CI 移除 `1000 + github.run_number` 计算，直接解析并校验 APK 版本；`AppInfo` 与 build number 由测试校验一致。
- [x] **工具链与可复现参数固定**：新增 `rust-toolchain.toml` 固定 Rust `1.100.0`，CI 两个 Rust 步骤固定 `dtolnay/rust-toolchain@1.100.0`；Cargokit 读取 `LATCH_RUST_TOOLCHAIN` 并使用版本化工具链；Flutter 保持 `3.50.3`、NDK 保持 `28.2.13676358`；CI 构建导出 `SOURCE_DATE_EPOCH` 为提交时间。
- [x] **F-Droid 未签名构建通道**：`android/app/build.gradle.kts` 新增 `LATCH_FDROID_BUILD=true` 分支，跳过签名配置引用与签名门禁（与 `LATCH_INTERNAL_BUILD=true` 互斥；正式发布仍强制生产签名 Secrets），用于 F-Droid 及可复现重建。
- [x] **Fastlane 商店元数据**：新增 `fastlane/metadata/android/en-US` 与 `zh-CN` 的标题、简述、完整说明、图标、5 张应用截图与 `changelogs/1032.txt`，满足 F-Droid 字符数量限制。
- [x] **可复现配方与维护说明**：新增 `tool/fdroid/build_apk.sh`、`tool/fdroid/com.latch.latch.yml` 与 `tool/fdroid/README.md`；配方 `Binaries` 指向 GitHub Release `app-release.apk`，`AllowedAPKSigningKeys` 固定生产证书，预构建固定 Flutter/Rust 工具链，构建路径 `/home/runner/work/latch/latch` 与 GitHub Actions 工作区保持一致；配方后续在 Step 23/25 随正式版本同步（当前为 `1.2.3/1034`）；实际提交 MR 前确认对应 tag 已发布。
- [x] **验证与测试**：新增 `test/core/fdroid_metadata_test.dart` 与 `app_info_test` build number 校验；`flutter pub get --enforce-lockfile`、`flutter analyze --no-pub` 无问题；Flutter `flutter test --no-pub` 133 passed；Rust `cargo test --manifest-path rust/Cargo.toml --locked` 83 passed、`cargo check` 通过；workflow/配方 YAML 解析、`bash -n` 脚本检查、fdroiddata `remove_signing_keys` 模拟与 `git diff --check` 通过。未执行本地 Gradle/APK 构建（遵循低配环境红线）；实际 fdroiddata buildserver Docker 构建与可复现比对需在提交 MR 前通过 fdroiddata fork CI 完成。

## Step 23：UI 细节修复、液态玻璃修复与 v1.2.2 发布

- [x] **主机入口与纯图标**：移除首页右下角“添加主机”FAB，在设置页顶部新增“添加主机”入口并复用主机表单，空状态保留首次添加引导；主机首页右上角设置/连接全部按钮与卡片更多菜单去除背景底色，改为纯图标。
- [x] **关于页与导航修复**：关于页新增 GitHub 地址 `https://github.com/lincux0/latch`；`EmptyState` 移除外层灰色光环；`NavigationBar` 叠加层设为透明以消除切换灰影；选中胶囊改为按完整页签宽度对齐，监控/命令台/Agent 三页签图标与文字居中。
- [x] **液态玻璃修复**：`LiquidGlass` 默认模糊提高到 26，亮色渐变透明度降为 0.58/0.34、暗色降为 0.50/0.26，并增强高光描边；补充透明度与实时模糊测试。
- [x] **本地验证**：`flutter pub get --enforce-lockfile`、`flutter analyze --no-pub` 无问题；Flutter `flutter test --no-pub` 136 passed（新增设置添加主机、单层空状态与液态玻璃透明度测试）；Rust `cargo test --locked` 83 passed、`cargo check` 通过；YAML/Bash/`git diff --check` 通过。未执行本地 Gradle/APK 构建。
- [x] **v1.2.2 正式发布**：`pubspec.yaml` 升级为 `1.2.2+1033`、`AppInfo` fallback 同步为 `1.2.2`（Commit `18b810c`）；F-Droid 配方与 Fastlane `1033` 更新日志同步到 `v1.2.2` 并随发布提交进入 tag；推送 `master` 触发 CI Run `49978735442`（#33）全绿，`Configure signing channel` 选择 `production`，`aapt` 核对 `com.latch.latch` / versionCode `1033` / versionName `1.2.2`，Android 16 / API 36 模拟器烟雾测试通过（PID `2337` 存活 20 秒、首页可见、无致命日志）；自动创建 Release `v1.2.2`（APK SHA-256 `4872f00d99246691850e428cb5008036ef0017ae850c6fa5b4268b4e97e88b9f`），下载校验通过；Tag `v1.2.2` 指向 `18b810c`，包含 F-Droid 准备提交 `76daa9c`、`0aaba47` 与 UI 提交 `56e9d46`。

## Step 24：官网 APK 下载迁移至 Cloudflare R2 自定义域名

- [x] **R2 Bucket 与对象**：Cloudflare 账号内创建 `latch-downloads` Bucket，上传 `downloads/app-release.apk`（v1.2.2，24,298,296 字节，`application/vnd.android.package-archive`、`Content-Disposition: attachment`、`Cache-Control: public, max-age=86400`）与 `downloads/app-release.apk.sha256`（`text/plain; charset=utf-8`、`Cache-Control: public, max-age=3600`）。
- [x] **自定义域名与缓存**：绑定 R2 自定义域名 `dl.latchapp.top`（自动创建 proxied CNAME → `public.r2.dev` 并签发证书），创建 `http_request_cache_settings` Cache Rule 对 `dl.latchapp.top/downloads/*` 启用 24 小时边缘缓存（TTL 遵循源站，浏览器缓存遵循源站）；验证 IPv4/IPv6 均返回 200、GET 边缘缓存命中 `HIT`。
- [x] **官网链接切换**：中英文官网“下载 APK”与“SHA-256”按钮改为 `https://dl.latchapp.top/downloads/app-release.apk?v=1.2.2` 与 `...apk.sha256?v=1.2.2`，保留本机 `/var/www/latchapp.top/downloads/` 备份；完整下载文件大小 24,298,296 字节、SHA-256 `4872f00d99246691850e428cb5008036ef0017ae850c6fa5b4268b4e97e88b9f` 与 Release 一致；公网主站经 Cloudflare 代理返回 200。

## Step 25：主机卡片/导航/玻璃精修、Agent Markdown 与自动重附着、检查更新（v1.2.3）

- [x] **主机卡片与地区标签**：取消 VPS 卡片玻璃效果，改用 `SurfaceCard` 实心浮岛卡片；去除左上角服务器图标背景色与底部“进入控制台/断开连接”按钮；已连接卡片任意区域可点击进入控制台，“断开连接”移入右上角更多菜单；通过 `HostGeoLookup`（`ipwho.is`，`lang=zh-CN`）解析公网 IP/域名属地并在状态胶囊行显示国旗 + 国家/地区标签，失败静默隐藏。
- [x] **导航、玻璃与下拉菜单**：底部导航内容区统一内缩 6dp，选中胶囊到外层 Dock 四边边距一致（按完整页签宽度/高度定位）；`LiquidGlass` 透明度降至亮色 0.44/0.20、暗色 0.36/0.16，仅保留在导航与输入区；全局 `PopupMenuTheme` 与所有 `PopupMenuButton` 设置 `elevation: 0`/透明阴影/透明染色，命令台 `DropdownButton` 设置 `elevation: 0`，去除展开瞬间及展开后的灰色虚影。
- [x] **Agent Markdown 与自动重新附着**：对话渲染新增 GFM 表格（列对齐与横向滚动）、带语言标签的围栏代码块（` ``` `/`~~~`）、行内代码、任务列表、删除线及下划线强调；新增 `AppLifecycleListener.onResume`：仅在“后台保持连接”开启且存在未附着会话时，等待 `reconnectActiveHosts` 完成并确认连接后自动重新附着，关闭开关时不触发，原有重试附着/刷新逻辑保留。
- [x] **检查更新与 GitHub 按钮**：设置页新增“检查更新”入口，读取 `https://latchapp.top/version.json` 并比较版本；有更新时弹出窗口显示说明与下载进度，下载 APK 到应用缓存，Kotlin 原生层校验 SHA-256 后通过 `FileProvider` 调起 Android 系统安装器，首次需授权安装未知应用并在返回后自动继续安装；关于页默认隐藏 GitHub URL，改为“访问”按钮通过系统浏览器打开仓库。
- [x] **本地验证**：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 145 passed（新增地区解析/国旗、卡片整卡点击与菜单断开、导航 6dp 四边距、玻璃透明度范围、下拉菜单零 elevation、Markdown 表格/代码块/任务列表、前台恢复自动重新附着开关、检查更新下载/安装/权限返回流程与版本比较测试）；未修改 Rust，未执行本地 Gradle/APK 构建（遵循低配环境红线）。
- [x] **v1.2.3 正式发布**：`pubspec.yaml` 升级为 `1.2.3+1034`、`AppInfo` fallback 同步为 `1.2.3`（Commit `c78621f`）；F-Droid 配方与 Fastlane `1034` 中英文更新日志同步；`master` 推送触发 CI Run `50011540509` 全绿，`Resolve version` 解析 `1.2.3 (versionCode 1034)`，`Configure signing channel` 选择 `production`，`aapt`/`apksigner` 核对 `com.latch.latch` / versionCode `1034` / versionName `1.2.3` 与生产证书，Android 16 / API 36 模拟器烟雾测试通过（PID `2293` 存活 20 秒、首页可见、无致命日志）；自动创建 Release `v1.2.3`，APK `24,626,912` 字节、SHA-256 `74d4c98f594339ae1e06b593762c6748cb9c9c421b4aedb5caeba61606f7583d`；Tag `v1.2.3` 指向 `c78621f`，Release 说明已更新。
- [x] **官网/R2 同步**：上传 v1.2.3 APK 与 `.sha256` 至 R2 `latch-downloads/downloads/`，公网完整下载文件大小与 SHA-256 与 Release 一致；本机 `/var/www/latchapp.top/downloads/` 同步备份；官网中英文页面下载链接切换为 `?v=1.2.3` 并部署；新增 `website/version.json`（version `1.2.3`、versionCode `1034`、apkUrl、sha256、notes）并部署到 `https://latchapp.top/version.json`，公网返回 200 且内容校验一致。

## Step 26：自更新合规提示（策略 A）与 v1.2.4 发布

- [x] **F-Droid 自更新合规（策略 A）**：`_UpdateDialog` 在版本说明下方新增醒目提示，明确说明继续操作将从官网下载安装包并绕过 F-Droid 的更新检查，建议 F-Droid 用户改用 F-Droid 客户端更新；取消按钮改为“暂不更新”、继续按钮改为“仍从官网更新”，两者均为 44dp 高按钮、同等易点；只有点击“仍从官网更新”后才调用下载与安装，单纯检查更新不下载任何文件。
- [x] **测试**：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 146 passed（新增更新提示文案、按钮文案及点击“暂不更新”不触发下载/安装的组件测试）；`test/core/fdroid_metadata_test.dart` 通过；使用 fdroidserver 2.4.6 运行 `fdroid readmeta` 与 `fdroid lint com.latch.latch` 通过。
- [x] **v1.2.4 正式发布**：`pubspec.yaml` 升级为 `1.2.4+1035`、`AppInfo` fallback 同步为 `1.2.4`（Commit `2be5511`）；F-Droid 配方与 Fastlane `1035` 中英文更新日志同步，配方 `commit` 更新为完整 64 位发布提交哈希 `2be5511962823b5fba9b5c5f2d48d2ae19ba56fcb5a273fce12289659b8e67b7`；推送 `master` 触发 CI Run `50024062185` 全绿，解析 `1.2.4 (versionCode 1035)`、选择 `production` 渠道、`aapt`/`apksigner` 校验通过；Android 16 / API 36 模拟器烟雾测试通过（PID `2405` 存活 20 秒、首页可见、无致命日志）；自动创建 Release `v1.2.4`，APK `24,626,912` 字节、SHA-256 `ddc92d00662ac174f3b779d6d6e5d8a07bd614f781514242cfe005bc69501e94`；Tag `v1.2.4` 指向 `2be5511`。
- [x] **官网/R2 同步**：上传 v1.2.4 APK 与 `.sha256` 至 R2 并核对公网完整下载 SHA-256；本机 `/var/www/latchapp.top/downloads/` 同步备份；中英文官网切换 `?v=1.2.4`；`website/version.json` 更新为 `1.2.4/1035` 并部署，公网返回 200。
- [x] **F-Droid MR 提交**：创建公开 fork `https://gitlab.com/lincux0/fdroiddata`（id `90427970`），分支 `com.latch.latch` 提交仅包含 `metadata/com.latch.latch.yml`（commit `df52055668acbd952e867976e1fc596a3c791f3e`），创建 Merge Request：`https://gitlab.com/fdroid/fdroiddata/-/merge_requests/62769`（`New app: Latch`，变更 1 个文件、无冲突）。MR 说明中引用现有用户证据（GitHub Releases `v1.2.0`–`v1.2.3` 的 APK/校验文件下载计数，以及官网 R2/CDN 近 7 天来自中国大陆、韩国、澳大利亚等地区的 APK 下载请求）申请公开开发 6 个月政策例外，并说明 `v1.2.4` 自更新弹窗的显式告知与确认流程；本地 `fdroid readmeta`/`fdroid lint` 通过。GitLab fork 因账号身份验证限制无法运行 CI（流水线 `3212202416`/`3212207043` 无 job 失败），已按 MR 模板在 MR 留言请 F-Droid 维护者触发 CI。
- [ ] **MR 关闭与后续**：2026-12-17 维护者 `Licaon_Kter` 关闭 MR !62769，留言 `app is not ready, see Policy Quality point 6`（公开活跃开发至少 6 个月；现有用户下载证据例外未获接受）；另提及截图路径（仓库 `v1.2.4` tag 已包含 `fastlane/metadata/android/en-US/images/phoneScreenshots/1.jpg`–`5.jpg`，重提时可在 MR 说明中明确说明）。仓库 2026-12-15 公开，正常最早 **2027-06-15** 满足期限；届时保留/更新 `lincux0/fdroiddata` 分支 `com.latch.latch`，以最新正式版本配方重新提交 MR 并请维护者触发 CI。

## Step 27：AtomGit 国内镜像仓库与官网双下载入口

- [x] **AtomGit 仓库与认证**：使用 AtomGit 用户令牌创建公开镜像仓库 `https://atomgit.com/qq_47968354/latch`（id `11634836`，默认分支 `master`），仓库说明标注为 GitHub 源码镜像；通过 Git HTTPS（浏览器 User-Agent）同步源码快照提交 `6e8f6a5`，并将 tag `v1.2.4` 指向该快照。
- [x] **Release 附件**：创建 `v1.2.4` Release，上传 `app-release.apk`（24,626,912 字节）与 `app-release.apk.sha256`；从 OVH 直传 `file.gitcode.com` 仅约 9KB/s 会超时，改用临时 Cloudflare Worker 从 R2 拉取并中转上传（约 6 秒完成），上传后立即删除临时 Worker 与路由并确认 R2 主源正常。
- [x] **直链验证**：匿名访问 `https://atomgit.com/qq_47968354/latch/releases/download/v1.2.4/app-release.apk` 返回 HTTP 200、`Content-Type: application/vnd.android.package-archive`、24,626,912 字节，完整下载 SHA-256 为 `ddc92d00662ac174f3b779d6d6e5d8a07bd614f781514242cfe005bc69501e94`，与官方主源一致；校验文件内容一致。
- [x] **官网双入口**：中文页底部主按钮改为“国内镜像下载（AtomGit）”，保留“官方直链（dl.latchapp.top）”“发布说明（GitHub）”“SHA-256”链接；英文页主按钮保持官方 `Download APK`，增加 “China mirror (AtomGit)” 链接；FAQ 说明两者文件与 SHA-256 一致；`website/version.json` 的 `apkUrl` 继续指向 Cloudflare R2 官方主源，供应用内检查更新使用。README 中英文下载区与 `tool/fdroid/README.md`/`docs/DEVELOPMENT.md` 同步记录镜像地址与发布同步步骤。

---

## Step 30：P1/P2 审查修复发布（v1.2.5）与官网/R2 同步

- [x] **审查修复内容**：合入 P1/P2 审查修复与 4.3 工程安全硬化——`sed`/`perl`/`awk` 命令风险识别加固、应用内更新强制 64 位 SHA-256 校验、主机公网 IP 属地查询改为默认关闭的隐私开关、监控流断线重订阅与重试、内存详情同时采集 CPU/内存 Top 进程、SSH 待连接可取消与无响应 Agent PTY 回收、OpenCode CLI 探测回退与只读 SQLite/zstd/tmux 加固、Agent 审批按提示类型发送载荷、删除主机清理 `AgentLastViewedStore`、Android `allowBackup="false"` 与敏感页面 `FLAG_SECURE`、PR 临时签名证书校验与 Release 防静默覆盖、固定 `cargo-ndk 4.1.2`。
- [x] **本地验证**：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 152 项全绿；`cargo test --manifest-path rust/Cargo.toml --locked` 86 项全绿；`cargo check --locked` 通过；`test/core/fdroid_metadata_test.dart` 与 `test/core/app_info_test.dart` 通过。
- [x] **v1.2.5 正式发布**：`pubspec.yaml` 升级为 `1.2.5+1036`、`AppInfo` fallback 同步为 `1.2.5`（Commit `18d3233`）；Fastlane `1036` 中英文更新日志同步，F-Droid 配方版本同步为 `1.2.5/1036`、`commit` 指向完整 64 位发布提交 `18d32335b13ca56ddb14d4d136703f615dc0ad885c5aaaad450634c86c6c1330`；推送 `master` 触发 CI Run `50055628317` 全绿，解析 `1.2.5 (versionCode 1036)`、选择 `production` 渠道、`aapt`/`apksigner` 校验通过；Android 16 / API 36 模拟器烟雾测试通过；自动创建 Release `v1.2.5`，APK `24,737,684` 字节、SHA-256 `c44ec76e4ceb3fe8c0cee93963f20a50b571316affcdd184ec841c510b1d2de3`；Tag `v1.2.5` 指向 `18d3233`。
- [x] **官网/R2 同步**：上传 v1.2.5 APK 与 `.sha256` 至 R2 并核对公网完整下载 SHA-256 与大小；本机 `/var/www/latchapp.top/downloads/` 同步备份；中英文官网切换 `?v=1.2.5` 与 AtomGit `/v1.2.5/` 链接；`website/version.json` 更新为 `1.2.5/1036` 并部署，公网返回 200 且内容校验一致。
- [x] **AtomGit 国内镜像同步**：同步源码快照 `06dfe04` 与 tag `v1.2.5`，创建 Release `v1.2.5` 并通过临时 Cloudflare Worker 从 R2 中转上传 `app-release.apk`（24,737,684 字节）与 `app-release.apk.sha256`，上传后删除临时 Worker 与路由；删除旧 `v1.2.4` 附件（只保留最新版本）；匿名直链返回 HTTP 200、`Content-Type: application/vnd.android.package-archive`、24,737,684 字节，完整下载 SHA-256 `c44ec76e4ceb3fe8c0cee93963f20a50b571316affcdd184ec841c510b1d2de3` 与官方主源一致。

---

## Step 31：命令台流式输出、关于页检查更新与 v1.2.6

- [x] **命令台实时输出与终端清洗**：Rust 新增 `CommandStreamEvent` 与 `execute_command_stream`（FRB 生成 Dart `Stream<CommandStreamEvent>`），`exec.rs` 在读取 SSH 通道时按 512KB 总上限实时推送 stdout/stderr 分块，`SessionActor` 通过 `spawn_exec_stream` 复用执行队列与超时控制；Dart 命令台立即插入“运行中”卡片、增量 UTF-8 解码、约 50ms 节流刷新并自动滚动到底部；新增 `TerminalOutputBuffer` 处理 `\r` 覆盖、退格、制表符、ANSI CSI/OSC 控制序列（进度条、光标隐藏/移动、清行/清屏、颜色、标题/超链接），最终仍保留原始输出用于转交 Agent 与历史字节统计。
- [x] **关于页检查更新**：将“检查更新”入口与更新弹窗从设置页迁移到关于页（版本号下方），设置页移除该入口并更新“关于”副标题；保留最新版本提示、F-Droid 绕过提示、显式确认、SHA-256 校验、下载进度、权限返回自动继续安装与失败重试逻辑。
- [x] **底部导航与工作过程图标**：底部导航栏高度 72→80dp，选中胶囊高度收窄为导航栏的 80% 并上下居中；Agent 工作过程左侧图标去掉圆角方块底色，仅保留线性图标，展开详情左缩进同步调整。
- [x] **本地验证**：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 162 项全绿（新增 `TerminalOutputBuffer` 7 项、命令台实时流式与失败清理、关于页检查更新入口、工作过程无背景图标断言）；`cargo test --manifest-path rust/Cargo.toml --locked` 86 项全绿；`cargo check --locked` 通过；`test/core/fdroid_metadata_test.dart` 与 `test/core/app_info_test.dart` 通过。
- [x] **v1.2.6 正式发布**：`pubspec.yaml` 升级为 `1.2.6+1037`、`AppInfo` fallback 同步为 `1.2.6`（Commit `62ba174`）；Fastlane `1037` 中英文更新日志同步，F-Droid 配方版本同步为 `1.2.6/1037`、`commit` 指向完整 64 位发布提交 `62ba174c414c5bd35ff9800ff48f1357faeb2eb657670fcb6e9278f43b9aee1a`；推送 `master` 触发 CI Run `50069567445` 全绿，解析 `1.2.6 (versionCode 1037)`、选择 `production` 渠道、`aapt`/`apksigner` 校验通过；Android 16 / API 36 模拟器烟雾测试通过；自动创建 Release `v1.2.6`，APK `24,803,764` 字节、SHA-256 `b9617b43234926547e17b8fc4281544f871393b6d7095c22fea3ca7c36a10d4b`；Tag `v1.2.6` 指向 `62ba174`。
- [x] **官网/R2 同步**：上传 v1.2.6 APK 与 `.sha256` 至 R2 并核对公网完整下载 SHA-256 与大小；本机 `/var/www/latchapp.top/downloads/` 同步备份；中英文官网切换 `?v=1.2.6` 与 AtomGit `/v1.2.6/` 链接；`website/version.json` 更新为 `1.2.6/1037` 并部署，公网返回 200 且内容校验一致。
- [x] **AtomGit 国内镜像同步**：同步源码快照 `f69873e` 与 tag `v1.2.6`，创建 Release `v1.2.6` 并通过临时 Cloudflare Worker 从 GitHub Release 中转上传 `app-release.apk`（24,803,764 字节）与 `app-release.apk.sha256`，上传后删除临时 Worker 与路由；删除旧 `v1.2.5` 附件（只保留最新版本）；匿名直链返回 HTTP 200、`Content-Type: application/vnd.android.package-archive`、24,803,764 字节，完整下载 SHA-256 `b9617b43234926547e17b8fc4281544f871393b6d7095c22fea3ca7c36a10d4b` 与官方主源一致。

---

## Step 32：后台监控修复、扁平导航、主机国旗与延迟状态（v1.2.7）

- [x] **后台监控恢复**：Rust `MONITOR_EXEC_TIMEOUT` 5s→10s，`MonitorState` 增加连续失败计数，仅连续 3 次失败才向 UI 推送错误；连接关闭时仅 `mark_lost` 触发重连、不广播原始超时错误；`PROBE_TIMEOUT` 800ms→3s；Dart `MonitorPage` 增加 `AppLifecycleListener`，回到前台且连接已连接时若流出错、关闭或采样过期自动重订阅；Android `ConnectionKeepAliveService.onStartCommand` 再次确保 `PARTIAL_WAKE_LOCK` 持有。
- [x] **底部导航整体扁平化**：`NavigationBar` 高度 80→64dp，选中胶囊高度为导航栏等高（`heightFactor: 1`），与外部 Dock 上下左右均保持 6dp 边距。
- [x] **关于页检查更新样式**：`_CheckUpdateTile` 改为 `text.bodyMedium` 单行标题并移除“当前版本”副标题，保持与关于页其他行一致。
- [x] **主机卡片国旗与延迟**：开启“显示主机地区”且解析成功时，卡片左上角显示无背景国旗 emoji 替代服务器图标，未开启或解析失败仍显示服务器图标；移除原地区标签胶囊；首页每 2 秒调用 `refreshHandshakeLatency` 更新已连接主机最后一次 SSH 握手延迟；延迟标签按 >5000ms 橙色、2000-5000ms 灰色、≤2000ms 绿色显示。
- [x] **本地验证**：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 165 项全绿（新增监控前台恢复重订阅、延迟刷新与颜色阈值、主机地区国旗/服务器图标切换等断言）；`cargo test --manifest-path rust/Cargo.toml --locked` 87 项全绿；`cargo check --locked` 通过；`test/core/fdroid_metadata_test.dart` 与 `test/core/app_info_test.dart` 通过。
- [x] **v1.2.7 正式发布**：`pubspec.yaml` 升级为 `1.2.7+1038`、`AppInfo` fallback 同步为 `1.2.7`（Commit `89e8bc7`）；Fastlane `1038` 中英文更新日志同步，F-Droid 配方版本同步为 `1.2.7/1038`、`commit` 指向完整 64 位发布提交 `89e8bc7988abfd5eef1ba09275754cad08bb3f3d3ecaf29944889dd7e1155739`；推送 `master` 触发 CI Run `50078951230` 全绿，解析 `1.2.7 (versionCode 1038)`、选择 `production` 渠道、`aapt`/`apksigner` 校验通过；Android 16 / API 36 模拟器烟雾测试通过；自动创建 Release `v1.2.7`，APK `24,803,460` 字节、SHA-256 `f57718b914bafe551a1faca6ce5e325cc7a7fdbdf039b647bf6fd7aaeff02880`；Tag `v1.2.7` 指向 `89e8bc7`。
- [x] **官网/R2 同步**：上传 v1.2.7 APK 与 `.sha256` 至 R2 并核对公网完整下载 SHA-256 与大小；本机 `/var/www/latchapp.top/downloads/` 同步备份；中英文官网切换 `?v=1.2.7` 与 AtomGit `/v1.2.7/` 链接；`website/version.json` 更新为 `1.2.7/1038` 并部署，公网返回 200 且内容校验一致。
- [x] **AtomGit 国内镜像同步**：同步源码快照 `c56f7d8` 与 tag `v1.2.7`，创建 Release `v1.2.7` 并通过临时 Cloudflare Worker 从 GitHub Release 中转上传 `app-release.apk`（24,803,460 字节）与 `app-release.apk.sha256`，上传后删除临时 Worker 与路由；删除旧 `v1.2.6` 附件（只保留最新版本）；匿名直链返回 HTTP 200、`Content-Type: application/vnd.android.package-archive`、24,803,460 字节，完整下载 SHA-256 `f57718b914bafe551a1faca6ce5e325cc7a7fdbdf039b647bf6fd7aaeff02880` 与官方主源一致。

---

## Step 33：首页视觉与交互细节、主机排序与健康状态（v1.2.8）

- [x] **首页图标与导航**：主界面 AppBar Logo 34→42dp；设置与连接全部图标统一 24dp，连接全部改为 `Icons.link_rounded`；底部 `NavigationBar` 高度 64→56dp，Dock 在系统安全区上再上移 24dp，选中胶囊与导航栏等高且到 Dock 四边均为 6dp。
- [x] **模糊过渡与设置样式**：新增 `BlurredEdgeFade` 组件，命令台与 Agent 内容区顶部增加 92dp、sigma 16 的模糊渐隐过渡；所有设置开关改为 `CompactSwitchListTile`（`Switch` 纵向缩放 0.8）；外观页配色 `ChoiceChip` 关闭默认对勾与阴影，选中/未选中统一 8dp 圆点，仅选中项内部增加对勾。
- [x] **主机排序与延迟**：首页使用 `ReorderableListView` + `ReorderableDelayedDragStartListener` 支持长按拖动排序，`HostListController.reorderHosts` 乐观更新并持久化（失败回滚）；握手延迟颜色阈值改为 >5000ms 橙色、2500–5000ms 灰色、≤2500ms 绿色。
- [x] **主机健康状态**：新增 `HostHealth` 模型（CPU >95%、内存 >95%、磁盘 >90% 判为异常）；首页为已连接主机订阅监控指标，在 VPS 卡片底部显示绿色“运行正常”/红色“状态异常”/灰色检测或未知状态；`SurfaceCard` 支持自定义背景色，监控页对异常 CPU/内存/磁盘指标卡片使用淡红色背景。
- [x] **本地验证**：`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 177 项全绿（新增主机健康模型、淡红指标卡片、主机排序持久化、延迟 2500ms 阈值、紧凑开关、配色选中样式、模糊过渡与图标尺寸等测试/断言）；`cargo test --manifest-path rust/Cargo.toml --locked` 87 项全绿、`cargo check --locked` 通过；同步更新 `docs/UI_SPEC.md` 与 `docs/ARCHITECTURE.md`。
- [x] **v1.2.8 正式发布**：`pubspec.yaml` 升级为 `1.2.8+1039`、`AppInfo` fallback 同步为 `1.2.8`（Commit `bedaca8`）；Fastlane `1039` 中英文更新日志同步，F-Droid 配方版本同步为 `1.2.8/1039`、`commit` 指向完整 64 位发布提交 `bedaca883d16bf5b64cbca987c3c9246b139550f9897c2bb2b32b7d83e5e51c4`；推送 `master` 触发 CI Run `50204290692` 全绿，解析 `1.2.8 (versionCode 1039)`、选择 `production` 渠道、`aapt`/`apksigner` 校验通过；Android 16 / API 36 模拟器烟雾测试通过；自动创建 Release `v1.2.8`，APK `24,869,300` 字节、SHA-256 `89a1be71258ca46b8722bb5803f41de2850e82122b844fe53cb6474544d2ad85`；Tag `v1.2.8` 指向 `bedaca8`。
- [x] **官网/R2 同步**：上传 v1.2.8 APK 与 `.sha256` 至 R2 并核对公网完整下载 SHA-256 与大小；本机 `/var/www/latchapp.top/downloads/` 同步备份；中英文官网切换 `?v=1.2.8` 与 AtomGit `/v1.2.8/` 链接；`website/version.json` 更新为 `1.2.8/1039` 并部署，公网返回 200 且内容校验一致。
- [x] **AtomGit 国内镜像同步**：同步源码快照 `d2c7581` 与 tag `v1.2.8`，创建 Release `v1.2.8` 并通过临时 Cloudflare Worker 从 GitHub Release 中转上传 `app-release.apk`（24,869,300 字节）与 `app-release.apk.sha256`（首次路由传播返回 401 后重试成功），上传后删除临时 Worker 与路由；删除旧 `v1.2.7` 附件（只保留最新版本）；匿名直链返回 HTTP 200、`Content-Type: application/vnd.android.package-archive`、24,869,300 字节，完整下载 SHA-256 `89a1be71258ca46b8722bb5803f41de2850e82122b844fe53cb6474544d2ad85` 与官方主源一致。

---

## Step 34：1.2.9 界面细节调整

- [x] **主机卡片健康标签同行**：`HostCard` 将健康状态 `PillBadge` 移入系统标签与延迟标签所在的 `Wrap`，移除底部独立 `Align` 行。
- [x] **发送按钮缩小**：共享 `ConsoleInputBar` 发送按钮由 44dp 调整为 36dp（最小尺寸 36×36），箭头图标 20→18、忙碌指示器 16→14，命令台与 Agent 同步生效。
- [x] **底部导航胶囊突出**：选中胶囊 `ShapeDecoration` 增加主题色细描边与柔和主题色投影，保持 56dp 高度及四边 6dp 边距。
- [x] **详情页状态图标化**：`HostWorkspacePage` 右上角状态标签移除文字，仅保留 `StatusPulseDot`，通过 `Tooltip` 与语义标签保留状态说明（`workspace-connection-status`）。
- [x] **设置开关恢复默认**：设置页与外观页全部 `CompactSwitchListTile` 改回标准 `SwitchListTile`，删除 `compact_switch_list_tile.dart`，测试改为断言默认比例。
- [x] **本地验证**：`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 177 项全绿（更新详情页状态图标化、输入栏发送按钮 36dp 与开关恢复默认比例等测试断言，主机健康标签同行布局沿用既有断言）；`cargo test --manifest-path rust/Cargo.toml --locked` 87 项全绿、`cargo check --locked` 通过；同步更新 `docs/UI_SPEC.md` 与 `docs/ARCHITECTURE.md`。
- [x] **v1.2.9 正式发布**：`pubspec.yaml` 升级为 `1.2.9+1040`、`AppInfo` fallback 同步为 `1.2.9`（Commit `3c35490`）；Fastlane `1040` 中英文更新日志同步，F-Droid 配方版本同步为 `1.2.9/1040`、`commit` 指向完整 64 位发布提交 `3c3549082ad64e05632e58c9e572f1403e316111946185207881198107f2be17`；推送 `master` 触发 CI Run `50210518587` 全绿，解析 `1.2.9 (versionCode 1040)`、选择 `production` 渠道、`aapt`/`apksigner` 校验通过；Android 16 / API 36 模拟器烟雾测试通过；自动创建 Release `v1.2.9`，APK `24,869,300` 字节、SHA-256 `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee`；Tag `v1.2.9` 指向 `3c35490`。
- [x] **官网/R2 同步**：上传 v1.2.9 APK 与 `.sha256` 至 R2 并核对公网完整下载 SHA-256 与大小；本机 `/var/www/latchapp.top/downloads/` 同步备份；中英文官网切换 `?v=1.2.9` 与 AtomGit `/v1.2.9/` 链接；`website/version.json` 更新为 `1.2.9/1040` 并部署，公网返回 200 且内容校验一致。
- [x] **AtomGit 国内镜像同步**：同步源码快照 `be29614` 与 tag `v1.2.9`，创建 Release `v1.2.9` 并通过临时 Cloudflare Worker 从 GitHub Release 中转上传 `app-release.apk`（24,869,300 字节）与 `app-release.apk.sha256`（首次尝试即成功），上传后删除临时 Worker 与路由；删除旧 `v1.2.8` 附件（只保留最新版本）；匿名直链返回 HTTP 200、`Content-Type: application/vnd.android.package-archive`、24,869,300 字节，完整下载 SHA-256 `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee` 与官方主源一致。

---

## 关键设计决策与 FFI 变更记录

| 日期 / 阶段 | 涉及模块 | 决策或变更内容 | 原因说明 |
| :--- | :--- | :--- | :--- |
| Step 0 | `security` / `api` | 将 `ZeroizeOnDrop` 移至内部 `SecretAuth`，`AuthPayload` 保持纯 FFI DTO | 规避 FRB 按值移动字段与 `Drop` 的编译冲突 |
| Step 2 | `ssh` / `api` | `HostConfig` 增加 `known_host_fingerprint`；`execute_command_block` 增加 `confirmed`；新增 disconnect/reconnect/host_fingerprint FFI | 支持 TOFU/指纹阻断、高危确认门禁与前台恢复 |
| Step 2 | `ssh` | `SecretAuth` 仅由 Actor 持有以支持静默重连，手动断开/替换/销毁时 ZeroizeOnDrop，全程无 clone | 兼顾弱网自动重连与凭证内存生命周期 |
| Step 3 | `agent` / `api` | `AgentUiEvent` 增加 `OutputSummary { summary, diff }`；新增 tmux 列表/ensure 与环境探测 FFI | 为辅助视图提供结构化摘要与工作目录会话管理 |
| Step 3 | `agent` | tmux 参数统一 `shell_quote`，PTY 宽度限制 80–100 列，原始轨复用 `throttle::ByteBatchBuffer` | 防止命令注入、保证窄屏可读性并限制 FFI 高频调用 |
| Step 4 | `lib/core`, `lib/features/hosts` | 恢复 `material_ui 1.1.0` 直接依赖用于 Material 组件；建立 OLED 暗色/高对比亮色 Token 体系与通用组件 | 当前 Flutter 3.50 推荐 `material_ui` 且 UI 已实际使用 |
| Step 4 | `hosts` | 主机配置与凭证分键存储；TOFU 指纹在首次握手后拉取展示，信任后持久化、拒绝即断开 | 在不改动 Step 2 FFI 的前提下完成首次信任交互 |
| Step 4 | Git | 仓库迁移为 SHA-256 对象格式（GitHub 远端要求 `object-format=sha256`） | 解决推送到远端时的哈希算法不兼容 |
| Step 5 | `theme` | 默认主题由固定暗色改为 `ThemeMode.system`，跟随系统明暗；保留手动切换与 OLED 暗色/高对比亮色两套主题 | 按用户最新要求适配系统主题 |
| Step 5 | `gateway` / `workspace` | 新增 `HostConsoleGateway` 适配层与主机工作台三页 `IndexedStack` 导航；仅监控 Tab 活跃时保持指标订阅 | 保持 FFI 可测试性、监控按需轮询与三页状态保留 |
| Step 6 | CI / docs | GitHub Actions 采用 `test` + `build-android` 双 job；NDK 经 `sdkmanager` 固定安装 r28c（`28.2.13676358`），Rust 先经 `cargo-ndk --platform 24` 交叉编译，再由 Flutter/Cargokit 构建 arm64 release APK；成功后自动发布 `v1.0.0-build.<run_number>` GitHub Release | 满足云端 arm64 打包与持续 Release 分发要求，避免本地低配机拉起 Gradle |
| Step 7 | `settings` / `monitor` / `api` | 新增 `start_monitor_stream_ms`（毫秒级间隔，clamp 100–60000ms）并保留旧 `start_monitor_stream`；新增 `AppSettings` 持久化采样间隔与回车发送开关；`watchMetrics` 改收 `intervalMs` | 支持 0.5–3.0 秒采样设置并即时生效 |
| Step 7 | `agent` / `api` | 新增 `list_agent_sessions` / `ensure_opencode_tmux_session` FFI 与 `AgentSessionInfo`；新增 `serde_json` 解析 `opencode session list`；摘要分析跳过 tmux 状态栏行 | 解决 Agent 页只显示 tmux 会话、看不到 OpenCode 历史会话的问题 |
| Step 7 | Android / command deck | `MainActivity` 清除 `FLAG_SECURE`；命令输入恢复普通键盘；命令输出默认展开、限高滚动、空输出隐藏 | 满足真机体验修复要求 |
| Step 8 | `agent` | OpenCode 会话探测改为只读查询 `opencode.db`（`session_v2`/`session`，跨项目顶层会话），Python/sqlite3/CLI 多级回退 | `opencode session list` 仅返回当前项目，导致会话检测不全 |
| Step 8 | `settings` / UI | 服务探测新增常用 VPS 服务并过滤未检测项；设置加入快捷动作与变更免确认开关；移除主页/监控页连接信息与首页指纹徽章；内存卡片 Swap 换行；Agent 分段按钮独占一行 | 1.1.0 体验修复 |
| Step 8 | CI / docs | 版本号改为 `APP_VERSION_NAME = 1.1.0` + `versionCode = 1000 + run_number`，Tag 使用 `v${APP_VERSION_NAME}` | 发布 1.1.0 并保持覆盖安装 versionCode 递增 |
| Step 9 | `agent` / `api` | 新增 `load_agent_conversation` FFI 与 `AgentConversationMessage`/`AgentToolCall` 类型，读取 `opencode.db` 结构化消息；Flutter 渲染对话式聊天界面 | 替代抽象的 vt100 摘要，提供接近 OpenCode App 的对话体验 |
| Step 9 | `hosts` / `settings` / `monitor` | 新增 `CredentialVault.readCredentials` 与 `HostConnectionController.connectAll` 单次生物识别并发连接；主题切换移入设置页；首页卡片与监控顶部间距压缩；sing-box 进程/二进制探测 | 满足布局、批量连接与 sing-box 显示需求 |
| Step 10 | `agent` / `api` | `list_agent_sessions` / `load_agent_conversation` / `ensure_agent_tmux_session` 增加 `source` 参数并支持 Claude Code、Codex、Antigravity；`AgentConversationMessage` 增加 `reasoning`，`AgentToolCall` 增加 `detail` | 支持多 Agent 会话浏览、恢复与工作过程展示 |
| Step 10 | `agent_console` / `settings` | Agent 顶部改为 Agent 下拉 + 会话标题（移除多会话胶囊），持久化上次查看会话，新增工作过程显示/折叠设置与圆角行内代码 | 按新交互重构 Agent 界面并改善阅读体验 |
| Step 11 | `ssh` / `hosts` | 新增 `host_handshake_latency_ms` FFI；Rust 在 `attempt_connect` 记录真实建连+认证耗时；Dart 连接/重连完成后回填最近握手延迟 | 避免重连/后台恢复时延迟包含退避等待总时长 |
| Step 11 | `settings` / `hosts` / `monitor` / `agent` | 新增关于页与 AppInfo/图标资源；首页 AppBar 改图标；卡片左右边距一致；服务胶囊最多 2 行隐藏溢出；OpenCode 连续工具调用按轮合并 | 1.1.3 界面与信息整理 |
| Step 12 | `theme` / `widgets` / 四个核心页面 | 洁净室引入 FlClash 风格填充层级、无描边卡片、浮动 Dock/输入坞与大圆角体系，保留原品牌锚点色值与测试固定色值；四个核心页面逐页换肤并保留全部 Key 与业务逻辑 | 提升视觉质感与排版一致性，同时保证零回归 |
| Step 12 | CI / release | 经用户确认将 `APP_VERSION_NAME` 更新为 `1.1.4`（同步 `AppInfo` fallback）；特性分支只产 Artifact 不发布 Release | 保证云端构建版本与关于页一致，待真机验收后合并发布 |
| Step 13 | `agent` / `monitor` / UI | Agent 下拉无阴影、分段切换去外框与底色、输入坞精简；监控跨 Tab 持续采样并动态调整 X 轴时间分度；工作过程按轮次分块并支持逐条展开 | 按真机反馈精修交互与可读性，发布 1.1.5 |
| Step 14 | `ssh` / `api` / `hosts` | 新增 `probe_host_key`/`HostKeyProbe`、连接代次与端点校验、`remove_host_session`、`stop_monitor_stream` 与监控 `subscriptionId`；编辑连接前强制断开 | 满足 TOFU fail-closed、前台恢复不覆盖断开与删除主机回收 |
| Step 14 | `agent` / `api` / `throttle` | Agent attach/detach/resize/send 携带 `attachmentId`，新增 `AgentUiEvent::Attached`；PTY 输出改用 `run_coalescer` 有界队列，Dart 增加增量 UTF-8 解码器 | 保证输入与具体 PTY 绑定、断线可恢复、积压有上限且跨批中文不乱码 |
| Step 14 | `ssh` / `security` | Actor 的长命令与监控任务异步化并受并发信号量/统一截止时间控制；`execute_command` 超时覆盖开通道与 exec 并显式关闭通道；命令风险词法器处理多行/注释/续行 | 避免长任务阻塞断开与输入，关闭命令分级绕过 |
| Step 14 | `android` / CI | 内测与正式渠道分离包名和签名：内测 `com.latch.latch.internal` + 固定内测签名；正式 release 必须提供生产 keystore 环境变量，缺失失败；CI 未配置生产 secrets 时只产内测包且不发布 Release；已配置生产 Secrets 并发布正式签名 `v1.1.6` | 消除仓库公开调试签名被用于正式发布的信任问题，同时保留内测交付 |
| Step 14 | `rust_builder` / CI | Windows 批处理透传 Cargokit 退出码；Gradle 校验目标 ABI 的 `liblatch_core.so`；CI 解包验证核心原生库 | 防止原生编译失败仍产出无法启动的 APK |
| Step 15 | `agent` / `api` | 直接启用已在锁文件中的 `sha2` 计算 tmux 会话名稳定摘要；Agent 探测/对话脚本错误透传与解析错误结果化；截断时减半条数重试 | 解决同后缀/清洗冲突、静默空结果与超限截断 |
| Step 15 | `monitor` / `ssh` | 监控错误通过流错误发送；横轴改用 Rust `timestampMs`，长空档分段断线，窄卡减少刻度并放大字号；在线状态取连接控制器 | 消除旧样本误报在线、静默采样失败与不真实时间轴 |
| Step 15 | `command_deck` / `hosts` / `widgets` | 命令历史 20 条/2MB 预算并淘汰提示；草稿版本保护；表单交互校验；抽屉短视口收起说明且保持子树稳定与聚焦滚动；首页横幅正常流布局、空列表隐藏 FAB、产品自绘启动器/启动图 | 修复 P2 内存、布局、校验与品牌一致性 |
| Step 15 | CI / `pubspec` / `AppInfo` | `pubspec.yaml` 成为唯一版本来源（1.1.7+1019）；CI 解析 versionName 仅覆盖构建号并校验 APK 版本/包名；发布前比对已有标签提交，不同提交拒绝覆盖 | 避免同版本重发错配标签、安装包与关于页版本不一致 |
| Step 16 | `agent` / `api` | `AgentConversationMessage` 增加 `work_items: Vec<AgentWorkItem>`；Python 解析脚本按源数据顺序输出 work，Flutter 按 work 顺序渲染 | 保留“思考/工具”真实时间顺序，避免旧模型先列全部思考后列全部工具 |
| Step 16 | `agent_console` | PTY 增量 UTF-8 解码改为保留 0–3 字节尾部并即时输出完整字符 | 修复 Dart `Utf8Decoder.startChunkedConversion` 缓冲到 close 导致原始终端空白 |
| Step 16 | `monitor` / `command_deck` / 图标 | 监控摘要同行、状态图去 X 轴文字；命令台仅最新输出展开、搜索按钮化、快捷动作去图标；全平台图标由新 SVG 生成 | 按用户视觉与交互要求统一界面、减少噪点并统一品牌图标 |
| Step 17 | `settings` / `hosts` | 新增持久化 `autoConnect`；设置加载完成后主机页按开关自动执行一次 `connectAll` | 支持应用启动自动连接全部主机，同时保留 TOFU 与生物识别门禁 |
| Step 17 | `monitor` / `widgets` | Sparkline 自适应断线阈值（至少 4× 采样间隔/3s，结合中位数）；指标卡固定高度 174；摘要文本 `Flexible` 动态宽度 | 避免采样抖动被误判成长空档断线，并收紧卡片与摘要占位 |
| Step 17 | `widgets` / `workspace` / `agent_console` / `command_deck` | 新增 `LiquidGlass` 与 `ConsoleInputBar`；底部导航高度 72 并接入液态玻璃开关；输入条统一为圆角玻璃条+圆形发送按钮；Agent 输入坞键盘态不再套紧凑变体 | 满足液态玻璃开关、统一输入框样式与键盘展开时布局一致要求 |
| Step 17 | 品牌图标 | 应用内图标改用 `app_icon_mark.svg` 生成的透明加边距 PNG（512×512 RGBA），首页/关于展示尺寸缩小；启动器图标保持完整底板 | 去除应用内图标背景并增大留白边距 |
| Step 18 | `workspace` / `command_deck` / `agent_console` / `monitor` | `Scaffold(extendBody: true)` + 页面内 `Stack` 悬浮输入/审批/导航覆盖滚动内容，列表按悬浮高度预留底部内边距；移除原始终端 UI、快捷键栏、解码器与 `xterm` 依赖 | 去掉底部控件外侧背景使其真正悬浮，并按需求精简 Agent 界面 |
| Step 18 | `hosts` / `widgets` | `HostCard` 使用 `LiquidGlass` 实时模糊卡片并跟随液态玻璃设置；回前台探测健康连接期间保持在线状态，不预置恢复中 | 首页卡片玻璃化，避免后台回前台时健康连接出现无意义中断闪烁 |
| Step 18 | Android / `lifecycle` | 新增 `ConnectionKeepAliveService`（dataSync FGS + 通知 + PARTIAL_WAKE_LOCK）与 `ConnectionKeepAliveScope` MethodChannel 联动，按活跃连接启停 | 应用切到后台时保持 SSH 连接与监控采样持续运行 |
| Step 18 | 品牌图标 | `app_icon.svg` / 新增 `app_icon_foreground.svg` 核心图形缩放 0.72 并重新生成 Android/iOS 全量启动器与启动图资源 | 降低启动器图形占比、增大安全边距 |
| Step 19 | `widgets` / `monitor` | `LiquidGlass` 降低填充 alpha 提升通透度；监控 `GridView` 清零 padding 修复继承空白，指标卡 174→144，关键服务间距 md→xxs | 让玻璃更通透并消除监控页异常大留白、压缩卡片高度 |
| Step 19 | `settings` / `theme` | 设置页合并回车发送与变更免确认同卡；新增 `LatchPalette` 5 套配色、`paletteDepth` 深浅调节与持久化；新增独立 `AppearancePage` 承载主题/配色/深浅/液态玻璃 | 按需求重组设置层级，提供可调多配色主题体验 |
| Step 20 | 许可证 / Android CI / 签名 | 新增 Apache-2.0 LICENSE/NOTICE；移除仓库内 `ci-debug.p12`，内测与正式签名均改为 CI Secrets 注入；新增签名迁移公告与历史清理计划 | 满足 v1.2.0 开源前许可与供应链安全要求 |
| Step 20 | Android 打包 / 保活 | 限定/过滤仅 `arm64-v8a` 并新增 APK ABI 完整性门禁；实现 `dataSync` FGS `onTimeout`、通知权限请求、状态同步与后台保活设置开关 | 修复默认安装 x86_64 崩溃并满足 Android 15+ 保活时限要求 |
| Step 20 | `agent` / `ssh` / UI | PTY 写入回执 + 15 秒超时；附着/输入/Resize 后台化与取消；Actor 代次/附着隔离；UI 防重复提交、失败保留与重试附着 | 解决入队即成功、重复提交与主循环阻塞问题 |
| Step 20 | `hosts` / `security` | 主机列表变更串行化；凭证版本化引用 + 迁移备份 + 发放回滚/删除清理队列；保存/删除期间禁用主机操作 | 保证配置、指纹与凭证一致性及异常恢复能力 |
| Step 20 | 发布 / 版本 | `pubspec.yaml` 升级为 `1.2.0+1031`、`AppInfo` fallback 同步为 `1.2.0`；`master` 推送触发 Run `49825746934`（#31）自动发布 `v1.2.0`（versionCode `1031`） | 完成开源后正式发布并校验下载资产与生产签名 |
| Step 20 | `theme` | `LatchColors.resolve` 按实际前景/背景对比度选择 `onAccent` 并二分收敛配色明度；新增 5×2×11 对比度矩阵测试 | 保证多配色/深浅滑杆下普通文字与按钮文字满足 WCAG AA 4.5:1 |
| Step 20 | `ssh` / `api` | 命令待执行队列上限 16（并发 4）；接收请求时生成总截止时间并传入 `execute_command_until`，排队等待计入超时并返回繁忙/超时错误 | 避免无限排队与排队时间绕过命令超时 |
| Step 20 | CI / 文档 | Android 16 API 36 x86_64 模拟器默认安装/冷启动 20 秒烟雾测试（`tool/smoke_test_android_apk.sh` + 证据 Artifact）；`flutter pub get --enforce-lockfile`；README 首屏实际截图/下载校验/首次连接，新增 CHANGELOG/CONTRIBUTING/SECURITY；CODE_REVIEW 标记本机证据并脱敏截图地址 | 完成 P2 体验/协作项与开源前可复现验证门禁 |
| Step 21 | 分支合并 | 合并 `feat/product-website`（`f38387d`）与 `codex/app-ui`（`36187d0`）到 `master`；官网静态站并入仓库，工作台 UI 采用新主题层级、主机/设置页面与四项实时指标详情 | 将并行开发成果纳入主线并作为 1.2.1 发布内容 |
| Step 21 | 发布 / 版本 | `pubspec.yaml` 升级为 `1.2.1+1032`、`AppInfo` fallback 同步为 `1.2.1`；`master` 推送触发 Run `49957988662`（#32）自动发布 `v1.2.1`（versionCode `1032`） | 发布包含官网与工作台 UI 更新的正式版本并校验下载资产与生产签名 |
| Step 22 | F-Droid / 版本 / CI | `pubspec.yaml` 成为 versionName+versionCode 唯一来源；固定 Rust 1.100.0/Flutter 3.50.3/NDK 28.2.13676358 与 `SOURCE_DATE_EPOCH`；Cargokit 支持 `LATCH_RUST_TOOLCHAIN` | 保证 GitHub CI、F-Droid 配方与本地测试使用同一工具链和版本号，为可复现构建打基础 |
| Step 22 | F-Droid / 构建 / 元数据 | Gradle 增加 `LATCH_FDROID_BUILD=true` 未签名构建通道（保留正式发布签名门禁）；新增 Fastlane 中英文元数据、`tool/fdroid/build_apk.sh`、配方草案与一致性测试 | 采用可复现构建 + 上游生产签名方案，避免现有用户切换 F-Droid 时因签名不同而卸载重装 |
| Step 23 | `hosts` / `settings` / `about` / 导航 | 移除首页 FAB 并将首页右上角与卡片更多菜单改为纯图标；关于页新增 GitHub 地址；设置页顶部新增“添加主机”入口；移除空状态外环与导航墨水深影，选中胶囊三页签居中 | 按反馈精简首页操作层级并修复导航与空状态灰色虚影，保持现有业务与 Key 稳定 |
| Step 23 | `widgets` / 液态玻璃 / 发布 | `LiquidGlass` 恢复实时模糊并将填充透明度降至亮色 0.58/0.34、暗色 0.50/0.26；版本号升至 `1.2.2+1033`，F-Droid 配方与 Fastlane 1033 日志随版本同步，CI 自动发布 `v1.2.2` | 让液态玻璃效果真实可见，同时将 F-Droid 提交准备随 1.2.2 一并进入正式发布 |
| Step 24 | Cloudflare R2 / 官网下载 | 创建 `latch-downloads` Bucket 并上传 v1.2.2 APK 与校验文件；绑定 `dl.latchapp.top` 自定义域名并配置 `/downloads/*` 边缘缓存；官网下载按钮切换到 R2 域名 | 避免所有用户从单台美国源站直连下载，利用 Cloudflare 边缘缓存与 IPv4/IPv6 双栈改善下载体验 |
| Step 25 | `hosts` / `workspace` / `widgets` / `theme` | 主机卡片改实心浮岛并取消图标底色/底部按钮，整卡点击进控制台，断开移入更多菜单；接入 `ipwho.is` 属地查询显示国旗；导航内容区四边 6dp；液态玻璃降至亮色 0.44/0.20、暗色 0.36/0.16；全局及控件级 popup/dropdown elevation 0 与透明阴影 | 按反馈消除卡片/导航/下拉视觉问题并保留快捷连接与既有业务门禁 |
| Step 25 | `agent_console` / settings / Android | Markdown 增补表格/围栏代码/任务列表/删除线；后台保活开启时前台恢复等待重连后自动重新附着；设置新增检查更新读取 `version.json`，Dart 下载 + Kotlin FileProvider/SHA-256/系统安装器，关于页 GitHub 改为访问按钮 | 提升 Agent 阅读与后台恢复体验，并提供可用且带校验的站内更新路径 |
| Step 25 | 发布 / 官网 | 升级 `1.2.3+1034`（Commit `c78621f`，CI Run `50011540509`），Release/R2/本机备份与 `website/version.json` 同步；APK `24,626,912` 字节、SHA-256 `74d4c98f594339ae1e06b593762c6748cb9c9c421b4aedb5caeba61606f7583d` | 发布 1.2.3 并让应用内检查更新具备线上清单 |
| Step 26 | `settings` / 发布 | 更新弹窗新增“绕过 F-Droid 更新检查”明确提示与“暂不更新/仍从官网更新”等高按钮；升级 `1.2.4+1035`（Commit `2be5511`，CI Run `50024062185`），APK `24,626,912` 字节、SHA-256 `ddc92d00662ac174f3b779d6d6e5d8a07bd614f781514242cfe005bc69501e94`；同步 Release/R2/官网/`version.json` | 满足 F-Droid 自更新显式同意政策（策略 A），并保持单 APK 可复现构建 |
| Step 27 | AtomGit / 官网下载 | 创建 AtomGit 公开镜像仓库与 `v1.2.4` Release 附件，匿名直链校验通过；中文官网主按钮切换为 AtomGit 国内镜像，官方主源保留 Cloudflare R2/GitHub，`version.json` 仍指向 R2 | 为国内用户提供免费直连下载镜像，同时保持官方主源与更新清单稳定 |
| Step 30 | 发布 / 修复 | 合入 P1/P2 审查修复（隐私/更新/监控/Agent/CI/Android 加固）；升级 `1.2.5+1036`（Commit `18d3233`，CI Run `50055628317`），APK `24,737,684` 字节、SHA-256 `c44ec76e4ceb3fe8c0cee93963f20a50b571316affcdd184ec841c510b1d2de3`；同步 Release/R2/官网/`version.json`/AtomGit 镜像（删除旧附件） | 修复审查发现的安全、隐私与可靠性问题并发布 1.2.5 |
| Step 31 | 命令台 / 设置 / UI / 发布 | 命令台新增 Rust 流式 exec 与 `TerminalOutputBuffer` 清洗 ANSI/进度条序列；检查更新入口移至关于页；底部导航高度 80dp 且选中胶囊收窄为 80%；Agent 工作过程图标去背景；升级 `1.2.6+1037`（Commit `62ba174`，CI Run `50069567445`），APK `24,803,764` 字节、SHA-256 `b9617b43234926547e17b8fc4281544f871393b6d7095c22fea3ca7c36a10d4b`；同步 Release/R2/官网/`version.json`/AtomGit 镜像（删除旧附件） | 按用户反馈优化实时命令输出与界面细节并发布 1.2.6 |
| Step 32 | 监控 / 主机 / UI / 发布 | 修复后台监控流超时中断（10s 超时、3 次失败阈值、3s 恢复探测、前台自动重订阅与保活 WakeLock 加固）；底部导航整体 64dp 扁平化且选中胶囊四边 6dp 等距；关于页检查更新行样式统一；开启主机地区后卡片左上角无背景国旗替代服务器图标并移除原地区标签；首页每 2 秒刷新最后 SSH 握手延迟并按阈值着色；升级 `1.2.7+1038`（Commit `89e8bc7`，CI Run `50078951230`），APK `24,803,460` 字节、SHA-256 `f57718b914bafe551a1faca6ce5e325cc7a7fdbdf039b647bf6fd7aaeff02880`；同步 Release/R2/官网/`version.json`/AtomGit 镜像（删除旧附件） | 修复后台监控中断并落实五项界面与主机信息优化，发布 1.2.7 |
| Step 33 | 首页 / 主机 / 设置 / 发布 | 首页图标与连接图标统一 24dp + 链环图标；底部导航 56dp 且安全区上再上移 24dp；命令台/Agent 顶部 92dp 模糊渐隐；设置开关纵向 0.8；配色选中色点统一 8dp 并移除默认对勾阴影；长按排序主机并持久化；延迟阈值 2500/5000ms；主机健康标签与监控异常指标淡红卡片；升级 `1.2.8+1039`（Commit `bedaca8`，CI Run `50204290692`），APK `24,869,300` 字节、SHA-256 `89a1be71258ca46b8722bb5803f41de2850e82122b844fe53cb6474544d2ad85`；同步 Release/R2/官网/`version.json`/AtomGit 镜像（删除旧附件） | 落实九项 App 体验与主机状态优化并发布 1.2.8 |
| Step 34 | 主机 / 输入区 / 导航 / 设置 / 发布 | 主机健康状态标签移入系统与延迟标签同一行；命令台与 Agent 输入框发送按钮 44→36dp；底部导航选中胶囊增加主题色描边与柔和投影；详情页右上角连接状态仅保留状态圆点图标与 Tooltip；设置与外观开关恢复系统默认 `SwitchListTile` 并删除 `CompactSwitchListTile`；升级 `1.2.9+1040`（Commit `3c35490`，CI Run `50210518587`），APK `24,869,300` 字节、SHA-256 `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee`；同步 Release/R2/官网/`version.json`/AtomGit 镜像（删除旧附件） | 落实五项界面细节调整并发布 1.2.9 |
| Step 28 | P1 审查修复（隐私 / 更新 / 监控 / 风控） | 主机地区查询改为默认关闭且过滤非公网 IP 并补齐隐私披露；应用内更新强制 64 位 SHA-256（后台线程校验、失败清理缓存重下与下载期禁止返回键关闭）；监控流断线重连后自动重建并支持手动重试；Rust 风控加固 `sed`/`perl`/`awk` 绕过检测（Rust 84/84、Flutter 150/150 全绿） | 修复独立代码审查识别的 4 项 P1 隐私、安全与可靠性缺陷 |
| Step 29 | P2 修复与 4.3 工程安全硬化 | 修复 OpenCode Python 探测阻断 `opencode session list` 回退、监控内存详情进程按 CPU 截断、`SessionActor` 连接挂起阻塞断开与 `detach_agent` 无响应 PTY 残留、外部 PR 临时证书校验失败、Agent 审批按提示类型/菜单发送载荷；同步落实 SQLite `?mode=ro`、zstd 子进程回收、`tmux set-option` 清理、`cargo-ndk 4.1.2` 固定与 Release 防静默覆盖、`MainActivity` 捕获顺序与表单临时 `FLAG_SECURE`、`allowBackup="false"`、`HostCard.busy` 及删除主机清理 `AgentLastViewedStore`（Rust 86/86、Flutter 152/152 全绿） | 关闭审查报告全部 5 项 P2 与 4.3 非破坏性工程/安全硬化项 |

---

## 熔断与阻塞记录区（三轮未收敛时填写）

> 若触发三轮熔断，请在此登记摘要，并将完整原始报错与排查过程写入根目录 `BLOCKERS.md` 后立即停机。

| 阶段 | 阻塞问题描述 | 已尝试次数 | 状态 | 备注 / `BLOCKERS.md` 索引 |
| :--- | :--- | :---: | :---: | :--- |
| *（暂无）* | | | | |