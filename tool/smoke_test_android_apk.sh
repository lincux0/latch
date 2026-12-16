#!/usr/bin/env bash
# Installs an APK with the emulator's default ABI selection and verifies a
# cold start on an Android 16 API 36 x86_64 emulator.
set -euo pipefail

APK="${1:?usage: smoke_test_android_apk.sh <apk> [output-dir]}"
OUT_DIR="${2:-build/smoke}"
mkdir -p "$OUT_DIR"

SDK_ROOT="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
AAPT="${AAPT:-$(find "$SDK_ROOT/build-tools" -type f -name aapt 2>/dev/null | sort -V | tail -n 1)}"
if [[ -z "$AAPT" ]]; then
  echo "aapt not found under $SDK_ROOT/build-tools" >&2
  exit 1
fi
if [[ ! -s "$APK" ]]; then
  echo "APK is missing or empty: $APK" >&2
  exit 1
fi

BADGING=$("$AAPT" dump badging "$APK")
PACKAGE=$(printf '%s\n' "$BADGING" | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -n 1)
ACTIVITY=$(printf '%s\n' "$BADGING" | sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p" | head -n 1)
if [[ -z "$PACKAGE" || -z "$ACTIVITY" ]]; then
  echo "Unable to resolve package or launchable activity from APK badging" >&2
  exit 1
fi
echo "Smoke testing $PACKAGE/$ACTIVITY on $(adb shell getprop ro.build.version.release | tr -d '\r') (API $(adb shell getprop ro.build.version.sdk | tr -d '\r'))"

adb wait-for-device
for _ in $(seq 1 60); do
  if [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; then
    break
  fi
  sleep 2
done
if [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != "1" ]]; then
  echo "Emulator did not finish booting" >&2
  exit 1
fi
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
adb shell input keyevent 82 >/dev/null 2>&1 || true

# Install without --abi so the system's default ABI selection is exercised.
INSTALL_OUTPUT=$(adb install -r "$APK")
echo "$INSTALL_OUTPUT"
if [[ "$INSTALL_OUTPUT" != *"Success"* ]]; then
  echo "APK install failed" >&2
  exit 1
fi

adb logcat -c
adb shell am force-stop "$PACKAGE" || true
LAUNCH_OUTPUT=$(timeout 120 adb shell am start -W -S -n "$PACKAGE/$ACTIVITY")
echo "$LAUNCH_OUTPUT" | tee "$OUT_DIR/launch.txt"
if ! printf '%s\n' "$LAUNCH_OUTPUT" | grep -q 'Status: ok'; then
  echo "Cold start did not report Status: ok" >&2
  exit 1
fi

PID=$(adb shell pidof "$PACKAGE" 2>/dev/null | tr -d '\r' | head -n 1 || true)
if [[ -z "$PID" ]]; then
  echo "Application process is not running after launch" >&2
  exit 1
fi

HOME_OK=0
for _ in $(seq 1 20); do
  if adb shell uiautomator dump /sdcard/latch-smoke-ui.xml >/dev/null 2>&1; then
    adb exec-out cat /sdcard/latch-smoke-ui.xml > "$OUT_DIR/ui.xml" || true
    if grep -qE '还没有主机|添加第一台主机' "$OUT_DIR/ui.xml"; then
      HOME_OK=1
      break
    fi
  fi
  sleep 1
done
if [[ "$HOME_OK" -ne 1 ]]; then
  echo "Home screen text was not found in the UI hierarchy" >&2
  exit 1
fi

sleep 20
PID_AFTER=$(adb shell pidof "$PACKAGE" 2>/dev/null | tr -d '\r' | head -n 1 || true)
if [[ "$PID_AFTER" != "$PID" ]]; then
  echo "Application process did not survive 20 seconds (before=$PID after=${PID_AFTER:-<none>})" >&2
  exit 1
fi
TOP_ACTIVITY=$(adb shell dumpsys activity activities 2>/dev/null | grep -m 1 -E 'mResumedActivity|topResumedActivity' || true)
printf '%s\n' "$TOP_ACTIVITY" > "$OUT_DIR/top-activity.txt"
if ! printf '%s\n' "$TOP_ACTIVITY" | grep -q "$PACKAGE"; then
  echo "Application activity is not resumed after 20 seconds: ${TOP_ACTIVITY:-<none>}" >&2
  exit 1
fi

adb exec-out screencap -p > "$OUT_DIR/home.png"
if [[ ! -s "$OUT_DIR/home.png" ]]; then
  echo "Failed to capture emulator screenshot" >&2
  exit 1
fi
adb logcat -d -v threadtime > "$OUT_DIR/logcat.txt"
adb logcat -d -b crash -v threadtime > "$OUT_DIR/crash.txt" 2>/dev/null || true

APP_LOGS=$(grep -E "(\b${PID}\b|${PACKAGE})" "$OUT_DIR/logcat.txt" || true)
CRASH_LOGS=$(grep -E "(${PACKAGE}|FATAL EXCEPTION|Fatal signal|UnsatisfiedLinkError|Failed to load dynamic library|RenderFlex overflowed|panicked at)" "$OUT_DIR/crash.txt" || true)
FATAL_PATTERNS='FATAL EXCEPTION|UnsatisfiedLinkError|Failed to load dynamic library|RenderFlex overflowed|Unhandled Exception|Fatal signal|panicked at'
if printf '%s\n' "$APP_LOGS" | grep -E "$FATAL_PATTERNS" > "$OUT_DIR/fatal.txt"; then
  echo "Fatal application logs detected:" >&2
  cat "$OUT_DIR/fatal.txt" >&2
  exit 1
fi
if printf '%s\n' "$CRASH_LOGS" | grep -qE "$FATAL_PATTERNS"; then
  echo "Crash buffer contains fatal entries:" >&2
  printf '%s\n' "$CRASH_LOGS" >&2
  exit 1
fi
: > "$OUT_DIR/fatal.txt"

echo "Smoke test passed: $PACKAGE pid=$PID stayed alive for 20s with a visible home screen and clean logs"
