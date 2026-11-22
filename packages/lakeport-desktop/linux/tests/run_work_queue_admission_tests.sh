#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
TASK=${LAKEPORT_WORK_QUEUE_TEST_TASK:-$HOME/.cache/lakeport/tasks/work-queue-admission}
case "$TASK/" in "$HOME"/.cache/lakeport/tasks/*) ;; *) echo 'Use owned disk task storage' >&2;exit 2;; esac
mkdir -p "$TASK/tmp";export TMPDIR="$TASK/tmp"
L=packages/lakeport-desktop/linux;N=packages/lakeport-host/native
read -r -a GTK <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
for mode in plain san;do
 flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections -Ipackages/lakeport-web/host)
 if [[ $mode == san ]];then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer);fi
 cc "${flags[@]}" "$L/tests/work_queue_admission_test.c" "$L/"{lp_native_pure,lpcss_native,layout_native,text_pango_native,lp2_wire_native}.c "$N/"{native_text,native_style_engine}.c "${GTK[@]}" -Wl,--gc-sections -lm -pthread -o "$TASK/$mode"
 ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/$mode" > "$TASK/$mode.log" 2>&1
done
sha256sum "$L/tests/"work_queue_admission_test.c "$L/lakeport_linux_host.c" "$TASK/"{plain,san} > "$TASK/sha256.txt"
echo "PASS work queue admission plain + ASan/UBSan/leaks: $TASK"
