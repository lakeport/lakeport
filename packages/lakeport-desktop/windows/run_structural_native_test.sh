#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_STRUCTURAL_WINDOWS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-structural/windows}"
STRUCTURAL="${1:?usage: run_structural_native_test.sh structural.lpcss tailwind.lpcss pseudo.lpcss}"
TAILWIND="${2:?missing Tailwind binary}"
PSEUDO="${3:?missing pseudo binary}"
mkdir -p "$TASK/tmp" "$TASK/source" "$TASK/evidence";export TMPDIR="$TASK/tmp"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/css-structural-$(date -u +%Y%m%dT%H%M%S)-$$"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
cd "$ROOT"
FILES=(packages/lakeport-desktop/linux/{lpcss_native.c,lpcss_native.h,lp_native_pure.c,lp_native_pure.h,lp2_wire_native.c,lp2_wire_native.h,tests/structural_native_test.c,tests/structural_layout_test.c}
 packages/lakeport-desktop/windows/{render_d2d.cpp,render_d2d.h,layout_win.h,strings.h,effects_win.h,lakeport_plugin_win.h,svg_d2d.h,text_dwrite.cpp,text_dwrite.h,lakeport_windows_host.cpp,runtime/lp2_win_msvc_compat.c}
 packages/lakeport-web/host/lakeport.h)
# New semantic host glue is a transitive source dependency when present.
if [[ -f packages/lakeport-host/native/semantic_props.c ]]; then FILES+=(packages/lakeport-host/native/{semantic_props.c,json_mini.c,json_mini.h}); fi
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/{native_text.c,native_text.h,native_text_internal.h,native_style_engine.c,native_style_engine.h})
FILES+=(packages/lakeport-desktop/linux/{layout_native.c,layout_native.h} packages/lakeport-host/native/*.{h,c} packages/lakeport-desktop/windows/strings.h)
FILES+=(packages/lakeport-desktop/linux/*.h packages/lakeport-web/host/*.h)
FILES+=(packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h)
cp --parents -- "${FILES[@]}" "$TASK/source/"
cp "$STRUCTURAL" "$TASK/source/structural.lpcss";cp "$TAILWIND" "$TASK/source/tailwind.lpcss";cp "$PSEUDO" "$TASK/source/pseudo.lpcss"
(cd "$TASK/source" && sha256sum "${FILES[@]}" structural.lpcss tailwind.lpcss pseudo.lpcss) > "$TASK/evidence/source-sha256.txt"
cp "$TASK/evidence/source-sha256.txt" "$TASK/source/source-sha256.txt"
"${SSH[@]}" "mkdir -p '$REMOTE'"
tar -C "$TASK/source" -cf - . | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-structural.log"
set -euo pipefail
cd "$W";sha256sum -c source-sha256.txt;df -h .
WW="$(cygpath -m "$PWD")";export TEMP="$WW/tmp" TMP="$WW/tmp";mkdir -p tmp obj
TC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows
CC="$TC/bin/clang.exe"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
KL='C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
F=(--target=x86_64-pc-windows-msvc -O2 -Wall -Wextra -Werror -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t
   -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include
   -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared"
   -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows -I packages/lakeport-web/host -I packages/lakeport-desktop/windows/runtime -I obj)
"$CC" --version
for src in packages/lakeport-desktop/linux/{lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c;do
 "$CC" "${F[@]}" -std=c11 -c "$src" -o "obj/$(basename "$src" .c).o"
done
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-host/native/json_mini.c -o obj/json_mini.o
SHARED=(obj/json_mini.o obj/lpcss_native.o obj/lp_native_pure.o obj/lp2_wire_native.o obj/lp2_win_msvc_compat.o)
for test in structural_native_test structural_layout_test;do
 "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-desktop/linux/tests/$test.c" -o "obj/$test.o"
done
"$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/structural_native_test.o "${SHARED[@]}" -L "$KL" -lm -o structural_native_test.exe
./structural_native_test.exe structural.lpcss tailwind.lpcss
"$CC" "${F[@]}" -std=c11 -c packages/lakeport-desktop/linux/layout_native.c -o obj/layout_win.o
for unit in native_text native_style_engine;do "$CC" "${F[@]}" -std=c11 -c "packages/lakeport-host/native/$unit.c" -o "obj/$unit.o";done
for source in render_d2d lakeport_windows_host text_dwrite;do
 "$CC" "${F[@]}" -std=c++17 -fno-exceptions -fno-rtti -Wno-unused-parameter -Wno-missing-field-initializers -c "packages/lakeport-desktop/windows/$source.cpp" -o "obj/$source.o"
done
"$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread obj/structural_layout_test.o obj/layout_win.o obj/native_text.o obj/native_style_engine.o obj/text_dwrite.o "${SHARED[@]}" -L "$KL" -ldwrite -lole32 -luser32 -lm -o structural_layout_test.exe
./structural_layout_test.exe pseudo.lpcss
sha256sum structural_native_test.exe structural_layout_test.exe obj/render_d2d.o obj/lakeport_windows_host.o
REMOTE_SH
printf 'Remote snapshot: %s\n' "$REMOTE" | tee "$TASK/evidence/remote.txt"
