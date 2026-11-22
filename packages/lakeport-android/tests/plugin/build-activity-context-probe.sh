#!/bin/bash
set -euo pipefail
CONTEXT_TASK=/home/ubuntu/.cache/lakeport/tasks/package-foundations-20261115/activity-probe
CONTEXT_SDK=/home/ubuntu/Android/Sdk
CONTEXT_BT="$CONTEXT_SDK/build-tools/35.0.0"
export TMPDIR="$CONTEXT_TASK/tmp"
mkdir -p "$TMPDIR" "$CONTEXT_TASK/classes" "$CONTEXT_TASK/dex"
javac -Xlint:all,-serial,-options -Werror --release 11 -cp "$CONTEXT_SDK/platforms/android-35/android.jar" -d "$CONTEXT_TASK/classes" \
  packages/lakeport-android/java/dev/lakeport/runtime/plugin/LakeportOwnerScope.java \
  packages/lakeport-android/java/dev/lakeport/runtime/plugin/LakeportPluginErrorCode.java \
  packages/lakeport-android/java/dev/lakeport/runtime/plugin/LakeportActivityContext.java \
  packages/lakeport-android/tests/plugin/ActivityContextProbeActivity.java \
  packages/lakeport-android/tests/plugin/ActivityContextResultActivity.java \
  packages/lakeport-android/tests/plugin/ActivityContextInstrumentation.java
jar cf "$CONTEXT_TASK/probe.jar" -C "$CONTEXT_TASK/classes" .
"$CONTEXT_BT/d8" --min-api 24 --lib "$CONTEXT_SDK/platforms/android-35/android.jar" --output "$CONTEXT_TASK/dex" "$CONTEXT_TASK/probe.jar"
"$CONTEXT_BT/aapt2" link -I "$CONTEXT_SDK/platforms/android-35/android.jar" --manifest packages/lakeport-android/tests/plugin/ActivityContextProbeManifest.xml -o "$CONTEXT_TASK/base.apk"
cp "$CONTEXT_TASK/base.apk" "$CONTEXT_TASK/unsigned.apk"
(cd "$CONTEXT_TASK/dex" && zip -q "$CONTEXT_TASK/unsigned.apk" classes.dex)
"$CONTEXT_BT/zipalign" -f 4 "$CONTEXT_TASK/unsigned.apk" "$CONTEXT_TASK/aligned.apk"
"$CONTEXT_BT/apksigner" sign --ks /home/ubuntu/.cache/lakeport/tasks/lean-cli-v1/keystore/debug.keystore --ks-pass pass:android --key-pass pass:android --ks-key-alias lakeport --out "$CONTEXT_TASK/probe.apk" "$CONTEXT_TASK/aligned.apk"
"$CONTEXT_BT/apksigner" verify "$CONTEXT_TASK/probe.apk"
sha256sum "$CONTEXT_TASK/probe.apk"
