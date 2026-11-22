#!/bin/bash
set -euo pipefail
TASK=/home/ubuntu/.cache/lakeport/tasks/package-foundations-20261115/android-native
SDK=/home/ubuntu/Android/Sdk
BT="$SDK/build-tools/35.0.0"
export TMPDIR=/home/ubuntu/.cache/lakeport/tasks/package-foundations-20261115/tmp
mkdir -p "$TASK/classes" "$TASK/dex"
javac -Xlint:all,-serial,-options -Werror --release 11 -cp "$SDK/platforms/android-35/android.jar" -d "$TASK/classes" examples/lakeport-chat/native/android/HarborSecureStore.java examples/lakeport-chat/native/tests/HarborSecureInstrumentation.java
jar cf "$TASK/tests.jar" -C "$TASK/classes" .
"$BT/d8" --min-api 24 --lib "$SDK/platforms/android-35/android.jar" --output "$TASK/dex" "$TASK/tests.jar"
cat > "$TASK/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="dev.lakeport.harbor.securetest"><uses-sdk android:minSdkVersion="24" android:targetSdkVersion="35"/><application android:label="Harbor secure store acceptance" android:allowBackup="false"/><instrumentation android:name="dev.lakeport.harbor.account.HarborSecureInstrumentation" android:targetPackage="dev.lakeport.harborchat"/></manifest>
XML
"$BT/aapt2" link -I "$SDK/platforms/android-35/android.jar" --manifest "$TASK/AndroidManifest.xml" -o "$TASK/base.apk"
cp "$TASK/base.apk" "$TASK/unsigned.apk"
(cd "$TASK/dex" && zip -q "$TASK/unsigned.apk" classes.dex)
"$BT/zipalign" -f 4 "$TASK/unsigned.apk" "$TASK/aligned.apk"
"$BT/apksigner" sign --ks /home/ubuntu/.cache/lakeport/tasks/lean-cli-v1/keystore/debug.keystore --ks-pass pass:android --key-pass pass:android --ks-key-alias lakeport --out "$TASK/securetest.apk" "$TASK/aligned.apk"
TARGET_APK="${HARBOR_TEST_APK:-examples/lakeport-chat/dist/android/lakeport-chat.apk}"
"$BT/apksigner" sign --ks /home/ubuntu/.cache/lakeport/tasks/lean-cli-v1/keystore/debug.keystore --ks-pass pass:android --key-pass pass:android --ks-key-alias lakeport --out "$TASK/harbor-target.apk" "$TARGET_APK"
adb -s emulator-5554 install -r "$TASK/harbor-target.apk"
adb -s emulator-5554 install -r "$TASK/securetest.apk"
adb -s emulator-5554 shell am instrument -w -e phase write dev.lakeport.harbor.securetest/dev.lakeport.harbor.account.HarborSecureInstrumentation | tee "$TASK/write.log"
rg -q "result=PASS write" "$TASK/write.log"
adb -s emulator-5554 shell am instrument -w -e phase restart dev.lakeport.harbor.securetest/dev.lakeport.harbor.account.HarborSecureInstrumentation | tee "$TASK/restart.log"
rg -q "result=PASS restart" "$TASK/restart.log"
