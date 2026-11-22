#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TASK="${LAKEPORT_MEDIA_TEST_DIR:-/home/ubuntu/.cache/lakeport/tasks/css-media-v2}"
export TMPDIR="$TASK/tmp" XDG_CACHE_HOME="$TASK/cache"
mkdir -p "$TMPDIR" "$TASK/build" "$TASK/evidence" "$XDG_CACHE_HOME"
L="$ROOT/packages/lakeport-desktop/linux"
sed -n '/^static uint32_t gtk_media_environment(void) {/,/^static void gtk_refresh_media_environment(/p' "$L/lakeport_linux_host.c" | sed '$d' > "$TASK/build/media_environment.inc"
read -r -a GTK_FLAGS <<< "$(pkg-config --cflags --libs gtk4)"
"${CC:-gcc}" -std=c11 -O1 -g -Wall -Wextra -Werror -I "$TASK/build" \
    "$L/tests/media_gtk_environment_test.c" "${GTK_FLAGS[@]}" -o "$TASK/build/media_gtk_environment_test"
xvfb-run -a "$TASK/build/media_gtk_environment_test" | tee "$TASK/evidence/gtk-media.log"
