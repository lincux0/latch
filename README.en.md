<p align="center">
  <img src="assets/branding/app_icon.png" alt="Latch app icon" width="120" height="120" />
</p>

<h1 align="center">Latch</h1>

<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

<p align="center">
  <a href="https://github.com/lincux0/latch/actions/workflows/build_android.yml"><img src="https://github.com/lincux0/latch/actions/workflows/build_android.yml/badge.svg?branch=master" alt="CI" /></a>
  <a href="https://github.com/lincux0/latch/releases/latest"><img src="https://img.shields.io/github/v/release/lincux0/latch?style=flat-square&amp;label=release" alt="Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/lincux0/latch?style=flat-square" alt="License" /></a>
  <a href="#download--verification"><img src="https://img.shields.io/badge/Android-7.0%2B%20%C2%B7%20arm64--v8a-3DDC84?style=flat-square&amp;logo=android&amp;logoColor=white" alt="Platform" /></a>
  <a href="https://latchapp.top"><img src="https://img.shields.io/badge/website-latchapp.top-0F766E?style=flat-square" alt="Website" /></a>
</p>

<p align="center"><strong>Your servers, in your pocket.</strong> Latch is a VPS operations and CLI Agent console built with Flutter and Rust (<code>flutter_rust_bridge</code> v2), available as a native Android app and a <a href="https://apps.microsoft.com/detail/9N8H6G669D70">Windows desktop app (Microsoft Store)</a>. It brings live monitoring, a safer command deck, and remote AI coding sessions into one workspace.</p>

<p align="center"><strong>Website</strong>: <a href="https://latchapp.top">latchapp.top</a> (<a href="https://latchapp.top/en/">English</a>) · <strong>Download</strong>: <a href="https://github.com/lincux0/latch/releases/latest">Latest release</a> · <strong>Docs</strong>: <a href="docs/">docs/</a></p>

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/hosts.jpg" alt="Host list with online VPS instances and latency" width="100%"></td>
    <td width="50%"><img src="docs/screenshots/monitor.jpg" alt="Monitoring dashboard with CPU, memory, disk, network and key services" width="100%"></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/command-deck.jpg" alt="Command deck with quick actions and command output" width="100%"></td>
    <td width="50%"><img src="docs/screenshots/agent-console.jpg" alt="Agent console with multi-agent conversation and work process" width="100%"></td>
  </tr>
</table>

<sub>Actual app screenshots. Public host addresses have been replaced with the documentation example `203.0.113.10:30120`; more screenshots in [`docs/screenshots/`](docs/screenshots/).</sub>

## Features

- **All-in-one VPS workspace**: one SSH connection multiplexes monitoring, command execution, and tmux PTY sessions. Switch between **Monitor / Command Deck / Agent** inside the same host workspace.
- **Live monitoring**: 2×2 metric cards for CPU/load, memory/swap, disk, and network throughput, charted against real sample timestamps with gap handling; automatic detection of common VPS services with drill-down into processes and listening ports.
- **Safer command deck**: Rust lexical risk analysis distinguishes read-only, mutating, and high-risk commands. Read-only commands run directly, mutations require light confirmation, and high-risk operations require slide-to-confirm or biometric approval; commands stream output live with ANSI and progress-bar control sequences cleaned for readability, and failed commands can be handed off to an Agent for analysis.
- **Multi-Agent mobile console**: supports **OpenCode, Claude Code, Codex, and Antigravity** with conversation bubbles and a chronological work-process timeline, session resume/attach, approvals, and a retry-attach action.
- **Security by design**: credentials stay in system secure storage and are only read after biometric or device-lock authentication; first-time connections verify the SHA-256 host fingerprint via TOFU and block known-key changes; Rust `SecretAuth` uses `zeroize` on disconnect/replacement.
- **Reliable and polished mobile experience**: pure-Rust SSH core (`russh` + `ring`) with per-host async actors, bounded command queues, and timeouts; system/light/dark themes, five palettes with WCAG AA contrast guarantees, liquid glass effects, an optional public-IP country flag on host cards (off by default), update checks in the About page, and Android background connection keep-alive.

## Download & Verification

**Windows desktop**: Get [Latch VPS](https://apps.microsoft.com/detail/9N8H6G669D70) from the Microsoft Store (free, Windows 10 version 1809+ / Windows 11 x64, updated automatically by the Microsoft Store; no standalone exe download is offered).

The latest official Android release is **[v1.2.9](https://github.com/lincux0/latch/releases/tag/v1.2.9)**:

| Item | Details |
|---|---|
| APK | [`app-release.apk`](https://github.com/lincux0/latch/releases/latest/download/app-release.apk) / [`app-release.apk.sha256`](https://github.com/lincux0/latch/releases/latest/download/app-release.apk.sha256) |
| China mirror | [AtomGit Releases](https://atomgit.com/qq_47968354/latch/releases/tag/v1.2.9) (same file as the official source; verify SHA-256) |
| Version / Build | `1.2.9` / `1040` |
| Package / ABI | `com.latch.latch` / `arm64-v8a` only (Android 7.0+) |
| APK SHA-256 | `a8cdceb7fee3e91afb96f1609eb71b04b076a67095735001e7bf9aaad59c1fee` |

> **64-bit ARM (`arm64-v8a`) only.** Other architectures cannot install the APK. No iOS build is available yet.

```bash
sha256sum -c app-release.apk.sha256
apksigner verify --print-certs app-release.apk   # requires Android SDK build-tools
```

- **Production signing certificate SHA-256** (`com.latch.latch`): `34:71:C2:26:84:1E:61:0C:98:6D:2D:7D:1C:6D:F8:2C:0C:F7:C4:24:9A:AB:7C:E0:B6:49:FC:BD:60:5E:00:1C`
- **Retired shared signing key**: versions `v1.1.5` and earlier cannot upgrade in place. Back up any host details you need, uninstall the old app, then install the new version; see [`docs/SIGNING_MIGRATION.md`](docs/SIGNING_MIGRATION.md).
- **Verification builds**: run `workflow_dispatch` manually in [Android ARM64 CI](https://github.com/lincux0/latch/actions/workflows/build_android.yml) to download `latch-android-arm64-release` and `android-smoke-evidence` artifacts.

## Quick Start

1. Prepare a Linux VPS reachable via SSH with a password or private key; a dedicated low-privilege account is recommended. Agent sessions require `tmux` and the corresponding CLI (see the [Agent support matrix](docs/ARCHITECTURE.md#cli-agent-支持)).
2. Install the APK and open the home screen. Tap “Add your first host”, or open “Settings” from the top-right gear icon and tap “Add host” when hosts already exist, then enter the name, address, port, username, and credentials.
3. Tap connect or “Connect all VPS” and complete the system biometric check (falls back to the device lock screen PIN/password when biometrics are unavailable).
4. Verify and trust the host's SHA-256 fingerprint on first connection, then use the bottom navigation to switch between **Monitor / Command Deck / Agent**.

## Documentation

| Document | Contents |
|---|---|
| [latchapp.top](https://latchapp.top) | Product website and interactive demo ([English](https://latchapp.top/en/)) |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Architecture, module responsibilities, tech stack, and CLI Agent support |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Development setup, local commands, tests, CI builds, and release process |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | Release history and build records |
| [docs/SIGNING_MIGRATION.md](docs/SIGNING_MIGRATION.md) | Legacy signing migration, reinstall steps, and certificate verification |
| [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) | Contribution workflow, PR guidelines, and security red lines |
| [docs/SECURITY.md](docs/SECURITY.md) | Vulnerability reporting, security model, and known limitations |
| [PRIVACY.md](PRIVACY.md) | Privacy statement: credential storage, direct connections, data collection, AI conversations, and uninstall behavior (currently written in Chinese) |
| [docs/UI_SPEC.md](docs/UI_SPEC.md) | Visual design specification and theme tokens |
| [docs/PROGRESS.md](docs/PROGRESS.md) / [docs/reviews/](docs/reviews/) | Development progress and historical code review snapshots |

<sub>Additional documentation is currently written in Chinese.</sub>

## License & Copyright

Project code, documentation, and original assets under `assets/branding` (icons/SVGs) are licensed under the **Apache License 2.0**, Copyright **赵泽玮 (2026)**; see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE). Third-party components such as `rust_builder/cargokit` remain under their own licenses (MIT/Apache-2.0).
