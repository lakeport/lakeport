#!/usr/bin/env bash
# Lakeport Desktop (Windows) — build + run the 4th headless layout oracle ("windows-directwrite")
#
# Pure bash, run from Linux. Steps:
#   1. snapshot the suite (cases.json + reference oracle results) into a disk-backed task dir;
#   2. precompile every case's cssFile to .lpcss with the repo's Lean compiler
#      (`packages/lakeport-cli/bin/lakeport compile-lpcss`), content-addressed cache, and write
#      evidence/windows-oracle-lpcss-manifest.json (css/lpcss sha256 + compiler warnings);
#   3. stage sources (windows/*, linux/{lpcss,lp2_wire,lp_native_pure}_native — compiled UNMODIFIED),
#      bundled fonts, cases and .lpcss to windows-dev over `ssh -o BatchMode=yes` (tar stream);
#   4. build windows_layout_oracle.exe on windows-dev with MSVC cl.exe + Windows SDK (dwrite.lib);
#   5. run it, copy the result back to evidence/windows-oracle-results.json;
#   6. build the C comparator locally and write evidence/windows-oracle-report.{json,md} plus
#      evidence/windows-oracle-build-receipt.json.
#
# Usage: packages/lakeport-desktop/windows/build_windows_oracle.sh [--skip-remote] [--skip-compare]
# Env overrides: LAKEPORT_TASK_DIR, LAKEPORT_WIN_HOST, LAKEPORT_WIN_DIR, LAKEPORT_ORACLE_SUITE_DIR
#
# Never writes to /dev/shm. Never touches any host other than $LAKEPORT_WIN_HOST (default windows-dev).
set -euo pipefail

WIN_DIR_LOCAL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESK="$(cd "$WIN_DIR_LOCAL/.." && pwd)"
REPO="$(cd "$DESK/../.." && pwd)"
SUITE_DIR="${LAKEPORT_ORACLE_SUITE_DIR:-$REPO/examples/css-conformance-gallery/oracle}"
TASK="${LAKEPORT_TASK_DIR:-/home/ubuntu/.cache/lakeport/tasks/wave2-thread2/2c}"
HOST="${LAKEPORT_WIN_HOST:-windows-dev}"
[[ "$HOST" == windows-dev ]] || { echo "only windows-dev is authorized for this build" >&2; exit 2; }
RDIR="${LAKEPORT_WIN_DIR:-/c/Users/russell/Lakeport/wave2-win/2c/oracle}"
LAKEPORT_BIN="$REPO/packages/lakeport-cli/bin/lakeport"
EVID="$DESK/evidence"
MSVC_BIN="/c/BuildTools/VC/Tools/MSVC/14.44.35207/bin/Hostx64/x64"
SKIP_REMOTE=0
SKIP_COMPARE=0
for a in "$@"; do
  case "$a" in
    --skip-remote) SKIP_REMOTE=1 ;;
    --skip-compare) SKIP_COMPARE=1 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

case "$TASK" in /dev/shm*) echo "refusing /dev/shm task dir" >&2; exit 2 ;; esac
export TMPDIR="$TASK/tmp"
mkdir -p "$TASK/tmp" "$TASK/run" "$TASK/lpcss-cache" "$TASK/bin" "$EVID"
FREE_KB=$(df -Pk "$TASK" | awk 'NR==2 {print $4}')
if [ "$FREE_KB" -lt 2097152 ]; then echo "less than 2 GiB free under $TASK ($FREE_KB KiB)" >&2; exit 2; fi

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 "$HOST")
RUN="$TASK/run"
STAGE="$RUN/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE/src/windows/oracle" "$STAGE/src/linux" "$STAGE/fonts" "$STAGE/lpcss" "$RUN/suite"
log() { printf '[build_windows_oracle] %s\n' "$*" >&2; }
sha() { sha256sum "$1" | awk '{print $1}'; }

# ---- 1. suite snapshot ------------------------------------------------------------------------
cp "$SUITE_DIR/cases.json" "$RUN/suite/cases.json"
for e in chromium apple android; do
  if [ -f "$SUITE_DIR/$e-results.json" ]; then cp -p "$SUITE_DIR/$e-results.json" "$RUN/suite/$e-results.json"; fi
done
CASES_SHA=$(sha "$RUN/suite/cases.json")
CASE_COUNT=$(jq '.cases | length' "$RUN/suite/cases.json")
log "suite snapshot: $CASE_COUNT cases (sha256 $CASES_SHA)"

# ---- 2. .lpcss precompile (Lean compiler, content-addressed cache) ------------------------------
[ -x "$LAKEPORT_BIN" ] || { echo "missing Lean CSS compiler $LAKEPORT_BIN" >&2; exit 1; }
COMPILER_SHA=$(sha "$LAKEPORT_BIN")
MAN_TSV="$RUN/lpcss-manifest.tsv"
: > "$MAN_TSV"
FAIL_COUNT=0
jq -r '.cases[] | [.id, .cssFile, (.css | @base64)] | @tsv' "$RUN/suite/cases.json" |
while IFS=$'\t' read -r cid cssfile css_b64; do
  src="$SUITE_DIR/$cssfile"
  inline_match=false
  if [ -f "$src" ]; then
    # cssFile = one leading "/* id: description */" comment line + the inline css text
    if cmp -s <(printf '%s' "$css_b64" | base64 -d) <(tail -n +2 "$src"); then inline_match=true; fi
    css_sha=$(sha "$src")
    key="${css_sha}-${COMPILER_SHA:0:16}"
    if [ ! -f "$TASK/lpcss-cache/$key.lpcss" ]; then
      if "$LAKEPORT_BIN" compile-lpcss "$src" "$TASK/lpcss-cache/$key.tmp" > "$TASK/lpcss-cache/$key.log" 2>&1; then
        mv "$TASK/lpcss-cache/$key.tmp" "$TASK/lpcss-cache/$key.lpcss"
      else
        rm -f "$TASK/lpcss-cache/$key.tmp"
      fi
    fi
    if [ -f "$TASK/lpcss-cache/$key.lpcss" ]; then
      cp "$TASK/lpcss-cache/$key.lpcss" "$STAGE/lpcss/$cid.lpcss"
      lp_sha=$(sha "$STAGE/lpcss/$cid.lpcss")
      status=compiled
    else
      lp_sha=""
      status=compile_failed
    fi
    warn=$(grep -h 'warning' "$TASK/lpcss-cache/$key.log" 2>/dev/null | sed 's/^lpcss-compile: warning: //' | tr '\t' ' ' | paste -sd '|' - || true)
  else
    css_sha=""; lp_sha=""; status=missing_css_file; warn=""
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$cid" "$cssfile" "$css_sha" "$lp_sha" "$status" "$inline_match" "$warn" >> "$MAN_TSV"
done
COMPILED=$(awk -F'\t' '$5=="compiled"' "$MAN_TSV" | wc -l)
WARNED=$(awk -F'\t' '$7!=""' "$MAN_TSV" | wc -l)
MISMATCH=$(awk -F'\t' '$6!="true"' "$MAN_TSV" | wc -l)
log "lpcss: $COMPILED/$CASE_COUNT compiled, $WARNED with compiler warnings (skipped features), $MISMATCH inline-css/cssFile mismatches"
jq -R -s --arg compiler "packages/lakeport-cli/bin/lakeport compile-lpcss" --arg csha "$COMPILER_SHA" \
   --arg cases_sha "$CASES_SHA" '
  { schema: "lakeport-windows-oracle-lpcss-manifest/1",
    compiler: { command: $compiler, sha256: $csha },
    casesSha256: $cases_sha,
    cases: (split("\n") | map(select(length > 0) | split("\t") |
      { id: .[0], cssFile: .[1], cssSha256: .[2], lpcssSha256: .[3], status: .[4],
        inlineCssMatchesCssFile: (.[5] == "true"),
        compilerWarnings: (if (.[6] // "") == "" then [] else (.[6] | split("|")) end) })) }' \
   "$MAN_TSV" > "$EVID/windows-oracle-lpcss-manifest.json"

# ---- 3. stage sources + fonts --------------------------------------------------------------------
for f in layout_win.h strings.h text_dwrite.h text_dwrite.cpp oracle_main.c; do cp "$WIN_DIR_LOCAL/$f" "$STAGE/src/windows/"; done
cp "$WIN_DIR_LOCAL/oracle/json_mini.h" "$WIN_DIR_LOCAL/oracle/json_mini.c" "$STAGE/src/windows/oracle/"
for f in layout_native.c "$DESK/linux/"*.h lpcss_native.c lp2_wire_native.c lp_native_pure.c; do
  cp "$DESK/linux/${f##*/}" "$STAGE/src/linux/"
done
mkdir -p "$STAGE/src/lakeport-desktop" "$STAGE/src/lakeport-host/native"
cp -p "$REPO/packages/lakeport-host/native/"*.[ch] "$STAGE/src/lakeport-host/native/"
mv "$STAGE/src/linux" "$STAGE/src/lakeport-desktop/linux"
ln -s lakeport-desktop/linux "$STAGE/src/linux"
mv "$STAGE/src/windows" "$STAGE/src/lakeport-desktop/windows"
ln -s lakeport-desktop/windows "$STAGE/src/windows"
mkdir -p "$STAGE/src/lakeport-desktop/linux/tests"
cp "$DESK/linux/tests/layout_canonical_fixture.h" "$DESK/linux/tests/complete_element_fixture.h" "$STAGE/src/lakeport-desktop/linux/tests/"
# Font lock: W3C Ahem = the exact file the Chromium oracle embeds; LakeportSans/Inter = packages/lakeport-style
cp "$REPO/examples/css-conformance-gallery/assets/fonts/Ahem.ttf" "$STAGE/fonts/"
for f in LakeportSans-Regular LakeportSans-Bold Inter-Regular Inter-Bold; do
  cp "$REPO/packages/lakeport-style/fonts/$f.ttf" "$STAGE/fonts/"
done
cp "$RUN/suite/cases.json" "$STAGE/cases.json"
SRC_JSON=$(cd "$STAGE/src" && find . -type f | sort | while read -r f; do printf '{"path":"%s","sha256":"%s"}\n' "${f#./}" "$(sha "$f")"; done | jq -s .)
FONT_JSON=$(cd "$STAGE/fonts" && for f in *.ttf; do printf '{"file":"%s","sha256":"%s"}\n' "$f" "$(sha "$f")"; done | jq -s .)
LAYOUT_PORT_SHA=$(sha "$DESK/linux/layout_native.c")

RESULT="$EVID/windows-oracle-results.json"
if [ "$SKIP_REMOTE" -eq 0 ]; then
  # ---- 4. remote build -------------------------------------------------------------------------
  log "staging to $HOST:$RDIR"
  "${SSH[@]}" "rm -rf '$RDIR' && mkdir -p '$RDIR'"
  (cd "$STAGE" && tar cf - src fonts lpcss cases.json) | "${SSH[@]}" "cd '$RDIR' && tar xf -"
  log "building windows_layout_oracle.exe (MSVC)"
  set +e
  "${SSH[@]}" "cd '$RDIR' && mkdir -p obj && cd obj && rm -f oracle_json_mini.obj && \
    cl -nologo -experimental:c11atomics -std:c11 -O2 -W3 -Dssize_t=ptrdiff_t -D_CRT_SECURE_NO_WARNINGS -I../src/lakeport-desktop/linux -I../src/lakeport-desktop/windows -c \
      ../src/lakeport-desktop/linux/layout_native.c ../src/lakeport-host/native/native_text.c ../src/lakeport-host/native/native_style_engine.c ../src/lakeport-desktop/windows/oracle_main.c \
      ../src/lakeport-desktop/linux/lpcss_native.c ../src/lakeport-desktop/linux/lp2_wire_native.c ../src/lakeport-desktop/linux/lp_native_pure.c && \
    cl -nologo -std:c11 -D_CRT_SECURE_NO_WARNINGS -I../src/lakeport-desktop/linux -c ../src/lakeport-host/native/json_mini.c -Focore_json_mini.obj && \
    cl -nologo -std:c++17 -EHsc -O2 -W3 -D_CRT_SECURE_NO_WARNINGS -I../src/lakeport-desktop/linux -I../src/lakeport-desktop/windows -c ../src/lakeport-desktop/windows/text_dwrite.cpp && \
    '$MSVC_BIN/link.exe' -nologo -out:../windows_layout_oracle.exe *.obj dwrite.lib" > "$RUN/remote-build.log" 2>&1
  BUILD_RC=$?
  set -e
  grep -E 'error|warning' "$RUN/remote-build.log" | head -40 >&2 || true
  if [ "$BUILD_RC" -ne 0 ]; then echo "remote build failed (rc=$BUILD_RC), see $RUN/remote-build.log" >&2; exit 1; fi

  # ---- 5. run ----------------------------------------------------------------------------------
  log "running oracle on $HOST"
  set +e
  "${SSH[@]}" "cd '$RDIR' && ./windows_layout_oracle.exe --cases cases.json --fonts fonts --lpcss-dir lpcss \
      --suite-sha256 '$CASES_SHA' --out oracle-windows.json --fonts-report fonts-report.txt" > "$RUN/remote-run.log" 2>&1
  RUN_RC=$?
  set -e
  tail -12 "$RUN/remote-run.log" >&2
  mkdir -p "$RUN/fetched"
  "${SSH[@]}" "cd '$RDIR' && tar cf - oracle-windows.json fonts-report.txt windows_layout_oracle.exe" | tar xf - -C "$RUN/fetched"
  REMOTE_INFO=$("${SSH[@]}" 'printf "%s\n" "$(cmd //c ver | tr -d "\r" | grep -v "^$")"; cl 2>&1 | head -1 | tr -d "\r"; powershell -NoProfile -Command "(Get-Item C:\Windows\System32\DWrite.dll).VersionInfo.FileVersion" | tr -d "\r"')
  cp "$RUN/fetched/oracle-windows.json" "$RESULT"
  EXE_SHA=$(sha "$RUN/fetched/windows_layout_oracle.exe")
  RES_SHA=$(sha "$RESULT")
  WIN_VER=$(printf '%s\n' "$REMOTE_INFO" | sed -n 1p)
  CL_VER=$(printf '%s\n' "$REMOTE_INFO" | sed -n 2p)
  DW_VER=$(printf '%s\n' "$REMOTE_INFO" | sed -n 3p)
  jq -n --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg host "$HOST" --arg rdir "$RDIR" \
     --arg git "$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo unknown)" \
     --arg winver "$WIN_VER" --arg clver "$CL_VER" --arg dwver "$DW_VER" \
     --arg exe "$EXE_SHA" --arg res "$RES_SHA" --arg cases "$CASES_SHA" --argjson n "$CASE_COUNT" \
     --argjson rc "$RUN_RC" --arg port "$LAYOUT_PORT_SHA" --arg comp "$COMPILER_SHA" \
     --argjson src "$SRC_JSON" --argjson fonts "$FONT_JSON" \
     --arg fontsReport "$(cat "$RUN/fetched/fonts-report.txt")" \
     --arg runlog "$(tail -3 "$RUN/remote-run.log")" '
    { schema: "lakeport-windows-oracle-build-receipt/1", generatedAt: $ts, gitHead: $git,
      host: { name: $host, dir: $rdir, windows: $winver, compiler: $clver, dwriteDll: $dwver },
      buildCommand: "cl -std:c11 (C) + cl -std:c++17 (text_dwrite.cpp) + link.exe dwrite.lib",
      engine: "windows-directwrite", exeSha256: $exe, resultSha256: $res,
      casesSha256: $cases, caseCount: $n, oracleExitCode: $rc, oracleLogTail: $runlog,
      layoutPortedFromLinuxLayoutNativeCSha256: $port, lpcssCompilerSha256: $comp,
      sources: $src, fonts: $fonts, directWriteFontReport: $fontsReport }' > "$EVID/windows-oracle-build-receipt.json"
  log "result -> $RESULT (oracle rc=$RUN_RC)"
fi

# ---- 6. compare --------------------------------------------------------------------------------
if [ "$SKIP_COMPARE" -eq 0 ]; then
  [ -f "$RESULT" ] || { echo "no result file $RESULT" >&2; exit 1; }
  cc -std=c11 -O2 -o "$TASK/bin/compare_windows_oracle" "$WIN_DIR_LOCAL/oracle/compare_windows_oracle.c" "$WIN_DIR_LOCAL/oracle/json_mini.c"
  REF_ARGS=()
  CASES_MTIME=$(stat -c %Y "$SUITE_DIR/cases.json")
  for e in chromium apple android; do
    f="$RUN/suite/$e-results.json"
    [ -f "$f" ] || continue
    REF_ARGS+=(--ref "$e=$f")
    n=$(jq '.results | length' "$f")
    m=$(stat -c %Y "$f")
    note="$n cases; results file mtime $(date -u -d @"$m" +%Y-%m-%dT%H:%M:%SZ)"
    if [ "$m" -lt "$CASES_MTIME" ]; then
      note="$note PREDATES the current cases.json ($(date -u -d @"$CASES_MTIME" +%Y-%m-%dT%H:%M:%SZ)); same-id cases may have been regenerated since, so this pair is indicative only"
    fi
    REF_ARGS+=(--ref-note "$e=$note")
  done
  "$TASK/bin/compare_windows_oracle" --cases "$RUN/suite/cases.json" --subject "windows=$RESULT" "${REF_ARGS[@]}" \
     --suite-note "cases.json sha256 $CASES_SHA ($CASE_COUNT cases); .lpcss precompiled by the Lean compiler (see windows-oracle-lpcss-manifest.json)" \
     --out-json "$EVID/windows-oracle-report.json" --out-md "$EVID/windows-oracle-report.md"
  jq -e '.internalReftests | (.pairs | length) == .pairCount' "$EVID/windows-oracle-report.json" >/dev/null
  {
    printf '\n## Provenance & gates\n\n'
    if [ -f "$EVID/windows-oracle-build-receipt.json" ]; then
      jq -r '"- Built on `\(.host.name)` (\(.host.windows)), \(.host.compiler); DWrite.dll \(.host.dwriteDll)\n- `windows_layout_oracle.exe` sha256 `\(.exeSha256)`; result sha256 `\(.resultSha256)`; oracle exit code \(.oracleExitCode)\n- Layout ported from `linux/layout_native.c` sha256 `\(.layoutPortedFromLinuxLayoutNativeCSha256)`; Lean lpcss compiler sha256 `\(.lpcssCompilerSha256)`\n- Fonts (private DirectWrite in-memory collection): " + ([.fonts[] | "`\(.file)` \(.sha256[0:12])"] | join(", "))' "$EVID/windows-oracle-build-receipt.json"
    fi
    printf -- '- .lpcss: %s/%s compiled by `lakeport compile-lpcss`; %s case sheets had compiler warnings (features skipped natively, listed in windows-oracle-lpcss-manifest.json)\n' "$COMPILED" "$CASE_COUNT" "$WARNED"
    printf -- '- This is a runtime layout oracle run of the real Windows layout+DirectWrite code; it is not a paint/pixel conformance proof (no Direct2D rendering is exercised).\n'
  } >> "$EVID/windows-oracle-report.md"
  log "report -> $EVID/windows-oracle-report.{json,md}"
fi
