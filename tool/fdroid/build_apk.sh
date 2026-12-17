#!/usr/bin/env bash
# Builds the unsigned arm64 release APK for F-Droid or reproducible-build checks.
# Production releases must continue to use .github/workflows/build_android.yml
# with protected signing secrets.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

VERSION_SPEC=$(awk '/^version:/ {print $2}' pubspec.yaml)
if [[ ! "$VERSION_SPEC" =~ ^([^+]+)\+([0-9]+)$ ]]; then
  echo "pubspec.yaml version must use <versionName>+<numeric versionCode>, got: ${VERSION_SPEC:-<missing>}" >&2
  exit 1
fi
VERSION_NAME="${BASH_REMATCH[1]}"
VERSION_CODE="${BASH_REMATCH[2]}"

RUST_TOOLCHAIN=$(sed -n -E 's/^channel[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' rust-toolchain.toml | head -n 1)
if [[ -z "$RUST_TOOLCHAIN" ]]; then
  echo "rust-toolchain.toml is missing a pinned channel" >&2
  exit 1
fi

export LATCH_FDROID_BUILD=true
export LATCH_RUST_TOOLCHAIN="${LATCH_RUST_TOOLCHAIN:-$RUST_TOOLCHAIN}"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}"

echo "Building unsigned F-Droid Latch ${VERSION_NAME} (versionCode ${VERSION_CODE}) with Rust ${LATCH_RUST_TOOLCHAIN}"
flutter build apk --release --target-platform android-arm64 \
  --build-number "$VERSION_CODE" \
  --dart-define=APP_VERSION="$VERSION_NAME"

APK="build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -s "$APK" ]]; then
  echo "Expected APK was not produced: $APK" >&2
  exit 1
fi
./tool/verify_apk_native_libs.sh "$APK" arm64-v8a
echo "F-Droid unsigned APK ready: $APK"
