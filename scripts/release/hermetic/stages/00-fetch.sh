#!/usr/bin/env bash
# Stage 00-fetch: fetch and verify all pinned inputs for $TARGET into the content-addressed cache.
set -euo pipefail

STAGE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/release/hermetic/lib.sh
source "$STAGE_SCRIPT_DIR/../lib.sh"

if [[ -z "${WORK:-}" || -z "${TARGET:-}" ]]; then
  echo "00-fetch.sh: WORK and TARGET must be set (invoke via build-release.sh or hermetic_init)" >&2
  exit 2
fi
hermetic_init "$WORK" "$TARGET"

rc=0
stage_begin 00-fetch || rc=$?
if [[ "$rc" -eq 10 ]]; then exit 0; fi
if [[ "$rc" -ne 0 ]]; then exit "$rc"; fi

trap 'stage_end failed "00-fetch aborted unexpectedly"' ERR

INPUT_SPECS=(
  "lean-toolchain:$TARGET"
  "lean4-src:"
  "libuv-src:"
  "emsdk:$TARGET"
  "android-ndk:$TARGET"
  "android-sdk-packages.build-tools-archive:$TARGET"
  "android-sdk-packages.platform-archive:"
  "tailwind:$TARGET"
)

MANIFEST_ROWS="$STAGE_DIR/tmp/rows.tsv"
: > "$MANIFEST_ROWS"

for spec in "${INPUT_SPECS[@]}"; do
  id="${spec%%:*}"
  host="${spec#*:}"
  if [[ -n "$host" ]]; then
    p="$(fetch_input "$id" "$host")"
  else
    p="$(fetch_input "$id")"
  fi
  stage_input "$p"
  sha="$(basename "$p")"
  sz="$(stat -c %s "$p" 2>/dev/null || stat -f %z "$p")"
  printf '%s\t%s\t%s\t%s\n' "$id" "$host" "$sha" "$sz" >> "$MANIFEST_ROWS"
done

# Verify checked-in patches against the lockfile
PATCH_DIR="$HERMETIC_ROOT/scripts/release/hermetic/patches"
stage_input "$PATCH_DIR"
"$HERMETIC_PYTHON" -I - "$HERMETIC_LOCK_FILE" "$PATCH_DIR" <<'PY'
import hashlib, json, pathlib, sys
lock = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
pdir = pathlib.Path(sys.argv[2])
patches = lock.get("patches") or {}
if not patches:
    raise SystemExit("00-fetch: lockfile has no patches section")
for name, want in patches.items():
    fp = pdir / name
    if not fp.is_file():
        raise SystemExit(f"00-fetch: missing checked-in patch {fp}")
    got = hashlib.sha256(fp.read_bytes()).hexdigest()
    if got != want:
        raise SystemExit(f"00-fetch: patch hash mismatch for {name}: got {got}, want {want}")
PY

"$HERMETIC_PYTHON" -I - "$MANIFEST_ROWS" "$STAGE_OUT/fetched-manifest.json" "$TARGET" <<'PY'
import json, pathlib, sys
rows_p, out_p, target = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
entries = {}
for line in rows_p.read_text(encoding="utf-8").splitlines():
    if not line.strip():
        continue
    iid, host, sha, sz = line.split("\t")
    entries[iid] = {
        "host": host or None,
        "cache_rel": f"sha256/{sha}",
        "sha256": sha,
        "bytes": int(sz),
    }
doc = {
    "schema": "lakeport.fetch-manifest/1",
    "target": target,
    "inputs": entries,
}
out_p.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
PY

rm -rf "$STAGE_DIR/tmp"
trap - ERR
stage_end passed
