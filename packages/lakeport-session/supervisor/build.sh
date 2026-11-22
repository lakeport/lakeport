#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec 8>/dev/shm/lakeport-pure-compile.lock
flock 8
exec 9>supervisor/build.lock
flock 9
lean_bin=/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean
mkdir -p '/home/ubuntu/.cache/lakeport/tasks/supervisor/scratch'
build_dir=$(mktemp -d /home/ubuntu/.cache/lakeport/tasks/supervisor/scratch/supervisor.XXXXXX)
trap 'rm -rf "$build_dir"' EXIT
mkdir -p "$build_dir/LakeportSession/Supervisor"
cp LakeportSession/Ids.lean LakeportSession/Broker.lean LakeportSession/Proofs.lean "$build_dir/LakeportSession/"
cp LakeportSession/Supervisor/*.lean "$build_dir/LakeportSession/Supervisor/"
cd "$build_dir"
export LEAN_PATH="$build_dir"
export TMPDIR="$build_dir" TEMP="$build_dir" TMP="$build_dir"
for module in Ids Broker Proofs Supervisor/Types Supervisor/Targets Supervisor/Kernel Supervisor/TargetPolicy Supervisor/Proofs Supervisor/CallProgress Supervisor/Acknowledgments Supervisor/RemountHealth Supervisor/ReleaseCausality Supervisor/Fixtures Supervisor/Witnesses Supervisor/BrokerLifecycle Supervisor/ReservationCapacity Supervisor/BrokerCredits Supervisor/JournalEmbedding Supervisor/OwnerBatch Supervisor/SupervisorReservation Supervisor/ReservationAvailability Supervisor/CopyInvariant Supervisor/ActivationAdequacy Supervisor/PausedInvariant Supervisor/PauseFrame Supervisor/ValidationOrigin Supervisor/DispositionDomain Supervisor/PreCut Supervisor/CheckpointLineage Supervisor/CheckpointHealth Supervisor/ActivationAdmission Supervisor/CutInvalidation Supervisor/SealProvenance Supervisor/CandidateSeed Supervisor/CutControl Supervisor/CutCalls Supervisor/Stage2Fixtures Supervisor/Stage2Witnesses; do
  "$lean_bin" -j1 -o "$build_dir/LakeportSession/$module.olean" "LakeportSession/$module.lean"
done
"$lean_bin" -j1 --run LakeportSession/Supervisor/Fixtures.lean
cat > Stage2ModelRun.lean <<'EOF'
import LakeportSession.Supervisor.Stage2Fixtures
def main : IO Unit := LakeportSession.Supervisor.Stage2Fixtures.run
EOF
"$lean_bin" -j1 --run Stage2ModelRun.lean
