#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
if [[ $# -lt 2 || $# -gt 4 ]]; then
  echo "Usage: $0 GenericApp-boot.pub bundle.lpcss [animation.lpcss [motion.lpcss]]" >&2
  exit 2
fi
BASE="${LAKEPORT_NATIVE_FRAME_TEST_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/native-frame-ownership}"
RUN="$BASE/run-$(date -u +%Y%m%dT%H%M%S)-$$"
mkdir -p "$RUN/tmp" "$RUN/fixtures"
export TMPDIR="$RUN/tmp"
df -h "$BASE" > "$RUN/disk.txt"
cp -- "$1" "$RUN/fixtures/boot.pub"
cp -- "$2" "$RUN/fixtures/style.lpcss"
ARGS=("$RUN/fixtures/boot.pub" "$RUN/fixtures/style.lpcss")
if [[ $# -ge 3 ]]; then cp -- "$3" "$RUN/fixtures/animation.lpcss"; ARGS+=("$RUN/fixtures/animation.lpcss"); fi
if [[ $# == 4 ]]; then cp -- "$4" "$RUN/fixtures/motion.lpcss"; ARGS+=("$RUN/fixtures/motion.lpcss"); fi
python3 - "$ROOT" "$RUN" <<'PY'
from pathlib import Path
import sys,shutil,json,hashlib,os
repo,task=map(Path,sys.argv[1:]); hashes={}
for prefix in ['packages/lakeport-desktop/linux','packages/lakeport-desktop/linux/tests','packages/lakeport-host/native','packages/lakeport-host/tests']:
    for source in (repo/prefix).glob('*'):
        if source.suffix not in ['.c','.h']:continue
        dest=task/'source'/source.relative_to(repo);dest.parent.mkdir(parents=True,exist_ok=True)
        dest.write_bytes(source.read_bytes());hashes[str(source.relative_to(repo))]=hashlib.sha256(dest.read_bytes()).hexdigest()
snapshot=os.environ.get('LAKEPORT_CSS_SOURCE_SNAPSHOT')
if snapshot:
    for name in ['lpcss_native.c','lpcss_native.h','lp_color_gradient_impl.h']:
        rel=Path('packages/lakeport-desktop/linux')/name
        data=(Path(snapshot)/rel).read_bytes()
        (task/'source'/rel).write_bytes(data);hashes[str(rel)]=hashlib.sha256(data).hexdigest()
    (task/'css-snapshot.txt').write_text(snapshot+'\n')
(task/'source-sha256.json').write_text(json.dumps(hashes,indent=2)+'\n')
PY
FLAGS=(-std=c11 -O1 -g -Wall -Wextra -Werror -pthread)
MODE=production
if [[ "${LAKEPORT_CSS_AUDIT_TEST_MODE:-0}" == 1 ]]; then
  MODE=explicit-css-audit-test
  FLAGS+=(-DLP_CSS_CHECKED_ALLOCATION_TEST -DLP_CSS_CHECKED_ANIMATION_TEST)
fi
printf '%s\n' "$MODE" > "$RUN/mode.txt"
L="$RUN/source/packages/lakeport-desktop/linux"
N="$RUN/source/packages/lakeport-host/native"
T="$RUN/source/packages/lakeport-host/tests"
SOURCES=("$T/native_frame_lifetime_test.c" "$N/native_text.c" "$L/layout_native.c" "$L/lpcss_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c")
"${CC:-cc}" "${FLAGS[@]}" "${SOURCES[@]}" -Wl,--wrap=lpcss_animation_sample_checked -lm -o "$RUN/plain" > "$RUN/plain-build.log" 2>&1
"$RUN/plain" "${ARGS[@]}" > "$RUN/plain.log" 2>&1
"${CC:-cc}" "${FLAGS[@]}" -fsanitize=address,undefined "${SOURCES[@]}" -Wl,--wrap=lpcss_animation_sample_checked -lm -o "$RUN/sanitized" > "$RUN/sanitized-build.log" 2>&1
ASAN_OPTIONS=detect_leaks=1 "$RUN/sanitized" "${ARGS[@]}" > "$RUN/sanitized.log" 2>&1
sha256sum "$RUN/plain" "$RUN/sanitized" "${ARGS[@]}" > "$RUN/artifact-sha256.txt"
printf 'PASS owning-frame plain + ASan/UBSan (%s); evidence %s\n' "$MODE" "$RUN"
