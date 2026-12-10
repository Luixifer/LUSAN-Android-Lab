#!/usr/bin/env bash
set -euo pipefail
umask 077
root="$RUNNER_TEMP/private-build"
output="$RUNNER_TEMP/private-build-evidence"
mkdir -p "$output"
export GRADLE_USER_HOME="$RUNNER_TEMP/private-gradle"
cd "$root"
# Keep the private source, paths, compiler diagnostics and test reports out of public logs.
if bash ./gradlew --no-daemon --console=plain :app:assembleDebug :app:assembleDebugAndroidTest :app:testDebugUnitTest :app:lintDebug >"$output/gradle.log" 2>&1; then
  echo "PRIVATE_GRADLE_OK"
else
  echo "PRIVATE_GRADLE_NEEDS_REVIEW"
  exit 1
fi
apk="$root/app/build/outputs/apk/debug/app-debug.apk"
testapk="$root/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
test -s "$apk"
test -s "$testapk"
cp "$apk" "$output/next-debug.apk"
sha256sum "$output/next-debug.apk" >"$output/apk.sha256"
cp -r "$root/app/build/test-results" "$output/test-results" 2>/dev/null || true
cp "$root/app/build/reports/lint-results-debug.xml" "$output/lint-results.xml" 2>/dev/null || true
echo "PRIVATE_APK_BUILD_OK"
