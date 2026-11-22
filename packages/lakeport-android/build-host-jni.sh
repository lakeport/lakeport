#!/bin/bash
# Linux host JNI over the canonical C codec and per-instance runtime.
# Default stub is an explicitly synthetic model fixture. current links the fresh
# generated Chat application and configured runtime-base native objects; no stubs
# substitute for a successful application build. Artifacts stay under TASK.
set -euo pipefail
MODE=${1:-stub}
case "$MODE" in stub|current) ;; *) echo "expected stub (synthetic) or current (compiled Lean)" >&2; exit 2 ;; esac
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
TASK=${LAKEPORT_ANDROID_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/android-host-tests}
CONFIG=${LAKEPORT_TOOLCHAIN_CONFIG:-$REPO/.lakeport/toolchain.json}
TC=${LAKEPORT_LEAN_TC:-$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["leanTcDir"])' "$CONFIG")}
HOSTDIR=$REPO/packages/lakeport-web/host
JAVA_PREFIX=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")}
JNI=$JAVA_PREFIX/include
OUT=$TASK/build/host
export TMPDIR=$TASK/tmp
mkdir -p "$OUT" "$TMPDIR"

CC=${CC:-clang}
INC=(-I"$TC/include" -I"$HOSTDIR" -I"$HERE/c" -I"$JNI" -I"$JNI/linux")
DEV_OBJECTS=()
DEV_LIBS=()
if [ "${LAKEPORT_NATIVE_DEV:-0}" = 1 ]; then
  DEV_FLAGS=(-DLP_NATIVE_DEV=1)
  "$CC" -O2 -fPIC -fvisibility=hidden -Wall -Wextra -Werror -c "$REPO/packages/lakeport-host/native/dev/module_loader.c" -o "$OUT/module_loader.o"
  DEV_OBJECTS+=("$OUT/module_loader.o")
  DEV_LIBS+=(-ldl -pthread)
else
  DEV_FLAGS=()
fi
COMMON=("${DEV_FLAGS[@]}" -O2 -fPIC -fvisibility=hidden -ffunction-sections -fdata-sections)
"$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Werror -c "$HERE/c/lp2_jni.c" -o "$OUT/lp2_jni.o"
# Shared pure C11 wire/mirror includes semantic_props.c and json_mini.c once.
"$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Werror -c "$HERE/c/native_wire_jni.c" -o "$OUT/native_wire_jni.o"
"$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Werror -c "$HERE/../lakeport-desktop/linux/lp2_wire_native.c" -o "$OUT/shared_wire.o"
# Actual portable engine: no Pango or platform SDK units.
ENGINE_OBJECTS=()
for entry in shared_pure:lakeport-desktop/linux/lp_native_pure shared_css:lakeport-desktop/linux/lpcss_native shared_layout:lakeport-desktop/linux/layout_native shared_text:lakeport-host/native/native_text shared_engine:lakeport-host/native/native_style_engine; do
  name=${entry%%:*}; source=${entry#*:}
  "$CC" "${COMMON[@]}" "${INC[@]}" -std=c11 -Wall -Wextra -Werror -c "$REPO/packages/$source.c" -o "$OUT/$name.o"
  ENGINE_OBJECTS+=("$OUT/$name.o")
done
if [ "$MODE" = current ]; then
  APP=${LAKEPORT_ANDROID_APP_C:-${LAKEPORT_ANDROID_APP_DIR:-$REPO/examples/lakeport-chat}/.lakeport/build/linux/c}
  BASE=${LAKEPORT_ANDROID_NATIVE_BASE:-$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["closureReleaseDir"])' "$CONFIG")/native/obj/plain}
  if [ ! -f "$APP/LakeportAppRoot.c" ]; then
    echo "Missing generated application root: $APP/LakeportAppRoot.c. Build the real app for Linux or set LAKEPORT_ANDROID_APP_C explicitly." >&2
    exit 1
  fi
  # Current generated roots have this exact contract. Refuse stale lp2 roots
  # before compiling, rather than silently selecting a historical ABI.
  for symbol in lakeport_create lakeport_step; do
    if ! grep -Eq "LEAN_EXPORT .* ${symbol}\\(" "$APP/LakeportAppRoot.c"; then
      echo "Selected application root lacks current export $symbol: $APP/LakeportAppRoot.c" >&2
      exit 1
    fi
  done
  test -d "$BASE"
  mkdir -p "$OUT/current"
  "$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Wno-unused-function -DLP_ROOT_INIT=initialize_LakeportAppRoot -DLP_ROOT_CREATE=lakeport_create -DLP_ROOT_STEP=lakeport_step -c "$HERE/c/lp2_android_adapter.c" -o "$OUT/current/adapter.o"
  app_objects=()
  while IFS= read -r source; do
    obj="$OUT/current/$(basename "${source%.c}").o"
    # Recompile the selected source closure: mtime is not source identity.
    "$CC" "${COMMON[@]}" "${INC[@]}" -w -c "$source" -o "$obj"
    app_objects+=("$obj")
  done < <(find "$APP" -maxdepth 1 -name '*.c' | sort)
  base_objects=()
  while IFS= read -r obj; do
    if [ ! -f "$APP/$(basename "${obj%.o}").c" ]; then base_objects+=("$obj"); fi
  done < <(find "$BASE" -maxdepth 1 -name '*.o' | sort)
  LIB=$OUT/liblakeport_lp2_host_jni_current.so
  "$CC" -shared -o "$LIB" "$OUT/lp2_jni.o" "${DEV_OBJECTS[@]}" "${DEV_LIBS[@]}" "$OUT/native_wire_jni.o" "$OUT/shared_wire.o" "${ENGINE_OBJECTS[@]}" -lm "$OUT/current/adapter.o" "${app_objects[@]}" "${base_objects[@]}" \
    -L"$TC/lib/lean" -lleanshared -Wl,-rpath,"$TC/lib/lean" -Wl,--no-undefined -Wl,--gc-sections -Wl,--version-script="$HERE/c/jni-exports.map"
  sha256sum "$APP"/*.c "${base_objects[@]}" > "$OUT/current-inputs.sha256"

else
  "$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Wno-unused-function -DLP_ROOT_INIT=initialize_LpstDemoRoot \
    -c "$HERE/c/lp2_android_adapter.c" -o "$OUT/lp2_android_adapter.o"
  "$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Werror -c "$HERE/test/native/lpst_demo_root.c" -o "$OUT/lpst_demo_root.o"
  "$CC" "${COMMON[@]}" "${INC[@]}" -Wall -Wextra -Werror -c "$HERE/../lakeport-host/native/web_host.c" -o "$OUT/web_host.o"
  LIB=$OUT/liblakeport_lp2_host_jni.so
  "$CC" -shared -o "$LIB" "$OUT/lp2_jni.o" "${DEV_OBJECTS[@]}" "${DEV_LIBS[@]}" "$OUT/native_wire_jni.o" "$OUT/shared_wire.o" "${ENGINE_OBJECTS[@]}" -lm "$OUT/lp2_android_adapter.o" "$OUT/lpst_demo_root.o" "$OUT/web_host.o" \
    -L"$TC/lib/lean" -lleanshared -Wl,-rpath,"$TC/lib/lean" -Wl,--no-undefined -Wl,--gc-sections \
    -Wl,--version-script="$HERE/c/jni-exports.map"
fi
readelf -h -d "$LIB" | grep -E 'Machine|Class|NEEDED' || true
nm -D --defined-only "$LIB" | awk '{print $3}' | sort > "$LIB.exports.txt"
wc -l < "$LIB.exports.txt"
sha256sum "$LIB"
