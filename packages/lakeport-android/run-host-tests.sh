#!/bin/bash
# Host/JNI regression runner: synthetic model and current compiled-Lean application
# run in separate JVMs. Independent failed suites remain failures while later
# checks run. Android compilation/dex/API checks do not certify APK/device behavior.
set -euo pipefail
MODE=${1:-unit}
case "$MODE" in unit|application) ;; *) echo "usage: $0 [unit|application]" >&2; exit 2;; esac
HERE=$(cd "$(dirname "$0")" && pwd)
LAKEPORT_BIN=${LAKEPORT_BIN:-"$HERE/../lakeport-cli/bin/lakeport"}
TASK=${LAKEPORT_ANDROID_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/android-host-tests}
SDK=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}
if [ ! -d "$SDK" ]; then SDK=${XDG_CACHE_HOME:-$HOME/.cache}/lakeport-android-sdk; fi
JAR=$SDK/platforms/android-35/android.jar
BT=$SDK/build-tools/35.0.0
if [ ! -f "$JAR" ] || [ ! -d "$BT" ]; then echo "Android API 35 and build-tools 35.0.0 required; set ANDROID_HOME." >&2; exit 1; fi
export TMPDIR=$TASK/tmp LAKEPORT_ANDROID_TASK=$TASK
mkdir -p "$TMPDIR" "$TASK/fixtures" "$TASK/evidence" "$TASK/logs"
cd "$HERE"
for n in cascade workspace-board parity; do
  "$LAKEPORT_BIN" compile-lpcss "fixtures/$n.css" "$TASK/fixtures/$n.lpcss" --json "$TASK/fixtures/$n.rules.json"
done
bash build-host-jni.sh > "$TASK/logs/build-host-jni-stub.log" 2>&1
if [ "$MODE" = application ]; then bash build-host-jni.sh current > "$TASK/logs/build-host-jni-current.log" 2>&1; fi
C=$TASK/classes/host
rm -rf "$C"; mkdir -p "$C"
# Oracle sources are deliberately discovered only below test; production below uses java alone.
HOST_SRC=$(find java -name '*.java' | sort)
javac -Xlint:all,-serial,-options -Werror --release 11 -encoding UTF-8 -classpath "$JAR" -d "$C" $HOST_SRC $(find test -name '*.java' | sort)
"$LAKEPORT_BIN" compile-lpcss ../lakeport-cli/tests/fixtures/css/placeholder.css "$TASK/fixtures/placeholder.lpcss"
cp ../lakeport-cli/tests/fixtures/selectors/{manual-native-wire.json,cases.json,expected-chromium156.json,reference.css} "$TASK/fixtures/"
cp test/schema3-lean-goldens.jsonl "$TASK/fixtures/"
failures=0
java -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni.so" -cp "$C:$JAR" dev.lakeport.runtime.HostTests \
  "$TASK/fixtures" "$TASK/evidence/host-tests.json" goldens cascade presentation layout parity jni transports supports placeholder selectors interaction media || failures=1
if [ "$MODE" = application ]; then
  java -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni_current.so" -cp "$C:$JAR" dev.lakeport.runtime.CurrentLeanTest || failures=1
else echo "Application root/APK verification: NOT RUN (unit mode)"; fi
# Owning-frame tests execute production C with an explicitly synthetic font provider.
printf '' > "$TASK/fixtures/frame-empty.css"
"$LAKEPORT_BIN" compile-lpcss "$TASK/fixtures/frame-empty.css" "$TASK/fixtures/frame-empty.lpcss"
java -Xcheck:jni -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni.so" -cp "$C:$JAR" \
  dev.lakeport.runtime.NativeStyleFrameTest "$TASK/fixtures/frame-empty.lpcss" || failures=1
java -Xcheck:jni -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni.so" -cp "$C:$JAR" \
  dev.lakeport.runtime.NativeSemanticFrameTest "$TASK/fixtures/frame-empty.lpcss" || failures=1
if [ "$MODE" = application ]; then
  APP_LPCSS=${LAKEPORT_ANDROID_APP_LPCSS:-$HERE/../../examples/lakeport-chat/dist/linux/bundle.lpcss}
  java -Xcheck:jni -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni_current.so" -cp "$C:$JAR" \
    dev.lakeport.runtime.CurrentFrameTest "$APP_LPCSS" || failures=1
fi
for suite in ProductionLoaderRefusalTest CompleteElementTest OrderedNativePropertiesTest UiSemanticTest NativeWireTest NativeMirrorTest NativeDataTest NativeMetadataTest SessionInstallFailureTest NativeWebSocketTest session.HmrDeliveryTest session.EffectPayloadTest session.TypedEffectOutcomeTest; do
  java -Xcheck:jni -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni.so" -cp "$C:$JAR" "dev.lakeport.runtime.$suite" || failures=1
done
STUB=$TASK/classes/a11y-stub
rm -rf "$STUB"; mkdir -p "$STUB"
javac -Xlint:all,-serial,-options -Werror --release 11 -encoding UTF-8 -classpath "$JAR" -d "$STUB" $(find test-stubs -name '*.java' | sort)
java -cp "$STUB:$C:$JAR" dev.lakeport.runtime.ui.TestIdA11yTest --require-node-info || failures=1
A=$TASK/classes/android
rm -rf "$A" "$TASK/dex"; mkdir -p "$A" "$TASK/dex"
javac -Xlint:all,-serial,-options -Werror --release 11 -encoding UTF-8 -classpath "$JAR" -d "$A" $(find java -name '*.java' | sort)
"$BT/d8" --release --min-api 24 --lib "$JAR" --output "$TASK/dex" $(find "$A" -name '*.class' | sort)
"$LAKEPORT_BIN" api-check "$TASK/dex/classes.dex" "$SDK/platforms/android-35/data/api-versions.xml" "$BT/dexdump" 24 \
  java/dev/lakeport/runtime/ui/LakeportActivity.java > "$TASK/evidence/api-check.json"
sha256sum $(find java test -name '*.java' | sort) > "$TASK/evidence/java-inputs.sha256"
echo "api check: PASS ($TASK/evidence/api-check.json)"
if [ "$failures" != 0 ]; then echo "host tests: FAILED (see retained suite output)"; exit 1; fi
echo "host tests: OK"
