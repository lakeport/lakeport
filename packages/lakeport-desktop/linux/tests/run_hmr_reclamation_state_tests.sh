#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
TASK=${LAKEPORT_LINUX_HMR_TEST_TASK:-$HOME/.cache/lakeport/tasks/runtime-bugs-hmr/linux-hmr-soak}
case "$TASK/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use owned disk task storage' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/work"
export TMPDIR="$TASK/tmp"

L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
read -r -a GTK <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

for mode in plain san; do
  work="$TASK/work/$mode"
  mkdir -p "$work"
  packages/lakeport-cli/bin/lakeport compile-lpcss packages/lakeport-host/tests/fixtures/frame-motion.css "$work/bundle.lpcss"
  base_flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -I"$L" -Ipackages/lakeport-web/host)
  if [[ $mode == san ]]; then
    base_flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer)
  fi

  # Build real dynamic shared objects (.so) for gen_a, gen_b, and failing gen_bad
  cc "${base_flags[@]}" -fPIC -shared -DHMR_GEN_ID=0 "$L/tests/hmr_mock_module.c" "$L/lp2_wire_native.c" -o "$work/libhmr_gen_a.so"
  cc "${base_flags[@]}" -fPIC -shared -DHMR_GEN_ID=1 "$L/tests/hmr_mock_module.c" "$L/lp2_wire_native.c" -o "$work/libhmr_gen_b.so"
  cc "${base_flags[@]}" -fPIC -shared -DHMR_GEN_ID=1 -DHMR_GEN_FAIL=1 "$L/tests/hmr_mock_module.c" "$L/lp2_wire_native.c" -o "$work/libhmr_gen_bad.so"

  # Build host HMR test binary linking module_loader.c + native runtime sources
  cc "${base_flags[@]}" -ffunction-sections -fdata-sections \
    "$L/tests/hmr_reclamation_state_test.c" \
    "$L/"{lp_native_pure,lpcss_native,layout_native,text_pango_native,lp2_wire_native}.c \
    "$N/"{native_text,native_style_engine,json_mini,dev/module_loader}.c \
    "${GTK[@]}" -Wl,--gc-sections -lm -pthread -ldl \
    -o "$TASK/hmr_test_$mode"

  ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
    "$TASK/hmr_test_$mode" \
    "$work/libhmr_gen_a.so" "$work/libhmr_gen_b.so" "$work/libhmr_gen_bad.so" "$work" \
    | tee "$TASK/$mode.log"
done
echo "PASS linux HMR reclamation + state handoff plain + strict ASan/UBSan/LSan (zero suppressions): $TASK"
