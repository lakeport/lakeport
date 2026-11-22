#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
task=${LAKEPORT_WEB_CODEC_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/web-canonical-codecs-final}
mkdir -p "$task/tmp"
export TMPDIR="$task/tmp"
sources=(packages/lakeport-host/native/web_codec.c packages/lakeport-desktop/linux/lp2_wire_native.c packages/lakeport-host/native/json_mini.c)
for test in web_codec web_codec_values; do
 extra=()
 if [ "$test" = web_codec_values ]; then extra=(packages/lakeport-host/native/web_codec_values.c); fi
 "${CC:-gcc}" -std=c11 -Wall -Wextra -Werror -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer "packages/lakeport-cli/tests/${test}_c_test.c" "${extra[@]}" "${sources[@]}" -o "$task/$test-san"
 ASAN_OPTIONS=detect_leaks=1 "$task/$test-san"
done
