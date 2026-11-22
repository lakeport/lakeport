#!/usr/bin/env bash
set -euo pipefail
TASK=${LAKEPORT_WINDOWS_BUDGET_TASK:?Set unique task directory}
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp"
df -h "$TASK"
REMOTE="/c/Users/russell/.cache/lakeport/tasks/windows-transport-budget-$(date -u +%Y%m%dT%H%M%S)-$$"
ssh windows-dev "mkdir -p '$REMOTE'; df -h '$REMOTE'"
FILES=(packages/lakeport-desktop/windows/{effects_win.c,effects_win.h,native_http_buffered_win.h,lakeport_plugin_win.h,native_ws_test.c,native_ws_loopback.js,transport_budget_test.c,transport_budget_loopback.js} packages/lakeport-desktop/linux/*.{c,h} packages/lakeport-host/native/*.{c,h})
sha256sum "${FILES[@]}" > "$TASK/sources.sha256"
tar -cf - "${FILES[@]}" | ssh windows-dev "tar -C '$REMOTE' -xf -"
ssh windows-dev "W='$REMOTE' bash -s" <<'REMOTE' 2>&1 | tee "$TASK/windows.log"
set -euo pipefail
cd "$W"
export TEMP="$(cygpath -w "$PWD")\\tmp" TMP="$TEMP"
mkdir -p tmp
cat > build.cmd <<'BAT'
@echo off
call C:\BuildTools\VC\Auxiliary\Build\vcvars64.bat >nul
set FLAGS=/nologo /std:c11 /O1 /Zi /Gy /MD /D_CRT_SECURE_NO_WARNINGS /Dssize_t=ptrdiff_t /Ipackages/lakeport-desktop/linux /Ipackages/lakeport-desktop/windows
if "%1"=="asan" set FLAGS=%FLAGS% /fsanitize=address
cl %FLAGS% /c packages/lakeport-desktop/linux/lp_native_pure.c packages/lakeport-desktop/linux/lp2_wire_native.c
if errorlevel 1 exit /b 1
cl %FLAGS% packages/lakeport-desktop/windows/transport_budget_test.c lp_native_pure.obj lp2_wire_native.obj /Fe:transport_budget_test.exe /link /OPT:REF winhttp.lib user32.lib
if errorlevel 1 exit /b 1
cl %FLAGS% packages/lakeport-desktop/windows/native_ws_test.c packages/lakeport-desktop/windows/effects_win.c lp_native_pure.obj lp2_wire_native.obj /Fe:native_ws_test.exe /link /OPT:REF winhttp.lib user32.lib
exit /b %errorlevel%
BAT
export PATH="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64:$PATH"
for mode in plain asan;do
 MSYS2_ARG_CONV_EXCL='*' cmd.exe /c "build.cmd $mode"
 node packages/lakeport-desktop/windows/transport_budget_loopback.js "$(cygpath -m "$PWD/transport_budget_test.exe")"
 node packages/lakeport-desktop/windows/native_ws_loopback.js "$(cygpath -m "$PWD/native_ws_test.exe")"
 sha256sum *.exe > "$mode.sha256"
done
REMOTE
printf '%s\n' "$REMOTE" > "$TASK/remote-directory.txt"
