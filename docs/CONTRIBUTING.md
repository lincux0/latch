# 贡献指南（CONTRIBUTING）

欢迎提交 Issue 与 Pull Request。为保持 Latch 的安全边界与移动端稳定性，请先阅读本指南、[`README.md`](../README.md) 与 [`SECURITY.md`](SECURITY.md)。

## 开发环境

- Flutter **3.50.3** / Dart **3.14.3**
- Rust **1.100.0**（由根目录 `rust-toolchain.toml` 固定，含 `cargo` / `rustup`）
- Android 构建（仅云端或具备完整环境时）：JDK 17、Android SDK（compile/target 36）、NDK `28.2.13676358`、`cargo-ndk`、Rust target `aarch64-linux-android`
- 低配开发机请把 Gradle/APK 构建交给 GitHub Actions，不要依赖本地构建验证。

## 本地检查

提交前请在仓库根目录运行：

```bash
export PATH="$HOME/tools/flutter/bin:$HOME/.cargo/bin:$PATH"

cd rust
cargo test --locked
cargo check --locked
cd ..

flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
git diff --check
```

说明：

- 不要执行 `flutter build apk` 或在低配环境拉起 Gradle；APK 构建与模拟器烟雾测试由 GitHub Actions 完成。
- `lib/bridge/` 与 `rust/src/frb_generated.rs` 由 `flutter_rust_bridge_codegen` 生成，**禁止手改**；仅修改 `rust/src/api/` 接口后按 README 重新生成。
- 保持 `pubspec.yaml` 为版本号唯一来源；修改版本时同步检查 `AppInfo` 默认值与测试。
- 涉及主题/配色/布局变更时，请新增或更新对应 Flutter 测试，并确认配色/文字对比度满足 WCAG AA（普通文字至少 4.5:1）。
- 涉及 Rust 行为变更时请补充单元测试（覆盖错误路径、取消/超时/队列上限等边界）。

## 提交与 Pull Request

- 一个 PR 聚焦一个主题，避免混入无关重构或格式化噪声。
- 补充或更新测试，更新受影响的文档（根目录 `README.md` 以及 `docs/CHANGELOG.md`、`docs/PROGRESS.md` 或相关文档）。
- PR 描述请说明动机、主要修改、验证命令与结果；未执行的检查请明确标注。
- 不要提交任何签名密钥、keystore、口令、Token、私人主机凭证、真实公网主机地址或含敏感信息的截图/日志。贡献截图前先做脱敏。
- 签名材料只能通过受保护的 GitHub Actions Secrets 注入，PR 不得试图绕过正式/内测签名渠道检查。
- 新增依赖前请先评估是否必要，并保持 `rust/Cargo.toml`/`Cargo.lock` 与 `pubspec.lock` 已锁定；禁止引入 OpenSSL/libssh2/aws-lc-rs 等与项目纯 Rust SSH 栈冲突的依赖。

## 分支与发布

- `master`/`main` 的推送会触发云端构建；只有具备受保护生产签名 Secrets 的正式渠道才能发布 GitHub Release。
- 请勿在同一版本标签指向不同提交时重复发布或覆盖历史资产；候选发布前需核对 `pubspec.yaml`、关于页版本与 APK 清单一致。
- 历史签名迁移与旧版本风险说明见 [`SIGNING_MIGRATION.md`](SIGNING_MIGRATION.md)。

## 安全反馈

请勿在公开 Issue 中披露未修复漏洞或真实凭据；报告方式见 [`SECURITY.md`](SECURITY.md)。
