#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_GRADIENT_WINDOWS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-gradients/windows}"
CASES="${LAKEPORT_GRADIENT_CASES:-$ROOT/packages/lakeport-cli/tests/fixtures/gradient-interpolation/cases.json}"
REFERENCE="${LAKEPORT_GRADIENT_REFERENCE:-/home/ubuntu/.cache/lakeport/tasks/css-gradients/browser-dpr2}"
mkdir -p "$TASK/tmp" "$TASK/source" "$TASK/evidence";export TMPDIR="$TASK/tmp"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/css-gradients-$(date -u +%Y%m%dT%H%M%S)-$$"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
cd "$ROOT"
FILES=(packages/lakeport-desktop/linux/{lpcss_native.c,lpcss_native.h,lp_native_pure.c,lp_native_pure.h,lp_shadow_native.h,lp_shadow_native_impl.h,lp_color_gradient.h,lp_color_gradient_impl.h,lp2_wire_native.c,lp2_wire_native.h,tests/gradient_core_test.c,tests/gradient_ownership_test.c,tests/gradient_supports_test.c,tests/gradient_cascade_test.c,tests/generate_gradient_cases.py}
 packages/lakeport-desktop/windows/{render_d2d.cpp,render_d2d.h,layout_win.h,strings.h,effects_win.h,lakeport_plugin_win.h,svg_d2d.h,text_dwrite.h,gradient_d2d_test.cpp,runtime/lp2_win_msvc_compat.c}
 packages/lakeport-host/native/{semantic_props.c,json_mini.c,json_mini.h,element_event.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/{native_text.c,native_text.h,native_text_internal.h,native_style_engine.c,native_style_engine.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/*.{h,c} packages/lakeport-desktop/windows/strings.h)
FILES+=(packages/lakeport-desktop/linux/*.h packages/lakeport-web/host/*.h)
FILES+=(packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h)
cp --parents -- "${FILES[@]}" "$TASK/source/"
cp /home/ubuntu/.cache/lakeport/tasks/css-gradients/actual-producer/cases.lpcss "$TASK/source/cases.lpcss"
cp /home/ubuntu/.cache/lakeport/tasks/css-gradients/actual-producer/receipt.json "$TASK/source/producer-receipt.json"
cp "$CASES" "$TASK/source/cases.json";cp "$REFERENCE/receipt.json" "$TASK/source/browser-receipt.json"
python3 packages/lakeport-desktop/linux/tests/generate_gradient_cases.py "$CASES" "$REFERENCE" "$TASK/source/gradient_cases.inc"
python3 - "$TASK/source/packages/lakeport-desktop/windows/render_d2d.cpp" "$TASK/source/gradient_d2d.inc" <<'PY_EXTRACT'
import pathlib,sys
s=pathlib.Path(sys.argv[1]).read_text();a=s.index('typedef struct {',s.index('bool lpw_test_image')) if 'bool lpw_test_image' in s else s.rfind('typedef struct {',0,s.index('} Painter;'))
b=s.index('static void paint_text(',a)
t=s[s.index('template <class T>'):s.index('static inline float fmaxf_')]+s[s.index('static inline D2D1_COLOR_F to_color('):s.index('static inline bool is_translation_only')]+s[a:b]
pathlib.Path(sys.argv[2]).write_text(t)
PY_EXTRACT
(cd "$TASK/source" && sha256sum "${FILES[@]}" cases.json cases.lpcss producer-receipt.json browser-receipt.json gradient_cases.inc gradient_d2d.inc) > "$TASK/evidence/source-sha256.txt"
cp "$TASK/evidence/source-sha256.txt" "$TASK/source/source-sha256.txt"
"${SSH[@]}" "mkdir -p '$REMOTE'"
tar -C "$TASK/source" -cf - . | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-gradient.log"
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
cp gradient_cases.inc gradient_d2d.inc obj/
for test in gradient_core_test gradient_ownership_test gradient_supports_test gradient_cascade_test;do
 "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-desktop/linux/tests/$test.c" -o "obj/$test.o"
 "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread "obj/$test.o" "${SHARED[@]}" -L "$KL" -lm -o "$test.exe"
done
./gradient_core_test.exe
./gradient_ownership_test.exe
./gradient_supports_test.exe cases.lpcss
if ./gradient_cascade_test.exe cases.lpcss;then echo C_CASCADE_MATRIX_PASS;else echo C_CASCADE_MATRIX_FAIL;fi
"$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c packages/lakeport-desktop/windows/render_d2d.cpp -o obj/render_d2d.o
"$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -Wno-unused-function -c packages/lakeport-desktop/windows/gradient_d2d_test.cpp -o obj/gradient_d2d_test.o
"$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/gradient_d2d_test.o "${SHARED[@]}" -L "$KL" -ld2d1 -lole32 -lwindowscodecs -luser32 -luuid -lm -o gradient_d2d_test.exe
mkdir -p pixels
if ./gradient_d2d_test.exe pixels cases.lpcss;then echo D2D_MATRIX_PASS;else echo D2D_MATRIX_FAIL;fi
sha256sum gradient_core_test.exe gradient_ownership_test.exe gradient_cascade_test.exe gradient_d2d_test.exe obj/{lpcss_native,render_d2d}.o pixels/*.png
REMOTE_SH
printf 'Remote snapshot: %s\n' "$REMOTE" | tee "$TASK/evidence/remote.txt"


"${SSH[@]}" "cd '$REMOTE' && tar -cf - pixels" | tar -C "$TASK/evidence" -xmf -
