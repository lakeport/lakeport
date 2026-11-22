#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
T=${LAKEPORT_PANGO_TASK:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/pango-lifetime-closure}
mkdir -p "$T/tmp"
df -h "$T" > "$T/repro-disk.txt"
export TMPDIR="$T/tmp"
read -ra flags <<< "$(pkg-config --cflags --libs fontconfig)"
cc -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer packages/lakeport-desktop/linux/tests/fontconfig_init_leak_repro.c "${flags[@]}" -o "$T/fc-init-repro"
ASAN_OPTIONS=detect_leaks=1 UBSAN_OPTIONS=halt_on_error=1 "$T/fc-init-repro" > "$T/fc-init-repro.log" 2>&1
