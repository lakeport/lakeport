#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
TASK=${LAKEPORT_WINDOWS_FRAME_TASK:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/windows-frame-closure}
FIXTURE="${1:?compiled LPCSS fixture required}"
mkdir -p "$TASK/tmp";export TMPDIR="$TASK/tmp"
[[ $(df -Pk "$TASK" | awk 'NR==2{print $4}') -gt 1048576 ]]
REMOTE=${LAKEPORT_WINDOWS_FRAME_REMOTE:-/c/Users/russell/.cache/lakeport/tasks/windows-runtime-final}
cd "$ROOT"
FILES=(packages/lakeport-desktop/windows/*.{h,cpp,inc} packages/lakeport-desktop/windows/host/* packages/lakeport-desktop/windows/plugin_instances_test.c packages/lakeport-desktop/windows/effects_win.c packages/lakeport-desktop/windows/runtime_fixture.c packages/lakeport-desktop/windows/owning_frame_dwrite_test.c packages/lakeport-desktop/windows/command_admission_msvc.sh packages/lakeport-desktop/linux/*.h packages/lakeport-desktop/linux/{layout_native,lpcss_native,lp2_wire_native,lp_native_pure}.c packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h packages/lakeport-host/native/*.{h,c} packages/lakeport-host/native/dev/*.h packages/lakeport-web/host/*.h)
sha256sum "${FILES[@]}" "$FIXTURE" > "$TASK/sources.sha256"
ssh -o BatchMode=yes windows-dev "mkdir -p '$REMOTE/src'; df -h /c"
tar -cf - "${FILES[@]}" | ssh -o BatchMode=yes windows-dev "cd '$REMOTE/src';tar xf -"
cat "$FIXTURE" | ssh -o BatchMode=yes windows-dev "cat > '$REMOTE/src/style.lpcss'"
for mode in plain asan;do
 ssh -o BatchMode=yes windows-dev "bash '$REMOTE/src/packages/lakeport-desktop/windows/command_admission_msvc.sh' '$REMOTE/src' '$mode'" > "$TASK/msvc-$mode.log" 2>&1
 ssh -o BatchMode=yes windows-dev "cd '$REMOTE/src';sha256sum owning_frame_dwrite_test.exe owning_host_frame_test.exe released_command_transaction_test.exe plugin_instances_test.exe obj/*.obj" > "$TASK/msvc-$mode.sha256"
done
