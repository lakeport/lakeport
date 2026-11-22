#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_SUPPORTS_WINDOWS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-supports/desktop/windows}"
REFERENCE="${1:?usage: run_supports_native_test.sh browser-reference.json [actual.lpcss]}"
FIXTURE="${2:-}"
BROAD="${3:-}"
mkdir -p "$TASK/tmp" "$TASK/source" "$TASK/evidence";export TMPDIR="$TASK/tmp"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/css-supports-$(date -u +%Y%m%dT%H%M%S)-$$"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
cd "$ROOT"
FILES=(packages/lakeport-desktop/linux/{lpcss_native.c,lpcss_native.h,lp_native_pure.c,lp_native_pure.h,lp2_wire_native.c,lp2_wire_native.h,tests/supports_native_test.c,tests/supports_tailwind_test.c}
 packages/lakeport-desktop/windows/{render_d2d.cpp,render_d2d.h,layout_win.h,strings.h,effects_win.h,lakeport_plugin_win.h,svg_d2d.h,text_dwrite.cpp,text_dwrite.h,lakeport_windows_host.cpp,runtime/lp2_win_msvc_compat.c}
 packages/lakeport-host/native/{semantic_props.c,json_mini.c,json_mini.h,element_event.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/{native_text.c,native_text.h,native_text_internal.h,native_style_engine.c,native_style_engine.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/*.{h,c} packages/lakeport-desktop/windows/strings.h)
FILES+=(packages/lakeport-desktop/linux/*.h packages/lakeport-web/host/*.h)
FILES+=(packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h)
cp --parents -- "${FILES[@]}" "$TASK/source/";cp "$REFERENCE" "$TASK/source/browser-reference.json"
EXTRA=(browser-reference.json)
if [[ -n "$BROAD" ]];then for mode in optimized nested;do cp "$BROAD/$mode.lpcss" "$TASK/source/broad-$mode.lpcss";EXTRA+=("broad-$mode.lpcss");done;fi
if [[ -n "$FIXTURE" ]];then cp "$FIXTURE" "$TASK/source/supports.lpcss";EXTRA+=(supports.lpcss);fi
(cd "$TASK/source" && sha256sum "${FILES[@]}" "${EXTRA[@]}") > "$TASK/evidence/source-sha256.txt"
cp "$TASK/evidence/source-sha256.txt" "$TASK/source/source-sha256.txt"
"${SSH[@]}" "mkdir -p '$REMOTE'"
tar -C "$TASK/source" -cf - . | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-supports.log"
set -euo pipefail
cd "$W";sha256sum -c source-sha256.txt;df -h .
WW="$(cygpath -m "$PWD")";export TEMP="$WW/tmp" TMP="$WW/tmp";mkdir -p tmp obj
TC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows
CC="$TC/bin/clang.exe"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
KL='C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
F=(--target=x86_64-pc-windows-msvc -O2 -Wall -Wextra -Werror -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -Dssize_t=ptrdiff_t
   -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared"
   -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows -I packages/lakeport-desktop/windows/runtime -I obj)
"$CC" --version
for src in packages/lakeport-desktop/linux/{lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c;do
 "$CC" "${F[@]}" -std=c11 -c "$src" -o "obj/$(basename "$src" .c).o"
done
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-host/native/json_mini.c -o obj/json_mini.o
SHARED=(obj/json_mini.o obj/lpcss_native.o obj/lp_native_pure.o obj/lp2_wire_native.o obj/lp2_win_msvc_compat.o)
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-desktop/linux/tests/supports_native_test.c -o obj/supports_native_test.o
"$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/supports_native_test.o "${SHARED[@]}" -L "$KL" -lm -o supports_native_test.exe
if [[ -f supports.lpcss ]];then ./supports_native_test.exe browser-reference.json supports.lpcss;else ./supports_native_test.exe browser-reference.json;fi
if [[ -f broad-optimized.lpcss ]];then
 "$CC" "${F[@]}" -std=c11 -c packages/lakeport-desktop/linux/tests/supports_tailwind_test.c -o obj/supports_tailwind_test.o
 "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/supports_tailwind_test.o "${SHARED[@]}" -L "$KL" -lm -o supports_tailwind_test.exe
 for mode in optimized nested;do ./supports_tailwind_test.exe "broad-$mode.lpcss";done
fi
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-desktop/linux/layout_native.c -o obj/layout_win.o
for unit in native_text native_style_engine;do "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-host/native/$unit.c" -o "obj/$unit.o";done
for source in render_d2d text_dwrite;do
 "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c "packages/lakeport-desktop/windows/$source.cpp" -o "obj/$source.o"
done
if "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c packages/lakeport-desktop/windows/lakeport_windows_host.cpp -o obj/lakeport_windows_host.o;then echo FULLHOST_COMPILE_PASS;else echo FULLHOST_COMPILE_FAILED_CURRENT_CLOSURE;fi
sha256sum supports_native_test.exe obj/{lpcss_native,render_d2d,layout_win,text_dwrite}.o
REMOTE_SH
printf 'Remote snapshot: %s\n' "$REMOTE" | tee "$TASK/evidence/remote.txt"
