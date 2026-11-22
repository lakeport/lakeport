#!/usr/bin/env bash
# Build and execute WebSocket, HTTP/SSE/cancellation and plugin queue tests on windows-dev.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TASK="${LAKEPORT_WINDOWS_WS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/wave2-windows-ws}"
mkdir -p "$TASK"
TASK="$(cd "$TASK" && pwd -P)"
case "$TASK/" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Test storage must be under /home/ubuntu/.cache/lakeport/tasks' >&2; exit 2 ;; esac
df -h "$TASK"
export TMPDIR="$TASK/tmp"
mkdir -p "$TMPDIR" "$TASK/evidence"
REMOTE="/c/Users/russell/Lakeport/wave2-win/ws-test-$(date -u +%Y%m%dT%H%M%S)-$$"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 windows-dev)
"${SSH[@]}" "mkdir -p '$REMOTE'"
FILES=(packages/lakeport-desktop/windows/{effects_win.c,effects_win.h,native_http_buffered_win.h,lakeport_plugin_win.h,native_ws_test.c,native_ws_loopback.js,wave2_effects_test.c,wave2_http_loopback.js,runtime/lp2_win_msvc_compat.c} packages/lakeport-desktop/linux/*.{c,h} packages/lakeport-host/native/*.{c,h} packages/lakeport-desktop/windows/effect_span_test.c)
cd "$ROOT"
sha256sum "${FILES[@]}" > "$TASK/evidence/source-sha256.txt"
tar -cf - "${FILES[@]}" | "${SSH[@]}" "tar -C '$REMOTE' -xmf -"
"${SSH[@]}" "W='$REMOTE' bash -s" <<'REMOTE_SH' 2>&1 | tee "$TASK/evidence/windows-ws.log"
set -euo pipefail
cd "$W"
df -h .
WW="$(cygpath -m "$PWD")"
export TEMP="$WW/tmp" TMP="$WW/tmp"
mkdir -p tmp obj
TC=/c/Users/russell/Lakeport/windows-runtime-435-20261110-a/lean-4.35.0-windows
CC="$TC/bin/clang.exe"
KI='C:/Program Files (x86)/Windows Kits/10/Include/10.0.26100.0'
KL='C:/Program Files (x86)/Windows Kits/10/Lib/10.0.26100.0/um/x64'
F=(--target=x86_64-pc-windows-msvc -O2 -std=c11 -Wall -Wextra -Werror -D_CRT_SECURE_NO_WARNINGS -Dssize_t=ptrdiff_t
   -isystem C:/BuildTools/VC/Tools/MSVC/14.44.35207/include
   -isystem "$KI/ucrt" -isystem "$KI/um" -isystem "$KI/shared"
   -I packages/lakeport-desktop/linux -I packages/lakeport-desktop/windows)
"$CC" --version
for src in packages/lakeport-desktop/windows/effects_win.c packages/lakeport-desktop/windows/runtime/lp2_win_msvc_compat.c packages/lakeport-desktop/linux/{lp_native_pure,lp2_wire_native}.c; do
    "$CC" "${F[@]}" -c "$src" -o "obj/$(basename "$src" .c).o"
done
for test in native_ws_test wave2_effects_test; do
    "$CC" "${F[@]}" -c "packages/lakeport-desktop/windows/$test.c" -o test.o
    "$CC" --target=x86_64-w64-windows-gnu -fuse-ld=lld -static -pthread test.o obj/*.o -L "$KL" -lwinhttp -luser32 -lm -o "$test.exe"
done
node packages/lakeport-desktop/windows/native_ws_loopback.js "$WW/native_ws_test.exe"
node packages/lakeport-desktop/windows/wave2_http_loopback.js "$WW/wave2_effects_test.exe"
sha256sum native_ws_test.exe wave2_effects_test.exe
REMOTE_SH
printf 'Remote test directory: %s\n' "$REMOTE" | tee "$TASK/evidence/remote-directory.txt"
