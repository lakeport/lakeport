#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
TASK=${LAKEPORT_WINDOWS_PAINT_TASK:-$HOME/.cache/lakeport/tasks/pre-release-unfreeze/windows-current-app-paint}
mkdir -p "$TASK/tmp";export TMPDIR="$TASK/tmp"
[[ $(df -Pk "$TASK" | awk 'NR==2{print $4}') -gt 1048576 ]]
REMOTE=${LAKEPORT_WINDOWS_PAINT_REMOTE:-/c/Users/russell/.cache/lakeport/tasks/windows-current-app-paint/src}
cd "$ROOT"
LAKEPORT_BIN="${LAKEPORT_CLI:-packages/lakeport-cli/bin/lakeport}"
if [[ ! -x "$LAKEPORT_BIN" ]]; then LAKEPORT_BIN="$(command -v lakeport)"; fi
"$LAKEPORT_BIN" compile-lpcss packages/lakeport-host/tests/fixtures/frame-motion.css "$TASK/motion.lpcss"
FILES=(packages/lakeport-desktop/windows/*.{h,cpp,c,inc} packages/lakeport-desktop/windows/host/* packages/lakeport-desktop/windows/frame_motion_msvc.sh packages/lakeport-desktop/linux/*.h packages/lakeport-desktop/linux/{layout_native,lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-desktop/linux/tests/{layout_canonical_fixture,complete_element_fixture}.h packages/lakeport-host/native/*.{h,c} packages/lakeport-host/native/dev/*.h packages/lakeport-web/host/*.h)
sha256sum "${FILES[@]}" packages/lakeport-host/tests/fixtures/frame-motion.css "$TASK/motion.lpcss" > "$TASK/paint-sources.sha256"
ssh -o BatchMode=yes windows-dev "mkdir -p '$REMOTE'"
tar -cf - "${FILES[@]}" | ssh -o BatchMode=yes windows-dev "cd '$REMOTE';tar xf -"
cat "$TASK/motion.lpcss" | ssh -o BatchMode=yes windows-dev "cat > '$REMOTE/style.lpcss'"
for mode in plain asan;do
 ssh -o BatchMode=yes windows-dev "bash '$REMOTE/packages/lakeport-desktop/windows/frame_motion_msvc.sh' '$REMOTE' '$mode'" > "$TASK/paint-$mode.log" 2>&1
 ssh -o BatchMode=yes windows-dev "cd '$REMOTE';sha256sum frame_motion_paint_test.exe obj/*.obj" > "$TASK/paint-$mode.sha256"
done
