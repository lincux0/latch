# Latch Windows App

独立 Windows Flutter 应用目录。通过 path 依赖复用根工程 `../lib`（`package:latch`）与 `../rust_builder` / `../rust`。

方案与阶段门禁见 [`../docs/WINDOWS_PLAN.md`](../docs/WINDOWS_PLAN.md)。当前已完成 **W0 预研**（CI Run `50284173423`）：包含最小运行壳、W0 自检与独立 Windows CI。详细实测记录见 `../docs/WINDOWS_PLAN.md` 的 W0 阶段。

## W0 验证内容

- `windows_app` 通过 path 依赖编译共享 `LatchApp`、Rust FFI 与平台插件。
- Windows release 包包含 `latch.exe`、`latch_core.dll`、`flutter_secure_storage_windows_plugin.dll`、`local_auth_windows_plugin.dll`。
- W0 smoke 模式（`LATCH_W0_SMOKE=1`）调用 Rust `evaluateCommandRisk` FFI，验证 4KB/16KB 私钥样式负载的 Windows 安全存储往返，检测 Windows Hello 插件可调用性，并渲染共享 `LatchApp` 首帧后写入 JSON 报告。

```powershell
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build windows --release --dart-define=APP_VERSION=1.2.9.1
```

CI：`.github/workflows/build_windows.yml`（手动触发或 `windows_app/**` 变更触发）。
