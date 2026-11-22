#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
TASK=${LAKEPORT_CONFIG_TASK:-$HOME/.cache/lakeport/tasks/linux-config-exact}
mkdir -p "$TASK/tmp"; export TMPDIR="$TASK/tmp"
read -r -a GTK <<< "$(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig)"
for mode in plain san; do
 flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -Wno-unused-function -ffunction-sections -fdata-sections -Ipackages/lakeport-web/host)
 if [[ $mode == san ]]; then flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer); fi
 cc "${flags[@]}" packages/lakeport-desktop/linux/tests/host_config_exact_test.c packages/lakeport-host/native/json_mini.c "${GTK[@]}" -Wl,--gc-sections -lm -pthread -o "$TASK/config-$mode"
 ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$TASK/config-$mode"
done
