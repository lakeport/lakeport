#!/usr/bin/env bash
# Dev-mode JNI (LAKEPORT_NATIVE_DEV=1) + HMR lifecycle policy & 120-swap soak verification.
# Uses explicitly synthetic C LpDevRuntimeApi stub modules (NOT compiled Lean roots).
# Production refusal of dev module loading stays tested separately in run-host-tests.sh.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
TASK=${LAKEPORT_ANDROID_HMR_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/android-hmr-lifecycle-tests}
CONFIG=${LAKEPORT_TOOLCHAIN_CONFIG:-$REPO/.lakeport/toolchain.json}
SDK=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}
if [ ! -d "$SDK" ]; then SDK=${XDG_CACHE_HOME:-$HOME/.cache}/lakeport-android-sdk; fi
JAR=$SDK/platforms/android-35/android.jar
if [ ! -f "$JAR" ]; then echo "Android API 35 android.jar required; set ANDROID_HOME." >&2; exit 1; fi
export TMPDIR=$TASK/tmp
mkdir -p "$TMPDIR" "$TASK/stubs" "$TASK/classes" "$TASK/staging"

LAKEPORT_NATIVE_DEV=1 LAKEPORT_ANDROID_TASK="$TASK" LAKEPORT_TOOLCHAIN_CONFIG="$CONFIG" \
  bash "$HERE/build-host-jni.sh" stub

CC=${CC:-clang}
INC=(-I"$REPO/packages/lakeport-web/host" -I"$REPO/packages/lakeport-host/native" -I"$REPO/packages/lakeport-desktop/linux" -I"$HERE/c")
WIRE="$TASK/build/host/shared_wire.o"
for spec in \
  "gen0:-DSTUB_GEN=0" \
  "gen1:-DSTUB_GEN=1" \
  "bad:-DSTUB_GEN=2" \
  "sticky:-DSTUB_GEN=1 -DSTUB_STICKY_RELEASE=1" \
  "nativeview:-DSTUB_GEN=1 -DSTUB_NATIVE_VIEW=1"; do
  name=${spec%%:*}
  flags=${spec#*:}
  "$CC" -O2 -fPIC -shared -Wall -Wextra -Werror $flags "${INC[@]}" \
    "$HERE/test/native/hmr_lifecycle_stub.c" "$WIRE" \
    -o "$TASK/stubs/libhmr_${name}.so"
done

javac -Xlint:all,-serial,-options -Werror --release 11 -encoding UTF-8 -classpath "$JAR" -d "$TASK/classes" \
  $(find "$HERE/java" -name '*.java' | sort) \
  "$HERE/test/dev/lakeport/runtime/HmrReclamationSoakTest.java" \
  "$HERE/test/dev/lakeport/runtime/HmrLifecyclePolicyTest.java"

java -Xcheck:jni \
  -Dlp2.lib="$TASK/build/host/liblakeport_lp2_host_jni.so" \
  -cp "$TASK/classes:$JAR" \
  dev.lakeport.runtime.HmrLifecyclePolicyTest \
  "$TASK/stubs/libhmr_gen0.so" \
  "$TASK/stubs/libhmr_gen1.so" \
  "$TASK/stubs/libhmr_bad.so" \
  "$TASK/stubs/libhmr_sticky.so" \
  "$TASK/stubs/libhmr_nativeview.so" \
  "$TASK/staging"

sha256sum "$TASK/build/host/liblakeport_lp2_host_jni.so" "$TASK"/stubs/libhmr_*.so > "$TASK/hmr-lifecycle.sha256"
