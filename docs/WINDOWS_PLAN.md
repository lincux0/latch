# Latch Windows 版本开发方案

> 状态：W0–W4 已完成（2026-12-18，W4 CI Run `50306121006`）；W5 Microsoft Store（MSIX）已完成首次上架：`1.2.9.0` 于 2026-12-23 通过认证并在 Store 上线，官网与 README 已增加 Microsoft Store 入口；Windows 宽屏布局、字体/开关悬停/手动更新入口修复已通过 Store 包 `1.2.10.0`（应用显示 `1.2.10.1`，CI Run `51225066847`）发布（Submission 2 已自动上线，待真实 Windows Store 安装验收）；独立签名 Inno 安装器路线保留为未启用备选。Android 正式版基线 `1.2.9+1040` 不变。
>
> 当前基线：`1.2.9+1040`（Android 正式版）。  
> 本文定义范围、目录边界、技术路线、阶段门禁与验收标准；各阶段实测记录见对应阶段。

## 1. 目标与范围

### 1.1 目标

在 Windows 10/11 x64 上提供与 Android 版核心能力一致的 Latch 桌面应用：

- 主机管理、SSH 连接、TOFU 主机指纹校验、断线重连与凭证保护。
- 实时监控（CPU、内存、根分区、网络、运行时间、关键服务、24 点历史曲线与详情）。
- 命令台（快捷动作、风险分级、滑动/生物识别确认、输出流、转交 Agent）。
- Agent 控制台（会话探测、tmux 附着、输入与附件、工作过程展示、审批流）。
- 设置、深浅主题、五套配色、液态玻璃开关。
- Windows 安装包、校验摘要、独立更新清单与可验证的应用内更新。

### 1.2 不在首版范围内

- 不修改 Android 版功能、界面、版本号、F-Droid 配方、AtomGit APK 镜像与 `website/version.json` 更新链路。
- 不同时支持 Linux、macOS 或 Windows ARM64；架构上保留后续扩展空间。
- 首版不做宽屏多栏重排、原生系统托盘常驻、多窗口等完整桌面重构；优先保证核心功能与安全边界等价。
- 不将 Windows 安装包上传 AtomGit Android Release；如需国内镜像，后续单独规划下载源。

### 1.3 Android 隔离原则

- 根目录仍是 Android/iOS 工程与共享核心，不把 Windows 运行壳混入根目录 `windows/`。
- 共享 Dart/Rust 代码只做“默认行为不变”的平台能力抽象；每次根目录改动都必须通过现有 Android 测试与 Rust 测试。
- Windows 专属入口、窗口配置、平台服务、打包脚本与测试全部放在 `windows_app/`。

## 2. 目录与复用架构

### 2.1 目录布局

后续实施时新增独立子目录 `windows_app/`：

```text
windows_app/
  pubspec.yaml                 # Windows 独立依赖与版本锁定
  pubspec.lock
  analysis_options.yaml
  lib/
    main.dart                  # Windows 启动入口、ProviderScope 覆盖
    platform/
      windows_platform_policy.dart
      windows_app_update_service.dart
      windows_credentials.dart # 视验证结果决定是否需要自研存储
      windows_url_launcher.dart
    ...
  assets/branding/app_icon.png # 与根目录品牌图标同步
  windows/                     # flutter create 生成的 Runner/CMake/RC/ICO
  test/                        # Windows 适配器、策略、组件测试
  tool/
    build_installer.ps1
    sync_icon.ps1
  packaging/
    latch.iss                  # Inno Setup 安装脚本
```

后续发布阶段再增加：

```text
.github/workflows/build_windows.yml
website/windows.json           # Windows 独立更新清单
website/windows/               # Windows 下载页/区块（不动现有 Android 主入口）
```

### 2.2 共享方式

`windows_app` 作为独立 Flutter Windows 应用，通过 path 依赖复用根工程，不复制业务代码：

```text
windows_app (Windows 入口 + 平台适配 + 安装包)
  ├─ latch: ../                 # 根工程共享 UI / 状态 / 模型 / 桥接
  └─ latch_core: ../rust_builder # Rust SSH / 监控 / 安全 / Agent 核心
        └─ ../rust
```

关键约束：

- `windows_app/lib/main.dart` 调用 `RustLib.init()` 后渲染根工程 `LatchApp`，Android 的 `lib/main.dart` 不改。
- 根工程 `lib/` 不散落 `Platform.isWindows` 分支；Windows 行为优先通过现有 Provider 覆盖点注入：
  - `secureKeyValueStoreProvider`
  - `biometricAuthenticatorProvider`
  - `appUpdateServiceProvider`
  - 必要时新增“平台能力描述”Provider，默认值严格保持 Android 当前行为与文案。
- 根工程只允许小范围、行为保持的扩展缝：
  - 关于页/更新弹窗中的 “APK”“F-Droid”“允许安装未知应用” 等 Android 专属文案，通过平台描述对象切换；Android 默认值逐字不变。
  - 设置页的“后台保持连接（Android 15+ 最长 6 小时）”在 Windows 隐藏；Android 默认仍显示。
- 现有 `ConnectionKeepAliveScope`、安全屏幕通道已有非 Android 容错，但 Windows 设置文案与开关仍按上述平台描述隐藏，避免误导。

### 2.3 Rust 桥接与资源

- 根目录 `lib/bridge/frb_generated.dart` 默认按 `latch_core` 动态库加载；Windows 上必须验证 `latch_core.dll` 被复制到 `latch.exe` 同目录，开发构建与安装后路径均能成功加载。
- 若 `rust_builder/windows/CMakeLists.txt` 输出的 DLL 未被 Runner 自动打包，在 `windows_app/windows/runner/CMakeLists.txt` 明确加入 `latch_core_bundled_libraries` 安装规则，不改 Rust API 与 Android 构建。
- `AppInfo.iconAsset` 当前是普通资源键 `assets/branding/app_icon.png`；`windows_app/pubspec.yaml` 需声明同名资源，并提供与根目录一致的图标副本。用 `sync_icon.ps1` 或校验测试防止漂移，Windows `.ico` 也由同一源图生成。
- 根目录 `rust-toolchain.toml` 继续锁定 Rust `1.100.0`，Windows 构建只额外安装 `x86_64-pc-windows-msvc` 目标与 MSVC 工具链，不改变 crate 版本。

## 3. 平台能力适配

### 3.1 凭证存储

- 优先复用 `flutter_secure_storage_windows`（当前依赖锁已包含）。
- 首阶段必须做容量与可靠性验证：SSH 私钥凭证可能超过 Windows 凭据管理器单条限制，设置项也会占用存储；实测长私钥写入、读取、覆盖、删除与应用重启后读取。
- 若默认实现容量或稳定性不满足，则在 `windows_app` 实现 `SecureKeyValueStore` 适配器：
  - 使用当前用户范围的 Windows 保护（DPAPI/Windows Credential Manager）加密后存入 `%LOCALAPPDATA%\Latch\`。
  - 文件与目录 ACL 仅允许当前用户访问；加密内容包含完整性校验。
  - 不改变根目录 `CredentialVault` 的接口与验证流程，不改 Android 存储方案。
- 不把明文凭证写入日志、崩溃信息或安装目录。

### 3.2 生物识别 / 身份验证

- `local_auth_windows` 已在依赖链中，用于调用 Windows Hello。
- 保留根目录 `CredentialVault` 的强制验证门禁：读取凭证前必须通过 Windows Hello；未设置 Windows Hello 或验证取消/失败时拒绝读取并提示先在系统设置中启用，不提供明文绕过。
- 如产品后续要求支持“无 Windows Hello 设备”的替代验证，需单独做安全评审与产品决策，不纳入本次默认实现。
- 验证打包安装后的 Windows Hello 弹窗、取消、重试、锁屏后返回等路径。

### 3.3 应用内更新

Android 更新线保持不变；Windows 使用独立清单与更新器，不复用 APK 安装通道。

- 清单地址：`https://latchapp.top/windows.json`（与现有 `https://latchapp.top/version.json` 分离）。
- 建议结构：

```json
{
  "version": "1.2.9.1",
  "installerUrl": "https://dl.latchapp.top/downloads/Latch-Setup-x64.exe",
  "sha256": "<64位十六进制>",
  "size": 12345678,
  "notes": "本次更新说明",
  "publishedAt": "2026-12-18T00:00:00Z"
}
```

- `windows_app` 实现 `AppUpdateService`：
  1. HTTPS 请求 `windows.json`，校验字段与版本比较，拒绝非 HTTPS 或非法 SHA-256。
  2. 下载到 `%LOCALAPPDATA%\Latch\updates\`，实时显示进度，限制仅使用受控文件名。
  3. 流式校验完整 SHA-256；Windows 上额外调用 `WinVerifyTrust` 校验安装包 Authenticode 签名，两者任一失败即删除并提示重试。
  4. 校验通过后启动安装器（静默升级参数由 Inno Setup 脚本固定），应用退出；不执行未签名或校验失败的文件。
- 关于页与更新弹窗通过平台描述对象切换文案：去掉 APK/F-Droid/未知来源安装提示，改为 Windows 安装包与“将启动系统安装程序”。Android 端文案与逻辑完全不变。
- `openUrl` 在 Windows 使用系统默认浏览器（原生 `ShellExecuteW` 通道或已可用的 Windows URL 启动实现），不依赖 Android `app_updater` 通道。

### 3.4 后台保活与其他 Android 专属能力

- Windows 不实现 Android 前台服务保活；`ConnectionKeepAliveScope` 在无原生处理器时保持现有容错，不阻塞连接。
- Windows 设置页隐藏“后台保持连接”及 Android 时限说明；其余设置项按现有逻辑持久化。
- 防截屏通道已有 Android 平台判断，Windows 直接无操作。
- 检查所有平台相关提示，确保没有 “Android/APK/F-Droid/模拟器” 等不适用文案残留到 Windows 主流程。

## 4. 桌面窗口与交互方案

### 4.1 首版策略：移动 UI 复用 + 桌面窗口壳

- 默认窗口内容区接近现有手机布局（约 `430×932` 逻辑像素，居中启动），最小窗口约 `390×720`，避免当前竖屏布局在过小尺寸下溢出。
- 窗口大小与最小尺寸在原生 Runner 中设置，不引入不必要插件；支持系统缩放与高 DPI。
- 首版保留现有底部导航、底部抽屉和输入坞布局，不做宽屏分栏。后续如需完整桌面布局，单独立项。
- Windows 标题栏显示 `Latch`，应用图标与 Android 品牌图标一致；关闭窗口前确保连接与流正常释放。

### 4.2 键鼠与输入

- 鼠标滚轮、悬停 Tooltip、文本选择、复制粘贴遵循 Flutter Windows 默认行为，重点回归长列表、监控详情、命令输出滚动区域。
- 验证物理键盘：
  - 命令台“回车键发送”开关在 Windows 下的回车/换行行为。
  - 多行输入、快捷动作表单、搜索框焦点切换与 Esc 关闭弹窗/抽屉。
  - 中文输入法（IME）组合输入不误触发送、不丢字。
- 不使用移动端软键盘假设；输入坞在桌面窗口高度变化时保持可用，审批条不被遮挡。

### 4.3 视觉与性能

- 五套配色 × 明暗主题、设置开关、主界面 Logo、导航胶囊等均复用共享 UI。
- 验证 Windows 上 `BackdropFilter` 液态玻璃效果与滚动帧率；保留用户关闭液态玻璃的回退路径，性能不足时默认引导关闭而非删除能力。

## 5. 构建、安装包与发布链路

### 5.1 构建环境

- 使用 GitHub Actions `windows-latest` 或独立 Windows 开发机；本机 Linux 不承担 Windows 编译。
- 工具链版本与根工程一致：
  - Flutter `3.50.3` / Dart `3.14.3`
  - Rust `1.100.0` + `x86_64-pc-windows-msvc`
  - Visual Studio 2022 的“使用 C++ 的桌面开发”工作负载、CMake、Windows SDK
  - Inno Setup 6（静默安装用于 CI）
- 在 `windows_app/` 内独立执行 `flutter pub get --enforce-lockfile`、`flutter analyze --no-pub`、`flutter test --no-pub`、`flutter build windows --release`。
- 根目录继续执行现有 Android 检查作为回归门禁，但不触发根目录 `windows/` 或 Android Gradle 构建。

### 5.2 安装包

- 采用 **Inno Setup 单用户安装包**：安装到 `%LOCALAPPDATA%\Programs\Latch`，无需管理员权限，创建开始菜单与桌面快捷方式并提供卸载程序。
- 安装包内包含 `latch.exe`、`latch_core.dll`、Flutter 运行库及必要资源；安装后启动自检确认 DLL 加载成功。
- 输出命名建议：`Latch-Setup-x64.exe`，同时生成 `Latch-Setup-x64.exe.sha256`。
- 卸载不删除用户凭证/设置时需在卸载页明确提示；卸载清理安装目录与快捷方式。

### 5.3 代码签名

- 发布前使用 Authenticode 证书签名 `latch.exe` 与安装包，CI 校验 `signtool verify /pa` 与 `WinVerifyTrust`。
- 证书通过 CI Secrets 注入，不进入仓库。
- 无签名构建仅用于开发/内测，不对外发布正式稳定版；正式签名还需接受 SmartScreen 信誉积累周期。

### 5.4 版本号与发布隔离

- Windows 使用独立四段数字版本，起始建议 `1.2.9.1`（基础功能对齐 `1.2.9`，末段为 Windows 自增构建号）；显示版本与 `windows.json` 使用同一字符串，界面通过 `--dart-define=APP_VERSION=1.2.9.1` 注入。
- Windows 发布使用独立 tag/Release，例如 `windows-v1.2.9.1`；创建 Release 时设置 `--latest=false`（或等价设置），保持 Android 的 `v*` 为 GitHub Latest，不改变现有 Android 下载链接和更新清单。
- Windows 构建与发布工作流独立于 `.github/workflows/build_android.yml`；不修改 Android tag 命名、APK 资产、AtomGit 镜像和 F-Droid 配方。
- 官网新增 Windows 下载入口与 `website/windows.json`，现有中文/英文首页 Android 主按钮、`version.json`、R2 APK 下载和校验流程保持不变。
- 安装包可先托管 GitHub Release，再按需同步到 R2 自定义域名；如未来上传 AtomGit，作为独立 Windows Release/下载线处理。

## 6. 实施阶段与门禁

### 阶段 W0：Windows 预研与关键路径验证（已完成，2026-12-18）

工作项：

- 在 Windows 环境/CI 创建最小 Flutter Windows 样例，验证 `windows_app` path 依赖根工程可编译。
- 验证 `RustLib.init()` 加载 `latch_core.dll` 并完成一次 FFI 调用。
- 验证 `flutter_secure_storage_windows` 对长 SSH 私钥的读写容量、`local_auth_windows` 的 Windows Hello 可用性、页面基础渲染。

退出标准：上述三项在 Windows 真机或 CI 构建产物中实测通过；若凭据存储容量不足，确定自研 DPAPI 存储路径。

**W0 实测结果**（GitHub Actions Run [`50284173423`](https://github.com/lincux0/latch/actions/runs/50284173423)，`windows-latest` / Windows Server 2025 Datacenter Build 26100）：

- `windows_app/` 独立工程通过 path 依赖编译共享 `LatchApp` 与 Rust 核心，release 产物含 `latch.exe`、`latch_core.dll`、`flutter_secure_storage_windows_plugin.dll`、`local_auth_windows_plugin.dll`，并正确打包 `assets/branding/app_icon.png`。
- `RustLib.init()` 成功加载 `latch_core.dll`；FFI 调用 `evaluateCommandRisk` 对 `ls -la` 返回 `safeReadOnly`，对 `rm -rf /` 返回 `highDanger`。
- `flutter_secure_storage_windows 4.2.2` 的 DPAPI JSON 存储对 4096/16384 字符私钥样式负载完成写入、读取、精确比对、存在性与删除清理，无截断，暂不需要自研存储实现。
- `local_auth_windows` 插件已注册且 `isDeviceSupported()` / `getAvailableBiometrics()` 可正常调用；CI 虚拟 runner 返回 `is_device_supported=false`、`available_biometrics=[]`，未触发 Windows Hello 实际弹窗，需在具备 Windows Hello（PIN/生物识别）的真机上于 W2 完成弹窗验收。
- 共享 `LatchApp` 在 430×932 窗口首帧渲染成功、无 Flutter 错误；Windows 宿主组件测试通过。
- 实施中发现并修复两项 Windows 路径/工具链问题：
  - `rust_builder/windows/CMakeLists.txt` 原先硬编码 `../../../../../../rust`，在嵌套 `windows_app/` 下指向错误目录；改为由宿主 `windows_app/windows/CMakeLists.txt` 传入 `../rust` 绝对路径，插件内用 `file(RELATIVE_PATH ...)` 动态计算相对清单路径。
  - `local_auth_windows 2.0.2` 的 `/await` 实验协程在 runner 的 VS 18 / MSVC v145 STL 下触发弃用编译错误；在 `windows_app` 中仅为该插件目标定义 `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`，不修改共享插件或 Android 构建。

### 阶段 W1：`windows_app` 骨架与 CI（已完成，2026-12-18）

工作项：

- 新增 `windows_app/`、Runner、窗口尺寸/标题/图标、资源同步脚本与独立锁文件。
- 建立 `build_windows.yml`：分析、测试、Windows release 构建、上传未签名构建产物。
- 确认根 Android 工程文件与测试无变更。

退出标准：CI 产出可启动的 `latch.exe` 与 `latch_core.dll`；模拟器外的 Windows 单元/组件测试全绿。

**W1 实测结果**（GitHub Actions Run [`50287833475`](https://github.com/lincux0/latch/actions/runs/50287833475)，`windows-latest` / Windows Server 2025 Datacenter Build 26100）：

- Runner 与窗口：可执行名 `latch.exe`、窗口标题 `Latch`、默认客户区 `430×932` 逻辑像素；`win32_window.cpp` 处理 `WM_GETMINMAXINFO`，按当前显示器 DPI 缩放最小窗口为 `390×720` 逻辑像素；`Runner.rc` 资源元数据使用 `Latch` / `latch.exe`。
- 图标资源：新增 `windows_app/tool/sync_icon.ps1`，从根工程 `assets/branding/app_icon.png` 同步 PNG，并用 Windows `System.Drawing` 生成包含 16/24/32/48/64/128/256 的 PNG 条目 ICO；`-Check` 校验 PNG SHA-256 与 ICO 7 个尺寸条目完整性。新增 `icon_sync_test.dart` 在组件测试中校验 PNG 与共享品牌图标一致、ICO 头/条目/边界完整。默认 Flutter 图标已替换为 Latch 图标。
- 独立锁文件：`windows_app/pubspec.lock` 已生成并提交，CI 通过 `flutter pub get --enforce-lockfile` 校验；与根工程依赖隔离。
- CI：`.github/workflows/build_windows.yml`（`Windows Desktop CI`）覆盖路径触发（`windows_app/**`、共享 `lib/**`、`rust/**`、`rust_builder/**`、品牌资源等）与手动触发；执行图标同步校验、`flutter analyze --no-pub`、`flutter test --no-pub`、Windows release 构建、产物完整性校验与启动 smoke 检查。
- 未签名产物：artifact `latch-windows-x64-unsigned` 解压后直接包含 `latch-windows-x64-1.2.9.1-unsigned.zip`、对应 `.sha256` 与 `windows-smoke-report.json`；本次运行 zip `15,538,486` 字节、SHA-256 `00eec192715dc81631046c705bd1ac10cb691c945ccb7c4dbdb88065b73e1aa6`，`sha256sum -c` 通过；zip 内含 `latch.exe`、`latch_core.dll`、`flutter_secure_storage_windows_plugin.dll`、`local_auth_windows_plugin.dll`、`flutter_windows.dll`、`dartjni.dll`、`data/` 与打包图标。
- 启动自检通过：`RustLib.init()` 与风险判定 FFI、4KB/16KB 安全存储往返、`LatchApp` 首帧渲染均通过；Windows Hello 插件可调用但仍为 CI 虚拟环境不可用状态（真机弹窗仍需在 W2 前验收）。
- 回归确认：根 Android 代码与测试未改动（仅调整 Windows 专用 `rust_builder/windows/CMakeLists.txt`）；本地 `flutter analyze --no-pub` 无问题、`flutter test --no-pub` 177 项全绿、`cargo test --locked` 87 项、`cargo check --locked` 通过；`windows_app` 静态检查无问题、2 项组件/图标测试全绿。

### 阶段 W2：平台服务与安全边界（已完成，2026-12-18）

工作项：

- 完成 Windows 凭证存储、Windows Hello 适配、URL 打开、独立更新服务与清单解析。
- 增加平台能力描述层，隐藏 Android 专属设置与文案；保持根工程 Android 默认值不变。
- 增加更新清单校验、下载摘要校验、安装包签名验证测试。

退出标准：Windows 上主机连接、凭证持久化、生物识别门禁、失败提示与重试全部通过；Android 回归测试无变化。

**W2 实测结果**（GitHub Actions Run [`50292052157`](https://github.com/lincux0/latch/actions/runs/50292052157)，`windows-latest` / Windows Server 2025 Datacenter Build 26100）：

- **凭证存储与持久化**：继续复用 `flutter_secure_storage_windows` 的 DPAPI 保护存储，无需自研替代实现。首次启动 smoke 进程写入 `HostCredential`，第二个独立 `latch.exe` 进程读取并比对标记一致后删除（`windows-smoke-report.json` 中 `credential_persistence.action=write`、`windows-credential-persistence-report.json` 中 `action=verify`、`matches=true`）。
- **Windows Hello 门禁**：`windows_app/lib/platform/windows_biometric_authenticator.dart` 通过可注入 `WindowsHelloGateway` 封装 `local_auth_windows`，对未设置 Hello、取消、校验失败、无生物识别硬件等均返回含“Windows 设置 > 账户 > 登录选项”的可操作提示；根工程 `CredentialVault` 与命令台高危确认通过可选 `BiometricFailureMessage` 接口展示该提示，Android 默认文案与行为逐字不变。CI 虚拟 runner 无 Windows Hello，smoke 验证读取凭证被拒绝且提示正确、原凭证未被删除；成功/取消/异常/凭证门禁路径由 6 项单元测试使用假 Gateway 覆盖。真实 Windows Hello 弹窗仍需具备 PIN/生物识别的真机验收。
- **独立更新服务**：`windows_app/lib/platform/windows_app_update_service.dart` 读取独立清单 `https://latchapp.top/windows.json`（要求数值 version、HTTPS `installerUrl`、64 位 `sha256`、可选正整数 `size`），下载到 `%LOCALAPPDATA%\Latch\updates\`，清理旧 `latch-setup-*.exe`，校验文件大小与流式 SHA-256；`installApk` 再次校验摘要，签名失败或摘要不一致时删除文件并拒绝启动；`openUrl` 仅允许 HTTP/HTTPS 并由原生 `ShellExecuteW` 打开。
- **原生 Windows 桥**：`FlutterWindow` 新增 `com.latch.latch/windows_platform` 方法通道，`verifyAuthenticode` 调用 `WinVerifyTrust`，`openUrl` 用 `ShellExecuteW` 且校验协议。Smoke 验证通道可调用、当前未签名 `latch.exe` 的 `WinVerifyTrust` 返回未通过（`current_exe_verified=false`、`unsigned_exe_rejected=true`），非法 URL 被通道拒绝且未启动外部程序。正式签名安装包的正向验签待 W4 证书与安装器就绪后验证。
- **平台能力描述层**：根工程新增 `AppPlatformPolicy` Provider，默认值完整保持 Android 文案与能力；Windows 覆盖 `showBackgroundKeepAlive=false`（隐藏后台保活开关）并将关于页更新弹窗改为 Windows 安装包/“已启动 Windows 安装程序”/“下载并更新”等文案，不显示 APK、F-Droid 或未知来源安装提示。组件测试覆盖 Windows 设置隐藏项与更新弹窗文案。
- **主机连接实测**：CI 启动临时 Python Paramiko 回环 SSH 服务，Windows 应用通过真实 `RustHostSessionGateway` 执行 `probeHostKey` 并完成密码认证连接，状态达到 `connected`（`ssh_connection.connected=true`、`probe_ok=true`、返回指纹），随后清理会话；Python 服务在步骤结束后终止。
- **自动化与回归**：`windows_app` 共 19 项测试全绿（Windows Hello/凭证门禁 6、更新清单/下载/摘要/签名/URL 9、平台文案 2、图标同步 1、共享宿主渲染 1）；CI 未签名 artifact `latch-windows-x64-unsigned` 含 zip（15,587,886 字节，SHA-256 `5a6c0cd4de2c7a2b9ef5dd7296dfe06bf6d27a478f94f8329ab5636fd741241f`，校验通过）、`.sha256`、`windows-smoke-report.json` 与 `windows-credential-persistence-report.json`。根工程 `flutter analyze --no-pub` 无问题、Flutter 177 项全绿、Rust `cargo test --locked` 87 项与 `cargo check --locked` 通过，Android 行为与既有测试未回退。

### 阶段 W3：桌面交互与视觉回归（已完成，2026-12-18）

工作项：

- 验证键盘回车发送、IME、Esc、滚轮、Tooltip、焦点顺序与窗口缩放。
- 回归五个页面的主题/配色/液态玻璃/底部导航/输入坞与审批条。
- 测试 100%/125%/150%/200% DPI 与最小窗口尺寸；修复溢出。

退出标准：Windows 手动验收清单无阻塞问题；无 Android 专属文案或不可用开关暴露。

**W3 实测结果**（GitHub Actions Run [`50295723367`](https://github.com/lincux0/latch/actions/runs/50295723367)，`windows-latest`）：

- **平台文案补齐**：`AppPlatformPolicy` 增加 Windows Hello 相关文案字段：高危确认按钮/提示/失败兜底改为“使用 Windows Hello 放行”“验证 Windows Hello 以执行高危命令”等；设置页勾选“变更命令无需确认”后的说明改为“高危命令仍需滑动或 Windows Hello 放行”；主机表单提示改为 Windows 受保护存储与 Windows Hello 验证；无主机空状态说明同步为 Windows 措辞。Android 默认值逐字保持，根工程 177 项 Flutter 测试与 `flutter analyze` 通过。
- **窗口客户区与缩放修复**：`Win32Window::Create` 通过动态解析的 `AdjustWindowRectExForDpi` 将 `430×932` 逻辑客户区换算为外框尺寸；`WM_GETMINMAXINFO` 同样按外框换算，保证最小客户区 `390×720`（旧 API 可作为回退）。Smoke 报告新增 `page_render.viewport` 字段：CI runner 受 768 高工作区限制，实测逻辑视口为 `430×749 @ 1.0 DPR`，水平宽度精准为请求客户区宽度；真实屏幕高度足够时高度为请求的 932。
- **桌面交互回归**（`windows_app/test/desktop_interaction_test.dart`，8 项）：
  - 命令台输入框支持 IME composing 更新期间不误触发提交，commit 后 `TextInputAction.send` 正确执行含中文命令；回车发送由 `TextField` 的 action/onSubmitted 链路验证。
  - 关闭“回车键发送命令”时命令台为 3 行多行输入、`newline` action 不执行命令，点击发送按钮提交带换行命令。
  - 高危命令确认弹层显示“使用 Windows Hello 放行”；CI 无 Hello 时点击显示含“Windows 设置”指引的提示且不执行；Esc 可关闭弹层。
  - Agent 输入坞保持多行、`newline` action 不误发送，点击发送按钮送出多行文本；在 `390×720` + 200% DPR 下审批条按钮完整可点击并发送批准键。
  - 主机表单显示 Windows Hello 凭证提示，Esc 可关闭底部抽屉；Tab 焦点按 主机名称→地址→端口 顺序移动。
  - 鼠标滚轮可滚动设置长列表；鼠标悬停外观页主题按钮显示 Tooltip。
- **视觉/DPI/窗口缩放回归**（`windows_app/test/windows_layout_regression_test.dart`，5 项）：
  - `windows_app` 最小逻辑窗口 `390×720` 在 100%/125%/150%/200% DPR 下主页无溢出并显示 Windows 空状态文案。
  - 5 套配色 × 明暗 × 液态玻璃开/关 共 20 组组合在 Windows 策略下主页无异常。
  - 最小窗口 + 200% DPR 下工作台监控/命令台/Agent 的底部导航玻璃胶囊、命令输入坞、Agent 输入坞与审批条均完整可点。
  - 运行期在 `390×720`、`430×932`、`1200×800` 之间动态调整窗口尺寸无溢出。
  - 设置、外观、关于页在 `390×720` + 200% DPR 下渲染无异常。
- **自动化与产物**：`windows_app` 共 33 项测试全绿；根工程 `flutter analyze --no-pub` 无问题、Flutter 177 项全绿。未签名 artifact `latch-windows-x64-unsigned` 含 zip（15,589,942 字节，SHA-256 `729e389b907b4e0cafe4e0d368061d2dec8c6ba0344af9a8cc95b9b98e6b78ee`，校验通过）、`.sha256`、`windows-smoke-report.json` 与 `windows-credential-persistence-report.json`；回环 SSH、凭证持久化、Windows Hello 门禁、原生桥接与首帧渲染全部继续通过。
- **仍需真机人工确认**：Windows 中文 IME 候选窗与提交体验、真实 Windows Hello 弹窗、真实显示器 150%/200% 系统缩放下的视觉观感无法由 CI 虚拟显示器完整替代，建议在 W4 签名安装包上做一次真机走查；自动化范围内未发现阻塞问题。

### 阶段 W4：安装包、签名与自动更新（已完成，2026-12-18）

工作项：

- 编写 Inno Setup 脚本与构建脚本，生成 `Latch-Setup-x64.exe` 与 `.sha256`。
- 接入代码签名与验证步骤；验证安装、覆盖升级、卸载、无管理员权限运行。
- 部署测试用 `windows.json`，验证下载、SHA-256/签名校验、启动安装器、错误重试。

退出标准：从上一 Windows 版本可自动升级；篡改摘要/签名被拒绝；安装与卸载无残留进程。

**W4 实测结果**（GitHub Actions Run [`50306121006`](https://github.com/lincux0/latch/actions/runs/50306121006)，`windows-latest`）：

- **Inno Setup 安装器**：新增 `windows_app/packaging/latch.iss`（per-user 安装到 `{localappdata}\Programs\Latch`，`PrivilegesRequired=lowest`、x64、开始菜单与桌面快捷方式、`CloseApplications=yes`；卸载时非静默模式提示保留 Windows 受保护存储中的主机凭证与设置）。新增 `tool/build_installer.ps1` 构建脚本，输出 `Latch-Setup-x64.exe` 与 `sha256` 校验文件；当前 Choco Inno Setup 未附带中文语言文件，安装器向导使用内置英文（后续可按需补充语言包）。
- **签名与验证**：新增 `tool/sign_windows.ps1`（SHA-256 Authenticode 签名并校验 `Valid`）。CI 支持生产证书 Secrets（`WINDOWS_CERT_PFX_BASE64`、`WINDOWS_CERT_PASSWORD`、可选 `WINDOWS_TIMESTAMP_URL`）；本次未配置生产证书，使用 `tool/create_test_cert.py` 生成临时 CA + Code Signing 叶证书与 PFX，导入本机 Root/TrustedPublisher 信任存储（`certutil -addstore` 非交互）。`latch.exe`、`Latch-Setup-x64.exe` 与上一版本安装器均签名并通过 `Get-AuthenticodeSignature`（`Valid`）与原生 `WinVerifyTrust` 实测（`current_exe_verified=true`、`installer_verified=true`）。
- **W4 构建产物**：artifact `latch-windows-x64-build` 包含 `signing-mode.txt`（本次 `test-ephemeral`）、`Latch-Setup-x64.exe`（12,815,320 字节，SHA-256 `9fdf661fe54032d39edbe33dc0904e166da7e4d889e6ec2dafafddf3e36f5692`，校验通过）、`Latch-Setup-x64.exe.sha256`、`latch-windows-x64-1.2.9.1-test-signed.zip`（15,602,485 字节，对应 `.sha256` 校验通过）、`windows-test.json`、三次 smoke/安装后 smoke 报告与凭证持久化报告。正式发布仍须配置生产证书替换 `test-ephemeral` 签名并进入 W5。
- **本地可信 HTTPS 更新链路**：新增 `tool/w4_update_server.py` 生成测试用 TLS 根 CA/叶证书与临时更新清单 `windows.json`，由本机可信 HTTPS 服务提供清单与已签名安装器。Smoke 通过真实 `WindowsAppUpdateService` 完成 HTTPS 获取清单（`1.2.9.1`）、真实下载、sha256/size 比对与进度完成；篡改安装器副本被 SHA-256 校验拒绝并删除（`tampered_rejected=true`）；签名安装器通过 WinVerifyTrust，随机未签名文件被拒绝（`unsigned_file_rejected=true`）；通过默认启动器以 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS` 启动真实安装器并等待安装完成；更新清单同时归档为测试产物 `windows-test.json`（URL 指向 CI 临时本地端口，仅作验证证据；生产 `https://latchapp.top/windows.json` 留待 W5 部署）。
- **安装/升级/卸载与无管理员运行**：
  - Smoke 自动更新真实启动安装器后，卸载注册表项 `DisplayName=Latch` 的 `DisplayVersion=1.2.9.1`，安装目录位于 `%LOCALAPPDATA%\Programs\Latch`（per-user，无提权）；开始菜单与桌面快捷方式存在；安装后的 `latch.exe` Authenticode `Valid`；从安装目录启动 smoke 成功（首帧渲染、`WinVerifyTrust` 为 true）。
  - 通过卸载器 `/VERYSILENT` 静默卸载后，`latch.exe`、开始菜单/桌面快捷方式与卸载注册表项全部清除，且无残留 `latch` 进程。
  - 重新静默安装上一版本 `1.2.9.0`，验证 `DisplayVersion=1.2.9.0` 且位于 LocalAppData；再用 `1.2.9.1` 安装包覆盖升级，`DisplayVersion` 更新为 `1.2.9.1` 且快捷方式保留；最终静默卸载并确认无文件、快捷方式、注册表项与进程残留。
- **自动化与回归**：`windows_app` 34 项测试全绿（新增更新服务生产清单/静默参数测试）；CI Run `50306121006` 全绿；根工程代码未改动，继续沿用 W3 已验证的 177 项回归。
- **仍需正式发布前确认**：本机无生产代码签名证书，正式分发与 SmartScreen 信誉仍需配置真实证书/时间戳后在 W5 验证；Windows 安装器中文语言包与公开 `https://latchapp.top/windows.json`、官网下载入口将在 W5 发布阶段一并落实。

### 阶段 W5：官网、文档与首个正式发布（路线调整，待 Microsoft Store 上架）

工作项：

- 发布独立 Windows Release `windows-v1.2.9.1`，上传安装包与摘要，保持 Android Latest 不变。
- 部署 Windows 独立更新清单与官网下载入口；更新 README/README.en、开发文档与变更记录。
- 验收 Android 现有更新线、官网 Android 下载与 AtomGit 镜像未被改动。

退出标准：Windows 安装包可从官网/GitHub 下载并通过摘要校验；Windows 更新线独立可用；Android CI 与现有发布资产全部保持正常。

**W5 收尾状态（2026-12-19）**

- **Android 发布线核验通过（未改动）**：未创建 Windows tag/Release；GitHub Latest 仍为 Android `v1.2.9`（`app-release.apk` `24,869,300` 字节、SHA-256 `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee`，`.sha256` 齐全）；公网 `https://latchapp.top/version.json` 仍为 `1.2.9 / 1040` 并指向 R2；R2 Android APK 返回 HTTP 200 且长度一致；AtomGit `v1.2.9` 附件 `app-release.apk` / `.sha256` 完整；官网中英文仍仅 Android 下载链接；`https://latchapp.top/windows.json` 为 404；Android CI 最新成功 Run `50210518587`。
- **独立 Inno 安装器路线状态**：W4 的 Inno 安装器、测试签名、自动更新、安装/升级/卸载链路已验证（仅 CI 测试证书）；提交 `5170cef` 在 Windows CI 中准备了 `windows-v*` 独立 Release 发布 job（强制 `signing-mode.txt=production`、校验 `.sha256`、`--latest=false`），但因仓库未配置 `WINDOWS_CERT_PFX_BASE64`/`WINDOWS_CERT_PASSWORD`，未推送 tag、未创建正式 Windows Release、未部署公开 `windows.json` 与官网 Windows 下载入口。该流程保留为未来可选独立渠道，不作为当前正式 Windows 分发路线。
- **正式 Windows 渠道调整为 MSIX + Microsoft Store（Store-only）**：微软当前官方文档确认 MSIX 上架 Store 无需自购 CA 证书（Store 认证后自动重新签名并提供内置更新），个人/企业新开发者注册流程均免费且应统一从 `https://storedeveloper.microsoft.com` 进入。待开发者账号注册、身份验证、预留应用名并取得 Partner Center 包身份信息后实施：
  1. 新增 MSIX 打包（x64、`runFullTrust`、图标与清单、`latch.exe` + `latch_core.dll` + 插件 DLL + `data/`），Windows CI 增加本地测试证书 MSIX 生成、安装/启动 smoke 与 WACK 自检。
  2. Store 渠道构建关闭应用内自更新：不读取 `windows.json`、不下载/启动外部安装器、不通过 `WinVerifyTrust` 自更新；About 页改为提示通过 Microsoft Store 更新；W4 Inno/自更新代码仅保留为开发内测能力。
  3. 在 MSIX 包身份下回归 Windows Hello、DPAPI 安全存储路径、Rust DLL 加载、外部浏览器/ShellExecute、窗口尺寸/DPI；由于 Windows 尚未公开发布，无旧 Windows 用户数据迁移；首版不并行维护 Store 与独立 exe 双渠道。
  4. 准备 Store 列表（中英文素材、Windows 截图、分类、年龄分级、隐私政策公网 URL、支持链接）并提交认证；审核通过后官网中英文增加 Microsoft Store 下载入口；公开 `windows.json` 与 R2 Windows 安装器对象暂不部署。
**W5 Microsoft Store 实施结果（2026-12-19）**

- **Partner Center 身份与 MSIX 清单**：产品 `Latch VPS`（Product ID `9N8H6G669D70`）使用 `Package/Identity/Name=zavier.LatchVPS`、`Publisher=CN=880C5A09-57F8-4A18-8304-003AE41070AD`、`PublisherDisplayName=zavier`；MSIX 包版本为 `1.2.9.0`（应用显示版本 `APP_VERSION=1.2.9.1`；Store 要求版本末段 Revision 为 `0`，首次上传的 `1.2.9.1` 被 Partner Center 以此拒绝后已修正，`build_msix.ps1` 增加版本末段 `0` 校验）；`windows_app/msix/AppxManifest.template.xml` 配置 x64、`Windows.Desktop`（最低 `10.0.17763.0`）、`runFullTrust`、`internetClient` 与 `Microsoft.VCLibs.140.00.UWPDesktop` 依赖；`tool/build_msix.ps1` 使用 `makepri`/`makeappx` 打包 release 目录、支持测试签名与 `Get-AuthenticodeSignature` 校验并生成 `.msix`、`.msixupload`、`.sha256` 与清单副本。图标与 5 张 1920×1080 Windows 商店截图由品牌源图/脱敏实际截图生成。
- **Store 渠道关闭应用内自更新**：`WindowsStoreManagedUpdateService` 在 Store 构建中替代 `WindowsAppUpdateService`：`fetchLatest` 返回 null，下载/安装外部安装器抛 `UnsupportedError`，不读取 `windows.json`、不调用外部安装器；`main()` 同时依据 `LATCH_STORE_BUILD=true` 与 MSIX 包身份启用 Store 策略，ProviderScope 注入 Store 文案策略，关于页隐藏“检查更新”并显示“由 Microsoft Store 自动提供更新”。W4 Inno 安装器/自更新代码保留为非 Store 开发内测与 CI 回归路径；Store smoke 断言外部更新服务未配置、Store 更新策略拒绝下载/安装且 `package_full_name` 与安装包一致。
- **CI 与打包后回归**：`.github/workflows/build_windows.yml` 保留原 W4 构建/自动更新/安装升级卸载步骤，新增 Store release 重建（禁用自更新）、临时测试证书（Subject 与清单 Publisher 一致）生成与信任、MSIX 签名校验、WACK 自检、注册 VCLibs 依赖与 `Add-AppxPackage` 安装、`Invoke-CommandInDesktopPackage` 以包身份运行两次 smoke（第二次验证凭证跨进程持久化），归档 MSIX、`.msixupload`、清单、WACK 与 smoke/持久化报告及 `store-listing/`。`windows_app` 新增 Store 策略与 MSIX/列表素材测试，测试总数 40 项。
- **商店列表与隐私材料**：`windows_app/msix/listing/` 提供 `listingData-9N8H6G669D70-filled.csv`（按 Partner Center 导出模板填充 `default` 英文与全部 `zh*` 简体中文）、`StoreListing.md` 中英文完整文案/截图说明/功能/搜索词、`StoreLogo300x300.png` 与 `DesktopScreenshot1.png`–`DesktopScreenshot5.png`；`docs/WINDOWS_STORE.md` 记录上传、定价/市场、属性/IARC、列表、提交与上架后验收步骤；`PRIVACY.md` 补充 Windows 桌面版凭证/权限/更新说明。根 `analysis_options.yaml` 排除独立 `windows_app/**`，避免 Android CI 根工程静态分析跨包扫描 `windows_app/test`；Windows 工作流仍单独 analyze/test 该包。
- **CI 运行结果与产物摘要**：

- 最终 Windows CI Run [`50431978457`](https://github.com/lincux0/latch/actions/runs/50431978457)（commit `ef8f324`，`windows-latest` / Windows Server 2025 Datacenter Build 26100）全绿；包版本已按 Partner Center 校验要求由被拒绝的 `1.2.9.1` 修正为 `1.2.9.0`（MSIX Revision 必须为 `0`；应用内显示版本仍为 `1.2.9.1`）。
- Artifact `latch-windows-x64-build` 包含：`LatchVPS-1.2.9.0-x64.msix`（`15,652,053` 字节，SHA-256 `105f822567a9becd944567d71fafeccd460b955f22ea6f0332338ed1e377f675`，与 `.sha256` 一致）、`LatchVPS-1.2.9.0-x64.msixupload`（`15,594,122` 字节，SHA-256 `ee0a5a742301d66dcc46ee2a22f11d3a2ba0383e6ad45423ee60bd7ba6fa673d`，ZIP 内含同一 MSIX）、`AppxManifest.xml`（`Identity Version="1.2.9.0"`）、WACK/包内 smoke/跨进程持久化报告与完整 `store-listing/`。
- WACK 报告 `windows-store-wack-report.xml`（`134,465` 字节，SHA-256 `c89520ee93572f60a1639ecc925edfbb38f8d552f25bca39d54ac28b3df6c7d5`）：`APP_TYPE=Centennial`、`APP_NAME=zavier.LatchVPS`、`APP_VERSION=1.2.9.0`、`OVERALL_RESULT=PASS`；必选测试 13/13 通过，可选启发式项 9 通过 / 2 非通过（`Archive files usage`：Flutter 资源 `NOTICES.Z`；`Blocked executables`：全信任桌面应用的 `ShellExecuteW`/`CreateProcessW` 与 `cmd`/`bash` 等字符串引用，属桌面运维应用预期，WACK 总体 PASS）。
- 包内 smoke 报告 `windows-store-smoke-report.json`：`ok=true`、`store_build=true`、`store_managed=true`、`store_managed_update_service=true`、`windows_update_service_configured=false`、`store_update_policy={configured:true, store_service:true, ok:true, fetch_latest_null:true, download_rejected:true, install_rejected:true}`、`native_bridge={packaged:true, package_full_name:zavier.LatchVPS_1.2.9.0_x64__213wbb7h06a2r, invalid_url_rejected:true}`、`rust.ok=true`、`secure_storage.all_ok=true`、`windows_hello.ok=true`、`credential_gate.ok=true`、`page_render.first_frame=true`。第二进程报告 `windows-store-persistence-report.json` 中 `credential_persistence={action:verify, ok:true, matches:true}`。
- W4 回归产物继续生成（`Latch-Setup-x64.exe` 测试签名 12,813,944 字节、`windows-smoke-report.json`/`windows-installed-smoke-report.json`/`windows-credential-persistence-report.json` 均通过），仅作开发内测与 CI 证据；W4 非 Store 自动更新链路保持正常。
- `windows_app` 40 项测试全绿；根工程 `flutter analyze --no-pub` 无问题、`flutter test --no-pub` 177 项全绿，Rust `cargo test --locked` 87 项全绿、`cargo check --locked` 通过。
**Windows 宽屏桌面适配（认证等待期间，2026-12-19）**

- **背景**：当前正在 Store 认证的 `1.2.9.0` 提交仍为窄屏移动布局；在等待认证期间完成 Windows 原生宽屏改造，不改动已提交包内容与版本号。
- **布局策略**：根 `AppPlatformPolicy` 增加 `wideLayout`（默认 `false`，Android 保持原布局；Windows 非 Store/Store 策略均为 `true`）。仅当 `wideLayout=true` 且窗口逻辑宽度 `>= 960` 时启用桌面布局；窄窗口继续回退原移动端布局与全部既有 Key。
- **桌面壳与页面**：新增 `lib/widgets/desktop_shell.dart`（`236dp` 侧栏、品牌区、导航项、标题/操作区）；主机页使用响应式 3/2/1 列主机卡片网格并支持长按拖拽重排；工作台去掉底部浮动导航，改为侧栏主机摘要 + 监控/命令台/Agent + 返回主机列表；监控按内容宽度切换 4/2 列；命令台快捷动作 4 列横排且输入栏最大 `1080dp`；Agent 内容/输入/审批按 `980dp` 居中；设置页双列（最大 `1120dp`），外观/关于最大 `920/760dp`。
- **Win32 Runner**：`main.cpp` 默认请求 `1280×820` 逻辑客户区；`win32_window.cpp` 按当前显示器工作区收敛初始尺寸（含 56 逻辑像素边距），最小窗口调整为 `720×560`，`AdjustWindowRectExForDpi` 与 PerMonitorV2 DPI 处理保留。
- **测试与 CI**：新增 `windows_app/test/windows_desktop_layout_test.dart` 4 项测试（策略开关、宽屏首页/设置/断点回退/拖拽排序、宽屏监控/命令台/Agent/审批、外观/关于）；`windows_app` 共 44 项测试全绿，根工程 `flutter analyze --no-pub` 无问题、177 项 Flutter 测试与 Rust 87 项测试保持全绿。Windows CI Run [`50444548448`](https://github.com/lincux0/latch/actions/runs/50444548448)（commit `3c38c07`）全绿：W4 回归、Store MSIX 构建/签名、WACK（总体 PASS）、包内 smoke 与跨进程持久化全部通过；Windows smoke 实测视口 `968×664`（`ok=true`，宽屏布局在 CI 工作区收敛后生效）。该 CI 产物包版本仍为 `1.2.9.0`，仅用于宽屏预览与验证，**不能**以同版本上传 Partner Center（与已提交 `1.2.9.0` 包全名冲突）。
- **后续**：等待当前 Store 认证结果；通过后将 Store 包版本递增到末段为 `0` 且更高的版本（例如 `1.2.10.0` 或 `1.3.0.0`），同步更新 `APP_VERSION`/CI `Version`/产物文件名后重新构建上传更新包，并按需替换 Store 列表截图。

**Windows 1.2.10.1 / Store 1.2.10.0 体验修复与发布准备（2026-12-23）**

- **字体修复**：根 `AppPlatformPolicy` 增加 `fontFamily`/`fontFamilyFallback`；`LatchTheme` 基于 `ThemeData` 平台基础 `textTheme` 使用 `copyWith` 保留字体族，Windows 显式使用 `Segoe UI` + `Microsoft YaHei UI` 中文回退；输入框、导航栏标签同步使用主题字体；`AppTextStyles.mono` 在 Windows 使用 `Consolas` + 中文回退。Android 保持原默认字体配置。
- **开关悬停虚影修复**：`switchTheme.overlayColor` 全部 `WidgetState` 设为透明，消除鼠标悬停时的圆形半透明虚影。
- **移除 Windows 手动检查更新**：`AppPlatformPolicy.showManualUpdateCheck` Android 默认 `true`、Windows 非 Store/Store 策略为 `false`；Windows 关于页不再显示“检查更新”按钮，Store 版保留静态“由 Microsoft Store 自动提供更新”提示。
- **版本与商店说明**：Windows 应用/安装器版本 `1.2.10.1`（`windows_app/pubspec.yaml` `1.2.10+1`），Store MSIX 版本 `1.2.10.0`（`WINDOWS_APP_VERSION`/`WINDOWS_MSIX_VERSION` 及 `build_installer.ps1`/`build_msix.ps1`/`latch.iss` 同步；上一版本安装器仍为 `1.2.9.0`）；`StoreListing.md` 与填充 CSV 的 ReleaseNotes 更新为宽屏版本说明。
- **集成远端评审修复**：本地提交已变基到远端 `d1890d6`（包含 P1/P2 评审修复提交 `cc21f92`、`1f66686`、`4662f9a`、`d1890d6`），保留远端 CI 凭据隔离、smoke 拆分构建、Runner/更新服务加固与单实例互斥等改动，解决 `.github/workflows/build_windows.yml` 与 `windows_app/packaging/latch.iss` 冲突后保留 UTF-8 BOM 与远端安装器逻辑。
- **验证与产物**：根工程 `flutter analyze --no-pub` 无问题、184 项 Flutter 测试全绿、Rust 87 项测试全绿；`windows_app` 48 项测试全绿。Windows CI Run [`51225066847`](https://github.com/lincux0/latch/actions/runs/51225066847)（commit `a99572c`）全绿：W4 回归、Store smoke/生产构建、WACK（`APP_VERSION=1.2.10.0`，总体 PASS，必选 13/13）、包内 smoke 与跨进程凭证持久化均通过，实测视口 `968×664`。产物：`LatchVPS-1.2.10.0-x64.msix`（`15,673,340` 字节，SHA-256 `a07b750f42a2512efb42ac48230c878a9c7dc9bd26ad2780c07797a4c518e798`）、`LatchVPS-1.2.10.0-x64.msixupload`（`15,615,667` 字节，SHA-256 `470f58343357e4edd332327e19539205b524e5df1676a43c50aa96f5d22f5ead`）、测试签名 `Latch-Setup-x64.exe`（`12,946,896` 字节，SHA-256 `deb407791ffd825d0ca17354ca759f99f35c6ff74b1ef9c345527cb0d5a96d74`）。
- **发布状态**：`1.2.10.0` 更新包已构建完成，等待首次 `1.2.9.0` Store 认证通过后在 Partner Center 作为更新提交上传；不得公开分发测试签名安装包/MSIX，也不得用同版本 `1.2.9.0` 上传内容不同的包。

- **待 Store 上架后完成的 W5 验收**：Partner Center 应用预订/包身份、MSIX 构建与认证签名、Store 审核通过、官网 Store 链接上线，并再次确认 Android `v1.2.9` Latest、官网 Android 下载、`version.json`、R2 与 AtomGit 镜像无变化。

## 7. 测试与验收清单

### 7.1 自动化

- 根工程保持原有 `flutter analyze --no-pub`、`flutter test --no-pub`、Rust `cargo test --locked` / `cargo check --locked` 全绿。
- `windows_app` 增加：
  - `windows.json` 解析与拒绝非法 URL/摘要/旧版本测试。
  - 下载进度、SHA-256 校验失败清理、安装器签名校验失败拒绝执行测试。
  - 平台能力描述测试：Windows 隐藏后台保活、更新文案不含 APK/F-Droid；Android 默认值逐字保持。
  - 窗口最小尺寸/扩展布局溢出测试。
  - 图标资源同步一致性检查。

### 7.2 Windows 手动验收

- 安装/首次启动/覆盖升级/卸载；非管理员账号安装运行；开始菜单与桌面快捷方式。
- SSH：密码、私钥、带 passphrase 私钥；TOFU 首次确认与指纹变化阻断；断线重连。
- 凭证：写入、重启后读取、Windows Hello 取消/失败拒绝、删除主机后清理。
- 监控：实时值、24 点曲线、详情、关键服务、断线保留旧值。
- 命令台：快捷动作、风险确认/滑动/高危验证、长输出滚动、失败转交 Agent。
- Agent：会话切换、附着、中文输入与附件、工作过程展开/折叠、审批。
- 外观：五套配色、深浅主题、液态玻璃开关、DPI 缩放与最小窗口。
- 更新：有新版提示、下载进度、摘要正确安装、摘要错误重试、签名无效拒绝。
- 关闭窗口与进程退出后无残留 SSH/Rust 后台线程或锁定文件。

## 8. 风险与待实施时确认项

| 风险 / 决策项 | 影响 | 处理方案 |
|---|---|---|
| 本机为 Linux，无法编译运行 Windows GUI | 无法本地验收 Windows 原生产物 | 使用独立 Windows 机器或 GitHub Actions `windows-latest`，GUI 验收需真实 Windows 环境 |
| Windows 代码签名证书与 SmartScreen 信誉 | 未签名安装包会触发安全提示，正式分发受限 | 正式发布前采购/配置 Authenticode 证书；无证书仅内测构建 |
| Windows Hello 可用性差异 | 未设置 Hello 时凭证读取被拒绝 | 提示用户启用 Windows Hello；不自动绕过，替代验证需另行安全评审 |
| `flutter_secure_storage_windows` 长私钥容量/行为 | 可能导致凭证写入失败或截断 | W0 实测；不足则在 `windows_app` 改用当前用户 DPAPI 文件存储 |
| `latch_core.dll` 未随安装包加载 | 应用启动即失败 | Runner CMake 显式安装 DLL；CI 与安装后都做启动自检 |
| 共享关于页/设置页含 Android 文案 | Windows 体验错误或出现 F-Droid 提示 | 使用平台能力描述 Provider，Android 默认值保持逐字不变并加回归测试 |
| 移动布局在桌面缩放下溢出 | 部分窗口尺寸不可用 | 限制最小窗口并测试多 DPI；完整宽屏布局延期 |
| Windows 更新 manifest/安装包被篡改 | 本地代码执行风险 | HTTPS + 强制 SHA-256 + Authenticode 签名验证，校验失败即删除并拒绝启动 |
| GitHub Release Latest 被 Windows 版本覆盖 | Android 下载链接/徽章错位 | Windows 独立 tag/Release 且不设为 Latest；Android `v*` 发布流程不改 |

## 9. 预估投入

- W0–W1（可运行窗口 + CI + FFI）：约 2–4 个工作日。
- W2–W3（平台安全服务、更新器、桌面交互回归）：约 4–7 个工作日。
- W4–W5（安装包、签名接入、官网/文档与首版发布）：约 3–5 个工作日。

合计约 **9–16 个工作日**（不含代码签名证书采购/审核、Windows 真机排队与 SmartScreen 信誉积累）。实际耗时主要受 Windows Hello/凭据存储实测结果和签名证书准备影响。
