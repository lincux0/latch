# Latch Windows App

独立 Windows Flutter 应用目录。通过 path 依赖复用根工程 `../lib`（`package:latch`）与 `../rust_builder` / `../rust`。

方案与阶段门禁见 [`../docs/WINDOWS_PLAN.md`](../docs/WINDOWS_PLAN.md)。当前已完成 **W0–W4**（W4 CI Run `50306121006`）：包含 Latch 图标、客户区/最小窗口尺寸、Windows 凭证/Windows Hello/更新/URL 平台服务、Windows 文案、桌面交互与 DPI/布局回归，以及 Inno Setup 安装器、Authenticode 签名、可信 HTTPS 本地自动更新、静默安装/覆盖升级/卸载和无管理员 per-user 运行验证。详细实测记录见 `../docs/WINDOWS_PLAN.md` 的 W0–W4 阶段。

## W0/W1 已落地内容

- `windows_app` 通过 path 依赖编译共享 `LatchApp`、Rust FFI 与平台插件，独立锁文件见 `pubspec.lock`。
- Runner：可执行文件 `latch.exe`、窗口标题 `Latch`、默认 `430×932` 逻辑像素、按 DPI 缩放的最小窗口 `390×720`。
- 图标：`tool/sync_icon.ps1` 从 `../assets/branding/app_icon.png` 同步 PNG 并生成 7 个尺寸的 Latch ICO；`-Check` 可校验同步状态。换图标后先运行脚本。
- 启动 smoke（`LATCH_W0_SMOKE=1`）调用 Rust `evaluateCommandRisk` FFI，验证 4KB/16KB 私钥样式负载的 Windows 安全存储往返，检测 Windows Hello 插件可调用性，并渲染共享 `LatchApp` 首帧后写入 JSON 报告。
- Windows release 包包含 `latch.exe`、`latch_core.dll`、`flutter_secure_storage_windows_plugin.dll`、`local_auth_windows_plugin.dll`、`flutter_windows.dll` 等。

```powershell
flutter pub get --enforce-lockfile
pwsh ./tool/sync_icon.ps1 -Check
flutter analyze --no-pub
flutter test --no-pub
flutter build windows --release --dart-define=APP_VERSION=1.2.9.1
```

CI：`.github/workflows/build_windows.yml`（`Windows Desktop CI`，手动触发或共享代码/Windows 路径变更触发）。

- artifact `latch-windows-x64-unsigned` 包含 `latch-windows-x64-1.2.9.1-unsigned.zip`、`.sha256`、`windows-smoke-report.json` 与 `windows-credential-persistence-report.json`。
- 该构建未进行代码签名，仅用于开发内测，不可直接作为正式分发稳定版。

## W2 平台服务

- `lib/platform/windows_biometric_authenticator.dart`：Windows Hello 封装与可操作失败提示；无 Hello 时拒绝读取凭证。
- `lib/platform/windows_app_update_service.dart`：独立 `windows.json` 清单校验、下载到 `%LOCALAPPDATA%\Latch\updates\`、大小与 SHA-256 校验、Authenticode 验签后启动安装器。
- `lib/platform/windows_platform_bridge.dart` + `windows/runner/flutter_window.cpp`：`WinVerifyTrust` 与 `ShellExecuteW` 原生方法通道。
- `lib/platform/windows_platform_policy.dart`：隐藏 Android 后台保活设置，切换 Windows 安装包更新文案。
- `tool/w2_ssh_loopback_server.py`：仅用于 CI 的回环密码认证 SSH 验证服务。
- 自动化测试 34 项（含 `desktop_interaction_test.dart`、`windows_layout_regression_test.dart` 与更新服务测试），覆盖键盘/IME/Esc/焦点/滚轮/Tooltip、100–200% DPI、最小窗口 `390×720`、5 套配色×明暗×液态玻璃、实时缩放、各页溢出、更新清单/下载摘要/签名/静默参数。
- Win32 Runner 将默认 `430×932` 与最小 `390×720` 按客户区经 `AdjustWindowRectExForDpi` 换算为外框；smoke 报告记录实际视口。

## W4 安装包、签名与更新

- `packaging/latch.iss`：Inno Setup per-user 安装脚本，默认安装到 `%LOCALAPPDATA%\Programs\Latch`，无需管理员权限，创建开始菜单与桌面快捷方式；卸载保留用户凭证与设置并提示。
- `tool/build_installer.ps1`：构建并生成 `Latch-Setup-x64.exe` 与 `.sha256`；可用 `-ChecksumOnly` 重算签名后的摘要。
- `tool/sign_windows.ps1` + `tool/create_test_cert.py`：生产证书 Secrets 或 CI 临时测试证书链签名与校验；`tool/w4_update_server.py` 为 CI 提供可信 HTTPS 测试清单/安装器。
- CI 产出 artifact `latch-windows-x64-build`：`Latch-Setup-x64.exe`、`.sha256`、测试签名 zip、`windows-test.json`、`signing-mode.txt` 与 smoke/安装后报告。
- 本地已实测：可信 HTTPS 更新清单与下载、SHA-256/大小校验、篡改拒绝、签名/未签名判定、启动真实静默安装器、自动安装 `1.2.9.1`、安装后启动、静默卸载、`1.2.9.0` 干净安装、覆盖升级 `1.2.9.1` 与最终卸载无残留进程。
- 注意：本次 CI 使用 `test-ephemeral` 临时测试证书（`WINDOWS_CERT_PFX_BASE64` / `WINDOWS_CERT_PASSWORD` / `WINDOWS_TIMESTAMP_URL` Secrets 配置后切换 `production`）；对外发布需生产证书并完成 W5 官网/公开 `windows.json` 部署。
- 仍待真机人工确认：Windows Hello 实际弹窗、中文 IME 候选窗体验、真实显示器 150%/200% 缩放观感，以及生产证书签名后的 SmartScreen 信誉。
