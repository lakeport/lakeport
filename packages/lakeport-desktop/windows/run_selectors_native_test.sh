#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_SELECTORS_WINDOWS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-selectors/desktop/windows}"
CASES="${1:?usage: run_selectors_native_test.sh cases.json expected.json}"
REFERENCE="${2:?missing independent browser reference}"
FIXTURE="${3:-}"
TAILWIND="${4:-}"
SCENARIOS="${5:-}"
TW_REFERENCE="${6:-}"
mkdir -p "$TASK/tmp" "$TASK/source" "$TASK/evidence";export TMPDIR="$TASK/tmp"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/css-selectors-$(date -u +%Y%m%dT%H%M%S)-$$"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
cd "$ROOT"
FILES=(packages/lakeport-desktop/linux/{lakeport_linux_host.c,lpcss_native.c,lpcss_native.h,lp_native_pure.c,lp_native_pure.h,lp2_wire_native.c,lp2_wire_native.h,tests/selectors_native_test.c,tests/selectors_oracle_test.c,tests/selectors_metadata_nul_test.c,tests/selectors_host_admission_test.c,tests/selectors_tailwind_oracle_test.c,tests/extract_selectors_host_admission.py,tests/selectors_layout_support.h,tests/placeholder_test_support.h}
 packages/lakeport-desktop/windows/{render_d2d.cpp,render_d2d.h,layout_win.h,strings.h,effects_win.h,lakeport_plugin_win.h,svg_d2d.h,text_dwrite.cpp,text_dwrite.h,lakeport_windows_host.cpp,selectors_d2d_test.cpp,runtime/lp2_win_msvc_compat.c}
 packages/lakeport-host/native/{semantic_props.c,json_mini.c,json_mini.h,element_event.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/{native_text.c,native_text.h,native_text_internal.h,native_style_engine.c,native_style_engine.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/*.{h,c} packages/lakeport-desktop/windows/strings.h)
FILES+=(packages/lakeport-desktop/linux/*.h packages/lakeport-web/host/*.h)
FILES+=(packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h)
cp --parents -- "${FILES[@]}" "$TASK/source/";cp "$REFERENCE" "$TASK/source/browser-reference.json";cp "$CASES" "$TASK/source/cases.json"
python3 "$ROOT/packages/lakeport-desktop/linux/tests/extract_selectors_host_admission.py" "$TASK/source" "$TASK/source/selectors_host_admission.inc"
EXTRA=(selectors_host_admission.inc);
if [[ -n "$TAILWIND" ]];then cp "$SCENARIOS" "$TASK/source/scenarios.json";cp "$TW_REFERENCE" "$TASK/source/tailwind-browser.json";EXTRA+=(scenarios.json tailwind-browser.json);for mode in nested optimized;do cp "$TAILWIND/$mode-controlled.lpcss" "$TASK/source/tailwind-$mode.lpcss";EXTRA+=("tailwind-$mode.lpcss");done;fi
if [[ -n "$FIXTURE" ]];then cp "$FIXTURE" "$TASK/source/selectors.lpcss";EXTRA+=(selectors.lpcss);fi
(cd "$TASK/source" && sha256sum "${FILES[@]}" browser-reference.json cases.json "${EXTRA[@]}") > "$TASK/evidence/source-sha256.txt"
cp "$TASK/evidence/source-sha256.txt" "$TASK/source/source-sha256.txt"
"${SSH[@]}" "mkdir -p '$REMOTE'"
tar -C "$TASK/source" -cf - . | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-selectors.log"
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
cp selectors_host_admission.inc obj/
for test in selectors_native_test selectors_oracle_test selectors_metadata_nul_test selectors_host_admission_test selectors_tailwind_oracle_test;do
 "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-desktop/linux/tests/$test.c" -o "obj/$test.o"
 "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread "obj/$test.o" "${SHARED[@]}" -L "$KL" -lm -o "$test.exe"
done
./selectors_native_test.exe
./selectors_metadata_nul_test.exe
./selectors_host_admission_test.exe
if [[ -f selectors.lpcss ]];then ./selectors_oracle_test.exe cases.json browser-reference.json selectors.lpcss;else ./selectors_oracle_test.exe cases.json browser-reference.json;fi
if [[ -f tailwind-nested.lpcss ]];then for mode in nested optimized;do ./selectors_tailwind_oracle_test.exe cases.json scenarios.json tailwind-browser.json "$mode" "tailwind-$mode.lpcss";done;fi
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-desktop/linux/layout_native.c -o obj/layout_win.o
for unit in native_text native_style_engine;do "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-host/native/$unit.c" -o "obj/$unit.o";done
for source in render_d2d text_dwrite;do
 "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c "packages/lakeport-desktop/windows/$source.cpp" -o "obj/$source.o"
done
if [[ -f selectors.lpcss ]];then
 sed -n '/^    LpwPaintCtx           \*ctx;/,/^} Painter;/p' packages/lakeport-desktop/windows/render_d2d.cpp > obj/painter.body
 { printf 'typedef struct {\n';cat obj/painter.body;
 sed -n '/^static inline D2D1_COLOR_F to_color(/,/^static inline bool is_translation_only/p' packages/lakeport-desktop/windows/render_d2d.cpp | sed '$d'
 sed -n '/^static void set_solid(/,/^static void push_geo_layer/p' packages/lakeport-desktop/windows/render_d2d.cpp | sed '$d'
 sed -n '/^static void paint_text(/,/^static void paint_input_placeholder(/p' packages/lakeport-desktop/windows/render_d2d.cpp | sed '$d'
 } > obj/selectors_d2d.inc
 "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c packages/lakeport-desktop/windows/selectors_d2d_test.cpp -o obj/selectors_d2d_test.o
 "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/selectors_d2d_test.o obj/layout_win.o obj/native_text.o obj/native_style_engine.o obj/text_dwrite.o "${SHARED[@]}" -L "$KL" -ldwrite -ld2d1 -lole32 -lwindowscodecs -luser32 -luuid -lm -o selectors_d2d_test.exe
 ./selectors_d2d_test.exe selector-glyph selectors.lpcss
 sha256sum selector-glyph*.png selectors_d2d_test.exe obj/selectors_d2d.inc
fi
if "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c packages/lakeport-desktop/windows/lakeport_windows_host.cpp -o obj/lakeport_windows_host.o;then echo FULLHOST_COMPILE_PASS;else echo FULLHOST_COMPILE_FAILED_CURRENT_CLOSURE;fi
sha256sum selectors_native_test.exe selectors_oracle_test.exe selectors_metadata_nul_test.exe selectors_host_admission_test.exe selectors_tailwind_oracle_test.exe obj/{lpcss_native,render_d2d,layout_win,text_dwrite}.o
REMOTE_SH
printf 'Remote snapshot: %s\n' "$REMOTE" | tee "$TASK/evidence/remote.txt"

if [[ -n "$FIXTURE" ]];then "${SSH[@]}" "cd '$REMOTE' && tar -cf - selector-glyph*.png" | tar -C "$TASK/evidence" -xmf -;fi
