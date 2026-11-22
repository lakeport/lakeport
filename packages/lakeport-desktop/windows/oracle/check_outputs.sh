#!/usr/bin/env bash
# Validate independently emitted native schemas and the zero-scroll sticky specimen.
set -euo pipefail
EVID="${1:?usage: check_outputs.sh evidence-directory}"
jq -e --slurpfile d "$EVID/windows-oracle-results.json" '
  .engine == "windows-directwrite" and
  (.cases|length) == ($d[0].results|length) and
  ([.cases[] | {key:.id,value:{nodes:.boxes}}]|from_entries) == $d[0].results
' "$EVID/windows-oracle-boxes.json" >/dev/null
jq -e '.results["sticky-zero-scroll"].nodes.header | .y == 0 and .width == 160 and .height == 64' \
  "$EVID/windows-oracle-sticky-result.json" >/dev/null
printf 'native boxes equivalence and zero-scroll sticky geometry: PASS\n'
