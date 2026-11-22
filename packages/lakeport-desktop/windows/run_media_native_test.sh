#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_MEDIA_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-media-v2}"
FIXTURE="${1:?usage: run_media_native_test.sh emitted-media.lpcss}"
mkdir -p "$TASK/tmp" "$TASK/evidence"
export TMPDIR="$TASK/tmp"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/windows-frame-closure-media"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
cd "$ROOT"
"${SSH[@]}" "mkdir -p '$REMOTE'"
FILES=(packages/lakeport-desktop/linux/{lpcss_native.c,lpcss_native.h,lp_native_pure.c,lp_native_pure.h,lp2_wire_native.c,lp2_wire_native.h,tests/media_native_test.c}
 packages/lakeport-desktop/windows/{render_d2d.cpp,render_d2d.h,layout_win.h,strings.h,effects_win.h,lakeport_plugin_win.h,svg_d2d.h,text_dwrite.h,lakeport_windows_host.cpp,media_environment_test.cpp,runtime/lp2_win_msvc_compat.c}
 packages/lakeport-web/host/lakeport.h)
FILES+=(packages/lakeport-desktop/linux/*.h packages/lakeport-host/native/*.[ch])
sha256sum "${FILES[@]}" "$FIXTURE" > "$TASK/evidence/windows-source-sha256.txt"
tar -cf - "${FILES[@]}" | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
cat "$FIXTURE" | "${SSH[@]}" "cat > '$REMOTE/media-environment.lpcss'"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-media.log"
set -euo pipefail
cd "$W"
df -h .
WW="$(cygpath -m "$PWD")"; export TEMP="$WW/tmp" TMP="$WW/tmp"; mkdir -p tmp obj
TC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows
CC="$TC/bin/clang.exe"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
KL='C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
F=(--target=x86_64-pc-windows-msvc -O2 -Wall -Wextra -Werror -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t
   -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include
   -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared"
   -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows -I packages/lakeport-web/host
   -I packages/lakeport-desktop/windows/runtime -I obj)
"$CC" --version
for src in packages/lakeport-desktop/linux/{lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-desktop/linux/tests/media_native_test.c packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c; do
    "$CC" "${F[@]}" -std=c11 -c "$src" -o "obj/$(basename "$src" .c).o"
done
"$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/lpcss_native.o obj/lp_native_pure.o obj/lp2_wire_native.o obj/media_native_test.o obj/lp2_win_msvc_compat.o -L "$KL" -lm -o media_native_test.exe
./media_native_test.exe media-environment.lpcss
for source in render_d2d lakeport_windows_host; do
    "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers \
        -c "packages/lakeport-desktop/windows/$source.cpp" -o "obj/$source.o"
done
sed -n '/^static void update_media_environment(HostApp \*app) {/,/^static void update_viewport_from_client(/p' packages/lakeport-desktop/windows/lakeport_windows_host.cpp | sed '$d' > obj/media_environment.inc
"$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -c packages/lakeport-desktop/windows/media_environment_test.cpp -o obj/media_environment_test.o
"$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static obj/media_environment_test.o -L "$KL" -luser32 -o media_environment_test.exe
./media_environment_test.exe
sha256sum media_native_test.exe media_environment_test.exe obj/render_d2d.o obj/lakeport_windows_host.o media-environment.lpcss
REMOTE_SH
