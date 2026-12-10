#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C
apk="$RUNNER_TEMP/qa-input.apk"
evidence="$RUNNER_TEMP/qa-evidence"
mkdir -p "$evidence"
adb wait-for-device
test "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1
test "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" = 35
adb shell wm size 1080x2400 >/dev/null
adb shell wm density 440 >/dev/null
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
badging="$("$ANDROID_HOME/build-tools/35.0.0/aapt" dump badging "$apk" 2>"$evidence/aapt-errors.txt")"
pkg="$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<< "$badging" | head -n1)"
activity="$(sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p" <<< "$badging" | head -n1)"
if [[ -z "$pkg" || -z "$activity" ]]; then echo "Launcher metadata unavailable"; exit 1; fi
adb install -r "$apk" >"$evidence/install.txt" 2>&1 || { echo "APK installation failed"; exit 1; }
grep -q Success "$evidence/install.txt"
echo "QA_INSTALL_OK"
adb logcat -c
adb shell am start -W -n "$pkg/$activity" >"$evidence/launch.txt" 2>&1 || { echo "Application launch failed"; exit 1; }
grep -q 'Status: ok' "$evidence/launch.txt"
sleep 5
adb shell pidof "$pkg" >"$evidence/pid.txt" || { echo "Application process stopped"; exit 1; }
adb shell uiautomator dump /sdcard/qa.xml >"$evidence/ui-command.txt" 2>&1
adb pull /sdcard/qa.xml "$evidence/ui.xml" >"$evidence/ui-pull.txt" 2>&1
adb exec-out screencap -p >"$evidence/screen.png"
adb logcat -d -b crash >"$evidence/crash.txt"
adb shell dumpsys activity activities >"$evidence/activities.txt"
python3 - "$evidence" "$pkg" <<'PY'
import sys, pathlib, xml.etree.ElementTree as ET
p=pathlib.Path(sys.argv[1]); pkg=sys.argv[2]
assert (p/"screen.png").read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
assert any(n.get("package")==pkg for n in ET.parse(p/"ui.xml").iter("node")), "App not visible in UI hierarchy"
print("QA_APP_VISIBLE_OK")
print("QA_SCREENSHOT_OK")
PY
if grep -q 'FATAL EXCEPTION' "$evidence/crash.txt"; then echo "Fatal exception detected; see encrypted evidence"; exit 1; fi
echo "QA_INITIAL_SMOKE_OK"
