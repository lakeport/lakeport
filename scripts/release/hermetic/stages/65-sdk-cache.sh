#!/usr/bin/env bash
# Stage 65-sdk-cache: prebuilt SDK olean/C cache for consumer `lakeport check` / `build`.
#
# Contract: WS2 docs/implementation/check-speed-profile.md §3 and release-lifecycle-ws1.md (interface 3).
# The stage-40 CLI checks (`--emit-c`) a probe project that imports every shipped SDK entry point
# against the stage-50 closure, with a stage-local XDG_CACHE_HOME. The portable
# `lakeport-lean-cache/6` entries it writes are filtered to shipped SDK modules only. An entry is kept
# when its admission receipt's `module` maps to a `.lean` file of a shipped SDK package (A.B.C ->
# <pkgRoot>/A/B/C.lean) whose sha256 equals the entry's `source_sha256`. Entries are copied
# verbatim. A manifest (`lakeport.sdk-cache-manifest/1`) binds every file's sha256 so the bundle
# verifier can check it. The CLI reads the cache read-only and falls back to compiling when it misses.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERMETIC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
source "${LAKEPORT_HERMETIC_LIB:-$HERMETIC_DIR/lib.sh}"

WORK_ARG="${WORK:-}"
TARGET_ARG="${TARGET:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --work) WORK_ARG="${2:?missing --work}"; shift 2 ;;
    --work=*) WORK_ARG="${1#*=}"; shift ;;
    --target) TARGET_ARG="${2:?missing --target}"; shift 2 ;;
    --target=*) TARGET_ARG="${1#*=}"; shift ;;
    --help|-h) echo "Usage: stages/65-sdk-cache.sh --work <dir> --target <target>"; exit 0 ;;
    *) echo "65-sdk-cache.sh: unknown option '$1'" >&2; exit 2 ;;
  esac
done
if [[ -z "$WORK_ARG" || -z "$TARGET_ARG" ]]; then
  echo "65-sdk-cache.sh: --work and --target (or WORK/TARGET env) are required" >&2
  exit 2
fi

hermetic_init "$WORK_ARG" "$TARGET_ARG"

TC_OUT="$(stage_out_of 10-toolchains)"
WEBRT_OUT="$(stage_out_of 20-webrt)"
CLI_OUT="$(stage_out_of 40-cli)"
CLOSURE_OUT="$(stage_out_of 50-closure)"

stage_input \
  "$WORK/stages/10-toolchains/receipt.json" \
  "$WORK/stages/20-webrt/receipt.json" \
  "$WORK/stages/40-cli/receipt.json" \
  "$WORK/stages/50-closure/receipt.json" \
  "$HERMETIC_ROOT/scripts/release/hermetic/stages/65-sdk-cache.sh" \
  "$HERMETIC_ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json"

rc=0
stage_begin 65-sdk-cache || rc=$?
if [[ "$rc" -eq 10 ]]; then exit 0; elif [[ "$rc" -ne 0 ]]; then exit "$rc"; fi

EXE_EXT=""
[[ "$TARGET" == win32-* ]] && EXE_EXT=".exe"
CLI_BIN="$CLI_OUT/bin/lakeport${EXE_EXT}"
WEBRT_DIR="$WEBRT_OUT/webrt"
STD_ARCHIVE="$WEBRT_DIR/std/libStd.a"
CLOSURE_DIR="$CLOSURE_OUT/closure"

LP_HOME="$STAGE_DIR/lakeport-home"
LP_TASK="$STAGE_DIR/task"
CACHE_HOME="$STAGE_DIR/xdg-cache"
PROBE="$STAGE_DIR/sdk-prewarm"
EMPTY_EM="$STAGE_DIR/empty-em-cache"
rm -rf "$LP_HOME" "$LP_TASK" "$CACHE_HOME" "$PROBE" "$EMPTY_EM"
mkdir -p "$LP_HOME/toolchains" "$LP_TASK" "$CACHE_HOME" "$EMPTY_EM"
ln -s "$TC_OUT/lean" "$LP_HOME/toolchains/lean-4.35.0"
ln -s "$HERMETIC_ROOT" "$LP_HOME/toolchains/repo"

TC_JSON="$LP_HOME/toolchains/toolchain.json"
"$HERMETIC_PYTHON" -I - "$TC_JSON" "$TC_OUT/lean" "$TC_OUT/emsdk" "$WEBRT_DIR" "$STD_ARCHIVE" "$CLOSURE_DIR" "$EMPTY_EM" <<'PY'
import hashlib, json, pathlib, sys
out, lean, emsdk, webrt, std, clo, em = (pathlib.Path(a) for a in sys.argv[1:8])
def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()
arch = clo / "archives/libComponentEntry2Closure.a"
pins = [arch, std, webrt / "build/leanrt/libleanrt.a", webrt / "build/init/libInit.a",
        webrt / "build/libuv/libuv.a", webrt / "build/init/cflags.txt"]
cfg = {"leanTcDir": str(lean), "emsdkDir": str(emsdk), "webrtDir": str(webrt), "stdArchive": str(std),
       "closureReleaseDir": str(clo), "closureArchive": str(arch), "oleanBaseSource": str(clo / "lib"),
       "emCacheSource": str(em), "sha256": {str(p): sha(p) for p in pins}}
out.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY

CLI_ENV=(
  "LAKEPORT_HOME=$LP_HOME"
  "LAKEPORT_TOOLCHAIN_CONFIG=$TC_JSON"
  "LAKEPORT_TASK_DIR=$LP_TASK"
  "LAKEPORT_REPO=$HERMETIC_ROOT"
  "LAKEPORT_CLI_DIR=$HERMETIC_ROOT/packages/lakeport-cli"
  "XDG_CACHE_HOME=$CACHE_HOME"
)

# Probe project: blank template plus one module importing every shipped SDK entry point.
if ! run_clean env "${CLI_ENV[@]}" "$CLI_BIN" init "$PROBE" --template blank --yes --no-setup --no-tailwind; then
  stage_end failed "lakeport init (blank) for the SDK prewarm probe failed"
  exit 1
fi
cat > "$PROBE/src/SdkPrewarm.lean" <<'LEAN'
import LakeportStyle
import LakeportRouter
import LakeportEffects
import LakeportJson
import LakeportXml
LEAN
"$HERMETIC_PYTHON" -I - "$PROBE/lakefile.toml" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text(encoding="utf-8")
s2 = re.sub(r'roots = \[([^\]]*)\]', lambda m: 'roots = [' + m.group(1) + ', "SdkPrewarm"]', s, count=1)
if s2 == s:
    raise SystemExit("could not add SdkPrewarm to lean_lib roots")
p.write_text(s2, encoding="utf-8")
PY

T0="$(date +%s)"
if ! with_compile_locks run_clean env "${CLI_ENV[@]}" "$CLI_BIN" check "$PROBE" --target web --emit-c --no-reachability; then
  stage_end failed "lakeport check --emit-c of the SDK prewarm probe failed"
  exit 1
fi
T1="$(date +%s)"

SRC_CACHE="$CACHE_HOME/lakeport/shared/olean-c-cache-v1"
OUT_CACHE="$STAGE_OUT/sdk-cache/olean-c-cache-v1"
rm -rf "$STAGE_OUT/sdk-cache"
mkdir -p "$OUT_CACHE"
# run_clean: the filter runs `git ls-files`, which native Windows Python only finds on the hermetic
# base PATH (the stage shell's sanitized PATH has no Git for Windows bin directory).
run_clean "$HERMETIC_PYTHON" -I - "$SRC_CACHE" "$OUT_CACHE" "$HERMETIC_ROOT" \
  "$HERMETIC_ROOT/packages/lakeport-cli/src/LakeportCli/runtime-bundle-contract.json" "$((T1 - T0))" <<'PY'
import hashlib, json, pathlib, shutil, subprocess, sys
src, dst, repo, contract_p, check_s = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), pathlib.Path(sys.argv[4]), int(sys.argv[5])
if not src.is_dir():
    raise SystemExit(f"no SDK cache produced at {src}")
contract = json.loads(contract_p.read_text(encoding="utf-8"))
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
# Shipped SDK package roots (git-tracked, as bundle.py snapshots them).
pkg_dirs = sorted({"/".join(d.split("/")[:2]) for d in contract["sdk_tracked_dirs"] if d.startswith("packages/")})
tracked = set(subprocess.check_output(["git", "-C", str(repo), "ls-files", "-z", "--", *pkg_dirs]).decode().split("\0"))
def source_for(module):
    # Returns (repo-relative path, kind) for a shipped SDK source, else None.
    base = module.replace(".", "/")
    hits = []
    for ext, kind in ((".lean", "lean"), (".lp", "lp-lowered")):
        for pd in pkg_dirs:
            for cand in (f"{pd}/{base}{ext}", f"{pd}/src/{base}{ext}"):
                if cand in tracked:
                    hits.append((cand, kind))
    return hits[0] if len(hits) == 1 else None
entries, dropped = {}, []
for adm in sorted(src.glob("*.admission.json")):
    key = adm.name[: -len(".admission.json")]
    rec = json.loads(adm.read_text(encoding="utf-8"))
    module, want = rec.get("module"), str(rec.get("source_sha256") or "").lower()
    hit = source_for(module) if isinstance(module, str) else None
    # .lean: the admission source_sha256 must equal the shipped file's sha256.
    # .lp: source_sha256 hashes the *lowered* Lean, so repo bytes are not comparable. Selection
    # is by shipped module identity, and correctness is enforced by the CLI's cache key, which
    # binds the consumer's own lowering of the bundled .lp. A mismatched entry is never used.
    if hit is None or (hit[1] == "lean" and sha(repo / hit[0]) != want):
        dropped.append(module)
        continue
    rel, kind = hit
    files = {}
    for f in sorted(src.glob(key + ".*")):
        if f.is_file() and not f.is_symlink():
            shutil.copyfile(f, dst / f.name)
            files[f.name] = sha(dst / f.name)
    entries[key] = {"module": module, "source": rel, "source_kind": kind, "files": files}
if not entries:
    raise SystemExit("no shipped-SDK entries in the produced cache")
manifest = {"schema": "lakeport.sdk-cache-manifest/1", "cache_schema": "lakeport-lean-cache/6",
            "probe_check_seconds": check_s, "entries": dict(sorted(entries.items())),
            "dropped_modules": sorted(m for m in dropped if m)}
(dst / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(f"65-sdk-cache: kept {len(entries)} SDK entries, dropped {len(dropped)} non-SDK entries, check {check_s}s")
PY

rm -rf "$CACHE_HOME" "$LP_TASK" "$PROBE"
stage_end passed "prebuilt SDK olean/C cache for shipped SDK modules (probe check $((T1 - T0)) s)"
