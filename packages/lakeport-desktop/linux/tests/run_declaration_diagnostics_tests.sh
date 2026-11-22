#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then
  echo 'Usage: run_declaration_diagnostics_tests.sh compiled-fixture.lpcss' >&2
  exit 2
fi
root_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
task_dir=${LAKEPORT_CSS_DIAGNOSTICS_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-declaration-diagnostics/current}
task_dir=$(realpath -m "$task_dir")
case "$task_dir" in /home/ubuntu/.cache/lakeport/tasks/*) ;; *) echo 'Use an owned disk-backed Lakeport task directory' >&2; exit 2;; esac
fixture=$(realpath "$1")
mkdir -p "$task_dir/tmp" "$task_dir/build" "$task_dir/evidence"
if [[ $(stat -f -c %T "$task_dir") == tmpfs ]]; then
  echo 'Test artifacts require disk-backed storage' >&2
  exit 2
fi
export TMPDIR="$task_dir/tmp"
if [[ "$fixture" != "$task_dir/fixture-input.lpcss" ]]; then
  cp -p -- "$fixture" "$task_dir/fixture-input.lpcss"
fi
linux_source="$task_dir/source/packages/lakeport-desktop/linux"
common_source="$task_dir/source/packages/lakeport-host/native"
mkdir -p "$linux_source/tests" "$common_source"
for name in lpcss_native.c lpcss_native.h lp_native_pure.c lp_native_pure.h lp2_wire_native.c lp2_wire_native.h \
  lp_color_gradient.h lp_color_gradient_impl.h lp_shadow_native.h lp_shadow_native_impl.h lp_css_token_boundary.h; do
  cp -p -- "$root_dir/packages/lakeport-desktop/linux/$name" "$linux_source/$name"
done
cp -p -- "$root_dir/packages/lakeport-host/native/"*.h "$root_dir/packages/lakeport-host/native/"*.c "$common_source/"
for name in css_declaration_diagnostics_test.c declaration_resource_test.c; do
  cp -p -- "$root_dir/packages/lakeport-desktop/linux/tests/$name" "$linux_source/tests/$name"
done
find "$task_dir/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$task_dir/evidence/source-sha256.txt"
sha256sum "$task_dir/fixture-input.lpcss" > "$task_dir/evidence/fixture-sha256.txt"
cc_bin=${CC:-cc}
"$cc_bin" --version > "$task_dir/evidence/compiler.txt"
flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I "$linux_source")
objects=()
for name in lp_native_pure lp2_wire_native lpcss_native; do
  object="$task_dir/build/$name.o"
  "$cc_bin" "${flags[@]}" -c "$linux_source/$name.c" -o "$object"
  objects+=("$object")
done
"$cc_bin" "${flags[@]}" "$linux_source/tests/css_declaration_diagnostics_test.c" "${objects[@]}" -lm -o "$task_dir/build/diagnostics"
"$task_dir/build/diagnostics" "$task_dir/fixture-input.lpcss" > "$task_dir/evidence/diagnostics.tap" 2> "$task_dir/evidence/diagnostics.stderr"
"$task_dir/build/diagnostics" --inventory "$task_dir/fixture-input.lpcss" > "$task_dir/evidence/inventory.json"
"$cc_bin" "${flags[@]}" "$linux_source/tests/declaration_resource_test.c" "${objects[@]}" -Wl,--wrap=realloc -lm -o "$task_dir/build/resources"
"$task_dir/build/resources" > "$task_dir/evidence/resources.tap" 2> "$task_dir/evidence/resources.stderr"
tail -n 1 "$task_dir/evidence/diagnostics.tap"
tail -n 1 "$task_dir/evidence/resources.tap"
echo "Evidence: $task_dir/evidence"
