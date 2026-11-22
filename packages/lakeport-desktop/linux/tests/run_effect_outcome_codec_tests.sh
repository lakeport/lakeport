#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_EFFECT_CODEC_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/effect-outcome-codec}"
mkdir -p "$TASK/tmp"
export TMPDIR="$TASK/tmp"
cd "$ROOT"
if [[ -z "${LEAN_BIN:-}" ]]; then
  if command -v lean >/dev/null 2>&1; then LEAN_BIN=lean
  elif [[ -f "$ROOT/.lakeport/toolchain.json" ]]; then
    LEAN_BIN="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("leanTcDir",""))' "$ROOT/.lakeport/toolchain.json")/bin/lean"
  fi
fi
if [[ -z "${LAKEPORT_EFFECT_LEAN_LIB:-}" && -f "$ROOT/.lakeport/toolchain.json" ]]; then
  OLEAN_BASE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("oleanBaseSource",""))' "$ROOT/.lakeport/toolchain.json")"
  LAKEPORT_EFFECT_LEAN_LIB="$TASK/lean-lib"
  mkdir -p "$LAKEPORT_EFFECT_LEAN_LIB/LakeportEffects"
  flock /dev/shm/lakeport-pure-compile.lock flock /tmp/lakeport-lean-build.lock env LEAN_PATH="$LAKEPORT_EFFECT_LEAN_LIB:$OLEAN_BASE" \
    "$LEAN_BIN" -j1 -o "$LAKEPORT_EFFECT_LEAN_LIB/LakeportEffects/Types.olean" packages/lakeport-effects/src/LakeportEffects/Types.lean
  flock /dev/shm/lakeport-pure-compile.lock flock /tmp/lakeport-lean-build.lock env LEAN_PATH="$LAKEPORT_EFFECT_LEAN_LIB:$OLEAN_BASE" \
    "$LEAN_BIN" -j1 -o "$LAKEPORT_EFFECT_LEAN_LIB/LakeportEffects/Codec.olean" packages/lakeport-effects/src/LakeportEffects/Codec.lean
  export LEAN_PATH="$LAKEPORT_EFFECT_LEAN_LIB:$OLEAN_BASE"
else
  : "${LAKEPORT_EFFECT_LEAN_LIB:?Set LAKEPORT_EFFECT_LEAN_LIB to the freshly checked Lean library}"
  export LEAN_PATH="$LAKEPORT_EFFECT_LEAN_LIB"
fi
flock /dev/shm/lakeport-pure-compile.lock flock /tmp/lakeport-lean-build.lock "${LEAN_BIN:-lean}" --run packages/lakeport-effects/tests/OutcomeCodecVectors.lean > "$TASK/vectors.txt"
L=packages/lakeport-desktop/linux
for mode in plain sanitized; do
  flags=(-std=c11 -O1 -g -Wall -Wextra -Werror)
  if [[ "$mode" == sanitized ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
  "${CC:-cc}" "${flags[@]}" -MMD -MP "$L/tests/effect_outcome_codec_test.c" "$L/lp2_wire_native.c" -o "$TASK/$mode"
  ASAN_OPTIONS=detect_leaks=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/$mode" "$TASK/vectors.txt" > "$TASK/$mode.log" 2>&1
done
python3 - "$ROOT" "$TASK" "$LAKEPORT_EFFECT_LEAN_LIB" <<'PY'
from pathlib import Path
import hashlib,json,sys
root,task,lib=map(Path,sys.argv[1:])
files=[root/'packages/lakeport-effects/tests/OutcomeCodecVectors.lean',root/'packages/lakeport-desktop/linux/tests/effect_outcome_codec_test.c',root/'packages/lakeport-desktop/linux/tests/run_effect_outcome_codec_tests.sh']
files+=list((root/'packages/lakeport-host/native').glob('*.[ch]'))
files+=list((root/'packages/lakeport-desktop/linux').glob('*.[ch]'))
files+=list(lib.rglob('*.olean'))
files+=[task/name for name in ['vectors.txt','plain','sanitized','plain.log','sanitized.log']]
subject={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
(task/'receipt.json').write_text(json.dumps({'scope':'23 actual Lean effect completion byte vectors, malformed status/body/span refusal; plain and ASan/UBSan, leak detection. Compound HTTP payload semantics remain Lean-admitted. Not a platform/world acceptance proof.','sha256':subject},indent=2)+'\n')
PY
cat "$TASK/plain.log" "$TASK/sanitized.log"
