# 开发、测试与发布

## 环境要求

- Flutter **3.50.3** / Dart **3.14.3**
- Rust **1.100.0**（由根目录 `rust-toolchain.toml` 固定）+ `cargo` / `rustup`
- `flutter_rust_bridge_codegen` **2.13.0**：`cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked`
- Android 构建另需：JDK 17、Android SDK（platform 36）、NDK `28.2.13676358`、`cargo-ndk`、Rust target `aarch64-linux-android`

低配开发机优先运行测试与静态检查，Gradle/APK 构建交给 GitHub Actions。

## 常用命令

```bash
# Flutter 依赖与检查
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub

# Rust 纯逻辑核心测试与检查（无需 Android 工具链）
cargo test --manifest-path rust/Cargo.toml --locked
cargo check --manifest-path rust/Cargo.toml --locked

# 仅修改 rust/src/api/ 签名后重新生成 FFI 绑定
flutter_rust_bridge_codegen generate
```

`lib/bridge/` 与 `rust/src/frb_generated.rs` 为生成文件，请勿手工修改。贡献流程、分支与 PR 要求见 [`CONTRIBUTING.md`](CONTRIBUTING.md)。

## 测试覆盖

| 套件 | 数量 | 覆盖重点 |
|---|---:|---|
| Rust `cargo test` | 83 | 监控 `/proc` 解析/差值/采样错误透传；安全命令词法分析、多行与复合绕过、确认门禁；凭证清理；TOFU 指纹与端点校验；throttle/PTY 背压与关闭 flush；SSH 状态机、Actor 非阻塞断开、命令队列上限与排队计入超时；Agent 探测/对话解析与错误截断处理 |
| Flutter `flutter test` | 146 | 主题与 5 套配色×明暗×11 档深浅 WCAG AA 矩阵；凭证访问/生物识别门禁；主机 CRUD、损坏存储隔离、连接代次/TOFU/批量连接；生命周期恢复；Android 后台保活超时/重启/失败重试；设置持久化、设置添加主机与外观页；监控时间轴、四项实时详情、速率换算、窄屏大字号与服务胶囊；命令台风控/草稿/历史预算/悬浮输入；Agent 会话切换/防重复提交/失败保留/重试附着/工作过程展示；主机配置与凭证一致性/迁移；跨模块转交闭环；空状态单层图标与液态玻璃透明度；底部导航三页签居中和无叠加层；版本号格式、F-Droid Fastlane 元数据与配方/CI 一致性 |

## GitHub Actions 云端打包

工作流：[`.github/workflows/build_android.yml`](../.github/workflows/build_android.yml)

### 官网版本清单与站内更新

- `website/version.json` 部署为 `https://latchapp.top/version.json`，字段：`version`、`versionCode`、`apkUrl`（HTTPS）、`sha256`、`notes`。
- 每次 CI 发布新版本并将 APK 上传 R2 后，更新 `website/version.json` 与官网下载链接版本参数（`?v=X.Y.Z`），同步到 `/var/www/latchapp.top/` 后验证 `curl -fsS https://latchapp.top/version.json` 返回新版本与正确 SHA-256。
- 应用内“设置 → 检查更新”读取该清单，下载后核对 SHA-256 并调起 Android 系统安装器；首次安装未知应用需用户在系统设置中允许，返回应用后自动继续安装。
- 国内镜像：AtomGit 仓库 `https://atomgit.com/qq_47968354/latch` 保存源码快照与最新正式版 Release 附件（APK + `.sha256`）；官网中文页默认“国内镜像下载（AtomGit）”、英文页提供 “China mirror (AtomGit)”，官方主源保持 Cloudflare R2（`dl.latchapp.top`）与 GitHub Releases，`website/version.json` 的 `apkUrl` 不指向 AtomGit。每次发布需同步 AtomGit 附件并更新官网链接中的版本路径 `/vX.Y.Z/`。

触发条件：`push` 到 `master`/`main`、指向 `master`/`main` 的 Pull Request，以及手动 `workflow_dispatch`。

1. **`test`**
   - Rust：`cargo test --locked`、`cargo check --locked`
   - Flutter：`flutter pub get --enforce-lockfile`、`flutter analyze`、`flutter test`
   - 使用完整 ABI、混合残缺 ABI、缺失库三个合成样本验证 ABI 门禁脚本的放行/拒绝逻辑
2. **`build-android`**
   - 安装 JDK 17、Android SDK、NDK r28c、Rust `aarch64-linux-android` 与 `cargo-ndk`
   - `cargo ndk --target arm64-v8a --platform 24 build --release --locked` 交叉编译 Rust 核心
   - 从 `pubspec.yaml` 的 `version: <versionName>+<versionCode>` 同时解析 `versionName` 与数值 `versionCode`；构建时通过 `--build-number` 注入并传入 `APP_VERSION`，使用固定 Rust 1.100.0 / Flutter 3.50.3 与 `SOURCE_DATE_EPOCH` 以支持可复现构建校验
   - 签名渠道选择：非 PR 的 `master`/`main` 必须使用受保护的生产签名 Secrets 构建正式包（`com.latch.latch`），缺失直接失败；PR 与内测构建使用受保护的内测签名 Secrets（PR 无 Secrets 时使用一次性临时签名），不发布正式资产
   - 打包阶段限定/过滤为 `arm64-v8a`；通过 [`tool/verify_apk_native_libs.sh`](../tool/verify_apk_native_libs.sh) 校验仅存在 `lib/arm64-v8a/` 且 `libflutter.so`、`libapp.so`、`liblatch_core.so`、`libdartjni.so` 完整非空；再用 `aapt` 校验包名、版本、`native-code: 'arm64-v8a'`，用 `apksigner` 校验签名证书指纹
   - 在 Android 16 / API 36 x86_64 模拟器上按系统默认 ABI 安装 APK、冷启动并观察 20 秒，校验首页文本可见、进程存活、Activity 前台且日志无致命异常/缺库/Rust panic/Flutter 布局溢出；日志与截图上传 `android-smoke-evidence` Artifact（脚本：[`tool/smoke_test_android_apk.sh`](../tool/smoke_test_android_apk.sh)）
   - 上传 `latch-android-arm64-release` Artifact（`build/app/outputs/flutter-apk/app-release.apk`，保留 14 天），生成 `app-release.apk.sha256`

### 自动发布 GitHub Release

- 版本规则：`versionName` 与 `versionCode` 均取 `pubspec.yaml` 的 `version: <versionName>+<versionCode>`（当前 `1.2.5+1036`），两者不再依赖 `github.run_number`；`AppInfo` 默认版本与 `pubspec.yaml`、数值 build number 由单元测试校验一致
- Tag：`v${VERSION_NAME}`（当前 `v1.2.5`）；同名标签指向不同 commit 时拒绝覆盖，避免版本错配
- 资产：`app-release.apk`、`app-release.apk.sha256`
- Release 标题：`Latch Android arm64 · v${VERSION_NAME}`；说明包含触发 commit、版本号、versionCode 与 Actions Run 链接
- 签名：仓库不保存任何 keystore 或签名口令。正式渠道使用 Secrets `LATCH_RELEASE_KEYSTORE_BASE64`、`LATCH_RELEASE_STORE_PASSWORD`、`LATCH_RELEASE_KEY_ALIAS`、`LATCH_RELEASE_KEY_PASSWORD`（可选 `LATCH_RELEASE_STORE_TYPE`）；内测渠道使用 `LATCH_INTERNAL_*` 对应 Secrets。旧签名迁移见 [`SIGNING_MIGRATION.md`](SIGNING_MIGRATION.md)

Pull Request 构建只运行测试与打包，不发布 Release；正式发布依赖生产签名 Secrets。

### F-Droid 发布准备（可复现构建）

F-Droid 采用“从源码重建 + 校验上游生产签名 APK”的可复现构建模式，保留现有 GitHub/官网用户的覆盖升级路径：

- 构建入口：[`tool/fdroid/build_apk.sh`](../tool/fdroid/build_apk.sh)。仅用于 F-Droid/可复现校验：设置 `LATCH_FDROID_BUILD=true` 生成不签名的 `arm64-v8a` release APK 并运行原生库校验；正式发布仍必须走 GitHub Actions 并注入生产签名 Secrets。
- 应用级开关：[`android/app/build.gradle.kts`](../android/app/build.gradle.kts) 识别 `LATCH_FDROID_BUILD=true` 时跳过签名配置引用与签名门禁，且与该开关和内测构建互斥。
- 工具链固定：根目录 [`rust-toolchain.toml`](../rust-toolchain.toml) 固定 Rust 1.100.0；Cargokit 通过 `LATCH_RUST_TOOLCHAIN` 使用同一版本。Flutter 固定 3.50.3，NDK 固定 `28.2.13676358`。
- 商店元数据：[`fastlane/metadata/android/`](../fastlane/metadata/android/) 包含 `en-US`（F-Droid 必需的英文 fallback）与 `zh-CN` 标题、简述、完整说明、图标、截图及按 versionCode 命名的更新日志。快速摘要不超过 80 字符且不以句号结尾，完整说明不超过 4000 字符，更新日志不超过 500 字符。
- fdroiddata 配方草案：[`tool/fdroid/com.latch.latch.yml`](../tool/fdroid/com.latch.latch.yml)。`Binaries` 指向 GitHub Release 的 `app-release.apk`，`AllowedAPKSigningKeys` 固定生产证书 SHA-256；配方在 `/home/runner/work/latch/latch` 路径构建以与 GitHub Actions 工作区一致。维护与提交步骤见 [`tool/fdroid/README.md`](../tool/fdroid/README.md)。
- 一致性门禁：`test/core/fdroid_metadata_test.dart` 校验 Fastlane 文件与长度、changelog 版本号、配方版本/签名指纹、Rust/Flutter 固定版本以及 CI 不再用 `run_number` 计算 versionCode。

新版本的 F-Droid 同步流程：先升级 `pubspec.yaml`（`X.Y.Z+code`）与 `AppInfo` 并补充对应 `changelogs/<code>.txt`；CI 发布生产签名 GitTag/Release 后，用该 tag 更新配方版本字段与 `commit`；在 fdroiddata fork 中通过可复现校验后再提交 Merge Request。详细清单见 [`tool/fdroid/README.md`](../tool/fdroid/README.md)。

## 相关文档

- [贡献指南](CONTRIBUTING.md)
- [系统架构与 Agent 支持](ARCHITECTURE.md)
- [安全策略与已知限制](SECURITY.md)
- [变更日志与历史构建记录](CHANGELOG.md)
