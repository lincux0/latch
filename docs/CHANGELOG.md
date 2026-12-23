# 变更日志

## 2026-12-23

- **Microsoft Store 首次上线**：`Latch VPS` 首次提交 `1.2.9.0` 通过 Microsoft Store 认证并上线，Store 页面 `https://apps.microsoft.com/detail/9N8H6G669D70` 可访问（HTTP 200）。
- **1.2.10.0 更新发布**：Submission 2 通过认证并自动发布；微软 Store 目录返回包全名 `zavier.LatchVPS_1.2.10.0_x64__213wbb7h06a2r`（版本 `1.2.10.0`，`LastUpdateDateUtc=2026-12-23T07:42:16Z`），Store 页面中英文更新说明（宽屏布局/字体/开关悬停/关于页更新入口）已生效。真实 Windows Store 安装验收待完成。
- **官网与 README Store 入口**：中英文官网首屏与页脚新增 Microsoft Store Windows 版入口，FAQ 更新支持设备说明；`README.md`/`README.en.md` 增加 Windows 桌面版下载说明。Android 下载链接、`version.json`、R2 与 AtomGit 镜像保持不变，复测通过。
- **IARC 评级生效**：2026-12-19 提交的 IARC 问卷已生效，Global Rating ID `a453360c-8361-82a2-8f40-3fdd73c63813`。
- **待办**：在真实 Windows 10/11 机器通过 Microsoft Store 安装/更新验收 `1.2.10.0`；下一次 Store 更新从 `1.2.11.0` 起递增。

## Windows 版开发进展（未公开发布）

- **W0–W4 已完成（2026-12-18）**：独立 `windows_app/` 完成路径依赖共享核心、Windows 凭证/Windows Hello/更新/URL 服务、Electron 风格外的原生 Win32 窗口和图标、桌面交互与 DPI/布局回归、Inno Setup 安装器、Authenticode 测试签名及可信 HTTPS 本地自动更新/安装升级卸载验证；W4 CI Run `50306121006` 全绿（34 项 Windows 测试）。当前仅 CI 测试签名产物，未对外发布正式 Windows 安装包。
- **W5 状态（2026-12-19）**：独立 Inno 生产签名发布流水线已准备（提交 `5170cef`），因未配置生产代码签名证书暂不公开 Release/官网 Windows 链接/公开 `windows.json`；正式 Windows 渠道调整为 **MSIX + Microsoft Store**。
- **W5 Microsoft Store MSIX 实施（2026-12-19）**：按 Partner Center 产品 `Latch VPS`（Product ID `9N8H6G669D70`）身份 `zavier.LatchVPS`、Publisher `CN=880C5A09-57F8-4A18-8304-003AE41070AD`、`PublisherDisplayName=zavier` 实现 x64 MSIX 打包（`runFullTrust`、`Windows.Desktop`、VCLibs 依赖、图标/清单/`makepri`/`makeappx`/`signtool`、`.msixupload`）；Store 构建通过 `LATCH_STORE_BUILD=true` 与运行期 MSIX 包身份关闭应用内自更新（`WindowsStoreManagedUpdateService`，不读取 `windows.json`、不下载/启动外部安装器），关于页改为 Microsoft Store 自动更新提示；Windows CI 新增测试证书签名、WACK、`Add-AppxPackage` 安装与包身份 smoke/凭证持久化验证，`windows_app` 40 项测试全绿；准备填充中英文 CSV、1920×1080 商店截图、`StoreListing.md` 与 `docs/WINDOWS_STORE.md` 上架说明，更新 `PRIVACY.md` 覆盖 Windows 桌面版；根 `analysis_options.yaml` 排除独立 `windows_app/**` 保持 Android CI 根工程分析稳定。首次上传 `1.2.9.1` 被 Partner Center 以“版本末段 Revision 必须为 `0`”拒绝后，已将 Store 包版本修正为 `1.2.9.0`（应用内显示版本仍 `1.2.9.1`）并在 `build_msix.ps1` 增加末段 `0` 校验；最终 Windows CI Run `50431978457`（commit `ef8f324`）全绿：MSIX `15,652,053` 字节（SHA-256 `105f822567a9becd944567d71fafeccd460b955f22ea6f0332338ed1e377f675`）、`.msixupload` `15,594,122` 字节（SHA-256 `ee0a5a742301d66dcc46ee2a22f11d3a2ba0383e6ad45423ee60bd7ba6fa673d`）；WACK `OVERALL_RESULT=PASS`（必选 13/13，全部可选启发式记录），包内 smoke 与跨进程凭证持久化通过；`windows_app` 40 项、根工程 177 项 Flutter 测试与 Rust 87 项测试全绿；CI 详情见 `docs/WINDOWS_PLAN.md` 与 `docs/WINDOWS_STORE.md`。
- **Windows 宽屏桌面适配（2026-12-19，认证等待期间）**：Android 默认保持 `wideLayout=false`；Windows 策略启用 `wideLayout=true` 且窗口宽度 `>=960` 时切换桌面宽屏布局——新增 `desktop_shell.dart`（236dp 侧栏与标题操作区），主机页响应式 3/2/1 列卡片网格与长按拖拽重排，工作台侧栏导航替代底部胶囊，监控 4/2 列，命令台 4 列快捷动作与 1080dp 居中输入栏，Agent/审批/输入按 980dp 居中，设置双列、外观/关于宽屏页；Win32 默认窗口改为按工作区收敛的 `1280×820`、最小 `720×560`。`windows_app` 新增 4 项宽屏布局测试，共 44 项全绿；根工程 177 项与 Rust 87 项保持通过。Windows CI Run `50444548448`（commit `3c38c07`）全绿，Windows smoke 实测视口 `968×664` 且宽屏布局生效。当前产物仍为已提交认证中的 `1.2.9.0` 版本，认证通过后需递增 Store 包版本（如 `1.2.10.0`）再上传更新包。
- **Windows 1.2.10.1 / Store 1.2.10.0 体验修复更新（2026-12-23）**：Windows 字体修复（`Segoe UI` + `Microsoft YaHei UI` 中文回退，等宽 `Consolas` + 中文回退，主题自定义样式保留平台字体族）、移除开关悬停圆形虚影（`switchTheme.overlayColor` 透明）、移除 Windows 应用内“检查更新”按钮（Android 保留）、保留宽屏桌面布局并合并远端评审修复（变基至 `d1890d6`）；应用/安装器版本升至 `1.2.10.1`，Store MSIX 版本 `1.2.10.0`，更新 `StoreListing.md` 与 CSV 的 ReleaseNotes。合并后 `windows_app` 48 项、根工程 184 项 Flutter 测试与 Rust 87 项测试全绿；Windows CI Run `51225066847`（commit `a99572c`）全绿，WACK `APP_VERSION=1.2.10.0` 总体 PASS（必选 13/13），包内 smoke/凭证持久化与 `968×664` 视口通过；产物 `LatchVPS-1.2.10.0-x64.msix`（15,673,340 字节，SHA-256 `a07b750f42a2512efb42ac48230c878a9c7dc9bd26ad2780c07797a4c518e798`）与 `.msixupload`（15,615,667 字节，SHA-256 `470f58343357e4edd332327e19539205b524e5df1676a43c50aa96f5d22f5ead`）已就绪，待首次 `1.2.9.0` Store 认证通过后提交更新。

## v1.2.9（2026-12-18）

- **正式发布**：`v1.2.9`（versionCode `1040`），提交 `3c35490`，CI Run `50210518587`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,869,300 字节，SHA-256 `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过；官网/R2 下载、AtomGit 国内镜像 Release `v1.2.9`（匿名直链校验一致，旧 `v1.2.8` 附件已清理）与 `https://latchapp.top/version.json` 同步完成。
- **主机卡片**：健康状态标签从卡片底部移动到状态行，与系统标签、SSH 握手延迟标签在同一行排列，空间不足时自动换行。
- **输入区发送按钮**：命令台与 Agent 控制台共用的发送按钮由 44dp 缩小为 36dp，箭头图标与忙碌指示器同步缩小。
- **底部导航**：选中胶囊增加主题色细描边与柔和投影，保持 56dp 高度与四边 6dp 等距边距不变，提升选中态视觉层次。
- **详情页状态标签**：工作台右上角连接状态标签移除文字，仅保留状态圆点图标，并通过 Tooltip/语义标签保留状态说明。
- **设置开关**：恢复设置页与外观页开关为系统默认 `SwitchListTile` 样式，移除上一版本引入的纵向 0.8 压扁效果及 `CompactSwitchListTile`。
- **测试与文档**：`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 177 项全绿（更新详情页状态图标化、输入栏发送按钮 36dp 与开关恢复默认比例等测试断言，主机健康标签同行布局沿用既有断言）；`cargo test --manifest-path rust/Cargo.toml --locked` 87 项全绿、`cargo check --locked` 通过；同步更新 `docs/UI_SPEC.md` 与 `docs/ARCHITECTURE.md`。

## v1.2.8（2026-12-18）

- **正式发布**：`v1.2.8`（versionCode `1039`），提交 `bedaca8`，CI Run `50204290692`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,869,300 字节，SHA-256 `89a1be71258ca46b8722bb5803f41de2850e82122b844fe53cb6474544d2ad85`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过；官网/R2 下载、AtomGit 国内镜像 Release `v1.2.8`（匿名直链校验一致，旧 `v1.2.7` 附件已清理）与 `https://latchapp.top/version.json` 同步完成。
- **首页与视觉细节**：主界面左上角 Logo 图标 34→42dp；右上角设置与“连接全部 VPS”图标统一为 24dp，连接图标更换为链环；底部导航栏高度 64→56dp 并在系统安全区上再上移 24dp，选中胶囊四周保持 6dp 等距边距；命令台与 Agent 内容区顶部增加 92dp 模糊渐隐过渡（sigma 16）；设置与外观全部开关采用纵向 0.8 紧凑比例；配色方案选中与未选中色点保持相同 8dp 半径，仅选中项内部显示对勾并移除默认选中对勾及阴影。
- **主机排序与延迟**：首页 VPS 列表支持长按拖动排序并持久化顺序；SSH 握手延迟标签颜色阈值调整为 ≤2500ms 绿色、2500–5000ms 灰色、>5000ms 橙色。
- **主机健康状态**：首页 VPS 卡片底部新增健康状态标签，基于最新 CPU、内存、磁盘指标综合判断（CPU >95%、内存 >95%、磁盘 >90% 为异常）；正常显示绿色“运行正常”，异常显示红色“状态异常”，未连接/等待采样显示灰色状态；监控页对异常指标对应的 CPU/内存/磁盘卡片使用淡红色背景。
- **测试与文档**：`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 177 项全绿（新增主机健康模型、淡红指标卡片、主机排序持久化、延迟 2500ms 阈值、紧凑开关、配色选中样式、模糊过渡与图标尺寸等测试/断言）；`cargo test --manifest-path rust/Cargo.toml --locked` 87 项全绿、`cargo check --locked` 通过；同步更新 `docs/UI_SPEC.md` 与 `docs/ARCHITECTURE.md`。

## v1.2.7（2026-12-17）

- **正式发布**：`v1.2.7`（versionCode `1038`），提交 `89e8bc7`，CI Run `50078951230`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,803,460 字节，SHA-256 `f57718b914bafe551a1faca6ce5e325cc7a7fdbdf039b647bf6fd7aaeff02880`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过；官网/R2 下载、AtomGit 国内镜像 Release `v1.2.7`（匿名直链校验一致，旧 `v1.2.6` 附件已清理）与 `https://latchapp.top/version.json` 同步完成。
- **后台监控修复**：监控轮询单次超时 5s→10s，连续 3 次失败才向 UI 推送错误；SSH 连接已关闭时仅触发重连、不再推送原始超时错误；前台恢复探测超时 800ms→3s，`MonitorPage` 在回到前台且监控流出错、关闭或采样过期时自动重新订阅；Android 保活服务在 `onStartCommand` 再次确保 `PARTIAL_WAKE_LOCK` 持有，减少后台监控流中断。
- **底部导航整体扁平化**：`NavigationBar` 高度 80→64dp，整个底部 Dock 更扁；选中胶囊高度恢复为与导航栏等高，与外部 Dock 上下左右均保持 6dp 等距边距。
- **关于页检查更新样式统一**：关于页“检查更新”行改为与版本号/开发者/GitHub 行一致的 `bodyMedium` 单行文字与线性图标样式，移除“当前版本”副标题。
- **主机卡片国旗与延迟**：开启“显示主机地区”且解析成功后，主机卡片左上角以无背景国旗 emoji 替代服务器图标，未开启或解析失败仍显示服务器图标；移除状态行中的原地区标签；首页每 2 秒读取已连接主机最后一次 SSH 握手延迟并更新状态胶囊，延迟标签按 >5000ms 橙色、2000-5000ms 灰色、≤2000ms 绿色区分状态。
- **测试与文档**：新增后台监控恢复重订阅、延迟刷新与三档颜色阈值、主机地区国旗/服务器图标切换等测试；`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 165 项全绿；Rust `cargo test --locked` 87 项全绿、`cargo check --locked` 通过；同步更新 `docs/UI_SPEC.md` 与 `docs/ARCHITECTURE.md`。

## v1.2.6（2026-12-17）

- **正式发布**：`v1.2.6`（versionCode `1037`），提交 `62ba174`，CI Run `50069567445`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,803,764 字节，SHA-256 `b9617b43234926547e17b8fc4281544f871393b6d7095c22fea3ca7c36a10d4b`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过；官网/R2 下载、AtomGit 国内镜像 Release `v1.2.6`（匿名直链校验一致，旧 `v1.2.5` 附件已清理）与 `https://latchapp.top/version.json` 同步完成。
- **命令台实时输出与终端渲染**：新增 Rust `execute_command_stream`（FRB `StreamSink<CommandStreamEvent>`），在 SSH exec 读取循环中实时推送 stdout/stderr 增量并保留最终 `CommandBlockResult`；Dart 命令台执行时立即显示“运行中”卡片，约 50ms 节流刷新并自动滚动到底部；新增 `TerminalOutputBuffer` 处理 `\r` 回车覆盖、退格、制表符及常见 ANSI CSI/OSC 控制序列（进度条、光标隐藏/移动、清行/清屏、颜色、OSC 标题/超链接），使 `opencode upgrade` 等命令的进度与加载动画可读；转交 Agent 与历史统计继续使用原始输出。
- **关于页检查更新**：将“检查更新”入口从设置页移至关于页（版本号下方），保留最新版本提示、新版本弹窗、F-Droid 绕过提示、SHA-256 校验、下载进度、权限返回自动继续安装与失败重试逻辑；设置页“关于”副标题更新为“版本、更新与开发者信息”。
- **底部导航与工作过程图标**：底部导航栏 `NavigationBar` 高度 72→80dp，选中胶囊高度调整为导航栏的 80% 并上下居中，视觉更扁平轻量；Agent 工作过程左侧图标移除圆角方块背景，仅保留线性图标并同步调整展开详情左缩进。
- **测试与文档**：新增 `TerminalOutputBuffer` 单元测试（SGR、进度条 `\r`、光标隐藏/移动、清行、分块转义、OSC、制表符与 Unicode）、命令台实时流式/失败清理测试、关于页检查更新入口测试与工作过程无背景图标断言；`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 162 项全绿；Rust `cargo test --locked` 86 项全绿、`cargo check --locked` 通过；同步更新 `docs/UI_SPEC.md` 与 `docs/ARCHITECTURE.md`。

## v1.2.5（2026-12-17）

- **正式发布**：`v1.2.5`（versionCode `1036`），提交 `18d3233`，CI Run `50055628317`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,737,684 字节，SHA-256 `c44ec76e4ceb3fe8c0cee93963f20a50b571316affcdd184ec841c510b1d2de3`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过；官网/R2 下载、AtomGit 国内镜像 Release `v1.2.5`（匿名直链校验一致，旧 `v1.2.4` 附件已清理）与 `https://latchapp.top/version.json` 同步完成。
- **安全与隐私**：Rust 命令风险识别加固 `sed`/`perl`/`awk`，覆盖 `sed` 的 `e` 执行外部命令、写入 `sshd_config` 等敏感配置、原地写文件，以及 `perl`/`awk` 执行或写文件行为；应用内更新强制要求并校验 64 位 SHA-256，下载后在原生后台线程校验，失败自动删除缓存并重新下载，下载期间禁止返回键关闭，清单缺少有效 SHA-256 时拒绝安装；主机公网 IP 属地查询改为默认关闭的“显示主机地区”开关，仅查询公网 IP 并内存缓存，同步更新隐私与安全说明；Android 设置 `allowBackup="false"`、应用名改为 `Latch`，凭证表单与主机指纹等敏感页面临时启用 `FLAG_SECURE`。
- **监控与稳定性**：监控指标流断线重连后自动重建订阅并支持手动重试；内存详情同时采集 CPU 与内存 Top 进程；待连接 SSH 会话支持取消，断开时中止挂起连接与无响应 Agent PTY 任务；OpenCode 会话探测恢复 `opencode session list` CLI 回退，并加固只读 SQLite 打开、zstd 子进程回收与 tmux 选项清理。
- **Agent 与主机**：Agent 审批按提示类型与菜单发送正确响应载荷；删除主机时清理 `AgentLastViewedStore` 查看记录；修正 `HostCard.busy` 状态处理。
- **CI 与工程硬化**：外部 PR 临时签名证书校验与 Release 防静默覆盖加固，固定 `cargo-ndk 4.1.2`；同步更新相关测试与文档。
- **测试**：`flutter analyze --no-pub` 无问题、`flutter test --no-pub` 152 项全绿；`cargo test --locked` 86 项全绿、`cargo check --locked` 通过；F-Droid 元数据一致性测试通过。

## v1.2.4（2026-12-17）

- **正式发布**：`v1.2.4`（versionCode `1035`），提交 `2be5511`，CI Run `50024062185`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,626,912 字节，SHA-256 `ddc92d00662ac174f3b779d6d6e5d8a07bd614f781514242cfe005bc69501e94`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过（PID `2405` 存活 20 秒、首页可见、日志无致命异常）；官网/R2 下载与 `https://latchapp.top/version.json` 同步完成。
- **自更新合规提示（策略 A）**：检查更新的新版本弹窗新增醒目提示，明确说明从官网下载安装包会绕过 F-Droid 的更新检查，建议通过 F-Droid 安装的用户改用 F-Droid 客户端更新。
- **显式选择**：取消按钮改为“暂不更新”、继续按钮改为“仍从官网更新”，二者等高且均可直接点击；仅在用户明确选择“仍从官网更新”后才下载 APK 并调起系统安装器，单纯检查更新不会下载任何文件。
- **测试与元数据**：补充弹窗提示与取消不触发下载的组件测试；F-Droid 配方版本同步为 `1.2.4`/`1035`、完整 commit 指向发布提交，Fastlane `1035` 中英文更新日志同步；本地 `fdroid readmeta`/`fdroid lint` 通过，Flutter `flutter test` 146 项全绿。

## v1.2.3（2026-12-17）

- **正式发布**：`v1.2.3`（versionCode `1034`），提交 `c78621f`，CI Run `50011540509`；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（24,626,912 字节，SHA-256 `74d4c98f594339ae1e06b593762c6748cb9c9c421b4aedb5caeba61606f7583d`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过（PID `2293` 存活 20 秒、首页可见、日志无致命异常）；官网/R2 下载与 `https://latchapp.top/version.json` 同步完成。
- **主机卡片**：取消卡片玻璃效果，改为实心浮岛卡片；去除左上角服务器图标背景色与底部“进入控制台/断开连接”按钮；点击已连接卡片任意区域进入控制台，“断开连接”移入右上角更多菜单；未连接时保留“快捷连接”。
- **公网 IP 属地**：连接前按主机公网 IP/域名解析属地，在状态胶囊行显示国旗与地区标签（解析失败时静默隐藏）。
- **导航与玻璃**：底部导航内容区四周统一内缩 6dp，选中胶囊到外层 Dock 各边边距一致；`LiquidGlass` 透明度进一步降至亮色 0.44/0.20、暗色 0.36/0.16，仅用于底部导航与输入区。
- **下拉菜单**：全局关闭 `PopupMenuTheme` 阴影，所有 `PopupMenuButton` 使用 `elevation: 0`/透明阴影/透明染色，命令台 `DropdownButton` 设 `elevation: 0`，去除展开瞬间与展开后的灰色虚影。
- **Agent 会话**：开启“后台保持连接”时，应用回到前台先等待主机重连完成再自动重新附着当前会话；关闭该开关时不触发。对话 Markdown 渲染新增 GFM 表格（列对齐、横向滚动）、带语言标签的围栏代码块（` ``` ` / `~~~`）、行内代码、任务列表、删除线及下划线强调。
- **设置与更新**：设置页新增“检查更新”，读取 `https://latchapp.top/version.json` 比较版本；有新版本时弹出更新窗口展示更新说明与进度，从官网下载 APK 到缓存，原生层校验 SHA-256 后调起 Android 系统安装器，首次安装未知应用引导授权并在返回后自动继续安装。关于页 GitHub 地址默认隐藏，改为“访问”按钮通过系统浏览器打开仓库。
- **测试与文档**：Flutter `flutter test` 145 项全绿、`flutter analyze` 无问题；F-Droid 配方与 Fastlane `1034` 中英文更新日志同步到 `1.2.3`。

## v1.2.2（2026-12-17）

- **正式发布**：`v1.2.2`（versionCode `1033`），提交 `18b810c`，CI Run `49978735442`（#33）；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（SHA-256 `4872f00d99246691850e428cb5008036ef0017ae850c6fa5b4268b4e97e88b9f`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过（PID `2337` 存活 20 秒、首页可见、日志无致命异常）。
- **入口与图标**：移除首页右下角“添加主机”悬浮按钮，将添加主机入口移入设置页顶部（空状态保留首次添加引导）；首页右上角设置/连接全部按钮与主机卡片更多菜单改为无背景底色的纯图标。
- **关于与导航**：关于页新增 GitHub 项目地址 `https://github.com/lincux0/latch`；去除底部导航切换墨水叠加与命令台/Agent 空状态外层灰色光环；选中胶囊按完整页签宽度对齐，监控/命令台/Agent 三个页签图标与文字居中。
- **液态玻璃修复**：`LiquidGlass` 恢复实时 `BackdropFilter` 模糊与高光描边，填充透明度由 0.79–0.92 降至更通透的亮色 0.58/0.34、暗色 0.50/0.26，使底部导航、输入条与 VPS 卡片呈现真实玻璃效果。
- **F-Droid 提交准备**：版本号由 `pubspec.yaml` 的 `versionName+versionCode` 单一来源解析并由 CI 使用；固定 Rust 1.100.0/Flutter 3.50.3/NDK 28.2.13676358 与 Cargokit 工具链；新增 `LATCH_FDROID_BUILD=true` 未签名构建通道、Fastlane 中英文商店元数据（含 1033 更新日志）、可复现构建脚本与 fdroiddata 配方草案（`tool/fdroid/`），配方已对齐 `v1.2.2` 与生产签名/构建路径。

## v1.2.1（2026-12-17）

- **正式发布**：`v1.2.1`（versionCode `1032`），提交 `35b1309`，CI Run `49957988662`（#32）；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（SHA-256 `73ac8f44b6d4dbe3995b953a645e0207383ba359895f60cffda0c0dbbf0a4093`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过（PID `2254` 存活 20 秒、首页可见、日志无致命异常）。
- **分支合并**：将 `feat/product-website`（合并提交 `f38387d`）与 `codex/app-ui`（合并提交 `36187d0`）合并到 `master`。
- **产品官网**：新增 `website/` 中英文产品官网与交互演示，支持主题切换、语言切换与滚动非线性弹出动效；静态站点部署于 `latchapp.top`（中文）与 `/en/`（英文）。
- **工作台与监控**：统一主题层级、主机管理与设置页面；重塑监控工作台导航与四项实时指标详情（进程/端口快照、真实时间戳图表、窄屏与大字号适配），校正网络速率单位（kbit/s 除以 8，按十进制换算 KB/s / MB/s / GB/s）。
- **命令台与 Agent**：调整 Agent 对话层级、命令快捷动作与输入栏；更新 `docs/UI_SPEC.md` 与测试覆盖（Flutter `flutter test` 131 项、Rust `cargo test` 83 项）。

## v1.2.0（2026-12-16）

- **正式发布**：`v1.2.0`（versionCode `1031`），提交 `876f542`，CI Run `49825746934`（#31）；正式包 `com.latch.latch` 由生产证书签名，仅含 `arm64-v8a`；Release 资产 `app-release.apk`（SHA-256 `05b525fc5f3b09762a34d5a7da3f841ac942adfa18ac922c6a5b6bb8b044b983`）与 `app-release.apk.sha256`；Android 16 / API 36 模拟器默认安装/冷启动烟雾测试通过（进程 `2306` 存活 20 秒、首页可见、日志无致命异常）；用户确认真机验收已完成。

- **许可证**：项目代码、文档与原创品牌资产改用 Apache License 2.0（Copyright 2026 赵泽玮），新增 `NOTICE` 与第三方 Cargokit 许可说明。
- **签名与历史**：废弃并清除仓库内旧共享签名 `android/app/ci-debug.p12`，重写全部 Git 历史与标签；正式与内测签名仅通过受保护 GitHub Actions Secrets 注入。移除了历史 Release 中的旧 APK/校验资产，新增 [`SIGNING_MIGRATION.md`](SIGNING_MIGRATION.md)。
- **Android 构建**：APK 仅支持/仅包含 `arm64-v8a`；新增 `tool/verify_apk_native_libs.sh` 校验原生库完整性，CI 增加 ABI 负样本门禁与 Android 16 / API 36 模拟器默认安装、冷启动 20 秒烟雾测试（`tool/smoke_test_android_apk.sh`）。
- **后台保活**：实现 Android 15+ `dataSync` 前台服务 `onTimeout(startId, fgsType)` 超时停止与唤醒锁释放；回前台自动检查状态、提示并重试保活；设置页新增“后台保持连接”开关。
- **Agent 与主机一致性**：PTY 输入/尺寸写入带回执与 15 秒超时，附着/输入移出 Actor 主循环并支持取消；UI 防重复提交、失败保留草稿/审批并提供“重试附着”。主机配置变更串行化，凭证改用版本化引用并支持旧数据自动迁移与失败清理队列。
- **P2 体验与可靠性**：5 套配色×明暗×深浅档位全部按实际对比度满足 WCAG AA 4.5:1；普通命令待执行队列有上限且排队时间计入总超时；README 首屏增加实际界面截图、支持范围、下载校验与首次连接步骤；新增贡献指南与安全报告渠道；历史审查报告标注本机证据范围。
- **CI**：Flutter 依赖使用 `flutter pub get --enforce-lockfile`；构建产物与测试数量以当前仓库为准。

## 历史版本构建与发布记录

> 说明：以下记录保留自历次发布说明。`v1.1.5` 及更早版本使用的旧共享签名（正式包）已退役，相关历史 GitHub Release 资产已撤下，请按 [`SIGNING_MIGRATION.md`](SIGNING_MIGRATION.md) 迁移；`v1.1.6` 至 `v1.1.11` 使用当前生产证书，但历史 Release 资产也已在公开仓库前撤下。构建号/哈希仅作历史追溯，不代表仍可下载。

- **v1.1.11**（Run `49783354392`，versionCode `1023`，commit `7ccda9a`）：versionName `1.1.11` / 包名 `com.latch.latch`；APK SHA-256 `eea140259b8ffe2d4a7857130069408ffa1ec161ffb8a89492968a081ca68630`；生产证书 `34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C`；包含 5 套配色/深浅调节/独立外观页、液态玻璃、144 高监控卡片、透明应用内图标（SHA-256 `942ffefb501c535f6bd4d4828421ae6e12ec9b1ca3dc53202b957e0468075cd6`）与 `lib/arm64-v8a/liblatch_core.so`、`libapp.so`、`libflutter.so`。
- **v1.1.10**（Run `49775809409`，versionCode `1022`，commit `8090321`）：APK SHA-256 `f61770363996ff6b370c3c34c1729a6d50b8496ea0ca8297287a5c1beb036103`；包含悬浮控件、移除原始终端、Android 后台保活与缩小启动器图形；生产证书与 `v1.1.11` 一致。
- **v1.1.9**（Run `49766141080`，versionCode `1021`，commit `41dff7e`）：APK SHA-256 `d4b63761441b572615287e6c4c59918ab622a8398349786ec3e4f4db157d3d49`；包含透明去背景应用内图标；生产证书与 `v1.1.10` 一致。
- **v1.1.8**（Run `49757865760`，versionCode `1020`，commit `1c396a3`）：APK SHA-256 `23bcb0f409908647eef76bb084d38e6aa20b9ec3a9f9b39e6959dbaae1aaaad1`；包含新 SVG 完整应用图标；生产证书与 `v1.1.9` 一致。
- **v1.1.7**（Run `49732770762`，versionCode `1019`，commit `c844b9a`）：APK SHA-256 `b42cbc0c147d032b644f5926fcee4b1d5cbac004d3ee323433d780fdb8aead3f`；包含旧自绘应用图标；生产证书与 `v1.1.8` 一致。
- **v1.1.6**（Run `49726019735`，versionCode `1018`，commit `b4f95cf`）：APK SHA-256 `000d3ca54004ac0a9d483366636f4abc16495bb91be7a75b5c1ef993a91f36b1`；versionName `1.1.6` / versionCode `1018` / 包名 `com.latch.latch`；生产证书与 `v1.1.7` 一致。
- **v1.1.5**（Run `49693769376`，versionCode `1015`）：APK SHA-256 `883ed14012d065f40b87b764331d6a25c50f67dffdbae5b5a7383e893e8656b6`；旧固定签名证书 SHA-256 与 `v1.0.8` 一致（已退役）。
- **v1.1.4**（特性分支 Artifact Run `49685232165`，versionCode `1014`）：APK SHA-256 `6d1cef7dbf5c5f2f2542f545695a96353c6ecfeb55c2523d07e7bf6a837f5767`。
- **v1.1.3**（Run `49565080061`，versionCode `1013`）：APK SHA-256 `c94b902b7e7a87e6562864bc2fa6e19425047798da17b9a4e1d398284645eec6`。
- **v1.1.2**（Run `49554307515`）：APK SHA-256 `e81816d87a969f8a941d0161f318c4942543cf3c774accce7aff3a04fa065ee8`。
- **v1.1.1**（Run `49544270039`）：APK SHA-256 `acefdf048a8fbf8ef402dea89cbe3ee4970bcc056d3b4788b80326b20438d6f1`。
- **v1.1.0**（Run `49535782703`）：APK SHA-256 `63263a744d42a9992bf3a03fa32daa1fca5cb6b32f690c5293f5d7f4a103331a`。
- **v1.0.8 及更早**：曾使用随机 debug 签名或旧共享签名，均需卸载旧版后重新安装新渠道包；历史 Release 资产已全部撤下。
