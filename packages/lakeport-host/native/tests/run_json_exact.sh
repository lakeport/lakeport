#!/bin/sh
set -eu
cd "$(dirname "$0")/../../../.."
TASK=/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/json-exact
mkdir -p "$TASK"
export TMPDIR="$TASK"
df -h "$TASK"
cc -std=c11 -Wall -Wextra -Werror -pedantic packages/lakeport-host/native/tests/json_exact_test.c -o "$TASK/plain"
"$TASK/plain" "$TASK/file.bin"
cc -std=c11 -Wall -Wextra -Werror -pedantic -g -fsanitize=address,undefined -fno-omit-frame-pointer packages/lakeport-host/native/tests/json_exact_test.c -o "$TASK/sanitized"
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/sanitized" "$TASK/file.bin"
