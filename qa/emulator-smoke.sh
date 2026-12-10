#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
sdk="${ANDROID_HOME:?Android SDK missing}"
bt="$sdk/build-tools/35.0.0"
jar="$sdk/platforms/android-35/android.jar"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/classes" "$work/dex" evidence
pkg=com.lusan.labprobe
adb wait-for-device
test "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1
test "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" = 35
adb shell getprop ro.build.version.release | tee evidence/android-version.txt
adb shell wm size 720x1600
adb shell wm density 320
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
cat > "$work/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.lusan.labprobe">
<uses-sdk android:minSdkVersion="26" android:targetSdkVersion="35"/>
<application android:label="LUSAN Lab Probe" android:theme="@android:style/Theme.Material.Light.NoActionBar">
<activity android:name=".MainActivity" android:exported="true">
<intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
</activity></application></manifest>
XML
cat > "$work/MainActivity.java" <<'JAVA'
package com.lusan.labprobe;
import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.*;
public class MainActivity extends Activity {
  @Override public void onCreate(Bundle state) {
    super.onCreate(state);
    LinearLayout root = new LinearLayout(this);
    root.setOrientation(LinearLayout.VERTICAL);
    root.setGravity(Gravity.CENTER);
    root.setPadding(24,24,24,24);
    TextView title = new TextView(this);
    title.setText("LUSAN ANDROID LAB");
    title.setTextSize(24);
    TextView status = new TextView(this);
    status.setText("ESPERANDO PULSACION");
    Button button = new Button(this);
    button.setText("PROBAR PULSACION");
    button.setOnClickListener(v -> status.setText("PULSACION VERIFICADA"));
    root.addView(title);
    root.addView(status);
    root.addView(button);
    setContentView(root);
  }
}
JAVA
javac -source 8 -target 8 -classpath "$jar" -d "$work/classes" "$work/MainActivity.java"
"$bt/d8" --min-api 26 --lib "$jar" --output "$work/dex" "$work/classes/com/lusan/labprobe/MainActivity.class"
"$bt/aapt2" link -I "$jar" --manifest "$work/AndroidManifest.xml" -o "$work/unsigned.apk"
(cd "$work/dex" && zip -q "$work/unsigned.apk" classes.dex)
"$bt/zipalign" -f 4 "$work/unsigned.apk" "$work/aligned.apk"
keytool -genkeypair -keystore "$work/probe.jks" -storepass android -keypass android -alias probe -keyalg RSA -keysize 2048 -validity 365 -dname "CN=Disposable Public Test" >/dev/null 2>&1
"$bt/apksigner" sign --ks "$work/probe.jks" --ks-pass pass:android --key-pass pass:android --out "$work/probe.apk" "$work/aligned.apk"
"$bt/apksigner" verify "$work/probe.apk"
adb install -r "$work/probe.apk" | tee evidence/install.txt
adb shell am start -W -n "$pkg/.MainActivity" | tee evidence/launch.txt
sleep 2
adb shell uiautomator dump /sdcard/lusan-before.xml >/dev/null
adb pull /sdcard/lusan-before.xml evidence/before.xml
adb exec-out screencap -p > evidence/before.png
read -r x y < <(python3 - <<'PY'
import re, xml.etree.ElementTree as ET
root=ET.parse("evidence/before.xml")
node=next(n for n in root.iter("node") if n.get("text")=="PROBAR PULSACION")
a,b,c,d=map(int,re.findall(r"\d+",node.get("bounds")))
print((a+c)//2,(b+d)//2)
PY
)
adb shell input tap "$x" "$y"
sleep 1
adb shell uiautomator dump /sdcard/lusan-after.xml >/dev/null
adb pull /sdcard/lusan-after.xml evidence/after.xml
python3 - <<'PY'
import xml.etree.ElementTree as ET
assert any(n.get("text")=="PULSACION VERIFICADA" for n in ET.parse("evidence/after.xml").iter("node"))
print("LUSAN_ANDROID_INPUT_OK")
PY
adb exec-out screencap -p > evidence/after.png
python3 - <<'PY'
from pathlib import Path
assert Path("evidence/after.png").read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
print("LUSAN_ANDROID_SCREENSHOT_OK")
PY
echo "LUSAN_ANDROID_LAB_OK"
