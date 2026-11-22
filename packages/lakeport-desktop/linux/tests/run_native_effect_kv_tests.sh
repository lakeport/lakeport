#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
TASK=${LAKEPORT_EFFECT_TASK:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/native-effect-outcomes}
case "$TASK" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) exit 2;; esac
mkdir -p "$TASK/tmp"; export TMPDIR="$TASK/tmp"
df -h "$TASK"
RUN=$(mktemp -d "$TASK/kv-run.XXXXXX")
for mode in plain sanitize; do
 flags=(); if [[ $mode == sanitize ]]; then flags=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 for test in native_effect_kv_test native_effect_kv_fault_test; do
  cc -std=c11 -Wall -Wextra -Werror -O1 -g "${flags[@]}" "packages/lakeport-desktop/linux/tests/$test.c" -o "$RUN/$test-$mode"
  "$RUN/$test-$mode" "$RUN/$test-$mode.kv" | tee "$RUN/$test-$mode.log"
 done
done
sha256sum packages/lakeport-desktop/linux/native_effect_kv.h packages/lakeport-desktop/linux/tests/native_effect_kv* "$RUN/"* > "$RUN/SHA256SUMS"
echo "$RUN"
