#!/usr/bin/env bash
# Real Windows x64 scalar-math checks, with immutable staged source hashes.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
RUN_ID="windows-$(date -u +%Y%m%dT%H%M%S)-$$"
TASK="${LAKEPORT_NUMBER_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-unitless-math/$RUN_ID}"
SAMPLE="${1:-}"
MEDIA="${2:-}"
PROBE="${3:-}"
mkdir -p "$TASK/tmp" "$TASK/source" "$TASK/evidence"
TASK="$(cd "$TASK" && pwd -P)"
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Test storage requires the Lakeport task cache' >&2; exit 2;; esac
cp -- "${BASH_SOURCE[0]}" "$TASK/evidence/executed-runner.sh"
export TMPDIR="$TASK/tmp"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/css-unitless-math-$RUN_ID"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
cd "$ROOT"
FILES=(packages/lakeport-desktop/linux/{lpcss_native.c,lpcss_native.h,lp_native_pure.c,lp_native_pure.h,lp2_wire_native.c,lp2_wire_native.h,tests/number_math_test.c,tests/color_native_test.c,tests/media_native_test.c}
 packages/lakeport-desktop/windows/{render_d2d.cpp,render_d2d.h,layout_win.h,strings.h,effects_win.h,lakeport_plugin_win.h,svg_d2d.h,text_dwrite.h,lakeport_windows_host.cpp,runtime/lp2_win_msvc_compat.c}
 packages/lakeport-web/host/lakeport.h)
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/{native_text.c,native_text.h,native_text_internal.h,native_style_engine.c,native_style_engine.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/*.{h,c} packages/lakeport-desktop/windows/strings.h)
FILES+=(packages/lakeport-desktop/linux/*.h packages/lakeport-web/host/*.h)
FILES+=(packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h)
cp --parents -- "${FILES[@]}" "$TASK/source/"
mkdir -p "$TASK/source/fixtures"
if [[ -n "$SAMPLE" ]]; then cp -- "$SAMPLE" "$TASK/source/fixtures/sample.lpcss"; FILES+=(fixtures/sample.lpcss); fi
if [[ -n "$MEDIA" ]]; then cp -- "$MEDIA" "$TASK/source/fixtures/media.lpcss"; FILES+=(fixtures/media.lpcss); fi
if [[ -n "$PROBE" ]]; then
  [[ -n "$SAMPLE" ]] || { echo 'A line-height probe requires the actual sample binary' >&2; exit 2; }
  cp -- "$PROBE" "$TASK/source/line-height-probe.c"; FILES+=(line-height-probe.c)
fi
(cd "$TASK/source" && sha256sum "${FILES[@]}") > "$TASK/evidence/source-sha256.txt"
cp "$TASK/evidence/source-sha256.txt" "$TASK/source/source-sha256.txt"
"${SSH[@]}" "mkdir -p '$REMOTE'"
tar -C "$TASK/source" -cf - . | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-number.log"
set -euo pipefail
cd "$W"
df -h .
sha256sum -c source-sha256.txt
WW="$(cygpath -m "$PWD")"; export TEMP="$WW/tmp" TMP="$WW/tmp"; mkdir -p tmp obj
TC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows
CC="$TC/bin/clang.exe"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
KL='C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
F=(--target=x86_64-pc-windows-msvc -O2 -Wall -Wextra -Werror -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t
   -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include
   -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared"
   -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows -I packages/lakeport-web/host
   -I packages/lakeport-desktop/windows/runtime)
"$CC" --version
for src in packages/lakeport-desktop/linux/{lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c; do
    "$CC" "${F[@]}" -std=c11 -c "$src" -o "obj/$(basename "$src" .c).o"
done
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-host/native/json_mini.c -o obj/json_mini.o
SHARED=(obj/json_mini.o obj/lpcss_native.o obj/lp_native_pure.o obj/lp2_wire_native.o obj/lp2_win_msvc_compat.o)
for test in number_math_test color_native_test media_native_test; do
    "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-desktop/linux/tests/$test.c" -o "obj/$test.o"
    "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread "obj/$test.o" "${SHARED[@]}" -L "$KL" -lm -o "$test.exe"
done
printf '%s\n' 'BEGIN scalar math checks'
./number_math_test.exe
printf '%s\n' 'BEGIN colour regression checks'
if [[ -f fixtures/sample.lpcss ]]; then ./color_native_test.exe fixtures/sample.lpcss; else ./color_native_test.exe; fi
printf '%s\n' 'BEGIN media regression checks'
if [[ -f fixtures/media.lpcss ]]; then ./media_native_test.exe fixtures/media.lpcss; else ./media_native_test.exe; fi
for source in render_d2d lakeport_windows_host; do
    "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers \
        -c "packages/lakeport-desktop/windows/$source.cpp" -o "obj/$source.o"
done
if [[ -f line-height-probe.c ]]; then
    "$CC" "${F[@]}" -std=c11 -c line-height-probe.c -o obj/line-height-probe.o
    "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/line-height-probe.o "${SHARED[@]}" -L "$KL" -lm -o line-height-probe.exe
    ./line-height-probe.exe fixtures/sample.lpcss | tee line-height-result.json
    node -e 'const fs=require("fs"),r=JSON.parse(fs.readFileSync("line-height-result.json","utf8"));for(const [key,want] of Object.entries({fontPx:24,lineHeightPx:32,parentFontPx:16,parentLineHeightPx:24})){if(!Number.isFinite(r[key]) || Math.abs(r[key]-want)>.001)throw Error(key+": "+r[key]);}console.log("Actual emitted sample heading/ancestor line-height assertions PASS");'
fi
sha256sum number_math_test.exe color_native_test.exe media_native_test.exe obj/render_d2d.o obj/lakeport_windows_host.o
if [[ -f line-height-probe.exe ]]; then sha256sum line-height-probe.exe line-height-result.json; fi
REMOTE_SH
printf 'Local evidence directory: %s\nRemote snapshot directory: %s\n' "$TASK" "$REMOTE" | tee "$TASK/evidence/directories.txt"
