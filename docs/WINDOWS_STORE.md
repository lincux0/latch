# Latch VPS · Microsoft Store 上架说明

> 适用范围：Latch Windows 正式版（MSIX + Microsoft Store，Store-only）。
> 产品：`Latch VPS` · Partner Center Product ID：`9N8H6G669D70`
> 状态更新：2026-12-23 · 首次提交 `1.2.9.0` 已上线（Submission 1）；`1.2.10.0` 更新（Submission 2）已通过认证并自动发布，Store 目录包全名 `zavier.LatchVPS_1.2.10.0_x64__213wbb7h06a2r`

## 1. 产品身份与包规格

| 项目 | 值 |
|---|---|
| Store 显示名 | `Latch VPS` |
| `Package/Identity/Name` | `zavier.LatchVPS` |
| `Package/Identity/Publisher` | `CN=880C5A09-57F8-4A18-8304-003AE41070AD` |
| `Package/Properties/PublisherDisplayName` | `zavier` |
| 包版本 | `1.2.10.0`（四段数字版本；Microsoft Store 要求最后一段 Revision 必须为 `0`） |
| 应用显示版本 | `1.2.10.1`（`APP_VERSION`，应用内关于页显示） |
| 架构与设备族 | x64 · `Windows.Desktop`（最低 Windows 10 版本 1809，`10.0.17763.0`） |
| 能力 | `internetClient`、`runFullTrust`（桌面托管应用） |
| 运行时依赖 | `Microsoft.VCLibs.140.00.UWPDesktop`（由 Store 随应用安装；MSIX 清单声明） |
| 定价 / 市场 | 免费 / 全球所有市场 |
| 应用内更新 | 已关闭：Store 版不读取 `windows.json`、不下载或启动外部安装器；更新由 Microsoft Store 自动管理 |

正式 Windows 渠道只通过 Microsoft Store 分发 MSIX。公开 `https://latchapp.top/windows.json`、R2 Windows 安装器与官网独立 exe 下载暂不部署；W4 的 Inno 安装器/自更新代码仅保留为开发内测与 CI 兜底能力。

## 2. 构建、测试签名与验证

`.github/workflows/build_windows.yml` 的手动触发（`workflow_dispatch`）会依次完成：

1. 现有 W4 非 Store 构建、Inno 安装器/自动更新/安装升级卸载回归保持原样。
2. 使用 `--dart-define=LATCH_STORE_BUILD=true` 重新构建 Store 版 Windows release；应用启动时同时检查 MSIX 包身份，即使漏传编译开关，打包后的应用也会强制切换到 Store 更新策略。
3. 生成 x64 MSIX 与 `.msixupload`，按清单 Identity/Publisher 生成临时测试证书并签名，校验 Authenticode `Valid`。
4. 运行 Windows App Certification Kit（WACK），保存 XML 报告并校验 `OVERALL_RESULT=PASS` 且所有必选测试通过；可选启发式项非通过会打印到日志但允许整体 PASS。
5. 在 `windows-latest` 上安装 VCLibs 依赖与测试签名 MSIX，以包身份启动应用执行 smoke：验证 `store_build=true`、`store_managed_update_service=true`、外部更新服务未配置、内部 Store 更新策略拒绝下载/安装外部安装器、MSIX 包身份与安装包全名一致、Rust DLL、DPAPI 安全存储、Windows Hello 提示/凭证门禁、首帧渲染；再启动第二个进程验证凭证跨进程持久化。
6. 将 MSIX、`.msixupload`、SHA-256、清单、WACK/smoke/持久化报告与 `store-listing/` 上传到 CI Artifact `latch-windows-x64-build`。

> 测试签名只用于 CI 安装验证与 Partner Center 提交流程（Store 认证后会用微软证书替换签名）。不要将测试签名 `.msix` 作为独立安装包对外分发；用户侧统一从 Microsoft Store 安装，由 Store 提供微软签名和自动更新。

CI 运行结果与产物摘要：

- 最新 Windows CI Run [`51225066847`](https://github.com/lincux0/latch/actions/runs/51225066847)（commit `a99572c`，`windows-latest` / Windows Server 2025 Datacenter Build 26100）全绿；此版本修复 Windows 字体与开关悬停虚影、移除 Windows 手动“检查更新”入口，并包含宽屏桌面布局。首次提交 `1.2.9.0` 的 CI 证据见 Run `50431978457`。
- Artifact `latch-windows-x64-build` 包含：`LatchVPS-1.2.10.0-x64.msix`（`15,673,340` 字节，SHA-256 `a07b750f42a2512efb42ac48230c878a9c7dc9bd26ad2780c07797a4c518e798`，与 `.sha256` 一致）、`LatchVPS-1.2.10.0-x64.msixupload`（`15,615,667` 字节，SHA-256 `470f58343357e4edd332327e19539205b524e5df1676a43c50aa96f5d22f5ead`，ZIP 内含同一 MSIX）、`AppxManifest.xml`（`Identity Version="1.2.10.0"`）、`Latch-Setup-x64.exe`（`12,946,896` 字节，SHA-256 `deb407791ffd825d0ca17354ca759f99f35c6ff74b1ef9c345527cb0d5a96d74`）、`latch-windows-x64-1.2.10.1-test-signed.zip`（`15,642,842` 字节，SHA-256 `da08371143ea9c71c1b334ebfc8c51ef8d9904b10381b15b8a5eb00a3a88d9f7`）、WACK/包内 smoke/跨进程持久化报告与完整 `store-listing/`。
- WACK 报告 `windows-store-wack-report.xml`（`135,387` 字节，SHA-256 `77ff93148744ca390e58cd6ebec6029e8e1e511f65212e20d74bbd8890b776d9`）：`APP_TYPE=Centennial`、`APP_NAME=zavier.LatchVPS`、`APP_VERSION=1.2.10.0`、`OVERALL_RESULT=PASS`；必选测试 13/13 通过，可选启发式项 9 通过 / 2 非通过（`Archive files usage`：Flutter 资源 `NOTICES.Z`；`Blocked executables`：全信任桌面应用的 `ShellExecuteW`/`CreateProcessW` 与 `cmd`/`bash` 等字符串引用，属桌面运维应用预期，WACK 总体 PASS）。
- 包内 smoke 报告 `windows-store-smoke-report.json`：`ok=true`、`store_build=true`、`store_managed=true`、`store_managed_update_service=true`、`windows_update_service_configured=false`、`store_update_policy={configured:true, store_service:true, ok:true, fetch_latest_null:true, download_rejected:true, install_rejected:true}`、`native_bridge={packaged:true, package_full_name:zavier.LatchVPS_1.2.10.0_x64__213wbb7h06a2r, invalid_url_rejected:true}`、`rust.ok=true`、`secure_storage.all_ok=true`、`windows_hello.ok=true`、`credential_gate.ok=true`、`page_render.first_frame=true`；视口实测 `968×664`。第二进程报告 `windows-store-persistence-report.json` 中 `credential_persistence={action:verify, ok:true, matches:true}`。
- `windows_app` 48 项测试全绿；根工程 `flutter analyze --no-pub` 无问题、`flutter test --no-pub` 184 项全绿，Rust `cargo test --locked` 87 项全绿、`cargo check --locked` 通过。

## 3. 提交到 Partner Center

1. 打开 Partner Center 产品 `Latch VPS`（Product ID `9N8H6G669D70`），进入当前草稿提交。
2. **包（Packages）**：更新提交上传 CI Artifact 中的 `LatchVPS-1.2.10.0-x64.msixupload`（推荐；如果页面仅接受单包，可上传同目录 `LatchVPS-1.2.10.0-x64.msix`，两者内容一致）。上传后确认列表中设备族为 `Windows 10/11 Desktop`、架构 `x64`、版本 `1.2.10.0`，并检查 Partner Center 验证无错误。首次 `1.2.9.0` 已于 2026-12-23 通过认证并上线，现在可直接在 Partner Center 新建更新提交并上传 `1.2.10.0` 更新。
   - 不需要上传 `.pfx`、`.cer` 或购买 CA 证书；Store 会在认证通过后自动重签。
   - Microsoft Store 要求 MSIX 版本号最后一段（Revision）为 `0`；`1.2.10.0` 已满足，且高于首次提交 `1.2.9.0`。若 Partner Center 提示 Publisher、Name 或版本不一致，先核对上传包是否来自最新 CI 运行（`AppxManifest.xml` 随 Artifact 提供）。
3. **定价和可用性（Pricing and availability）**：选择免费（Free），市场选择全球所有市场（所有可售地区）。
4. **属性（Properties）**：按产品实际填写；建议主分类为 **Developer tools / 开发人员工具**，辅助分类可选 **Utilities & tools / 实用工具与工具**。系统要求填写 Windows 10 版本 1809 或更高（x64）或 Windows 11。支持 URL 填 `https://github.com/lincux0/latch/issues`，隐私政策 URL 填 `https://github.com/lincux0/latch/blob/master/PRIVACY.md`。
5. **年龄分级（IARC）**：按问卷如实选择。应用通常只需说明不含广告、不提供社交/UGC 分享、无暴力色情等内容；结果通常为全年龄（例如 3+ / Everyone），以问卷实际结果为准。已提交记录：IARC 问卷提交日期 `2026-12-19`（`Saturday, December 19, 2026`），Global Rating ID `a453360c-8361-82a2-8f40-3fdd73c63813`，Storefront `Microsoft`，评级生效邮件已于 2026-12-23 收到；具体分级等级在 Partner Center 年龄分级页面核对。IARC 评级生效仅表示内容评级可用，不代表 Store 包认证通过或应用已发布；若后续版本新增会改变问卷答案的功能（如广告、UGC、社交分享），需重新填写 IARC 问卷。
6. **Store 一览（Store listing）**：
   - 列表语言建议添加 English 与 Chinese (Simplified)；默认列表语言建议使用 English（全球市场覆盖更好）。
   - 导入 `windows_app/msix/listing/listingData-9N8H6G669D70-filled.csv`（其中图片路径字段已留空，避免 Partner Center 因无法解析本地相对路径而报“您提供的值无效”）；导入文案、截图文案、功能与搜索词后，在 Store 一览页面的截图/Logo 区域手动上传 `StoreLogo300x300.png` 与 `DesktopScreenshot1.png`–`DesktopScreenshot5.png`，或按 `windows_app/msix/listing/StoreListing.md` 逐项粘贴。
   - 如果 Partner Center 当前未配置 English 列表语言（导出模板里没有 `en-*` 列），CSV 的 `default` 英文可先用于默认列表；中文文案已填在 `zh*` 列，也可直接参考 `StoreListing.md` 逐项粘贴。
   - 图片：1 个 300×300 Store Logo，5 张 1920×1080 Windows 桌面截图；截图说明、产品功能与搜索词均已写入 CSV/`StoreListing.md`。
7. **提交选项（Submission options）**：按常规选择认证通过后尽快发布；无需设置添加包、Xbox 或企业专用配置。由于清单声明受限能力 `runFullTrust`，Packages 页会显示“需要先请求批准”的警告；这是桌面托管应用的正常提示，按官方流程在 **Submission options → Restricted capabilities** 填写使用说明即可，无需单独发邮件申请。可直接使用以下说明：
   - 中文：`Latch VPS 是 MSIX 打包的 Win32/Flutter 桌面运维应用，使用 runFullTrust 运行本地桌面界面、加载随包分发的 Rust 核心 DLL (latch_core.dll)、调用 Windows Hello 与 Windows 受保护凭证存储、打开外部 HTTP/HTTPS 链接并直接连接用户配置的 SSH 服务器；不安装驱动、系统服务或后台服务。`
   - English: `Latch VPS is a packaged Win32/Flutter desktop operations app. runFullTrust is required to run the local desktop UI, load its bundled Rust core DLL (latch_core.dll), use Windows Hello and Windows protected credential storage, open external HTTP/HTTPS links, and connect directly to user-configured SSH servers. It does not install drivers, Windows services, or background services.`
8. **提交认证**：完成账号持有人声明（若 Partner Center 要求）并点击提交。等待 Microsoft 认证；认证若指出 Manifest/截图/隐私问题，按反馈修正后重新构建并上传新版本（版本号需递增且末位为 `0`，例如 `1.2.10.0`）。

## 4. 上线状态与验收

**2026-12-23 更新**：首次提交 `1.2.9.0`（应用显示 `1.2.9.1`）已通过 Microsoft Store 认证并上线；`1.2.10.0` 更新（`Submission 2`）也已通过认证并自动发布，Partner Center 显示“恭喜!你的产品现已更新”。公网核对结果：
- Store 页面 `https://apps.microsoft.com/detail/9N8H6G669D70` 中英文均返回 HTTP 200；微软 Store 目录 `displaycatalog` 返回包全名 `zavier.LatchVPS_1.2.10.0_x64__213wbb7h06a2r`（版本 `1.2.10.0`），`LastUpdateDateUtc=2026-12-23T07:42:16Z`。
- Store 页面 `notes` 字段中英文已更新为本次“Windows 宽屏版本更新 / Windows widescreen update”说明；支持语言包含 `Chinese (Simplified)` 与 `English (United States)`。
- 仍需在真实 Windows 10/11 机器从 Microsoft Store 安装/更新，人工验收 Windows 字体、宽屏布局、开关悬停无虚影、关于页无“检查更新”按钮，并确认已安装包版本 `1.2.10.0`（应用内显示 `1.2.10.1`）。

已完成的验收步骤：

1. Store 页面已可访问且名称为 `Latch VPS`；上线后仍需登录 Partner Center/Store 页面核对免费、全球可售、x64 Windows 10/11 与开发者 `zavier` 显示。
2. 官网中英文页面与 README 已增加 Microsoft Store 的 Windows 版入口（`website/index.html`、`website/en/index.html`、`website/style.css`、`README.md`、`README.en.md`），并已同步到 `/var/www/latchapp.top/`；Android 版本、APK 链接、`version.json`、R2 对象与 AtomGit 镜像保持不变。
3. Android 发布线复测通过：
   - GitHub Latest 仍为 Android `v1.2.9`，`app-release.apk` 大小 24,869,300 字节、SHA-256 `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee`；
   - `https://latchapp.top/version.json` 仍为 `1.2.9 / 1040`；
   - 官网 Android 下载链接、R2 APK HTTP 200 与 AtomGit 附件保持完整；
   - `https://latchapp.top/windows.json` 仍不部署（404）。

待完成：

4. 在真实 Windows 10/11 机器上通过 Microsoft Store 安装一次，走查 Windows Hello、中文 IME、高 DPI 缩放与外部链接打开。
5. `1.2.10.0` 更新（Submission 2）已通过认证并自动发布；待办为在真实 Windows 机器通过 Store 安装/更新验收宽屏布局、字体、开关悬停与关于页无手动检查更新入口，并确认真实安装版本为 `1.2.10.0`（应用内显示 `1.2.10.1`）。

## 5. 后续 Store 版本发布

- MSIX 版本号必须为四段数字并严格递增，且最后一段 Revision 必须为 `0`（当前准备发布的更新包为 `1.2.10.0`，应用显示版本 `1.2.10.1`；下一包继续递增如 `1.2.11.0` 或 `1.3.0.0`）；Store 通过 Microsoft Store 自动向用户更新。
- 更新版本时同步调整 `.github/workflows/build_windows.yml` 中的 `APP_VERSION` 与 Store `Version` / 产物文件名，以及 `windows_app/tool/build_msix.ps1` 默认 `Version`（脚本会拒绝末段非 `0` 的版本）。
- 重新运行 Windows CI，确认 WACK、Store 渠道 smoke 与新版本 MSIX 全部通过，再上传 Partner Center 新提交。
- 不部署公开 `windows.json` 或 R2 Windows 安装器，除非未来明确开启独立 exe 渠道并另做数据路径与签名设计。
- **1.2.10.0 更新已发布（2026-12-23）**：`LatchVPS-1.2.10.0-x64.msixupload`（CI Run `51225066847`）已通过 Submission 2 认证并在 Microsoft Store 自动发布，包含宽屏桌面布局、Windows 字体修复（`Segoe UI` + `Microsoft YaHei UI` / `Consolas`）、移除开关悬停虚影以及移除 Windows 应用内手动“检查更新”入口；Store 页面中英文更新说明已生效。后续更新需从更高版本开始（如 `1.2.11.0`，应用显示 `1.2.11.1`），仍须满足 MSIX 末段 `0`。**不要**用 `1.2.10.0` 上传内容不同的新包，否则会因包全名冲突被拒绝。
