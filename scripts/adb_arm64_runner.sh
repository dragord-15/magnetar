#!/usr/bin/env bash
# ARM_RUNNER wrapper for tests/parity.sh on an Android aarch64 device via adb.
set -uo pipefail

bin="${1:?usage: adb_arm64_runner.sh <arm64-elf>}"
name="$(basename "$bin")"
remote="/data/local/tmp/magnetar-arm64-${name}-$$"

adb push "$bin" "$remote" >/dev/null || exit 125
adb shell chmod 755 "$remote" >/dev/null 2>&1 || { adb shell rm -f "$remote" >/dev/null 2>&1; exit 125; }

set +e
adb shell "$remote" 2>&1 | tr -d '\r'
rc=${PIPESTATUS[0]}
set -e
adb shell rm -f "$remote" >/dev/null 2>&1 || true
exit "$rc"
