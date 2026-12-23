# Latch Windows App

独立 Windows Flutter 应用目录。通过 path 依赖复用根工程 `../lib`（`package:latch`）与 `../rust_builder` / `../rust`。

方案与阶段门禁见 [`../docs/WINDOWS_PLAN.md`](../docs/WINDOWS_PLAN.md)，Store 上架步骤见 [`../docs/WINDOWS_STORE.md`](../docs/WINDOWS_STORE.md)。当前已完成 **W0–W4**（W4 CI Run `50306121006`）以及 **W5 Microsoft Store（MSIX）打包与 Store 渠道改造**（2026-12-19）：包含 Latch 图标、客户区/最小窗口尺寸、Windows 凭证/Windows Hello/更新/URL 平台服务、Windows 文案、桌面交互与 DPI/布局回归，以及 Inno Setup 安装器、Authenticode 签名、可信 HTTPS 本地自动更新、静默安装/覆盖升级/卸载和无管理员 per-user 运行验证。正式 Windows 渠道为 **MSIX + Microsoft Store（Store-only）**。首次提交 `1.2.9.0`（应用显示 `1.2.9.1`）正在 Store 认证；当前已准备更新版本 **应用 `1.2.10.1` / MSIX 包 `1.2.10.0`**（宽屏布局、字体修复、移除开关悬停虚影、移除 Windows 手动“检查更新”入口），待首次认证通过后作为更新包提交。W4 Inno 安装器/自更新代码仅保留为开发内测与 CI 回归能力。

## W0/W1 已落地内容

- `windows_app` 通过 path 依赖编译共享 `LatchApp`、Rust FFI 与平台插件，独立锁文件见 `pubspec.lock`。
- Runner：可执行文件 `latch.exe`、窗口标题 `Latch`、默认 `1280×820` 逻辑像素（按当前显示器工作区自动收敛，避免超出屏幕）、按 DPI 缩放的最小窗口 `720×560`；窗口宽度窄于 `960` 逻辑像素时回退既有窄屏布局。
- 图标：`tool/sync_icon.ps1` 从 `../assets/branding/app_icon.png` 同步 PNG 并生成 7 个尺寸的 Latch ICO；`-Check` 可校验同步状态。换图标后先运行脚本。
- 启动 smoke（`LATCH_W0_SMOKE=1`）调用 Rust `evaluateCommandRisk` FFI，验证 4KB/16KB 私钥样式负载的 Windows 安全存储往返，检测 Windows Hello 插件可调用性，并渲染共享 `LatchApp` 首帧后写入 JSON 报告。
- Windows release 包包含 `latch.exe`、`latch_core.dll`、`flutter_secure_storage_windows_plugin.dll`、`local_auth_windows_plugin.dll`、`flutter_windows.dll` 等。

```powershell
flutter pub get --enforce-lockfile
pwsh ./tool/sync_icon.ps1 -Check
flutter analyze --no-pub
flutter test --no-pub
flutter build windows --release --dart-define=APP_VERSION=1.2.10.1

# Store 渠道构建（关闭应用内自更新）
flutter build windows --release --dart-define=APP_VERSION=1.2.10.1 --dart-define=LATCH_STORE_BUILD=true
```

CI：`.github/workflows/build_windows.yml`（`Windows Desktop CI`，手动触发、`windows-v*` tag 或 Windows 相关路径触发）。

- CI 产出 artifact `latch-windows-x64-build`：W4 内测产物（`Latch-Setup-x64.exe`、`.sha256`、测试签名 zip、`windows-test.json`、`signing-mode.txt` 与 smoke 报告）以及 Store 产物（`LatchVPS-1.2.10.0-x64.msix`、`.sha256`、`.msixupload`、`AppxManifest.xml`、WACK/包内 smoke/持久化报告与 `store-listing/`）。
- 无生产证书时 W4 安装器为 `test-ephemeral` 测试签名构建，仅用于开发内测，不可对外正式分发；Store MSIX 同样使用 CI 临时测试证书完成本地安装验证，提交 Partner Center 后由 Microsoft Store 认证重签，不作为独立安装包分发。

## W2 平台服务

- `lib/platform/windows_biometric_authenticator.dart`：Windows Hello 封装与可操作失败提示；无 Hello 时拒绝读取凭证。
- `lib/platform/windows_app_update_service.dart`：独立 `windows.json` 清单校验、下载到 `%LOCALAPPDATA%\Latch\updates\`、大小与 SHA-256 校验、Authenticode 验签后启动安装器。
- `lib/platform/windows_platform_bridge.dart` + `windows/runner/flutter_window.cpp`：`WinVerifyTrust` 与 `ShellExecuteW` 原生方法通道。
- `lib/platform/windows_platform_policy.dart`：隐藏 Android 后台保活设置，切换 Windows 安装包更新文案。
- `tool/w2_ssh_loopback_server.py`：仅用于 CI 的回环密码认证 SSH 验证服务。
- 自动化测试 48 项（含 `desktop_interaction_test.dart`、`windows_layout_regression_test.dart`、`windows_desktop_layout_test.dart`、更新服务、Store 渠道策略与 MSIX/列表素材测试），覆盖键盘/IME/Esc/焦点/滚轮/Tooltip、100–200% DPI、最小窗口 `390×720` 与宽屏 `960×664`/`1280×820`、5 套配色×明暗×液态玻璃、实时缩放、各页溢出、宽屏侧栏/网格/工作台/设置/外观/关于、更新清单/下载摘要/签名/静默参数、Store 版禁用外部更新服务与清单/图标尺寸校验。
- Win32 Runner 将默认 `1280×820` 与最小 `720×560` 按客户区经 `AdjustWindowRectExForDpi` 换算为外框，并按显示器工作区收敛默认尺寸；smoke 报告记录实际视口。

## W4 安装包、签名与更新

- `packaging/latch.iss`：Inno Setup per-user 安装脚本，默认安装到 `%LOCALAPPDATA%\Programs\Latch`，无需管理员权限，创建开始菜单与桌面快捷方式；卸载保留用户凭证与设置并提示。
- `tool/build_installer.ps1`：构建并生成 `Latch-Setup-x64.exe` 与 `.sha256`；可用 `-ChecksumOnly` 重算签名后的摘要。
- `tool/sign_windows.ps1` + `tool/create_test_cert.py`：生产证书 Secrets 或 CI 临时测试证书链签名与校验；`tool/w4_update_server.py` 为 CI 提供可信 HTTPS 测试清单/安装器。
- CI 产出 artifact `latch-windows-x64-build`：`Latch-Setup-x64.exe`、`.sha256`、测试签名 zip、`windows-test.json`、`signing-mode.txt` 与 smoke/安装后报告。
- 本地已实测：可信 HTTPS 更新清单与下载、SHA-256/大小校验、篡改拒绝、签名/未签名判定、启动真实静默安装器、自动安装 `1.2.10.1`、安装后启动、静默卸载、`1.2.9.0` 干净安装、覆盖升级 `1.2.10.1` 与最终卸载无残留进程。
- 注意：本次 CI 使用 `test-ephemeral` 临时测试证书（`WINDOWS_CERT_PFX_BASE64` / `WINDOWS_CERT_PASSWORD` / `WINDOWS_TIMESTAMP_URL` Secrets 配置后切换 `production`）；对外发布需生产证书并完成 W5 官网/公开 `windows.json` 部署。
- 仍待真机人工确认：Windows Hello 实际弹窗、中文 IME 候选窗体验、真实显示器 150%/200% 缩放观感，以及生产证书签名后的 SmartScreen 信誉。

## W5 Microsoft Store（MSIX）

- 2026-12-19：产品身份按 Partner Center 草稿配置为 `Package/Identity/Name=zavier.LatchVPS`、`Publisher=CN=880C5A09-57F8-4A18-8304-003AE41070AD`、`PublisherDisplayName=zavier`、显示名 `Latch VPS`；MSIX 包版本 `1.2.9.0`（Store 要求末段 Revision 为 `0`；应用内显示版本仍为 `1.2.9.1`），x64、`Windows.Desktop`（最低 `10.0.17763.0`）、`runFullTrust`、`internetClient`，声明 `Microsoft.VCLibs.140.00.UWPDesktop` 依赖；`build_msix.ps1` 会校验版本四段格式、各段 ≤65535 且末段为 `0`。
- 清单与图标：`msix/AppxManifest.template.xml` 与 `msix/Assets/`（StoreLogo 50×50、44×44、150×150、310×310、310×150、Splash 620×300 及 44×44 unplated 16/24/32/48/256 变体）；`tool/build_msix.ps1` 复制 release 目录（`latch.exe`、`latch_core.dll`、插件 DLL、`data/`），执行 `makepri` + `makeappx` 生成 MSIX，按需 `signtool` 签名与校验，并生成 `.msixupload` 与 `.sha256`。
- Store 渠道禁用应用内自更新：`--dart-define=LATCH_STORE_BUILD=true` 时使用 `WindowsStoreManagedUpdateService`（`fetchLatest` 返回 null，`downloadApk`/`installApk` 抛 `UnsupportedError`，不访问 `windows.json`、不启动外部安装器）；启动时同时检测 MSIX 包身份，已打包应用即使漏传开关也强制使用 Store 策略。关于页在 Store 模式下隐藏手动检查更新并显示“由 Microsoft Store 自动提供更新”；W4 自更新/Inno 代码仅保留在非 Store 构建。
- Store 上架素材：`msix/listing/` 包含填充后的 `listingData-9N8H6G669D70-filled.csv`（`default` 英文 + `zh*` 简体中文）、`StoreListing.md` 中英文文案、`StoreLogo300x300.png` 与 5 张 1920×1080 Windows 截图；上架检查清单见 [`../docs/WINDOWS_STORE.md`](../docs/WINDOWS_STORE.md)。
- CI 验证：W4 回归保持原样；新增 Store release 重建、临时测试证书（Subject `CN=880C5A09-57F8-4A18-8304-003AE41070AD`）签名与 `Get-AuthenticodeSignature` 校验、WACK 自检、安装 VCLibs 依赖与 `Add-AppxPackage`、通过 `Invoke-CommandInDesktopPackage` 以包身份运行 smoke（验证 `store_build`、Store 更新策略、包全名一致、Rust DLL、DPAPI、Windows Hello、首帧渲染）并在第二个进程验证凭证持久化，同时归档 WACK/smoke/持久化报告。
- CI 运行结果与产物摘要：

- 最终 CI Run [`50431978457`](https://github.com/lincux0/latch/actions/runs/50431978457)（commit `ef8f324`）全绿；Artifact `latch-windows-x64-build` 中 `LatchVPS-1.2.9.0-x64.msix` 为 15,652,053 字节（SHA-256 `105f822567a9becd944567d71fafeccd460b955f22ea6f0332338ed1e377f675`），`LatchVPS-1.2.9.0-x64.msixupload` 为 15,594,122 字节（SHA-256 `ee0a5a742301d66dcc46ee2a22f11d3a2ba0383e6ad45423ee60bd7ba6fa673d`）。
- Store 包版本为 `1.2.9.0`（Partner Center 要求 Revision 为 `0`；首次上传的 `1.2.9.1` 被以此拒绝，应用内显示版本仍为 `1.2.9.1`）。`build_msix.ps1` 默认 `Version` 及 CI 产物名均已改为 `1.2.9.0` 并校验末段 `0`。
- WACK：`OVERALL_RESULT=PASS`（Centennial，`zavier.LatchVPS` 1.2.9.0），必选 13/13 通过，可选启发式 2 项非通过（`NOTICES.Z` 归档识别与全信任桌面应用进程启动 API/命令字符串引用），属预期。
- 包内 smoke：`store_build=true`、`store_managed_update_service=true`、`windows_update_service_configured=false`、`store_update_policy.ok=true`、`package_full_name=zavier.LatchVPS_1.2.9.0_x64__213wbb7h06a2r`、`packaged=true`、Rust/DPAPI/Windows Hello/首帧渲染通过；第二进程凭证持久化 `matches=true`。
- `windows_app` 40 项测试全绿；根工程 177 项 Flutter 测试与 Rust 87 项测试保持全绿。
- 2026-12-19：未创建公开 Windows tag/Release，未创建公开 `windows.json` 或官网 Windows 下载链接；Android `v1.2.9` Latest、R2 APK、AtomGit 镜像与 `website/version.json` 均保持原状。独立 Inno `windows-v*` 发布 job 仅保留为未来可选独立渠道，不用于本次 Store 发布。

## Windows 宽屏桌面布局

- 平台策略：根 `AppPlatformPolicy.wideLayout` 默认 `false` 保持 Android 原布局；Windows 的 `windowsPlatformPolicy`/`windowsStorePlatformPolicy` 设为 `true`。桌面断点为逻辑宽度 `>= 960`，低于断点仍使用原窄屏布局，避免影响 Android 与窄窗口。
- 侧栏与页面壳：新增 `lib/widgets/desktop_shell.dart`，提供 `236dp` 桌面侧栏、品牌区、导航项、标题/副标题与操作区；主机页、工作台、设置、外观、关于均切换到桌面侧栏/内容布局。
- 主机页：侧栏显示主机/设置导航、连接统计与版本；主区为响应式主机卡片网格（内容宽度 ≥940 三列、≥620 两列、否则单列），卡片支持长按拖拽重排并持久化排序；空状态与连接/重连提示保持原 Key 与文案。
- 工作台：去掉底部浮动胶囊导航，改为左侧栏主机摘要 + 监控/命令台/Agent 导航与“返回主机列表”，主区显示主机名、地址与连接状态胶囊。
- 监控：宽屏下卡片按内容宽度切换 4 列/2 列（4 列时卡片高度更紧凑），服务卡片保持整行；命令台：快捷动作 4 列横排，输入栏居中最大宽度 `1080dp`；Agent：顶部区、对话列表、审批条与输入坞按 `980dp` 居中，避免超宽阅读。
- 设置/外观/关于：宽屏下使用桌面侧栏，设置页双列分组（最大 `1120dp`），外观页最大 `920dp`，关于页最大 `760dp`；返回按钮、保存/切换等交互 Key 保持不变。
- 窗口：`main.cpp` 默认请求 `1280×820` 逻辑客户区；`win32_window.cpp` 按当前显示器工作区收敛初始尺寸，最小窗口 `720×560`。窗口较窄时自动回到原移动端布局。
- 验证：Windows CI Run [`50444548448`](https://github.com/lincux0/latch/actions/runs/50444548448)（commit `3c38c07`）全绿，W4 回归、Store MSIX 构建/签名、WACK 与包内 smoke/凭证持久化均通过；CI runner 实测视口 `968×664` 且宽屏布局生效；宽屏改造后 `windows_app` 共 44 项测试。该 CI 产物仍为 `1.2.9.0`（仅宽屏预览，不是待上传更新包）；待当前 Store 认证通过后递增版本号（如 `1.2.10.0`）重新构建上传。

## 1.2.10.0 / 1.2.10.1 宽屏与体验修复更新（2026-12-23）

- 修复 Windows 字体：`AppPlatformPolicy` 增加 `fontFamily`/`fontFamilyFallback`，Windows 使用 `Segoe UI` + `Microsoft YaHei UI` 中文回退；主题所有自定义 `TextStyle` 基于平台基础 `textTheme` 使用 `copyWith` 保留字体族；等宽文本在 Windows 使用 `Consolas` + 中文字体回退。
- 移除开关悬停虚影：`switchTheme.overlayColor` 全状态设为透明，保留开关原有 thumb/track 配色与键盘/读屏语义。
- 移除 Windows 手动检查更新入口：`AppPlatformPolicy.showManualUpdateCheck` Android 默认 `true`，Windows 非 Store/Store 策略均为 `false`；Windows 关于页不显示“检查更新”按钮（Store 版仍显示静态“由 Microsoft Store 自动提供更新”提示）。
- 版本升级：Windows 应用/安装器 `1.2.10.1`（`windows_app/pubspec.yaml` `1.2.10+1`），Store MSIX 包 `1.2.10.0`（CI 顶部 `WINDOWS_APP_VERSION`/`WINDOWS_MSIX_VERSION` 同步）；上一版本安装器保持 `1.2.9.0` 用于升级回归。
- 测试与 CI：合并远端评审修复后，`windows_app` 48 项测试、根工程 184 项 Flutter 测试、Rust 87 项测试全绿；Windows CI Run [`51225066847`](https://github.com/lincux0/latch/actions/runs/51225066847)（commit `a99572c`）全绿，WACK 总体 PASS（必选 13/13）、包内 smoke 与跨进程凭证持久化通过，视口 `968×664`。
- 产物：`LatchVPS-1.2.10.0-x64.msix`（`15,673,340` 字节，SHA-256 `a07b750f42a2512efb42ac48230c878a9c7dc9bd26ad2780c07797a4c518e798`）、`LatchVPS-1.2.10.0-x64.msixupload`（`15,615,667` 字节，SHA-256 `470f58343357e4edd332327e19539205b524e5df1676a43c50aa96f5d22f5ead`）。当前等待首次 `1.2.9.0` Store 认证通过后上传此更新包；该 CI 产物不对外公开分发。
