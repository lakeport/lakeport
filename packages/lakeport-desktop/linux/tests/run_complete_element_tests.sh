#!/usr/bin/env bash
set -euo pipefail
root_dir=$(cd "$(dirname "$0")/../../../.." && pwd)
cache_dir=${XDG_CACHE_HOME:-${HOME:?HOME or XDG_CACHE_HOME required}/.cache}
task_dir=${LAKEPORT_COMPLETE_ELEMENT_TEST_TASK:-$cache_dir/lakeport/tasks/complete-elements}
case "$task_dir" in "$cache_dir"/lakeport/tasks/*) ;; *) echo 'Use an owned Lakeport task cache directory' >&2; exit 2;; esac
mkdir -p "$task_dir/tmp"
if [[ $(stat -f -c %T "$task_dir") == tmpfs ]]; then echo 'Tests require disk-backed storage' >&2; exit 2; fi
export TMPDIR="$task_dir/tmp"
cc_bin=${CC:-cc}
"$cc_bin" --version > "$task_dir/compiler.txt"
for mode in plain sanitizer; do
  flags=(-std=c11 -Wall -Wextra -Werror -O1 -g -fno-omit-frame-pointer)
  if [[ $mode == sanitizer ]]; then flags+=(-fsanitize=address,undefined); fi
  "$cc_bin" "${flags[@]}" "$root_dir/packages/lakeport-host/native/element_value.c" \
    "$root_dir/packages/lakeport-desktop/linux/tests/complete_element_test.c" -o "$task_dir/decoder-$mode"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$task_dir/decoder-$mode" > "$task_dir/decoder-$mode.log" 2>&1
  "$cc_bin" "${flags[@]}" -DLP_WIRE_TEST_HOOKS \
    "$root_dir/packages/lakeport-desktop/linux/lp2_wire_native.c" \
    "$root_dir/packages/lakeport-desktop/linux/tests/complete_mirror_test.c" -o "$task_dir/mirror-$mode"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$task_dir/mirror-$mode" > "$task_dir/mirror-$mode.log" 2>&1
  "$cc_bin" "${flags[@]}" -DLP_WIRE_TEST_HOOKS \
    "$root_dir/packages/lakeport-desktop/linux/lp2_wire_native.c" \
    "$root_dir/packages/lakeport-host/native/web_host.c" \
    "$root_dir/packages/lakeport-desktop/linux/tests/semantic_reply_admission_test.c" \
    -o "$task_dir/semantic-reply-$mode"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$task_dir/semantic-reply-$mode" > "$task_dir/semantic-reply-$mode.log" 2>&1
done
sha256sum "$root_dir/packages/lakeport-host/native/"{data_value.h,element_value.c,element_value.h,semantic_props.c} \
  "$root_dir/packages/lakeport-desktop/linux/"{lp2_wire_native.c,lp2_wire_native.h} \
  "$root_dir/packages/lakeport-host/native/"{web_host.c,web_host.h} \
  "$root_dir/packages/lakeport-desktop/linux/tests/"{complete_element_test.c,complete_element_fixture.h,complete_mirror_test.c,semantic_reply_admission_test.c,run_complete_element_tests.sh} \
  > "$task_dir/source-hashes.txt"
echo "Complete element decoder/mirror: plain and ASan/UBSan passed; evidence $task_dir"
