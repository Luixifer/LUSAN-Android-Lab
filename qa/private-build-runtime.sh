#!/usr/bin/env bash
set -euo pipefail
umask 077
root="$RUNNER_TEMP/private-build"
output="$RUNNER_TEMP/private-build-evidence"
mkdir -p "$output"
(
  adb wait-for-device
  test "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1
  adb shell wm size 1080x2400
  adb shell wm density 440
  adb shell input keyevent KEYCODE_WAKEUP
  adb shell wm dismiss-keyguard
  adb install -r "$root/app/build/outputs/apk/debug/app-debug.apk"
  adb install -r "$root/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
  adb shell cmd connectivity airplane-mode enable
  adb shell svc wifi disable
  adb shell svc data disable
  adb logcat -c
  adb shell am instrument -w -r -e class 'com.lusanstudios.survivalatlas.EditorialDeliveryTest#photographGuides' -e editorialCapture true com.lusanstudios.survivalatlas.test/androidx.test.runner.AndroidJUnitRunner >"$output/instrumentation.txt" 2>&1
  adb exec-out screencap -p >"$output/final-screen.png" || true
  adb shell am force-stop com.lusanstudios.survivalatlas.test || true
  adb pull /sdcard/Android/data/com.lusanstudios.survivalatlas/files/editorial "$output/editorial" || true
  adb logcat -b crash -t 200 >"$output/crash.txt" 2>&1 || true
  grep -Eq '^OK \(1 test\)' "$output/instrumentation.txt"
  ! grep -Eq 'FAILURES!!!|INSTRUMENTATION_FAILED|Process crashed' "$output/instrumentation.txt"
) >"$output/runtime.log" 2>&1 && { echo "PRIVATE_GUIDED_INSTRUMENTATION_OK"; exit 0; }
echo "PRIVATE_GUIDED_INSTRUMENTATION_NEEDS_REVIEW"
exit 1
