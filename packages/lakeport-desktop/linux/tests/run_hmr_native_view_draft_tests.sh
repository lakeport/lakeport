#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
TASK=${LAKEPORT_LINUX_HMR_NV_DRAFT_TASK:-$HOME/.cache/lakeport/tasks/hmr-handoff-20261126/linux-hmr-nv-draft}
case "$TASK/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use owned disk task storage' >&2; exit 2;; esac
mkdir -p "$TASK/tmp" "$TASK/work"
export TMPDIR="$TASK/tmp"
export NO_AT_BRIDGE=1
export GSETTINGS_BACKEND=memory

L=packages/lakeport-desktop/linux
N=packages/lakeport-host/native
read -r -a GTK <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"

cat > "$TASK/styles_v1.css" <<'EOF'
.root-box { position: relative; display: flex; flex-direction: column; width: 640px; height: 480px; margin: 0; padding: 0; }
.input-box { width: 280px; height: 32px; }
.notes-box { width: 280px; height: 64px; }
.map-box { position: absolute; left: 16px; top: 24px; width: 200px; height: 120px; }
EOF

cat > "$TASK/styles_v2.css" <<'EOF'
.root-box { position: relative; display: flex; flex-direction: column; width: 640px; height: 480px; margin: 0; padding: 0; }
.input-box { width: 300px; height: 36px; }
.notes-box { width: 300px; height: 72px; }
.map-box { position: absolute; left: 42px; top: 58px; width: 310px; height: 175px; }
EOF

LAKEPORT_CLI="${LAKEPORT_CLI:-packages/lakeport-cli/bin/lakeport}"
if [[ ! -x "$LAKEPORT_CLI" ]]; then
  for cand in \
    /home/ubuntu/.t3/projects/lakeport/packages/lakeport-cli/bin/lakeport \
    /home/ubuntu/.cache/lakeport/tasks/wave2-integration-20261125/cli-out/lakeport \
    /home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/final-cli-io-integration-20261117T1752/lakeport; do
    if [[ -x "$cand" ]]; then
      LAKEPORT_CLI="$cand"
      break
    fi
  done
fi

"$LAKEPORT_CLI" compile-lpcss "$TASK/styles_v1.css" "$TASK/styles_v1.lpcss"
"$LAKEPORT_CLI" compile-lpcss "$TASK/styles_v2.css" "$TASK/styles_v2.lpcss"

run_with_display() {
  if [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
    "$@"
  elif command -v xvfb-run >/dev/null 2>&1; then
    xvfb-run -a "$@"
  else
    "$@"
  fi
}

for mode in plain san; do
  work="$TASK/work/$mode"
  mkdir -p "$work"
  cp "$TASK/styles_v1.lpcss" "$work/bundle.lpcss"
  cp "$TASK/styles_v2.lpcss" "$work/styles_v2.lpcss"

  base_flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -I"$L" -Ipackages/lakeport-web/host)
  if [[ $mode == san ]]; then
    base_flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer)
  fi

  build_mod() {
    local out="$1"; shift
    cc "${base_flags[@]}" -fPIC -shared "$@" "$L/tests/hmr_nv_draft_mock_module.c" "$L/lp2_wire_native.c" -o "$work/$out"
  }

  # Positive generations: Gen0 (noCommit, base 10), Gen1 (noCommit, base 30, zoom 17), Gen2 (commit, base 60, zoom 22)
  build_mod libgen0.so -DHMR_MOD_BASE=10u -DHMR_MOD_GEN_TAG='"gen0"' -DHMR_MOD_ZOOM_STR='"10"' -DHMR_MOD_INPUT_STEP=0
  build_mod libgen1.so -DHMR_MOD_BASE=30u -DHMR_MOD_GEN_TAG='"gen1"' -DHMR_MOD_ZOOM_STR='"17"' -DHMR_MOD_INPUT_STEP=0
  build_mod libgen2.so -DHMR_MOD_BASE=60u -DHMR_MOD_GEN_TAG='"gen2"' -DHMR_MOD_ZOOM_STR='"22"' -DHMR_MOD_INPUT_STEP=1

  # Negative <native-view> candidates
  build_mod libnv_removed.so    -DHMR_MOD_BASE=70u -DHMR_MOD_NV_MODE=1 -DHMR_MOD_INPUT_STEP=1
  build_mod libnv_wrong_type.so -DHMR_MOD_BASE=70u -DHMR_MOD_NV_MODE=2 -DHMR_MOD_INPUT_STEP=1
  build_mod libnv_dup_key.so    -DHMR_MOD_BASE=70u -DHMR_MOD_NV_MODE=3 -DHMR_MOD_INPUT_STEP=1
  build_mod libnv_unkeyed.so    -DHMR_MOD_BASE=70u -DHMR_MOD_NV_MODE=4 -DHMR_MOD_INPUT_STEP=1

  # Negative half-typed draft candidates
  build_mod libdraft_removed.so   -DHMR_MOD_BASE=80u -DHMR_MOD_DRAFT_VARIANT=1 -DHMR_MOD_INPUT_STEP=1
  build_mod libdraft_pw.so        -DHMR_MOD_BASE=80u -DHMR_MOD_DRAFT_VARIANT=2 -DHMR_MOD_INPUT_STEP=1
  build_mod libdraft_ml.so        -DHMR_MOD_BASE=80u -DHMR_MOD_DRAFT_VARIANT=3 -DHMR_MOD_INPUT_STEP=1
  build_mod libdraft_overwrite.so -DHMR_MOD_BASE=80u -DHMR_MOD_DRAFT_VARIANT=0 -DHMR_MOD_INPUT_STEP=2

  cc "${base_flags[@]}" -ffunction-sections -fdata-sections \
    "$L/tests/hmr_native_view_draft_handoff_test.c" \
    "$L/"{lp_native_pure,lpcss_native,layout_native,text_pango_native,lp2_wire_native}.c \
    "$N/"{native_text,native_style_engine,json_mini,dev/module_loader}.c \
    "${GTK[@]}" -Wl,--gc-sections -lm -pthread -ldl \
    -o "$TASK/hmr_nv_draft_test_$mode"

  common_args=(
    "$work"
    "$work/bundle.lpcss" "$work/styles_v2.lpcss"
    "$work/libgen0.so" "$work/libgen1.so" "$work/libgen2.so"
    "$work/libnv_removed.so" "$work/libnv_wrong_type.so" "$work/libnv_dup_key.so" "$work/libnv_unkeyed.so"
    "$work/libdraft_removed.so" "$work/libdraft_pw.so" "$work/libdraft_ml.so" "$work/libdraft_overwrite.so"
  )

  # 1. Headless mode (no gtk_init / FcInit): strict ASan + UBSan + LSan (detect_leaks=1, zero suppressions)
  ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
    "$TASK/hmr_nv_draft_test_$mode" --headless-only "${common_args[@]}" \
    | tee "$TASK/headless_$mode.log"

  # 2. Interactive GTK4 mode under Xvfb (gtk_init initializes process-global Fontconfig/GTK singletons;
  #    matching run_password_accessibility_tests.sh, ASan+UBSan verify memory/UB safety with GSK_RENDERER=cairo)
  GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 \
    ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
    run_with_display "$TASK/hmr_nv_draft_test_$mode" --gtk-only "${common_args[@]}" \
    | tee "$TASK/gtk_$mode.log"
done

echo "PASS linux HMR <native-view> + half-typed draft handoff plain + strict ASan/UBSan/LSan: $TASK"
