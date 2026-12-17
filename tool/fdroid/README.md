# F-Droid 发布准备

本目录包含 F-Droid 官方主仓库提交前的构建与元数据支持，采用“可复现构建 + 上游生产签名”方案：

- F-Droid 按 `tool/fdroid/com.latch.latch.yml` 从源码重建 APK；
- 将重建结果与 GitHub Release 中生产签名的 `app-release.apk` 验证一致后，发布上游签名 APK；
- `AllowedAPKSigningKeys` 固定为当前生产证书 SHA-256，已有 GitHub/官网用户可直接覆盖升级。

## 文件说明

- `build_apk.sh`：F-Droid / 可复现构建入口。设置 `LATCH_FDROID_BUILD=true`，从 `pubspec.yaml` 读取 `versionName+versionCode`，使用锁定的 Rust/Flutter 工具链构建未签名的 arm64 release APK，并运行原生库校验。不要在正式发布中用它替代 CI 生产签名流程。
- `com.latch.latch.yml`：fdroiddata 配方草案。`Binaries` 指向 GitHub Release 资产，`AllowedAPKSigningKeys` 固定生产证书，声明 `ndk: 28.2.13676358`，安装并使用 JDK 17，构建路径 `/home/runner/work/latch/latch` 与 GitHub Actions 工作区一致，预构建阶段固定 Flutter 3.50.3 与 Rust 1.100.0。
- `../../fastlane/metadata/android/`：F-Droid 商店标题、简述、完整说明、图标、截图与按 versionCode 命名的更新日志。
- `../../rust-toolchain.toml`：Rust 1.100.0 工具链固定；Cargokit 通过 `LATCH_RUST_TOOLCHAIN` 使用同一版本。
- `.github/workflows/build_android.yml`：`versionName` 与 `versionCode` 均取自 `pubspec.yaml`，构建时固定 `SOURCE_DATE_EPOCH` 为提交时间，继续使用生产签名 Secrets。

## 本地检查（不执行 Gradle 的轻量检查）

```bash
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
cargo test --manifest-path rust/Cargo.toml --locked
cargo check --manifest-path rust/Cargo.toml --locked
```

`test/core/fdroid_metadata_test.dart` 会检查 Fastlane 元数据、配方版本号/签名指纹与 CI 工具链固定是否一致。

## 在 fdroiddata fork 中测试配方

1. Fork `https://gitlab.com/fdroid/fdroiddata`，创建分支 `com.latch.latch`。
2. 将 `tool/fdroid/com.latch.latch.yml` 复制为 `metadata/com.latch.latch.yml`。
3. 推送分支并确认 GitLab CI 的 `fdroid lint`、构建与可复现校验通过；如果 CI 失败，按日志修正配方。
4. 创建 Merge Request，标题使用 `New app: Latch`，说明应用功能、独特价值、现有用户情况、隐私说明和构建测试结果。

当前配方已对齐包含 F-Droid 支持的 `1.2.6` 版本（versionCode `1037`，完整 commit `62ba174c414c5bd35ff9800ff48f1357faeb2eb657670fcb6e9278f43b9aee1a`，tag `v1.2.6`）。 已提交 MR：`https://gitlab.com/fdroid/fdroiddata/-/merge_requests/62769`（fork `lincux0/fdroiddata` 分支 `com.latch.latch`），但于 2026-12-17 被维护者 `Licaon_Kter` 以 Inclusion Policy Quality point 6（公开活跃开发至少 6 个月）关闭，现有用户证据例外未获接受。本仓库 2026-12-15 公开，最早应于 **2027-06-15** 后用最新版本配方重新提交 MR。GitLab 还要求 fork 账号完成身份验证才能运行 CI；届时按 MR 模板留言请维护者触发 CI。`Builds.commit` 必须使用完整 commit hash，不能写 tag 或分支名；本仓库使用 SHA-256 Git 对象格式，所以是 64 位十六进制。正式提交 MR 前确认该 tag 与 GitHub Release 的签名 `app-release.apk` 已发布；后续版本按下方同步清单更新 `versionName`、`versionCode`、`commit`、`CurrentVersion`、`CurrentVersionCode` 与对应 changelog。

## 每次发布新版本时的同步清单

1. 更新 `pubspec.yaml` 的 `version: X.Y.Z+<新 versionCode>` 与 `lib/core/app_info.dart` 默认版本。
2. 在 `fastlane/metadata/android/en-US/changelogs/<新 versionCode>.txt` 和 `zh-CN/changelogs/<新 versionCode>.txt` 添加更新日志（各不超过 500 字符；旧文件不必删除）。
3. 推送版本提交到 `master`，等待 Android ARM64 CI 使用生产签名构建并发布 GitHub Release `vX.Y.Z`。
4. 用发布 tag 对应的完整 commit hash 更新 `tool/fdroid/com.latch.latch.yml` 的版本字段、`commit` 与 `CurrentVersion*`；不要使用 tag 或分支名。`Binaries` 中的 `%v` 会自动匹配 tag。
5. 在 fdroiddata fork 的 CI 中确认可复现校验通过后，再提交或更新 Merge Request。
6. 将新 APK 与 `.sha256` 同步上传到 Cloudflare R2 Bucket `latch-downloads` 的 `downloads/` 路径（自定义域名 `https://dl.latchapp.top/downloads/`；APK 使用 `application/vnd.android.package-archive` + `Content-Disposition: attachment`，`.sha256` 使用 `text/plain`），保留 `/var/www/latchapp.top/downloads/` 本机备份。
7. 更新 `website/version.json`（`version`、`versionCode`、`apkUrl`、`sha256`、`notes`）、官网下载链接的 `?v=X.Y.Z` 版本参数并部署到 `/var/www/latchapp.top/`，验证 `https://latchapp.top/version.json` 可供应用内“检查更新”读取。
8. 同步 AtomGit 国内镜像仓库 `https://atomgit.com/qq_47968354/latch` 与 Release `vX.Y.Z`（`app-release.apk`、`app-release.apk.sha256`；单附件 <50MB、单仓库附件总量 <1GB，只保留最新版本）；官网中文页“国内镜像下载（AtomGit）”与英文页“China mirror (AtomGit)”直链需同步版本号，`website/version.json` 的 `apkUrl` 继续指向 Cloudflare R2 官方主源。

## 签名与升级注意事项

- F-Droid 构建的未签名 APK 只供 F-Droid 服务端验证和签名使用，不要分发给用户。
- 生产签名证书 SHA-256（小写无冒号）：`3471c226841e610c986d2d7d1c6df82c0cf7c4249aab7ce0b649fcbd605e001c`。
- 如果可复现校验失败，F-Droid 会跳过该版本发布，因此每次新版本都需要确认 fdroiddata CI 的可复现结果。
- F-Droid 官方 Inclusion Policy 当前要求应用在公开仓库中活跃开发至少 6 个月（已证实有用户、作者已在 F-Droid 维护其他应用、仅用于活动等例外）；本仓库 2026-12-15 才公开，正常最早约 2027-06-15 满足期限，提前提交需在 MR 中说明例外依据。
- 应用内自更新会下载并安装 APK；F-Droid Inclusion Policy 要求此类行为必须由用户显式选择，并清楚说明会绕过 F-Droid 的更新检查。若审核要求，需为 F-Droid 提供不含自更新与 `REQUEST_INSTALL_PACKAGES` 的构建变体与对应参考 APK。
