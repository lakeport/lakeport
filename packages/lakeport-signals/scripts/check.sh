#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
LEAN_BIN=${LEAN_BIN:-/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin}
export LEAN_BIN
# Disk-only cleanup policy. Never use tmpfs for toolchains, builds, or receipts.
export TMPDIR=/home/ubuntu/.cache/lakeport-signals-tasks
for location in "$LEAN_BIN" "$TMPDIR" "$PWD/.lake" "$PWD/evidence"; do
  case "$location" in /dev/shm|/dev/shm/*) echo 'Refusing shared-memory path' >&2; exit 1;; esac
  resolved=$(realpath -m "$location")
  case "$resolved" in /dev/shm|/dev/shm/*) echo 'Refusing shared-memory symlink target' >&2; exit 1;; esac
done
mkdir -p "$TMPDIR"
export PATH="$LEAN_BIN:$PATH"
export LEAN_PATH="$PWD/.lake/build/lib/lean"
rm -f evidence/check-result.txt
mkdir -p .lake/build/lib/lean/LakeportSignals evidence
test -x "$LEAN_BIN/lean"
"$LEAN_BIN/lean" --version > evidence/toolchain.txt
sha256sum "$LEAN_BIN/lean" > evidence/toolchain-binary-sha256.txt
# Explicit sequential compilation; no downloads or default toolchain mutation.
: > evidence/build.txt
for module in Data Handles Witness Durability Read Examples Activation Graph Semantics Metatheory Fuel GraphExamples; do
  "$LEAN_BIN/lean" -o ".lake/build/lib/lean/LakeportSignals/$module.olean" "LakeportSignals/$module.lean" 2>&1 | tee -a evidence/build.txt
done
"$LEAN_BIN/lean" -o .lake/build/lib/lean/LakeportSignals.olean LakeportSignals.lean 2>&1 | tee -a evidence/build.txt
"$LEAN_BIN/lean" Audit.lean > evidence/axioms.txt
python3 scripts/audit.py
python3 scripts/checker-canaries.py > evidence/checker-canaries.txt
"$LEAN_BIN/lean" Interfaces.lean > evidence/interfaces.txt
python3 scripts/mutants.py > evidence/mutants.txt
"$LEAN_BIN/lean" --run ReferenceMain.lean > evidence/reference-runtime.txt
python3 scripts/reference-mutants.py > evidence/reference-mutants.txt
sha256sum LakeportSignals/*.lean LakeportSignals.lean ReferenceMain.lean Audit.lean Interfaces.lean lakefile.lean lean-toolchain scripts/check.sh scripts/mutants.py scripts/reference-mutants.py scripts/audit.py scripts/checker-canaries.py > evidence/source-sha256.txt
sha256sum .lake/build/lib/lean/LakeportSignals/*.olean .lake/build/lib/lean/LakeportSignals.olean > evidence/artifact-sha256.txt
printf 'PASS: sequential compilation, exact theorem axiom audit, foundation negative controls, reference runtime and mutation oracles.\n' > evidence/check-result.txt
rm -f evidence/reference-status.txt
