#!/usr/bin/env bash
# Verifies that an APK contains only the declared ABI and that every required
# native library for that ABI is present and non-empty.
set -euo pipefail

APK="${1:?usage: verify_apk_native_libs.sh <apk> [expected-abi]}"
EXPECTED_ABI="${2:-arm64-v8a}"
REQUIRED_LIBS=(
  "libflutter.so"
  "libapp.so"
  "liblatch_core.so"
  "libdartjni.so"
)

if [[ ! -s "$APK" ]]; then
  echo "APK is missing or empty: $APK" >&2
  exit 1
fi

mapfile -t ABI_DIRS < <(
  unzip -Z1 "$APK" 'lib/*' 2>/dev/null |
    awk -F/ '$1 == "lib" && $2 != "" { print $2 }' |
    sort -u
)

if [[ ${#ABI_DIRS[@]} -ne 1 || "${ABI_DIRS[0]}" != "$EXPECTED_ABI" ]]; then
  echo "Unexpected native ABI directories in APK: ${ABI_DIRS[*]:-<none>}" >&2
  echo "Expected only: $EXPECTED_ABI" >&2
  exit 1
fi

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT
for LIB in "${REQUIRED_LIBS[@]}"; do
  ENTRY="lib/$EXPECTED_ABI/$LIB"
  if ! unzip -Z1 "$APK" "$ENTRY" 2>/dev/null | grep -Fxq "$ENTRY"; then
    echo "Missing required native library: $ENTRY" >&2
    exit 1
  fi
  unzip -p "$APK" "$ENTRY" > "$TMP_DIR/$LIB"
  if [[ ! -s "$TMP_DIR/$LIB" ]]; then
    echo "Required native library is empty: $ENTRY" >&2
    exit 1
  fi
done

echo "Verified native libraries for $EXPECTED_ABI: ${REQUIRED_LIBS[*]}"
