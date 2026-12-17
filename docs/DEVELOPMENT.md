# 开发、测试与发布

## 环境要求

- Flutter **3.50.3** / Dart **3.14.3**
- Rust stable（建议 1.100.0）+ `cargo` / `rustup`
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
| Flutter `flutter test` | 131 | 主题与 5 套配色×明暗×11 档深浅 WCAG AA 矩阵；凭证访问/生物识别门禁；主机 CRUD、损坏存储隔离、连接代次/TOFU/批量连接；生命周期恢复；Android 后台保活超时/重启/失败重试；设置持久化与外观页；监控时间轴、四项实时详情、速率换算、窄屏大字号与服务胶囊；命令台风控/草稿/历史预算/悬浮输入；Agent 会话切换/防重复提交/失败保留/重试附着/工作过程展示；主机配置与凭证一致性/迁移；跨模块转交闭环 |

## GitHub Actions 云端打包

工作流：[`.github/workflows/build_android.yml`](../.github/workflows/build_android.yml)

触发条件：`push` 到 `master`/`main`、指向 `master`/`main` 的 Pull Request，以及手动 `workflow_dispatch`。

1. **`test`**
   - Rust：`cargo test --locked`、`cargo check --locked`
   - Flutter：`flutter pub get --enforce-lockfile`、`flutter analyze`、`flutter test`
   - 使用完整 ABI、混合残缺 ABI、缺失库三个合成样本验证 ABI 门禁脚本的放行/拒绝逻辑
2. **`build-android`**
   - 安装 JDK 17、Android SDK、NDK r28c、Rust `aarch64-linux-android` 与 `cargo-ndk`
   - `cargo ndk --target arm64-v8a --platform 24 build --release --locked` 交叉编译 Rust 核心
   - 从 `pubspec.yaml` 解析 `versionName`；`flutter build apk` 仅通过 `--build-number` 覆盖构建号并注入 `APP_VERSION`
   - 签名渠道选择：非 PR 的 `master`/`main` 必须使用受保护的生产签名 Secrets 构建正式包（`com.latch.latch`），缺失直接失败；PR 与内测构建使用受保护的内测签名 Secrets（PR 无 Secrets 时使用一次性临时签名），不发布正式资产
   - 打包阶段限定/过滤为 `arm64-v8a`；通过 [`tool/verify_apk_native_libs.sh`](../tool/verify_apk_native_libs.sh) 校验仅存在 `lib/arm64-v8a/` 且 `libflutter.so`、`libapp.so`、`liblatch_core.so`、`libdartjni.so` 完整非空；再用 `aapt` 校验包名、版本、`native-code: 'arm64-v8a'`，用 `apksigner` 校验签名证书指纹
   - 在 Android 16 / API 36 x86_64 模拟器上按系统默认 ABI 安装 APK、冷启动并观察 20 秒，校验首页文本可见、进程存活、Activity 前台且日志无致命异常/缺库/Rust panic/Flutter 布局溢出；日志与截图上传 `android-smoke-evidence` Artifact（脚本：[`tool/smoke_test_android_apk.sh`](../tool/smoke_test_android_apk.sh)）
   - 上传 `latch-android-arm64-release` Artifact（`build/app/outputs/flutter-apk/app-release.apk`，保留 14 天），生成 `app-release.apk.sha256`

### 自动发布 GitHub Release

- 版本规则：`versionName` 取 `pubspec.yaml` 的 `version:`（当前 `1.2.1`），`versionCode = 1000 + <github.run_number>`；`AppInfo` 默认版本与 `pubspec.yaml` 由单元测试校验一致
- Tag：`v${VERSION_NAME}`（当前 `v1.2.1`）；同名标签指向不同 commit 时拒绝覆盖，避免版本错配
- 资产：`app-release.apk`、`app-release.apk.sha256`
- Release 标题：`Latch Android arm64 · v${VERSION_NAME}`；说明包含触发 commit、版本号、versionCode 与 Actions Run 链接
- 签名：仓库不保存任何 keystore 或签名口令。正式渠道使用 Secrets `LATCH_RELEASE_KEYSTORE_BASE64`、`LATCH_RELEASE_STORE_PASSWORD`、`LATCH_RELEASE_KEY_ALIAS`、`LATCH_RELEASE_KEY_PASSWORD`（可选 `LATCH_RELEASE_STORE_TYPE`）；内测渠道使用 `LATCH_INTERNAL_*` 对应 Secrets。旧签名迁移见 [`SIGNING_MIGRATION.md`](SIGNING_MIGRATION.md)

Pull Request 构建只运行测试与打包，不发布 Release；正式发布依赖生产签名 Secrets。

## 相关文档

- [贡献指南](CONTRIBUTING.md)
- [系统架构与 Agent 支持](ARCHITECTURE.md)
- [安全策略与已知限制](SECURITY.md)
- [变更日志与历史构建记录](CHANGELOG.md)
