#!/bin/bash
# Isolated actual production C engine + JNI. No Lean application root, APK or device claim.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
TASK=${LAKEPORT_ANDROID_TASK:-$HOME/.cache/lakeport/tasks/pre-release-unfreeze/android-owning-frames}
export TMPDIR=$TASK/tmp
mkdir -p "$TMPDIR" "$TASK/isolated" "$TASK/fixtures"
df -h "$TASK"
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
JAR=$SDK/platforms/android-35/android.jar
JAVA_PREFIX=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")}
SOURCES=("$HERE/c/native_wire_jni.c" "$REPO/packages/lakeport-desktop/linux/lp2_wire_native.c"
 "$REPO/packages/lakeport-desktop/linux/lpcss_native.c" "$REPO/packages/lakeport-desktop/linux/layout_native.c"
 "$REPO/packages/lakeport-desktop/linux/lp_native_pure.c" "$REPO/packages/lakeport-host/native/native_text.c"
 "$REPO/packages/lakeport-host/native/native_style_engine.c")
INPUTS=("${SOURCES[@]}" "$HERE/c/native_style_jni.inc" "$HERE/c/jni-exports.map"
 "$HERE/c/native_frame_projection.inc" "$HERE/c/native_frame_projection_generated.inc"
 "$HERE/c/frame-projection-manifest.txt" "$HERE/tools/generate-frame-projection.py"
 "$REPO/packages/lakeport-host/native/native_style_engine.h"
 "$REPO/packages/lakeport-host/native/native_text.h"
 "$REPO/packages/lakeport-desktop/linux/lpcss_native.h"
 "$REPO/packages/lakeport-desktop/linux/layout_native.h"
 "$REPO/packages/lakeport-desktop/linux/lp2_wire_native.h")
while IFS= read -r source; do INPUTS+=("$source"); done < <(rg --files "$HERE/java" -g '*.java' | sort)
TEST_SRCS=("$HERE/test/dev/lakeport/runtime/MirrorFixture.java"
 "$HERE/test/dev/lakeport/runtime/PresentationFixture.java"
 "$HERE/test/dev/lakeport/runtime/CompleteElementTest.java"
 "$HERE/test/dev/lakeport/runtime/NativeStyleFrameTest.java"
 "$HERE/test/dev/lakeport/runtime/NativeFrameEnvironmentTest.java")
INPUTS+=("${TEST_SRCS[@]}")
sha256sum "${INPUTS[@]}" > "$TASK/isolated/inputs-before.sha256"
CC=${CC:-clang}
FLAGS=(-std=c11 -fPIC -Wall -Wextra -Werror -I"$JAVA_PREFIX/include" -I"$JAVA_PREFIX/include/linux")
# All consumers are rebuilt, without reusing root closure objects.
"$CC" "${FLAGS[@]}" -O1 -g -shared "${SOURCES[@]}" -lm -Wl,--no-undefined \
 -Wl,--version-script="$HERE/c/jni-exports.map" -o "$TASK/isolated/libframes.so"
printf '' > "$TASK/fixtures/frame-empty.css"
LAKEPORT_BIN=${LAKEPORT_BIN:-"$REPO/packages/lakeport-cli/bin/lakeport"}
"$LAKEPORT_BIN" compile-lpcss "$TASK/fixtures/frame-empty.css" "$TASK/fixtures/frame-empty.lpcss"
cat > "$TASK/fixtures/environment.css" <<'CSS'
* { opacity: .2; }
@media screen and (min-width: 300px) and (max-height: 250px) and (orientation: landscape) and (hover: hover) and (pointer: fine) and (any-hover: hover) and (any-pointer: coarse) and (any-pointer: fine) and (prefers-reduced-motion: reduce) { * { opacity: .77; } }
CSS
printf '* { width: var(--missing); }' > "$TASK/fixtures/unknown.css"
printf '@keyframes pulse { from { opacity: 0; } to { opacity: 1; } } * { animation: pulse 10s infinite; }' > "$TASK/fixtures/motion.css"
for fixture in environment unknown motion; do
 "$LAKEPORT_BIN" compile-lpcss "$TASK/fixtures/$fixture.css" "$TASK/fixtures/$fixture.lpcss"
done
mkdir -p "$TASK/isolated/classes"
javac -Xlint:all,-serial,-options -Werror --release 11 -encoding UTF-8 -classpath "$JAR" \
 -d "$TASK/isolated/classes" $(rg --files "$HERE/java" -g '*.java') "${TEST_SRCS[@]}"
java -Xcheck:jni -Dlp2.lib="$TASK/isolated/libframes.so" -cp "$TASK/isolated/classes:$JAR" \
 dev.lakeport.runtime.NativeStyleFrameTest "$TASK/fixtures/frame-empty.lpcss"
java -Xcheck:jni -Dlp2.lib="$TASK/isolated/libframes.so" -cp "$TASK/isolated/classes:$JAR" dev.lakeport.runtime.NativeFrameEnvironmentTest "$TASK/fixtures/environment.lpcss" "$TASK/fixtures/unknown.lpcss" "$TASK/fixtures/motion.lpcss"
if [ -z "${SAN_CC:-}" ]; then
 if [ -f "$("$CC" -print-file-name=libclang_rt.asan-x86_64.so)" ]; then SAN_CC=$CC
 else SAN_CC=gcc; fi
fi
"$SAN_CC" "${FLAGS[@]}" -O1 -g -shared -fsanitize=address,undefined -fno-omit-frame-pointer \
 "${SOURCES[@]}" -lm -o "$TASK/isolated/libframes-san.so"
if [ -z "${ASAN_LIB:-}" ]; then
 ASAN_LIB=$("$SAN_CC" -print-file-name=libclang_rt.asan-x86_64.so)
 if [ ! -f "$ASAN_LIB" ]; then ASAN_LIB=$("$SAN_CC" -print-file-name=libasan.so); fi
fi
ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 LD_PRELOAD="$ASAN_LIB" \
 java -Xcheck:jni -Dlp2.lib="$TASK/isolated/libframes-san.so" -cp "$TASK/isolated/classes:$JAR" \
 dev.lakeport.runtime.NativeStyleFrameTest "$TASK/fixtures/frame-empty.lpcss"
ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 LD_PRELOAD="$ASAN_LIB" \
 java -Xcheck:jni -Dlp2.lib="$TASK/isolated/libframes-san.so" -cp "$TASK/isolated/classes:$JAR" \
 dev.lakeport.runtime.NativeFrameEnvironmentTest "$TASK/fixtures/environment.lpcss" "$TASK/fixtures/unknown.lpcss" "$TASK/fixtures/motion.lpcss"
NDK=${ANDROID_NDK_HOME:-$SDK/ndk/28.2.13676358}
for abi in aarch64-linux-android x86_64-linux-android; do
 "$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/${abi}24-clang" -std=c11 -fPIC -Wall -Wextra -Werror \
  -O1 -g -shared "${SOURCES[@]}" -lm -Wl,--no-undefined \
  -Wl,--version-script="$HERE/c/jni-exports.map" -o "$TASK/isolated/libframes-$abi.so"
done
sha256sum "${SOURCES[@]}" "$HERE/c/native_style_jni.inc" "$REPO/packages/lakeport-host/native/native_style_engine.h" \
 "$TASK/isolated/"*.so > "$TASK/isolated/inputs-outputs.sha256"
sha256sum "${INPUTS[@]}" > "$TASK/isolated/inputs-after.sha256"
cmp "$TASK/isolated/inputs-before.sha256" "$TASK/isolated/inputs-after.sha256"
echo 'PASS: actual C frame JNI (synthetic facts), ASan/UBSan, NDK arm64/x86_64 API24 shared links; no APK/device claim'
