# Latch 增量与 Windows 版本独立代码审查报告（`e2bf12b..99bfa1e`）

- **审查日期**：2026-12-19
- **审查范围**：`e2bf12b..99bfa1e`（共 57 个提交、148 个文件变更、`+13,475 / -1,015` 行），涵盖：
  1. **Android / 共享核心优化**（`e2bf12b..ed3aefc`，`v1.2.5`–`v1.2.9`）及宽屏改造对共享层的影响（`3c38c07`）；
  2. **Windows 桌面版完整实现**（`295ce78..99bfa1e`，W0–W5、Microsoft Store MSIX 分发、Inno Setup 安装器、C++ Runner、宽屏桌面布局与 `Windows Desktop CI`）。
- **审查性质**：独立只读源码与 CI 日志审查（未在本地实机执行 Windows/Android 编译、WACK 或真机高 DPI 渲染）。

---

## 一、总体结论与 CI 现状

| 阶段 | 提交范围 | 核心内容 | GitHub Actions 现状 |
|---|---|---|---|
| **Android / 共享核心优化** | `e2bf12b..ed3aefc`（`v1.2.5`–`v1.2.9`）+ `3c38c07` | 命令台实时流式输出与 ANSI 清洗、后台监控防抖与恢复、关于页集成更新、首页健康/延迟/长按排序、扁平导航与宽屏适配 | `v1.2.5`–`v1.2.9` Android CI 全绿；但后续 `3c38c07` 修改大量共享页面后均携带 `[skip ci]`，**`99bfa1e` 尚未运行过 Android ARM64 CI**（最近两次 `50425035949` / `50426123749` 因根工程 `flutter analyze` 扫入 `windows_app` 失败，已由 `3b5dd9e` 排除但未重跑） |
| **Windows 完整桌面版** | `295ce78..99bfa1e` | 独立 `windows_app/` 子工程、Win32 C++ Runner、Windows Hello、自更新、Store MSIX、Inno Setup、WACK 与宽屏布局 | 最近 3 次 `Windows Desktop CI`（含最新 Run `50444548448`）全部通过 |

**风险分级汇总**：
- **P0（立即阻断）**：**0 项**（无密钥硬编码泄露、无命令注入、Windows Hello 严格 fail-closed、Store 渠道禁用自更新具备编译期+运行期双保险、上一轮 P1/P2 修复均保持完整）。
- **P1（高优先修复）**：**12 项**（Android/共享核心 3 项、Windows 应用与 Runner 6 项、Windows 打包与 CI 3 项）。
- **P2（中优先修复）**：**13 项**（Android/共享核心 2 项、Windows 应用与 Runner 6 项、Windows 打包/MSIX/CI 5 项）。

---

## 二、P1 问题清单（12 项 · 高优先）

### A. Android 与共享核心（3 项）

#### [P1-01] `TerminalOutputBuffer` 存在无界 CSI 光标参数导致的 OOM 闪退风险
- **证据**：`lib/features/command_deck/models/terminal_output.dart:145-182, 240-260`、`lib/features/command_deck/presentation/command_deck_page.dart:658-663`
- **成因与触发路径**：
  - `_applyCsi` 中的 `rawParam` 与 `countParam` 未做上限限制（`_csi` 缓冲允许最长 64 字符的数字）。
  - 远端命令输出仅需几十字节控制序列（如 `\x1b[9999999;1H` 触发 `_ensureRow` 分配千万行，或 `\x1b[99999999G` / `\x1b[99999999C` 后跟任意可见字符触发 `_writeRune` 执行 `List<int>.filled(_col - row.length, 0x20)` 分配数亿字节），即可绕过 Rust `OutputCollector` 的 512KB 输出限制导致 Dart VM OOM 崩溃。
  - `_commandEntryBytes` 仅统计原始 `stdout`/`stderr` 字节数，未计入渲染后 `_rows` 的实际内存占用。
- **修复建议**：对 `_row`、`_col` 及 CSI 移动计数增加硬上限（如最大列宽 `4096`、最大行数 `10000`），并补充恶意超大 CSI 参数单测。

#### [P1-02] `HostListController.reorderHosts` 绕过串行队列直接基于旧快照写盘
- **证据**：`lib/features/hosts/state/host_controllers.dart:237-267`
- **成因与触发路径**：
  - `reorderHosts` 在进入 `_enqueue(...)` 之前就读取 `current = _loadedHosts()` 并计算 `reordered`，随后在队列中直接 `saveHosts(reordered)`。
  - 若拖拽排序时队列中已有待完成的 `saveHost`、`deleteHost` 或 `trustFingerprint`（修改了主机列表、`knownFingerprint` 或轮换了 `credentialRef`），排在后面的 `reorderHosts` 会用过期快照覆写安全存储，破坏既有串行一致性保证，可能导致新凭证引用丢失或已删主机复活。
- **修复建议**：将列表重排移入 `_enqueue` 回调内部，基于最新 `_loadedHosts()` 按主机 ID 顺序计算并落盘，保持与 `saveHost`/`deleteHost` 一致的串行语义。

#### [P1-03] `CommandDeckPage` 列表底部内边距丢失 `bottomInset`，导致移动端与窄屏底部命令块被遮挡
- **证据**：`lib/features/command_deck/presentation/command_deck_page.dart:183-184, 274-279`
- **成因与触发路径**：
  - `3c38c07` 将原有 `final inputBottomPadding = bottomInset + 108;` 误改为 `const inputBottomPadding = 108.0;`。
  - 在 Android 移动端及 Windows 窄屏（`Scaffold(extendBody: true)`）下，`bottomInset` 包含悬浮底栏与系统手势栏高度（约 90–110px），输入框固定于 `Positioned(bottom: bottomInset)`，缺失 `+ bottomInset` 会导致滚动到底部时最后一条命令块底端被输入框遮挡。
- **修复建议**：恢复 `final inputBottomPadding = bottomInset + (desktop ? 116.0 : 108.0);`，并在窄屏下增加底部可见性组件测试。

---

### B. Windows 应用、C++ Runner 与宽屏布局（6 项）

#### [P1-04] 正式安装包与 Store MSIX 直接内置运行期环境变量触发的测试入口（`LATCH_W0_SMOKE=1`）
- **证据**：`windows_app/lib/main.dart:38-52, 58-60, 168-170, 232-422, 533-631`
- **成因与触发路径**：
  - smoke harness 未通过编译期常量或独立入口隔离，而是直接编译进了所有 Release 安装包与 Microsoft Store MSIX。
  - 在用户设备上只要进程环境变量包含 `LATCH_W0_SMOKE=1` 即可改变正式二进制行为：
    1. 非 Store 渠道下结合 `LATCH_W4_UPDATE_MANIFEST_URL` + `LATCH_W4_AUTO_INSTALL=1`，可驱使正式程序从任意 URL（含 `http://`）拉取清单并静默安装任意受信任签名程序；
    2. `LATCH_W0_REPORT` 可覆写当前用户可写的任意文件路径；
    3. `LATCH_W2_PERSIST_ACTION` 与内部检查路径会以 `requireBiometric: false` 直接读写用户真实安全存储测试键；
    4. Store 包中带入完整测试 harness 与本地回环 SSH 探测逻辑。
- **修复建议**：将 smoke harness 拆分为独立入口（如 `windows_app/lib/main_smoke.dart`，CI 使用 `flutter build windows -t lib/main_smoke.dart`）或叠加默认 `false` 的编译期 `--dart-define=LATCH_ENABLE_SMOKE=true` 门控。

#### [P1-05] Windows 自更新 Authenticode 校验未绑定发布者身份，且完全禁用吊销检查
- **证据**：`windows_app/windows/runner/flutter_window.cpp:17-44`、`windows_app/lib/platform/windows_app_update_service.dart:186-213`
- **成因与触发路径**：
  - `VerifyAuthenticodeSignature` 仅检查目标文件具备**任意受 Windows 信任的 Authenticode 签名**，未校验签名证书的 Subject / Publisher 或预期指纹。若更新清单源或 CDN/DNS 被劫持，攻击者只需提供任意第三方受信任代码签名证书签名的安装包并配对 `sha256`，即可通过双重校验并被 `/VERYSILENT` 静默执行。
  - `fdwRevocationChecks = WTD_REVOKE_NONE` 连本地缓存的证书吊销信息也完全跳过，证书泄露吊销后仍会被放行。
- **修复建议**：`WinVerifyTrust` 成功后通过 `WTHelperProvDataFromStateData` + `WTHelperGetProvSignerFromChain` 提取叶证书，校验固定发布者 Subject 或证书指纹；启用 `WTD_REVOKE_WHOLECHAIN`（保留 `WTD_CACHE_ONLY_URL_RETRIEVAL` 避免离线阻塞）。

#### [P1-06] Windows 更新清单与安装包下载允许 HTTPS → HTTP 重定向降级，且缺少响应体大小上限
- **证据**：`windows_app/lib/platform/windows_app_update_service.dart:118-126, 261-333`
- **成因与触发路径**：
  - `fetchLatest()` 未校验 `manifestUrl` 必须为 HTTPS；`_defaultFetchManifest` 与 `_defaultDownloadFile` 均未设置 `request.followRedirects = false`，Dart `HttpClient` 默认允许从 HTTPS 301/302 重定向到明文 HTTP。清单请求若被降级为 HTTP，后续依赖的 `sha256`、`size` 和 `installerUrl` 均失去完整性保护。
  - `_defaultFetchManifest` 未限制最大响应体大小，`_defaultDownloadFile` 在 `contentLength == -1` 时未限制最大写入字节数。
- **修复建议**：统一设置 `followRedirects = false`，手动处理最多 5 跳重定向且强制每跳均为 `https`，并为清单（如 256KB）与安装包（如 512MB）设置明确字节上限。

#### [P1-07] `HostWorkspacePage` 跨越 960px 断点缩放窗口时销毁并重建全部三大子页面
- **证据**：`lib/features/workspace/presentation/host_workspace_page.dart:130-150`
- **成因与触发路径**：
  - 宽屏（`Scaffold > Row > Expanded > SafeArea > Column > Expanded > content`）与窄屏（`Scaffold > content`）两棵子树深度不同，且 `content`（`IndexedStack`）未绑定 `GlobalKey`。
  - Windows 窗口拖动或 Win+左/右贴靠分屏跨越 960px 断点时，Flutter 会直接 `dispose()` 并重新 `initState()` 全部子页：正在流式执行的命令被强行取消、命令历史与输入草稿清空、Agent 触发 `detachAgentTmux` 断开会话、监控 24 点历史趋势清空。
- **修复建议**：在 `_HostWorkspacePageState` 中持有 `GlobalKey` 赋给 `IndexedStack`（或保持统一外层脚手架结构），并补充跨 960px 断点缩放的状态保持测试。

#### [P1-08] `WM_GETMINMAXINFO` 未受限于显示器工作区，高 DPI 笔记本最小窗口超屏无法缩小
- **证据**：`windows_app/windows/runner/win32_window.cpp:32-33, 163-176, 269-284`
- **成因与触发路径**：
  - `Win32Window::Create` 已按显示器工作区夹紧初始高度，但 `WM_GETMINMAXINFO` 无条件强制最小尺寸 `720×560` 逻辑像素。在常见 1920×1080 @ 200% DPI（最小窗口物理高度约 `1198px > 1000px` 工作区）或 1366×768 @ 125% DPI 上，窗口会被强行撑出屏幕底部，命令输入栏被任务栏裁切且用户无法拖小。
- **修复建议**：在 `WM_GETMINMAXINFO` 中查询当前显示器 `MONITORINFO.rcWork`，将 `ptMinTrackSize` 夹紧不超过工作区宽高。

#### [P1-09] 独立 Inno 安装器运行中静默自更新存在文件锁缺口且升级完成后不会重启应用
- **证据**：`windows_app/lib/platform/windows_app_update_service.dart:102-107, 335-345`、`windows_app/packaging/latch.iss:37-38, 63`
- **成因与触发路径**：
  - `silentInstallArgs` 传入 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS` 并在 `Process.start(..., detached)` 后主进程未主动退出；同时 `latch.iss` 配置 `CloseApplications=yes`（非 `force`）、无 `AppMutex`、`RestartApplications=no`、`[Run]` 带 `skipifsilent`。
  - 真实原地覆盖升级时，若 Restart Manager 未温和关闭进程会因文件占用静默失败；即使升级成功，Latch 也会直接消失且不会自动重启（CI smoke 从 `build\...\latch.exe` 而非安装目录启动，未覆盖该路径）。
- **修复建议**：配置单实例 `AppMutex`、调整静默升级关闭/重启策略（升级启动后主进程主动退出或配合 `CloseApplications=force` + 升级后拉起），并在 CI 增加真实安装目录原地覆盖升级验证。

---

### C. Windows 打包、签名与 CI 供应链（3 项）

#### [P1-10] 生产签名证书密码写入 `GITHUB_ENV` 跨全 Job 暴露，且临时 PFX 与机器级 Root CA 缺清理
- **证据**：`.github/workflows/build_windows.yml:107-118, 487-492`
- **成因与触发路径**：
  - 工作流早期将 `LATCH_SIGN_PFX` 与明文 `LATCH_SIGN_PASSWORD` 写入 `GITHUB_ENV`，导致后续全部步骤（`flutter pub get`、Rust build script、CMake、被测 `latch.exe`、WACK）均继承生产签名凭据环境变量，且临时 `.pfx` 未在签名后立即删除。
  - `certutil.exe -addstore -f Root/TrustedPublisher/TrustedPeople` 写入机器级存储的测试证书缺少 `if: always()` 清理步骤（迁移至 self-hosted runner 会残留受信任 Root CA）。
- **修复建议**：仅在签名步骤通过 step-level `env:` 注入凭据并在 `finally` 删除 `.pfx`，补充 `if: always()` 清理证书存储步骤。

#### [P1-11] `build_windows.yml` 的 `on.push` 同时声明 `tags` 与 `paths`，分支 push 永不触发且 `paths` 失效
- **证据**：`.github/workflows/build_windows.yml:3-18`
- **成因与触发路径**：
  - 按 GitHub Actions 规则，`on.push` 指定 `tags` 而未指定 `branches` 时，任何分支提交都不会触发 CI；而推送 `windows-v*` tag 时 `paths` 过滤器又会被完全忽略，既缺失日常分支自动回归，又留下失效死配置。
- **修复建议**：拆分为分支回归（`branches` + `paths`，并补充 `windows_app/pubspec.lock`）与 tag 发布两套清晰触发条件，或仅保留 tag + `workflow_dispatch` 并移除无效 `paths`。

#### [P1-12] `publish-windows-release` 缺版本一致性与发布前冲突校验，时间戳与随包二进制签名不完整
- **证据**：`.github/workflows/build_windows.yml:22-24, 150-214, 730-760`、`windows_app/tool/sign_windows.ps1:11-36`、`windows_app/packaging/latch.iss`
- **成因与触发路径**：
  - 全工作流 15+ 处硬编码 `1.2.9.1`/`1.2.9.0`，发布 job 直接取 `GITHUB_REF_NAME#windows-v` 却未校验其是否与 `APP_VERSION` / 安装包版本 / `pubspec.yaml` 一致；未在构建前检查目标 Release 是否已存在，且 `cancel-in-progress: true` 未豁免发布 tag。
  - `sign_windows.ps1` 使用旧版 `Set-AuthenticodeSignature -TimestampServer`（非 RFC 3161 `/tr /td SHA256`）且未断言 `$verify.TimeStamperCertificate -ne $null`，若时间戳附着失败，证书过期后历史包签名将失效；加载的 `X509Certificate2` 也未 `.Dispose()`。
  - `latch.iss` 未配置 `SignedUninstaller=yes`，内部 `unins000.exe` 及随包 DLL（`latch_core.dll`、`flutter_windows.dll`、插件 DLL）均未签名。
- **修复建议**：将版本号收敛为单一来源并在构建前校验 tag 一致性与 Release 冲突；统一 `sign_windows.ps1` 使用 `signtool.exe /fd SHA256 /tr ... /td SHA256` 并强制校验时间戳证书；为 `unins000.exe` 与随包原生 DLL 补齐签名。

---

## 三、P2 问题清单（13 项 · 中优先）

### A. Android 与共享核心（2 项）

#### [P2-01] `HostsPage` 首页常驻全主机高频监控订阅 + 每 2 秒轮询静态握手延迟
- **证据**：`lib/features/hosts/presentation/hosts_page.dart:49-179, 203`、`lib/features/hosts/state/host_controllers.dart:890-911`
- **问题**：`_latencyTimer` 每 2 秒对每台已连接主机轮询一次仅在建连时记录的静态 `last_handshake_ms`（连上后永不变化，纯空转 FFI/Actor）；`_syncHealthSubscriptions` 为首页每一台已连接主机永久保持 `watchMetrics` 流（最低 0.5s 一次 SSH `exec`），即使停在首页或进入单机工作台也不停止其余主机采样，显著增加耗电与流量；且 `build()` 末尾无条件调用 `_scheduleHealthSync()`。
- **建议**：移除静态握手延迟 2s 轮询（仅连接/重连后刷新一次或改为显式 RTT 探测）；首页健康采样使用独立低频间隔并在非首页暂停非当前主机订阅。

#### [P2-02] `SettingsPage` 宽屏双列布局依赖硬编码下标切片
- **证据**：`lib/features/settings/presentation/settings_page.dart:393, 400`
- **问题**：`children.sublist(0, 5)` 与 `children.sublist(6)` 强耦合顶层 13 项的精确下标，后续增删任意设置卡极易造成错列、丢项或 `RangeError`。
- **建议**：改为显式 `leftCards` / `rightCards` 分组构建。

---

### B. Windows 应用、C++ Runner 与宽屏布局（6 项）

#### [P2-03] `AboutPage` / `AppearancePage` 宽屏侧栏点击“设置”无响应
- **证据**：`lib/widgets/desktop_shell.dart:331-360`、`lib/features/settings/presentation/about_page.dart:152-153`、`lib/features/settings/presentation/appearance_page.dart:196-197`
- **问题**：两页调用 `desktopSettingsNavItems` 时传入 `selectedId: 'settings'`，导致 `onTap` 恒为 `null`，返回设置首页的 `Navigator.of(context).maybePop()` 分支成为死代码。

#### [P2-04] `WindowsBiometricAuthenticator` 单例 `_lastFailureMessage` 并发竞态且高危命令文案错位
- **证据**：`windows_app/lib/platform/windows_biometric_authenticator.dart:33-91`、`lib/features/command_deck/presentation/command_deck_page.dart:1338-1359`
- **问题**：`isAvailable()` 返回 `true` 时未清除旧 `_lastFailureMessage`，并发 `authenticate()` 会互相清空失败详情；且错误文案全部硬编码后缀“已拒绝读取凭证。”，导致高危命令放行取消时出现错位提示。

#### [P2-05] `FlutterWindow::MessageHandler` 处理 `WM_FONTCHANGE` 未判空 `flutter_controller_`
- **证据**：`windows_app/windows/runner/flutter_window.cpp:154-167`
- **问题**：窗口创建早期或 `OnDestroy()` 释放 `flutter_controller_` 后收到系统广播 `WM_FONTCHANGE`，`flutter_controller_->engine()->ReloadSystemFonts()` 将空指针解引用崩溃。

#### [P2-06] `DesktopSidebar` 的 `ValueKey` 绑定 `$selectedId` 导致每次切页签重建整棵侧栏
- **证据**：`lib/widgets/desktop_shell.dart:63`
- **问题**：`ValueKey('desktop-sidebar-panel-$selectedId')` 在切换监控/命令台/Agent 页签时销毁重建整棵侧栏，打断 `StatusPulseDot` 动画与点击波纹（全仓无测试依赖该 key）。

#### [P2-07] `CommandDeckPage` 桌面断点不一致且宽屏“快捷动作”标题居中偏移
- **证据**：`lib/features/command_deck/presentation/command_deck_page.dart:181-188, 333-336`
- **问题**：内部判断 `constraints.maxWidth >= 700` 未与外层 `960px` 宽屏断点对齐，在 `700~959px` 窄屏底栏模式下混用桌面布局；宽屏“快捷动作”标题缺少 `Align(alignment: Alignment.centerLeft)` 导致居中偏移。

#### [P2-08] 缺少单实例互斥锁，多开窗口并发写主机/设置存在静默覆盖风险
- **证据**：`windows_app/windows/runner/main.cpp:8-43`
- **问题**：允许同时打开多个 Latch 进程，并发写 `flutter_secure_storage` 中的 `latch.hosts.v1` 与 `latch.settings.v1` JSON 时后写会静默覆盖先写，并加剧静默升级时的文件锁风险。

---

### C. Windows 打包、MSIX Store 与 CI（5 项）

#### [P2-09] `latch.iss` 含中文卸载弹窗但无 UTF-8 BOM，英文 CI Runner 编译必现乱码
- **证据**：`windows_app/packaging/latch.iss:49-50, 69`（文件开头实测无 `EF BB BF` BOM）
- **问题**：Inno Setup 6 在英文 `windows-latest` Runner 上按 CP1252 解码无 BOM `.iss`，第 69 行中文卸载提示会编译成乱码；且 `[Languages]` 仅声明 `english`，界面语言混杂。

#### [P2-10] WACK XML 校验缺少空结果集保护与包身份核对
- **证据**：`.github/workflows/build_windows.yml:540-564`
- **问题**：未断言 `SelectNodes('//REQUIREMENT/TEST').Count -gt 0` 及报告根节点的 `APP_NAME`/`APP_VERSION` 匹配本次包；若未来 WACK XML 引入默认命名空间，无前缀 XPath 将返回 0 个节点静默放行全部必选测试项。

#### [P2-11] CI 图标同步校验顺序架空 `-Check`，且 `-Check` 不校验 `.ico` 像素同步
- **证据**：`.github/workflows/build_windows.yml:134-138`、`windows_app/tool/sync_icon.ps1:131-142`
- **问题**：CI 先执行 `sync_icon.ps1` 覆盖同步再执行 `-Check`，导致漏提交图标同步永远无法被拦截；且 `-Check` 仅检查 `.ico` 文件头与尺寸列表，不校验像素内容是否过期。

#### [P2-12] MSIX 清单/脚本边界与 Store 语言、版本及隐私披露一致性
- **证据**：`windows_app/tool/build_msix.ps1:117-128, 143, 160`、`windows_app/msix/AppxManifest.template.xml:16, 25-28`、`windows_app/pubspec.yaml:4`、`windows_app/msix/listing/StoreListing.md:32, 161`、`docs/WINDOWS_STORE.md:64`、`PRIVACY.md:38, 62`
- **问题**：
  - `build_msix.ps1` 用命令行 `/p $SignPassword` 传密且模板替换未做 XML 转义与 `[xml]` 结构校验；
  - `AppxManifest.template.xml` 同时声明 `zh-CN` 与 `en-US` 资源但应用仅中文 UI，存在 Store Policy 10.1 审核质疑风险；
  - MSIX 包版本 `1.2.9.0` 与关于页 `APP_VERSION`（`1.2.9.1`）展示不一致；`docs/WINDOWS_STORE.md:64` 示例 `1.2.9.2` 与末位必须为 `0` 规则矛盾；
  - 宽屏改造后 `StoreListing.md:161` 所用裁切 Android 截图应替换为真实桌面截图；若后续启用独立 Inno 安装器渠道，需同步更新 `PRIVACY.md` 对卸载保留数据与请求 `windows.json` 的说明。

#### [P2-13] 脚本参数/退出码、覆盖升级残留、`analysis_options.yaml` 排除覆盖与锁文件漂移
- **证据**：`windows_app/tool/build_installer.ps1:4, 60, 75`、`windows_app/packaging/latch.iss:56`、`windows_app/analysis_options.yaml:1-4`、`windows_app/pubspec.lock`、`windows_app/msix/listing/LatchVPS-StoreListingImages.zip`
- **问题**：
  - `build_installer.ps1` 未校验 `$AppVersion` 格式且递归调用 `-ChecksumOnly` 未检查 `$LASTEXITCODE`；
  - `latch.iss` 缺 `[InstallDelete]`，未来删除/重命名 DLL 时覆盖升级会残留旧文件；
  - `windows_app/analysis_options.yaml` 的 `exclude: [windows/**]` 会覆盖父配置的 `build/**` 排除；
  - 根 `pubspec.lock` 与 `windows_app/pubspec.lock` 存在 11 个传递依赖漂移，且 `jni` 被带入 `windows_app/windows/flutter/generated_plugins.cmake`；
  - `LatchVPS-StoreListingImages.zip`（1.7MB）与同目录 PNG 重复入库，易发生内容漂移。

---

## 四、已核实无问题的设计亮点

1. **既有安全与隐私修复保持完整**：`showHostRegion` 仍默认关闭（`c7a2abe` 仅恢复默认 `SwitchListTile` 控件样式，未改动隐私默认值）；`about_page.dart` 接管更新弹窗后完整保留 `PopScope`、SHA-256 强制校验与失败清缓存重下；`ConnectionKeepAliveService.kt` 新增 `acquireWakeLock()` 幂等安全。
2. **Windows 安全边界整体扎实**：Windows Hello 严格 fail-closed，无绕过/静默降级；启动安装器使用 `Process.start`（`runInShell: false` + 固定常量参数）无命令注入；`GetPackageFullNameUtf8` 缓冲区二次查询与 `WinVerifyTrust` 状态句柄释放均无越界或泄漏；Store 渠道通过编译期 `LATCH_STORE_BUILD` + 运行期 `GetCurrentPackageFullName` 双重禁用自更新；独立 Windows Release 使用 `--latest=false` 保护 Android Latest；WACK 与包内 DPAPI/Store 端到端测试已接入 CI 闭环。

---

## 五、优先修复顺序建议

1. **立即修复（影响 Android/Windows 现网体验与 Store 上架合规）**：`P1-04`（剥离正式包 `LATCH_W0_SMOKE`）、`P1-01`（CSI 光标上限防 OOM）、`P1-02`（`reorderHosts` 入串行队列）、`P1-03`（恢复命令台 `bottomInset`）、`P1-07`（工作台跨断点状态保持），并补跑一次最新 `master` 的 **Android ARM64 CI**。
2. **启用 Windows 独立安装器发布前必须完成**：`P1-05`（Authenticode 发布者绑定与吊销检查）、`P1-06`（禁止更新请求 HTTPS→HTTP 降级）、`P1-08`（`WM_GETMINMAXINFO` 高 DPI 夹紧）、`P1-09` & `P2-09`（Inno UTF-8 BOM、`AppMutex`、升级重启与签名）、`P1-10`/`P1-11`/`P1-12`（CI 凭据隔离、触发器修复、版本校验与 RFC 3161 时间戳校验）。
3. **体验与工程清理**：按 `P2-01`–`P2-13` 逐项收口，并补齐 `720×560` 矮窗、跨 960px 缩放、真实 `HttpClient` 重定向与窄屏命令台防遮挡测试。

---

## 六、修复执行记录（2026-12-19）

> 以下改动基于提交 `18082bc` 的当前工作区执行（涵盖第一轮基础修复 + 第二轮复核纠偏与 C++/CI 补齐），遵循最小改动与“先读后改、逐项验证”原则；**目前尚未提交 Git**。经用户授权已联网拉取 `windows_app/pubspec.lock` 锁定缓存包（未改动 `pubspec.lock`）；本机使用 VS 2022 BuildTools（MSVC `14.44.35207`）+ Windows 10 SDK（`10.0.26100.0`）完成了 C++ Runner 严格编译检查（`/W4 /WX`）及根工程与 `windows_app` 全量单测；仅未安装 Inno Setup 6（`iscc.exe`）。

### 6.1 P1 修复情况（11 项已完成，1 项部分完成，0 项跳过）

| 编号 | 状态 | 修改文件 | 改动摘要 | 验证情况 |
|---|---|---|---|---|
| **P1-01** | 已完成 | `lib/features/command_deck/models/terminal_output.dart`、`test/features/command_deck/terminal_output_test.dart` | 新增 `maxRows = 10000`、`maxCols = 4096`；对制表符、`8`/`u` 恢复光标、`countParam`、`_moveRow`、`_ensureRow`、`_nextLine`、`_writeRune` 全部夹紧；新增超大 CSI 坐标防 OOM 单测 | 全量根工程测试通过 |
| **P1-02** | 已完成 | `lib/features/hosts/state/host_controllers.dart`、`test/features/hosts/host_controllers_test.dart` | 将 `reorderHosts` 重排移入 `_enqueue` 回调内部，基于最新 `_loadedHosts()` 按 `movedId` 重排并先落盘再更新状态；新增并发 `saveHost` 不被覆盖单测 | 全量根工程测试通过 |
| **P1-03** | 已完成 | `lib/features/command_deck/presentation/command_deck_page.dart`、`test/features/command_deck/command_deck_page_test.dart` | 恢复 `final inputBottomPadding = bottomInset + (desktop ? 116.0 : 108.0);`；新增 `bottomInset` 预留空间组件测试 | 全量根工程测试通过 |
| **P1-04** | 已完成 | `windows_app/lib/main.dart`、`.github/workflows/build_windows.yml` | 新增编译期常量 `kWindowsEnableSmoke = bool.fromEnvironment('LATCH_ENABLE_SMOKE')` 门控 `smokeMode`（默认 `false`，Dart AOT tree-shaking 移除 `_runSmoke`）；CI 拆分 smoke 构建（`LATCH_ENABLE_SMOKE=true`）与最终正式独立/Store 构建（不带开关），并在打包前校验 `data/app.so` 不含 `LATCH_W4_AUTO_INSTALL`/`LATCH_W0_REPORT`；WACK 对最终无 smoke Store MSIX 执行 | `windows_app` 分析与 48/48 单测通过；YAML & PowerShell AST 通过 |
| **P1-05** | 已完成 | `windows_app/windows/runner/flutter_window.cpp`、`windows_app/windows/runner/CMakeLists.txt` | 链接 `crypt32.lib`；`ExtractAuthenticodeSubject` 启用 `WTD_REVOKE_WHOLECHAIN`（保留 `WTD_CACHE_ONLY_URL_RETRIEVAL` 防离线阻塞），通过 `WTHelperProvDataFromStateData` 提取叶证书 Subject，并与当前运行进程 `latch.exe` 签名叶证书 Subject 强制比对（fail-closed） | MSVC 2022 `/std:c++17 /W4 /WX` 编译零警告通过 |
| **P1-06** | 已完成 | `windows_app/lib/platform/windows_app_update_service.dart`、`windows_app/test/windows_app_update_service_test.dart` | 新增 `maxRedirects = 5`、`maxManifestBytes = 256KB`、`maxInstallerBytes = 512MB`；`fetchLatest()` 强制 HTTPS；新增 `_openHttpsGet` 禁用自动重定向并逐跳强制 HTTPS（drain 响应体）；清单与安装包流均加字节上限；补充单测 | `windows_app` 48/48 单测通过 |
| **P1-07** | 已完成 | `lib/features/workspace/presentation/host_workspace_page.dart`、`test/features/workspace/workspace_flow_test.dart` | 在 `_HostWorkspacePageState` 持有 `GlobalKey _contentKey` 并赋给 `IndexedStack`，跨 960px 断点不销毁子页；新增跨断点状态保持测试 | 全量根工程测试通过 |
| **P1-08** | 已完成 | `windows_app/windows/runner/win32_window.cpp` | `WM_GETMINMAXINFO` 查询当前显示器 `MONITORINFO.rcWork`，将 `ptMinTrackSize` 夹紧不超过工作区宽高 | MSVC 2022 `/std:c++17 /W4 /WX` 编译零警告通过 |
| **P1-09** | 已完成 | `windows_app/packaging/latch.iss`、`windows_app/lib/platform/windows_app_update_service.dart`、`windows_app/lib/main.dart`、`windows_app/test/windows_app_update_service_test.dart` | `latch.iss` 配置 `AppMutex=Local\Latch.SingleInstance.Mutex`、`CloseApplications=force`、`RestartApplications=yes` 及按 `/LATCH_RELAUNCH` 静默升级后重启的 `[Run]` 规则（不影响普通静默安装）；`WindowsAppUpdateService` 追加 `/FORCECLOSEAPPLICATIONS`、支持 `relaunchAfterInstall` 与 `onInstallerLaunched`；正式实例启动安装器后 250ms 主动 `exit(0)` 释放文件锁与互斥锁 | `windows_app` 48/48 单测通过；`latch.iss` UTF-8 BOM 校验通过（待 CI `iscc.exe` 编译实测） |
| **P1-10** | 已完成 | `.github/workflows/build_windows.yml` | 停止向 `GITHUB_ENV` 写入签名 PFX 与密码；生产 PFX 仅在签名步骤通过 step-level `env:` 注入并在 `finally` 删除；新增 `if: always()` 步骤清理临时文件并 `certutil.exe -delstore` 移除测试证书 | PyYAML 与 18 个 PowerShell 步骤 AST 校验通过 |
| **P1-11** | 已完成 | `.github/workflows/build_windows.yml` | 移除 `on.push.tags: ['windows-v*']` 下失效的 `paths:` 过滤块，保留 `workflow_dispatch` 与 `push.tags` | PyYAML 校验通过 |
| **P1-12** | 部分完成 | `.github/workflows/build_windows.yml`、`windows_app/tool/sign_windows.ps1` | 顶层集中 `WINDOWS_APP_VERSION`、`WINDOWS_PREV_APP_VERSION`、`WINDOWS_MSIX_VERSION`；`cancel-in-progress` 豁免 `windows-v*` tag；新增发布前 tag 一致性与 Release 冲突检查（区分 404 与非预期错误，避免 `pwsh` 下 `ErrorActionPreference=Stop` 误中断）；为 `latch.exe` 与随包原生 DLL 签名；`sign_windows.ps1` 改用 `signtool.exe /fd SHA256 /tr ... /td SHA256` 并强制断言 `TimeStamperCertificate != $null` 及 `.Dispose()`。**未改**：`latch.iss` `SignedUninstaller=yes`（本机无 `iscc.exe` 实测引号规则） | PyYAML 与 PowerShell AST 校验通过 |

### 6.2 P2 修复情况（9 项已完成，4 项部分完成，0 项跳过）

| 编号 | 状态 | 修改文件 | 改动摘要 | 验证情况 |
|---|---|---|---|---|
| **P2-01** | 已完成 | `lib/features/hosts/presentation/hosts_page.dart`、`test/features/hosts/hosts_page_test.dart` | 移除 2 秒静态握手延迟轮询（建连/重连已刷新）；首页健康采样改为最小 5s 间隔并在非当前路由（`ModalRoute.isCurrentOf`）时暂停订阅；移除 `build()` 末尾无条件 `_scheduleHealthSync()`；同步更新 `hosts_page_test.dart` 验证不再 2s 轮询且显式刷新延迟颜色阈值正常 | 全量根工程测试通过 |
| **P2-02** | 已完成 | `lib/features/settings/presentation/settings_page.dart` | 移除 `sublist(0, 5)` / `sublist(6)`，改为显式 `leftCards` 与 `rightCards` 分组 | 全量根工程测试与 `windows_app` 布局测试通过 |
| **P2-03** | 已完成 | `lib/features/settings/presentation/about_page.dart`、`lib/features/settings/presentation/appearance_page.dart` | 调用 `desktopSettingsNavItems` 时传入 `onSettingsTap: () => Navigator.of(context).maybePop()`，保留高亮同时恢复点击返回设置首页 | 全量根工程与 `windows_app` 测试通过 |
| **P2-04** | 已完成 | `windows_app/lib/platform/windows_biometric_authenticator.dart`、`windows_app/test/windows_biometric_authenticator_test.dart` | `isAvailable()` 返回 `true` 时清除旧 `_lastFailureMessage`；新增 `_authQueue` 串行化并发 `authenticate()` 调用避免弹窗冲突与错误互相覆盖；文案后缀统一为“已拒绝执行当前操作。”；补充单测 | `windows_app` 48/48 单测通过 |
| **P2-05** | 已完成 | `windows_app/windows/runner/flutter_window.cpp` | `WM_FONTCHANGE` 增加 `if (flutter_controller_ && flutter_controller_->engine())` 判空保护 | MSVC 2022 `/std:c++17 /W4 /WX` 编译零警告通过 |
| **P2-06** | 已完成 | `lib/widgets/desktop_shell.dart` | 移除绑定 `$selectedId` 的 `ValueKey('desktop-sidebar-panel-$selectedId')`，避免切页签销毁重建侧栏 | 全量根工程与 `windows_app` 测试通过 |
| **P2-07** | 已完成 | `lib/features/command_deck/presentation/command_deck_page.dart` | 桌面断点改为 `useWideLayout(context, policy)` 与外层 960px 断点对齐；宽屏“快捷动作”标题补齐 `Align(alignment: Alignment.centerLeft)` | 全量根工程与 `windows_app` 测试通过 |
| **P2-08** | 已完成 | `windows_app/windows/runner/main.cpp` | 非 smoke 进程启动时创建会话级单实例互斥锁 `Local\Latch.SingleInstance.Mutex`（与 `latch.iss` `AppMutex` 一致）；多开时唤醒已有 Latch 窗口并直接退出，RAII 释放句柄 | MSVC 2022 `/std:c++17 /W4 /WX` 编译零警告通过 |
| **P2-09** | 部分完成 | `windows_app/packaging/latch.iss` | 已补齐并校验 UTF-8 BOM（`EF BB BF`，合法 UTF-8），防止英文 CI Runner 解码中文卸载提示乱码；**未改**：`[Languages]`（缺本地 `iscc.exe` 验证官方安装包是否内置 `ChineseSimplified.isl`） | UTF-8 BOM 校验通过 |
| **P2-10** | 已完成 | `.github/workflows/build_windows.yml` | WACK XML 校验增加 `//REQUIREMENT/TEST` 空结果集拦截，以及 `APP_NAME`（兼容 `Latch\s*VPS`）与 `APP_VERSION` 身份匹配校验 | PyYAML 与 PowerShell AST 校验通过 |
| **P2-11** | 部分完成 | `.github/workflows/build_windows.yml` | 移除 CI 中先覆盖执行的 `sync_icon.ps1`，仅保留 `sync_icon.ps1 -Check`；**未改**：未在 `-Check` 中新增易受跨环境 GDI+ 差异影响的 `.ico` 像素重绘比对 | 本地 `sync_icon.ps1 -Check` 通过（SHA-256 一致） |
| **P2-12** | 部分完成 | `windows_app/tool/build_msix.ps1`、`docs/WINDOWS_STORE.md` | `build_msix.ps1` 模板替换值增加 `SecurityElement::Escape` XML 转义及写盘前 `[xml]` 校验；`docs/WINDOWS_STORE.md:64` 示例版本 `1.2.9.2` 修正为 `1.2.10.0`。**未改**：`signtool.exe` 无替代 `/p` 参数；`AppxManifest.template.xml` 保留 `en-US`；`StoreListing.md` 实机截图、`PRIVACY.md` 独立安装器说明及版本号对齐待发布决策 | PowerShell AST 校验通过 |
| **P2-13** | 部分完成 | `windows_app/tool/build_installer.ps1`、`windows_app/analysis_options.yaml` | `build_installer.ps1` 增加 `$AppVersion` 格式校验并抽取 `Write-InstallerChecksum` 函数替代递归调用；`windows_app/analysis_options.yaml` 补回 `build/**` 排除。**未改**：`latch.iss` `[InstallDelete]`（缺 `iscc.exe` 且无明确待删列表）、`windows_app/pubspec.lock`（按要求不改 lockfile）、`LatchVPS-StoreListingImages.zip`（保留已入库资产） | PowerShell AST 与 `windows_app` `flutter analyze` 通过 |

### 6.3 当前工作区汇总与待补验证

- **已通过本地全量检查**：
  - 根工程 `flutter analyze --no-pub`：零问题；全量 `flutter test --no-pub`：181/181 通过；
  - `windows_app` `flutter analyze --no-pub`：零问题；全量 `flutter test --no-pub`：48/48 通过；
  - Windows C++ Runner（`flutter_window.cpp`、`win32_window.cpp`、`main.cpp`）：VS 2022 MSVC `14.44.35207` `/std:c++17 /W4 /WX` 严格编译零警告通过；
  - 脚本与 CI 语法：`build_installer.ps1`、`build_msix.ps1`、`sign_windows.ps1` 及 `build_windows.yml` 全部 18 个 PowerShell 步骤 AST 与 PyYAML 校验通过；
  - `sync_icon.ps1 -Check`、`latch.iss` UTF-8 BOM 及 `git diff --check` 通过。
- **待补验证（推送后由 GitHub Actions 完成）**：
  1. 补跑最新代码的 **Android ARM64 CI**；
  2. 通过 **Windows Desktop CI** 实测分阶段无 smoke 独立/Store 构建、`app.so` 剥离断言、新 `VerifyAuthenticodeSignature` 发布者绑定与吊销检查、`latch.iss`（BOM + `AppMutex` + `CloseApplications=force` + `/LATCH_RELAUNCH`）编译与升级生命周期、WACK 新校验及证书清理步骤。
