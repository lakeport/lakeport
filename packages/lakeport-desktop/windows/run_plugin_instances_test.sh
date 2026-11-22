#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
TASK=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/windows-fail-closed
mkdir -p "$TASK/tmp" "$TASK/source"; export TMPDIR="$TASK/tmp"
df -h "$TASK"
cd "$ROOT"
FILES=(packages/lakeport-desktop/windows/*.{h,c,cpp} packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c packages/lakeport-desktop/linux/*.{h,c} packages/lakeport-desktop/linux/tests/complete* packages/lakeport-host/native/*.{h,c} packages/lakeport-web/host/lakeport.h packages/lakeport-web/host/lakeport_runtime.c packages/lakeport-plugin-transport/native/windows/* packages/lakeport-plugin-transport/tests/windows-http-probe.cpp packages/lakeport-desktop/tests/http-spans/windows-*.c packages/lakeport-desktop/tests/http-spans/*.h)
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/*.{h,c} packages/lakeport-desktop/windows/strings.h)
cp --parents "${FILES[@]}" "$TASK/source/"
(cd "$TASK/source" && sha256sum "${FILES[@]}") > "$TASK/source/source-sha256.txt"
REMOTE=/c/Users/russell/.cache/lakeport/tasks/windows-fail-closed
ssh windows-dev "mkdir -p '$REMOTE'"
tar -C "$TASK/source" -cf - . | ssh windows-dev "tar -C '$REMOTE' -xmf -"
ssh windows-dev "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/native.log"
set -euo pipefail
cd "$W"; sha256sum -c source-sha256.txt > hashes-checked.txt
WW=$(cygpath -m "$PWD"); export TMP="$WW/tmp" TEMP="$WW/tmp";mkdir -p tmp obj
TC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows
CC="$TC/bin/clang.exe"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
F=(--target=x86_64-pc-windows-msvc -O1 -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared" -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows -I packages/lakeport-web/host)
"$CC" --version | head -1
for s in lp2_wire_native lpcss_native lp_native_pure;do "$CC" "${F[@]}" -std=c11 -DLP_WIRE_TEST_HOOKS -c "packages/lakeport-desktop/linux/$s.c" -o "obj/$s.o";done
"$CC" "${F[@]}" -c packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c -o obj/compat.o
for s in effects_win;do "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-desktop/windows/$s.c" -o "obj/$s.o";done
for src in packages/lakeport-desktop/linux/layout_native.c packages/lakeport-host/native/{native_text,native_style_engine}.c;do "$CC" "${F[@]}" -std=c11 -c "$src" -o "obj/$(basename "$src" .c).o";done
for s in lakeport_windows_host render_d2d text_dwrite svg_d2d;do "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -c "packages/lakeport-desktop/windows/$s.cpp" -o "obj/$s.o";done
"$CC" "${F[@]}" -std=c++17 -c packages/lakeport-plugin-transport/native/windows/transport_http.cpp -o obj/transport.o
for source in packages/lakeport-desktop/tests/http-spans/windows-*.c;do
 case "$source" in *windows-lean-probe.c) continue;; esac
 "$CC" "${F[@]}" -c "$source" -o "obj/$(basename "$source" .c).o"
done
"$CC" "${F[@]}" -ffunction-sections -fdata-sections -c packages/lakeport-desktop/windows/plugin_instances_test.c -o obj/plugin_test.o
LINK=(--target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread -Wl,--gc-sections obj/plugin_test.o obj/lp2_wire_native.o obj/lp_native_pure.o obj/lpcss_native.o obj/compat.o -L "C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64" -lwinhttp -luser32 -lole32 -lshell32 -lgdi32)
"$CC" "${LINK[@]}" -o plugin_instances.exe
./plugin_instances.exe
"$CC" "${F[@]}" -ffunction-sections -fdata-sections -c packages/lakeport-desktop/windows/effect_span_test.c -o obj/effect_span.o
SPAN_LINK=("${LINK[@]}")
for i in "${!SPAN_LINK[@]}";do if [[ "${SPAN_LINK[$i]}" == obj/plugin_test.o ]];then SPAN_LINK[$i]=obj/effect_span.o;fi;done
"$CC" "${SPAN_LINK[@]}" -o effect_span.exe
./effect_span.exe
"$CC" "${F[@]}" -fsanitize=address -c packages/lakeport-desktop/windows/plugin_instances_test.c -o obj/asan-probe.o > asan-compiler.log 2>&1 && echo ASAN_COMPILE_OK || cat asan-compiler.log
sha256sum obj/*.o *.exe
REMOTE_SH
ssh windows-dev 'cp /c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows/bin/lld.exe /c/Users/russell/.cache/lakeport/tasks/windows-fail-closed/lld-link.exe'
ssh windows-dev 'bash -s' < packages/lakeport-desktop/windows/plugin_instances_msvc.sh 2>&1 | tee "$TASK/msvc.log"
