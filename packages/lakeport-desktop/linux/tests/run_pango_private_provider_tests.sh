#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../../.."
T=${LAKEPORT_PANGO_TASK:-/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/pango-lifetime-closure/provider}
mkdir -p "$T/tmp";df -h "$T" > "$T/disk.txt";export TMPDIR="$T/tmp"
mkdir -p "$T/regular" "$T/bold" "$T/invalid"
cp /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf "$T/regular/"
cp /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf "$T/bold/"
printf invalid > "$T/invalid/bad.ttf"
read -ra flags <<< "$(pkg-config --cflags --libs pangocairo pangoft2 fontconfig)"
for mode in plain san;do
 san=();if [[ $mode == san ]];then san=(-fsanitize=address,undefined -fno-omit-frame-pointer);fi
 cc -std=c11 -O1 -g -Wall -Wextra -Werror "${san[@]}" packages/lakeport-desktop/linux/tests/pango_private_provider_test.c packages/lakeport-desktop/linux/{text_pango_native,lpcss_native,lp_native_pure,lp2_wire_native}.c packages/lakeport-host/native/native_text.c "${flags[@]}" -Wl,--wrap=malloc,--wrap=calloc -lm -pthread -o "$T/provider-$mode"
 ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$T/provider-$mode" "$T/regular" "$T/bold" "$T/invalid" > "$T/provider-$mode.log" 2>&1
done
