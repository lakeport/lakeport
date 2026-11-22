import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Build.LeanScheduler
import LakeportCli.WasmCache

namespace LakeportCli.NativeOpt

open LakeportCli.Build

/-! ## Native Binary Size Optimization & Persistent Parallel Object Cache

Accelerates Linux, Android, macOS, and iOS native builds and slashes native binary sizes via:
- Parallel content-addressed native C `.o` compilation cache (`-MMD -MF` header-verified zero-subprocess hits)
- Sound link-time `Init`/`Std`/`Closure` initializer tree-shaking (`init_treeshake.o`) for Linux & Android
- Self-contained POSIX `sh` + `awk` (zero-Python) Apple framework archive cache & initializer tree-shaker
- Size-optimized release compiler/linker flags (`-Oz`, `-ffunction-sections`, `-fdata-sections`,
  `-Wl,--gc-sections`, `-Xlinker -dead_strip`, `strip --strip-all` / `strip -x`) -/

def nativeOptFlag (release : Bool) : String :=
  if release then "-Oz" else "-O1"

def appleSwiftOptFlags (release : Bool) : String :=
  if release then "-Osize -whole-module-optimization" else "-Onone"

def appleDeadStripFlags (release : Bool) : String :=
  if release then " -Xlinker -dead_strip" else ""

structure NativeCompileJob where
  src : System.FilePath
  outObj : System.FilePath
  flags : Array String
  deriving Inhabited

/-- Parse a GCC/Clang `-MMD -MF` Make depfile into unique existing header file paths. -/
private def parseMakeDepfile (depPath : System.FilePath) (mainSrc : String) : IO (Array String) := do
  if !(← depPath.pathExists) then return #[]
  let raw ← IO.FS.readFile depPath
  let cleaned := raw.replace "\\\n" " "
  let rhs := match cleaned.splitOn ":" with
    | _ :: rest => ":".intercalate rest
    | [] => ""
  let mut seen : Std.HashSet String := {}
  let mut out : Array String := #[]
  for tok in rhs.splitOn " " do
    let t := strTrim tok
    if !t.isEmpty && t != mainSrc && !seen.contains t then
      seen := seen.insert t
      if ← (System.FilePath.mk t).pathExists then
        out := out.push t
  pure (Toolchain.sortByteOrder out)

private def tryNativeFastHit (cacheDir : System.FilePath) (key : String) : IO (Option System.FilePath) := do
  let depJson := cacheDir / (key ++ ".deps.json")
  let objPath := cacheDir / (key ++ ".o")
  if !(← depJson.pathExists) || !(← objPath.pathExists) then return none
  try
    let j ← Toolchain.loadJson depJson
    let some wantOSha := (j.getObjValAs? String "out_sha256").toOption | return none
    let hdrArr ← match j.getObjVal? "headers" with
      | .ok (.arr xs) => pure xs
      | _ => return none
    for item in hdrArr do
      match item with
      | .arr #[.str hp, .str wantSha] =>
        if !(← (System.FilePath.mk hp).pathExists) then return none
        if (← Ffi.sha256File hp) != wantSha then return none
      | _ => return none
    if (← Ffi.sha256File objPath.toString) != wantOSha then return none
    return some objPath
  catch _ =>
    return none

private def writeNativeDepManifest (cacheDir : System.FilePath) (key outSha : String) (headers : Array String) : IO Unit := do
  let mut hdrJson : Array Lean.Json := #[]
  for hp in headers do
    if ← (System.FilePath.mk hp).pathExists then
      let h ← Ffi.sha256File hp
      hdrJson := hdrJson.push (.arr #[.str hp, .str h])
  let j := Lean.Json.mkObj [
    ("schema", .str "lakeport-native-obj/1"),
    ("key", .str key),
    ("out_sha256", .str outSha),
    ("headers", .arr hdrJson)
  ]
  Toolchain.saveJson (cacheDir / (key ++ ".deps.json")) j

/-- Compile a batch of native C files in parallel with persistent content-addressed caching under
    `~/.cache/lakeport/runtime-cache/native-obj/<bucket>/`. Header dependencies are verified via
    `-MMD -MF` manifests so warm rebuilds require zero compiler invocations. -/
def compileNativeCachedBatch
    (bucket : String)
    (cc : String)
    (jobs : Array NativeCompileJob)
    (tmpDir : System.FilePath)
    (parallelism? : Option Nat := none) : IO (Except String (Nat × Nat)) := do
  let (parallelism, _, _) ← match ← WasmCache.resolveExplicitOrCommonWorkers parallelism? "native-parallelism" with
    | .ok r => pure r
    | .error err => return .error err
  if jobs.isEmpty then return .ok (0, 0)
  let rtRoot ← WasmCache.runtimeCacheRoot
  let ccSha ← if ← (System.FilePath.mk cc).pathExists then Ffi.sha256File cc else pure cc
  let ccFp := strTake (Ffi.sha256Str (cc ++ ":" ++ ccSha)) 12
  let cacheDir := rtRoot / "native-obj" / s!"{bucket}-{ccFp}"
  let disableCache := ((← IO.getEnv "LAKEPORT_NO_NATIVE_OBJ_CACHE").getD "") == "1"
  if !disableCache then
    IO.FS.createDirAll cacheDir
  let envVars : Array (String × Option String) := #[
    ("TMPDIR", some tmpDir.toString),
    ("TEMP", some tmpDir.toString),
    ("TMP", some tmpDir.toString),
    ("LC_ALL", some "C")
  ]
  let pid ← IO.Process.getPID

  let mut hits : Nat := 0
  let mut misses : Array (Nat × NativeCompileJob × String) := #[]
  for idx in [0:jobs.size] do
    let j := jobs[idx]!
    if let some par := j.outObj.parent then IO.FS.createDirAll par
    let srcSha ← Ffi.sha256File j.src.toString
    let keyLines := #["lakeport-native-obj/1", cc, ccSha, srcSha] ++ j.flags
    let key := strTake (Ffi.sha256Str ("\n".intercalate keyLines.toList)) 32
    let hitOpt ← if disableCache then pure none else tryNativeFastHit cacheDir key
    match hitOpt with
    | some cachedO =>
      Toolchain.copyFileVerified cachedO j.outObj
      hits := hits + 1
    | none =>
      misses := misses.push (idx, j, key)

  if !misses.isEmpty then
    let batches ← match LeanScheduler.partitionJobsChecked LeanScheduler.defaultWorkerBudgetPolicy
        parallelism misses "native-parallelism" with
      | .ok bs => pure bs
      | .error err => return .error err.toMessage
    for batch in batches do
      -- Settle EVERY worker in `batch` before inspecting errors, returning, or moving on.
      let settled ← WasmCache.runBatchSettled batch fun (idx, j, key) => do
        let depFile := tmpDir / s!"dep-{pid}-{idx}.d"
        let tmpO := System.FilePath.mk (j.outObj.toString ++ s!".tmp-{pid}-{idx}")
        let args := j.flags ++ #["-MMD", "-MF", depFile.toString, "-c", j.src.toString, "-o", tmpO.toString]
        let res ← IO.Process.output { cmd := cc, args, env := envVars }
        pure (res, j, key, depFile, tmpO)

      let mut firstErr : Option String := none
      for (_, itemRes) in settled do
        match itemRes with
        | .error e =>
          if firstErr.isNone then
            firstErr := some s!"native compile worker error: {e}"
        | .ok (res, j, _, depFile, tmpO) =>
          if res.exitCode != 0 then
            if ← depFile.pathExists then try IO.FS.removeFile depFile catch _ => pure ()
            if ← tmpO.pathExists then try IO.FS.removeFile tmpO catch _ => pure ()
            if firstErr.isNone then
              firstErr := some s!"{cc} failed (exit {res.exitCode}) on {j.src}:\n{strTake (res.stdout ++ res.stderr) 3000}"

      match firstErr with
      | some err =>
        -- Clean up all staged outputs and depfiles from succeeded siblings in the failed batch
        -- and stop launching next batches.
        for (_, itemRes) in settled do
          if let .ok (_, _, _, depFile, tmpO) := itemRes then
            if ← depFile.pathExists then try IO.FS.removeFile depFile catch _ => pure ()
            if ← tmpO.pathExists then try IO.FS.removeFile tmpO catch _ => pure ()
        return .error err
      | none =>
        for (_, itemRes) in settled do
          if let .ok (_, j, key, depFile, tmpO) := itemRes then
            IO.FS.rename tmpO j.outObj
            if !disableCache then
              let hdrs ← parseMakeDepfile depFile j.src.toString
              let oSha ← Ffi.sha256File j.outObj.toString
              let dstO := cacheDir / (key ++ ".o")
              let cacheTmpO := System.FilePath.mk (dstO.toString ++ s!".tmp-{pid}")
              try
                Toolchain.copyFileVerified j.outObj cacheTmpO
                IO.FS.rename cacheTmpO dstO
                writeNativeDepManifest cacheDir key oSha hdrs
              catch _ =>
                if ← cacheTmpO.pathExists then try IO.FS.removeFile cacheTmpO catch _ => pure ()
            if ← depFile.pathExists then try IO.FS.removeFile depFile catch _ => pure ()
  return .ok (hits, misses.size)

/-- Build a content-addressed cached `init_treeshake.o` for ELF native targets (Linux or Android)
    using the same sound live-closure BFS as Wasm (`WasmCache.computeTreeshakePlan`). -/
def buildNativeInitTreeshake
    (targetTag : String)
    (nmBin : System.FilePath)
    (cc : String)
    (cflags : Array String)
    (appObjs : Array System.FilePath)
    (taggedArchives : Array (String × System.FilePath))
    (workDir tmpDir : System.FilePath) : IO (Except String (Option System.FilePath)) := do
  if ((← IO.getEnv "LAKEPORT_NO_INIT_TREESHAKE").getD "") == "1" then
    return .ok none
  try
    let envVars : Array (String × Option String) := #[
      ("TMPDIR", some tmpDir.toString),
      ("TEMP", some tmpDir.toString),
      ("TMP", some tmpDir.toString),
      ("LC_ALL", some "C")
    ]
    let (baseGraph, _) ← WasmCache.loadCachedArchiveSymGraph nmBin envVars taggedArchives
    let fullGraph ← WasmCache.scanPathsWithNm nmBin envVars "app" appObjs baseGraph
    let plan := WasmCache.computeTreeshakePlan fullGraph
    let rtRoot ← WasmCache.runtimeCacheRoot
    let tsCache := rtRoot / "native-treeshake" / targetTag
    IO.FS.createDirAll tsCache
    let cSha := Ffi.sha256Str plan.cSource
    let stubKey := strTake (Ffi.sha256Str (cSha ++ ":" ++ cc ++ ":" ++ " ".intercalate cflags.toList)) 24
    let cachedO := tsCache / s!"init_treeshake_{stubKey}.o"
    let outO := workDir / s!"init_treeshake_{stubKey}.o"
    if ← cachedO.pathExists then
      Toolchain.copyFileVerified cachedO outO
      return .ok (some outO)
    let stubC := workDir / s!"init_treeshake_{stubKey}.c"
    IO.FS.writeFile stubC plan.cSource
    let res ← IO.Process.output {
      cmd := cc
      args := cflags ++ #["-w", "-c", stubC.toString, "-o", outO.toString]
      env := envVars
    }
    if res.exitCode != 0 then
      return .error s!"native init_treeshake compile failed ({targetTag}): {strTake (res.stdout ++ res.stderr) 2000}"
    let pid ← IO.Process.getPID
    let tmpCached := System.FilePath.mk (cachedO.toString ++ s!".tmp-{pid}")
    try
      Toolchain.copyFileVerified outO tmpCached
      IO.FS.rename tmpCached cachedO
    catch _ =>
      if ← tmpCached.pathExists then try IO.FS.removeFile tmpCached catch _ => pure ()
    return .ok (some outO)
  catch e =>
    return .error s!"native init_treeshake error ({targetTag}): {e}"

/-- POSIX `sh` lines for `macos-vm` that content-address-cache `liblakeport_framework.a`
    under `$HOME/.cache/lakeport/apple-fw-cache/` so incremental macOS/iOS builds skip
    recompiling all ~170 framework `.c` files. -/
def appleFwCacheShellLines (workVar : String) (cOptFlag : String) (indent : String := "")
    (workers : Nat := LeanScheduler.defaultWorkerBudgetPolicy.defaultMax) : List String :=
  let i := indent
  let boundedWorkers := Nat.max 1 (Nat.min workers LeanScheduler.defaultWorkerBudgetPolicy.hardMax)
  [
    s!"{i}# 3. Build or reuse content-addressed cached framework archive",
    s!"{i}FW_LIST=\"{workVar}/fw_sources.txt\"",
    s!"{i}find \"$RDIR/framework-c\" -maxdepth 1 -name '*.c' | LC_ALL=C sort > \"$FW_LIST\"",
    s!"{i}if [ ! -s \"$FW_LIST\" ]; then",
    s!"{i}  echo \"missing staged framework C closure files\" >&2",
    s!"{i}  exit 1",
    s!"{i}fi",
    s!"{i}FW_CACHE_DIR=\"$HOME/.cache/lakeport/apple-fw-cache\"",
    s!"{i}mkdir -p \"$FW_CACHE_DIR\"",
    s!"{i}FW_HASH=$( (printf '%s\\n' \"$TARGET\" \"{cOptFlag}\" \"$( \"$CLANG\" --version | head -n 1 )\"; xargs shasum -a 256 < \"$FW_LIST\") | shasum -a 256 | awk '\{print $1}' | cut -c1-24 )",
    s!"{i}FW_ARCHIVE=\"$FW_CACHE_DIR/liblakeport_fw_$\{ARCH}_$\{FW_HASH}.a\"",
    s!"{i}if [ ! -f \"$FW_ARCHIVE\" ]; then",
    s!"{i}  cat > \"{workVar}/compile_fw.sh\" <<FWEOF",
    "#!/bin/sh",
    "set -eu",
    "SRC=\"\\$1\"",
    "BASE=\\$(basename \"\\$SRC\" .c)",
    s!"\"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOptFlag} -ffunction-sections -fdata-sections -w $LEAN_INC_FLAGS -c \"\\$SRC\" -o \"{workVar}/fw/\\$\{BASE}.o\"",
    "FWEOF",
    s!"{i}  chmod 755 \"{workVar}/compile_fw.sh\"",
    s!"{i}  NCPU={boundedWorkers}",
    s!"{i}  xargs -P \"$NCPU\" -n 1 \"{workVar}/compile_fw.sh\" < \"$FW_LIST\"",
    s!"{i}  FW_TMP=\"{workVar}/liblakeport_framework.tmp.a\"",
    s!"{i}  rm -f \"$FW_TMP\"",
    s!"{i}  \"$AR\" rcs \"$FW_TMP\" \"{workVar}\"/fw/*.o",
    s!"{i}  mv -f \"$FW_TMP\" \"$FW_ARCHIVE\"",
    s!"{i}fi"
  ]

/-- Self-contained POSIX `sh` + `awk` (zero-Python) initializer tree-shaker for Apple Mach-O builds.
    Scans `$CORE_OBJS $GEN_OBJS`, `$FW_ARCHIVE`, `$A_STD`, `$A_INIT`, `$A_LEANRT` with `$NM`,
    computes the sound live closure, and compiles `init_treeshake.o` into `$TS_OBJ`. -/
def appleInitTreeshakeShellLines (workVar : String) (cOptFlag : String) (indent : String := "") : List String :=
  let i := indent
  [
    s!"{i}# 4c. Sound Mach-O Init/Std/Framework initializer tree-shaker (zero Python, pure nm+awk)",
    s!"{i}TS_OBJ=\"\"",
    s!"{i}if [ \"$\{LAKEPORT_NO_INIT_TREESHAKE:-0}\" != \"1\" ]; then",
    s!"{i}  TS_DIR=\"{workVar}/treeshake\"",
    s!"{i}  mkdir -p \"$TS_DIR\"",
    s!"{i}  # shellcheck disable=SC2086",
    s!"{i}  \"$NM\" -g -P $CORE_OBJS $GEN_OBJS > \"$TS_DIR/app.nm\" 2>/dev/null || true",
    s!"{i}  \"$NM\" -g -P \"$FW_ARCHIVE\" > \"$TS_DIR/fw.nm\" 2>/dev/null || true",
    s!"{i}  \"$NM\" -g -P \"$A_STD\" > \"$TS_DIR/std.nm\" 2>/dev/null || true",
    s!"{i}  \"$NM\" -g -P \"$A_INIT\" > \"$TS_DIR/init.nm\" 2>/dev/null || true",
    s!"{i}  \"$NM\" -g -P \"$A_LEANRT\" > \"$TS_DIR/leanrt.nm\" 2>/dev/null || true",
    s!"{i}  cat > \"$TS_DIR/treeshake.awk\" <<'AWKEOF'",
    "function norm(s) { if (substr(s, 1, 1) == \"_\") return substr(s, 2); return s }",
    "function is_init(s) { return (index(s, \"initialize_\") == 1 || index(s, \"runtime_initialize_\") == 1 || index(s, \"builtin_initialize_\") == 1 || index(s, \"meta_initialize_\") == 1) }",
    "function load_nm(fname, tag,   line, cur, sym, stype, p, midx) {",
    "  cur = \"\"; midx = 0",
    "  while ((getline line < fname) > 0) {",
    "    if (line == \"\") continue",
    "    if (substr(line, length(line), 1) == \":\") {",
    "      midx++",
    "      cur = tag \"#\" midx \":\" substr(line, 1, length(line) - 1)",
    "      obj_tag[cur] = tag",
    "    } else {",
    "      if (cur == \"\") { midx++; cur = tag \"#\" midx \":single\"; obj_tag[cur] = tag }",
    "      split(line, p, /[ \\t]+/)",
    "      sym = norm(p[1]); stype = p[2]",
    "      if (sym == \"\" || stype == \"\") continue",
    "      if (stype == \"U\" || stype == \"u\" || stype == \"w\") {",
    "        undef_cnt[cur]++; undef_sym[cur, undef_cnt[cur]] = sym",
    "      } else {",
    "        def_cnt[cur]++; def_sym[cur, def_cnt[cur]] = sym",
    "        if (tag == \"app\" || !(sym in sym_owner)) sym_owner[sym] = cur",
    "        else if (tag == \"fw\" && obj_tag[sym_owner[sym]] != \"app\") sym_owner[sym] = cur",
    "        else if (tag == \"Std\" && obj_tag[sym_owner[sym]] != \"app\" && obj_tag[sym_owner[sym]] != \"fw\") sym_owner[sym] = cur",
    "        else if (tag == \"Init\" && obj_tag[sym_owner[sym]] == \"leanrt\") sym_owner[sym] = cur",
    "      }",
    "    }",
    "  }",
    "  close(fname)",
    "}",
    "BEGIN {",
    "  load_nm(dir \"/leanrt.nm\", \"leanrt\")",
    "  load_nm(dir \"/init.nm\",   \"Init\")",
    "  load_nm(dir \"/std.nm\",    \"Std\")",
    "  load_nm(dir \"/fw.nm\",     \"fw\")",
    "  load_nm(dir \"/app.nm\",    \"app\")",
    "  qh = 1; qt = 0",
    "  for (o in obj_tag) {",
    "    t = obj_tag[o]; mand = 0",
    "    if (t == \"Init\") {",
    "      for (k = 1; k <= def_cnt[o]; k++) {",
    "        s = def_sym[o, k]",
    "        if (s == \"initialize_Init_Core\" || s == \"initialize_Init_Prelude\" || s == \"initialize_Init_System_IO\") { mand = 1; break }",
    "      }",
    "    }",
    "    if (t == \"app\" || mand) { live[o] = 1; q[++qt] = o }",
    "  }",
    "  while (qh <= qt) {",
    "    o = q[qh++]",
    "    for (k = 1; k <= undef_cnt[o]; k++) {",
    "      u = undef_sym[o, k]",
    "      if (is_init(u)) continue",
    "      if (u in sym_owner) {",
    "        to = sym_owner[u]",
    "        if (!(to in live)) { live[to] = 1; q[++qt] = to }",
    "      }",
    "    }",
    "  }",
    "  for (o in obj_tag) {",
    "    t = obj_tag[o]",
    "    if (t != \"Init\" && t != \"Std\" && t != \"fw\") continue",
    "    is_l = (o in live)",
    "    for (k = 1; k <= def_cnt[o]; k++) {",
    "      s = def_sym[o, k]",
    "      if (!is_init(s)) continue",
    "      if (is_l) {",
    "        if (index(s, \"initialize_\") == 1) {",
    "          live_init[s] = 1",
    "          if (t == \"Init\") live_init_Init[s] = 1",
    "          if (t == \"Std\")  live_init_Std[s] = 1",
    "        }",
    "      } else {",
    "        dead_init[s] = 1",
    "      }",
    "      if (index(s, \"initialize_\") == 1) {",
    "        for (j = 1; j <= undef_cnt[o]; j++) {",
    "          u = undef_sym[o, j]",
    "          if (index(u, \"initialize_\") == 1) {",
    "            edge_cnt[s]++; edge_to[s, edge_cnt[s]] = u",
    "          }",
    "        }",
    "      }",
    "    }",
    "  }",
    "  for (idx = 1; idx <= qt; idx++) {",
    "    o = q[idx]",
    "    for (k = 1; k <= undef_cnt[o]; k++) {",
    "      u = undef_sym[o, k]",
    "      if (u in dead_init) refd_dead[u] = 1",
    "    }",
    "  }",
    "  if (\"initialize_Init\" in dead_init) refd_dead[\"initialize_Init\"] = 1",
    "  if (\"initialize_Std\"  in dead_init) refd_dead[\"initialize_Std\"] = 1",
    "  print \"#include <lean/lean.h>\"",
    "  print \"static inline lean_object* lp_ts_noop(uint8_t builtin) { (void)builtin; return lean_io_result_mk_ok(lean_box(0)); }\"",
    "  for (s in live_init) print \"lean_object* \" s \"(uint8_t builtin);\"",
    "  for (d in dead_init) {",
    "    if ((d in refd_dead) && index(d, \"initialize_\") == 1) {",
    "      split(\"\", vis); split(\"\", tgts); tc = 0; sp = 1; stk[1] = d",
    "      while (sp > 0) {",
    "        u = stk[sp--]",
    "        if (u in vis) continue",
    "        vis[u] = 1",
    "        for (k = 1; k <= edge_cnt[u]; k++) {",
    "          v = edge_to[u, k]",
    "          if (v in live_init) { if (!(v in tgts)) { tgts[v] = 1; tlist[++tc] = v } }",
    "          else if ((v in dead_init) && !(v in vis)) { stk[++sp] = v }",
    "        }",
    "      }",
    "      if (d == \"initialize_Init\") { for (s in live_init_Init) if (!(s in tgts)) { tgts[s] = 1; tlist[++tc] = s } }",
    "      if (d == \"initialize_Std\")  { for (s in live_init_Std)  if (!(s in tgts)) { tgts[s] = 1; tlist[++tc] = s } }",
    "      if (tc == 0) {",
    "        print \"lean_object* \" d \"(uint8_t builtin) { return lp_ts_noop(builtin); }\"",
    "      } else {",
    "        print \"static uint8_t _G_lpts_\" d \" = 0;\"",
    "        print \"lean_object* \" d \"(uint8_t builtin) { lean_object* res; if (_G_lpts_\" d \") return lean_io_result_mk_ok(lean_box(0)); _G_lpts_\" d \" = 1;\"",
    "        for (k = 1; k <= tc; k++) print \"  res = \" tlist[k] \"(builtin); if (lean_io_result_is_error(res)) return res; lean_dec_ref(res);\"",
    "        print \"  return lean_io_result_mk_ok(lean_box(0)); }\"",
    "      }",
    "    } else {",
    "      print \"lean_object* \" d \"(uint8_t builtin) { return lp_ts_noop(builtin); }\"",
    "    }",
    "  }",
    "}",
    "AWKEOF",
    s!"{i}  awk -v dir=\"$TS_DIR\" -f \"$TS_DIR/treeshake.awk\" /dev/null > \"$TS_DIR/init_treeshake.c\"",
    s!"{i}  # shellcheck disable=SC2086",
    s!"{i}  \"$CLANG\" -target \"$TARGET\" -isysroot \"$SDK_PATH\" {cOptFlag} -ffunction-sections -fdata-sections -w $LEAN_INC_FLAGS -c \"$TS_DIR/init_treeshake.c\" -o \"$TS_DIR/init_treeshake.o\"",
    s!"{i}  TS_OBJ=\"$TS_DIR/init_treeshake.o\"",
    s!"{i}fi"
  ]

end LakeportCli.NativeOpt
