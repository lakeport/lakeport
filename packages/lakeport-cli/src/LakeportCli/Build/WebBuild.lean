import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Project
import LakeportCli.VerifyStage3b
import LakeportCli.Config
import LakeportCli.Assets
import LakeportCli.PluginHooks
import LakeportCli.Progress
import LakeportCli.Pipeline
import LakeportCli.WasmCache
import LakeportCli.WasmSplit
import LakeportCli.Build.Common
import LakeportCli.Build.LeanCompile

namespace LakeportCli.Build

/-- Default maximum concurrent compiler workers per batch when `LAKEPORT_JOBS` is unset. -/
def objCacheParallelism : Nat := LeanScheduler.defaultWorkerBudgetPolicy.defaultMax

/-- Content-addressed object key over the complete preprocessed C input, compiler identity,
    every flag (in order), and target triple. Includes are captured by the compiler itself. -/
def objCacheKey (srcSha compiler triple : String) (flags : Array String) : String :=
  let lines := #["lakeport-obj-cache/preprocessed-2", s!"compiler={compiler}", s!"triple={triple}", s!"src={srcSha}"] ++
    flags.map (s!"flag={·}")
  Ffi.sha256Str ("\n".intercalate lines.toList)

structure ObjJob where
  name : String
  src : System.FilePath
  flags : Array String
  deriving Inhabited

structure ObjCacheOutcome where
  objects : Array System.FilePath
  hits : Nat
  misses : Nat
  json : Lean.Json
  deriving Inhabited

/-- Preprocessor options already earned their meaning in the immutable .i input.
    Keep code-generation and diagnostic flags; do not force headers in twice. -/
private def preprocessedCompileFlags (flags : Array String) : Array String := Id.run do
  let mut out := #[]
  let mut skipArgument := false
  for flag in flags do
    if skipArgument then
      skipArgument := false
    else if #["-I", "-D", "-U", "-include", "-imacros", "-isystem", "-iquote", "-idirafter"].contains flag then
      skipArgument := true
    else if #["-I", "-D", "-U", "-include", "-imacros", "-isystem", "-iquote", "-idirafter"].any (fun preFlag => flag.startsWith preFlag) then
      pure ()
    else
      out := out.push flag
  return out

/-- Compile `jobs` with `emcc -c` into `cacheDir/<key>.o`. Hits are reused; misses are compiled in
    checked bounded batches via `LeanScheduler.partitionJobsChecked` and `WasmCache.runBatchSettled`
    inside ONE hold of the existing coordination locks. Every launched worker in a batch settles
    before errors are returned or locks are released, and no subsequent batch launches after a failure. -/
def compileObjectsCached (cacheDir : System.FilePath) (profile : String) (jobs : Array ObjJob)
    (log : String → IO Unit) (parallelism? : Option Nat := none) : IO (Except CliError ObjCacheOutcome) := do
  let (par, budgetSource, memHeadroomHintMiB) ←
    match ← WasmCache.resolveExplicitOrCommonWorkers parallelism? "emcc-parallelism" with
    | .ok r => pure r
    | .error msg => return .error (.toolError msg)
  IO.FS.createDirAll cacheDir
  let compiler := Toolchain.emccBin.toString
  let driverSha ← Ffi.sha256File compiler
  let clangSha ← Ffi.sha256File (Toolchain.emsdkDir / "upstream/bin/clang").toString
  let compilerIdentity := compiler ++ ":" ++ driverSha ++ ":" ++ clangSha
  let triple := Toolchain.wasmTargetTriple
  let pid ← IO.Process.getPID
  let t0 ← Ffi.nowMs
  let mut objs : Array System.FilePath := #[]
  let mut rows : Array (String × Lean.Json) := #[]
  let mut pending : Array (ObjJob × String × String × String × System.FilePath) := #[]
  let mut hits : Nat := 0
  for index in [0:jobs.size] do
    let j := jobs[index]!
    let srcSha ← Ffi.sha256File j.src.toString
    -- Compile this exact immutable snapshot. Hashing only the outer .c file misses
    -- edits to headers and included shared C implementations.
    let scratch := cacheDir / s!".preprocess-{pid}-{index}.i"
    let pre ← Toolchain.runEm Toolchain.emccBin (j.flags ++ #["-E", j.src.toString, "-o", scratch.toString])
    if pre.exitCode != 0 then
      if ← scratch.pathExists then IO.FS.removeFile scratch
      return .error (.buildFailed #[{ file := j.src.toString, line := 1, col := 1, message := "emcc preprocessing failed: " ++ tailStr pre.stderr 3000, code := "emcc-preprocess" }] "emcc")
    let preparedSha ← Ffi.sha256File scratch.toString
    if (← Ffi.sha256File j.src.toString) != srcSha then
      IO.FS.removeFile scratch
      return .error (.buildFailed #[{ file := j.src.toString, line := 1, col := 1, message := "C source changed during preprocessing", code := "inputs-changed" }] "emcc")
    let key := objCacheKey preparedSha compilerIdentity triple j.flags
    let o := cacheDir / (key ++ ".o")
    let manifest := cacheDir / (key ++ ".o.sha256")
    let prepared := cacheDir / (key ++ ".i")
    let mut hit := false
    if (← o.pathExists) && (← manifest.pathExists) then
      let expected := strTrim (← IO.FS.readFile manifest)
      let actual ← Ffi.sha256File o.toString
      if expected != actual then
        IO.FS.removeFile scratch
        return .error (.buildFailed #[{ file := o.toString, line := 1, col := 1, message := "Cached object SHA256 mismatch", code := "object-tamper" }] "emcc")
      hit := true
    objs := objs.push o
    if hit then
      IO.FS.removeFile scratch
      hits := hits + 1
      rows := rows.push (j.name, Lean.Json.mkObj [
        ("src_sha256", .str srcSha), ("preprocessed_sha256", .str preparedSha),
        ("key", .str key), ("cached", .bool true),
        ("out_sha256", .str (strTrim (← IO.FS.readFile manifest)))])
    else
      if ← prepared.pathExists then
        if (← Ffi.sha256File prepared.toString) != preparedSha then
          IO.FS.removeFile scratch
          return .error (.buildFailed #[{ file := prepared.toString, line := 1, col := 1, message := "Cached preprocessed input SHA256 mismatch", code := "input-tamper" }] "emcc")
        IO.FS.removeFile scratch
      else IO.FS.rename scratch prepared
      pending := pending.push (j, srcSha, preparedSha, key, o)
  let mut batches : Nat := 0
  let mut failures : Array Diag := #[]
  if !pending.isEmpty then
    let pendingBatches ← match LeanScheduler.partitionJobsChecked LeanScheduler.defaultWorkerBudgetPolicy
        par pending "emcc-parallelism" with
      | .ok bs => pure bs
      | .error err => return .error (.toolError err.toMessage)
    let (settledAll, executedBatches, anyBatchFailed) ← match ← Toolchain.withCompileLocksExcept (do
      let mut acc : Array ((ObjJob × String × String × String × System.FilePath) × Except IO.Error (Toolchain.RunEmResult × System.FilePath × String)) := #[]
      let mut ranBatches : Nat := 0
      let mut failedAny := false
      for batch in pendingBatches do
        ranBatches := ranBatches + 1
        let settled ← WasmCache.runBatchSettled batch fun (j, _, preparedSha, key, o) => do
          let tmp : System.FilePath := o.toString ++ s!".tmp-{pid}-{strTake key 8}"
          let r ← Toolchain.runEmUnlocked Toolchain.emccBin (preprocessedCompileFlags j.flags ++ #["-c", (cacheDir / (key ++ ".i")).toString, "-o", tmp.toString])
          if r.exitCode == 0 then
            if (← Ffi.sha256File (cacheDir / (key ++ ".i")).toString) != preparedSha then
              if ← tmp.pathExists then try IO.FS.removeFile tmp catch _ => pure ()
              throw <| IO.userError "Preprocessed input changed during compilation"
            let outputSha ← Ffi.sha256File tmp.toString
            pure (r, tmp, outputSha)
          else
            if ← tmp.pathExists then try IO.FS.removeFile tmp catch _ => pure ()
            pure (r, tmp, "")
        let mut batchFailed := false
        for item in settled do
          acc := acc.push item
          match item.2 with
          | .error _ => batchFailed := true
          | .ok (r, _, _) => if r.exitCode != 0 then batchFailed := true
        -- Every worker in `batch` has settled above; do not launch the next batch after failure.
        if batchFailed then
          failedAny := true
          break
      if failedAny then
        for (_, res) in acc do
          if let .ok (_, tmp, _) := res then
            if ← tmp.pathExists then try IO.FS.removeFile tmp catch _ => pure ()
      pure (acc, ranBatches, failedAny)
    ) with
    | .ok r => pure r
    | .error e => return .error e
    batches := executedBatches
    for ((j, srcSha, preparedSha, key, o), res) in settledAll do
      match res with
      | .ok (r, tmp, outputSha) =>
        if r.exitCode != 0 then
          failures := failures.push { file := j.src.toString, line := 1, col := 1, message := s!"emcc failed (exit {r.exitCode}) for {j.name}: " ++ tailStr r.stderr 3000, code := "emcc" }
        else if !anyBatchFailed then
          IO.FS.rename tmp o
          let manifest := cacheDir / (key ++ ".o.sha256")
          let manifestTmp := System.FilePath.mk (manifest.toString ++ s!".tmp-{pid}")
          IO.FS.writeFile manifestTmp (outputSha ++ "\n")
          IO.FS.rename manifestTmp manifest
          rows := rows.push (j.name, Lean.Json.mkObj [
            ("src_sha256", .str srcSha), ("preprocessed_sha256", .str preparedSha),
            ("key", .str key), ("cached", .bool false),
            ("out_sha256", .str outputSha), ("seconds", jsonFloat r.seconds)])
          log s!"  emcc {j.name} {r.seconds}s"
      | .error e =>
        failures := failures.push { file := j.src.toString, line := 1, col := 1, message := s!"emcc worker error for {j.name}: {e}", code := "emcc" }
  let t1 ← Ffi.nowMs
  if !failures.isEmpty then
    return .error (.buildFailed failures "emcc")
  let misses := pending.size
  let json := Lean.Json.mkObj [
    ("dir", .str cacheDir.toString),
    ("profile", .str profile),
    ("key", .str "sha256(preprocessed C, driver+clang hashes, compiler path, flags, target triple)"),
    ("compiler", .str compiler),
    ("driver_sha256", .str driverSha), ("clang_sha256", .str clangSha),
    ("triple", .str triple),
    ("hits", .num hits),
    ("misses", .num misses),
    ("parallelism", .num par),
    ("worker_budget", .num par),
    ("worker_budget_source", .str budgetSource),
    ("memory_headroom_hint_mib", match memHeadroomHintMiB with | some m => .num m | none => .null),
    ("batches", .num batches),
    ("locks", .arr (Toolchain.locks.map Lean.Json.str)),
    ("compile_seconds", jsonFloat (Float.ofNat (t1 - t0).toNat / 1000.0)),
    ("objects", Lean.Json.mkObj rows.toList)
  ]
  return .ok { objects := objs, hits, misses, json }

private def isJsIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '$'

private def extractWasmExportRef? (jsText name : String) : Option String := Id.run do
  let lhsAlts := #[s!"Module[\"_{name}\"]", s!"Module['_{name}']", s!"Module._{name}"]
  for lhs in lhsAlts do
    for sep in #["=", " = "] do
      for (rhsPfx, endCharOpt) in #[("wasmExports[\"", some '"'), ("wasmExports['", some '\''), ("wasmExports.", none)] do
        let marker := lhs ++ sep ++ rhsPfx
        let parts := jsText.splitOn marker
        if parts.length > 1 then
          let after := parts[1]!
          let sym := match endCharOpt with
            | some ec => strTakeWhile after (· != ec)
            | none => strTakeWhile after isJsIdentChar
          if !sym.isEmpty then
            return some sym
  return none

/-- Verify that each required `lp_*` instance-runtime export is reachable: the emcc glue maps
    `Module["_<name>"]` / `Module['_<name>']` / `Module._<name>` to `wasmExports["<x>"]` / `wasmExports.<x>` and `<x>`
    is a FUNCTION export of the shipped wasm (or, unminified, `<name>` / `_<name>` itself is).
    Also checks the required runtime methods are exported. -/
def verifyLp2Exports (wasmBytes : ByteArray) (jsText : String) : Except String Lean.Json := do
  let exps ← Toolchain.wasmExports wasmBytes
  let funcExports := (exps.filter (·.2 == 0)).map (·.1)
  let mut rows : Array (String × Lean.Json) := #[]
  let mut missing : Array String := #[]
  for name in Toolchain.wasmRuntimeExports do
    let mapped : Option String :=
      match extractWasmExportRef? jsText name with
      | some x => some x
      | none =>
        if funcExports.contains name then some name
        else if funcExports.contains ("_" ++ name) then some ("_" ++ name)
        else none
    match mapped with
    | some x =>
      let ok := funcExports.contains x
      if !ok then missing := missing.push name
      rows := rows.push (name, Lean.Json.mkObj [("wasm_export", .str x), ("ok", .bool ok)])
    | none =>
      missing := missing.push name
      rows := rows.push (name, Lean.Json.mkObj [("wasm_export", .null), ("ok", .bool false)])
  let mut rtMissing : Array String := #[]
  for m in Toolchain.runtimeMethods do
    let hasBracket := (jsText.splitOn s!"Module[\"{m}\"]").length > 1 || (jsText.splitOn s!"Module['{m}']").length > 1
    let hasDot := (jsText.splitOn s!"Module.{m}").length > 1
    if !hasBracket && !hasDot then
      rtMissing := rtMissing.push m
  let json := Lean.Json.mkObj [
    ("required", .num Toolchain.wasmRuntimeExports.size),
    ("present", .num (Toolchain.wasmRuntimeExports.size - missing.size)),
    ("wasm_function_exports", .num funcExports.size),
    ("wasm_exports_total", .num exps.size),
    ("missing", .arr (missing.map Lean.Json.str)),
    ("runtime_methods_missing", .arr (rtMissing.map Lean.Json.str)),
    ("exports", Lean.Json.mkObj rows.toList),
    ("pass", .bool (missing.isEmpty && rtMissing.isEmpty))
  ]
  if !missing.isEmpty || !rtMissing.isEmpty then
    throw s!"lp2 export check failed: missing exports {missing}, missing runtime methods {rtMissing}"
  return json


/-- Pre-renderer location: `<cliRoot>/web-runtime/ssg-prerender.mjs` (same `web-runtime/` the runtime
    copies come from). `LAKEPORT_SSG_PRERENDER` explicitly overrides it (recorded in the report). -/
def ssgScriptPath : IO (System.FilePath × Bool) := do
  match ← IO.getEnv "LAKEPORT_SSG_PRERENDER" with
  | some v => if (strTrim v).isEmpty then pure (Toolchain.webRuntimeDir / "ssg-prerender.mjs", false)
              else pure (System.FilePath.mk v, true)
  | none => pure (Toolchain.webRuntimeDir / "ssg-prerender.mjs", false)


/-- Run the build-time multi-entry pre-renderer (ZERO SSR) over `dist`:
    `node <script> --dist-dir <abs dist> --routes '<json>' --static-only-routes '<json>'`.
    The final stdout line must be the JSON summary with `ok: true`; every requested route must be
    reported and its file must exist. Each produced HTML file is then gzipped. No SPA fallback. -/
def runSsgPrerender (dist : System.FilePath) (routes staticOnly : Array String) :
    IO (Except CliError Lean.Json) := do
  let fail (msg : String) : IO (Except CliError Lean.Json) :=
    pure (.error (.buildFailed #[{ file := "ssg", line := 1, col := 1, message := msg, code := "ssg" }] "ssg"))
  let (script, overridden) ← ssgScriptPath
  if !(← script.pathExists) then
    return ← fail s!"--ssg requested but the pre-renderer {script} does not exist (no SPA fallback)"
  let nodeCmd := ((← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty)).getD "node"
  let ver ← try IO.Process.output { cmd := nodeCmd, args := #["--version"] }
    catch e => return ← fail s!"--ssg requested but node ({nodeCmd}) could not be started: {e}"
  if ver.exitCode != 0 then
    return ← fail s!"--ssg requested but `{nodeCmd} --version` exited {ver.exitCode}"
  let absDist ← IO.FS.realPath dist
  let routesJson := (Lean.Json.arr (routes.map Lean.Json.str)).compress
  let staticJson := (Lean.Json.arr (staticOnly.map Lean.Json.str)).compress
  let argv := #[script.toString, "--dist-dir", absDist.toString, "--routes", routesJson,
                "--static-only-routes", staticJson]
  let t0 ← Ffi.nowMs
  let r ← IO.Process.output { cmd := "/usr/bin/timeout", args := #["--kill-after=5", "900", nodeCmd] ++ argv }
  let t1 ← Ffi.nowMs
  if r.exitCode != 0 then
    return ← fail s!"ssg pre-renderer exited {r.exitCode}: {tailStr r.stderr 4000}"
  let lines := (r.stdout.splitOn "\n").filter (fun l => !(strTrim l).isEmpty)
  let some lastLine := lines.getLast? | return ← fail "ssg pre-renderer printed no JSON summary line"
  let summary ← match Lean.Json.parse (strTrim lastLine) with
    | .ok j => pure j
    | .error e => return ← fail s!"ssg summary line is not JSON ({e}): {tailStr lastLine 500}"
  if (summary.getObjValAs? Bool "ok").toOption != some true then
    return ← fail s!"ssg summary does not report ok:true: {tailStr summary.compress 1000}"
  let rArr ← match summary.getObjVal? "routes" with
    | .ok (.arr xs) => pure xs
    | _ => return ← fail "ssg summary has no routes array"
  let mut gzRows : Array (String × Lean.Json) := #[]
  let mut seen : Array String := #[]
  for item in rArr do
    let some route := (item.getObjValAs? String "route").toOption | return ← fail s!"ssg route entry without route: {item.compress}"
    let some file := (item.getObjValAs? String "file").toOption | return ← fail s!"ssg route {route} without file"
    if !isSafeRelFile file then
      return ← fail s!"ssg route {route} reports unsafe file path '{file}'"
    let fp := dist / file
    if !(← fp.pathExists) then
      return ← fail s!"ssg route {route}: reported file {file} does not exist"
    match ← gzipKeep fp with
    | .ok (raw, gz) => gzRows := gzRows.push (file, Lean.Json.mkObj [("bytes", .num raw), ("gzip_bytes", .num gz)])
    | .error e => return ← fail e
    seen := seen.push route
  for want in routes do
    if !seen.contains want then
      return ← fail s!"ssg pre-renderer did not report requested route {want}"
  let manifestVal := (summary.getObjVal? "manifest").toOption.getD .null
  if let .str mf := manifestVal then
    if !isSafeRelFile mf || !(← (dist / mf).pathExists) then
      return ← fail s!"ssg manifest {mf} missing or unsafe"
  return .ok (Lean.Json.mkObj [
    ("ok", .bool true),
    ("routes", .arr rArr),
    ("manifest", manifestVal),
    ("summary", summary),
    ("script", .str script.toString),
    ("script_override_env", .bool overridden),
    ("node", .str nodeCmd),
    ("node_version", .str (strTrim ver.stdout)),
    ("argv", .arr ((#[nodeCmd] ++ argv).map Lean.Json.str)),
    ("routes_requested", .arr (routes.map Lean.Json.str)),
    ("static_only_requested", .arr (staticOnly.map Lean.Json.str)),
    ("gzip", Lean.Json.mkObj gzRows.toList),
    ("seconds", jsonFloat (Float.ofNat (t1 - t0).toNat / 1000.0))
  ])

private def replaceBetween (s startMarker endMarker replacement : String) : String :=
  match s.splitOn startMarker with
  | [] | [_] => s
  | before :: rest =>
    let tail := startMarker.intercalate rest
    match tail.splitOn endMarker with
    | [] | [_] => s
    | _ :: after => before ++ replacement ++ endMarker.intercalate after

private def relParentDir (rel : String) : String :=
  let segs := rel.splitOn "/"
  if segs.length <= 1 then "" else "/".intercalate (segs.take (segs.length - 1))

private def relBaseName (rel : String) : String :=
  (rel.splitOn "/").getLast?.getD rel

private def lookupStagedAssetUrl (assetsRes : Assets.AssetStageResult) (logicalRel : String) : String :=
  let norm := strDropWhile logicalRel (· == '/')
  match assetsRes.assets.find? (fun a => a.sourceRel == norm) with
  | some a => a.publicUrl
  | none =>
    match assetsRes.publicFiles.find? (fun a => a.outputRel == norm || a.sourceRel == norm) with
    | some a => a.publicUrl
    | none => "/" ++ norm

/-- Rewrite relative sibling ESM imports (e.g. `import("./water.mjs")`) and `/runtime/boot.mjs`
    inside staged `assets/*.mjs` files, then re-hash the rewritten output so immutable hashed
    `.mjs` modules never pin stale imports across deploys. -/
private def rewriteAndRehashMjsAssets (dist : System.FilePath) (assetsRes : Assets.AssetStageResult)
    (runtimePrefix : String) (doHash : Bool) : IO Assets.AssetStageResult := do
  let mut updated : Array Assets.AssetEntry := #[]
  let mut changedAny := false
  for a in assetsRes.assets do
    if a.sourceRel.endsWith ".mjs" then
      let fp := dist / a.outputRel
      if ← fp.pathExists then
        let txt ← IO.FS.readFile fp
        let mut out := txt
        if runtimePrefix != "/runtime" then
          out := out.replace "import(\"/runtime/boot.mjs\")" s!"import(\"{runtimePrefix}/boot.mjs\")"
          out := out.replace "import('/runtime/boot.mjs')" s!"import('{runtimePrefix}/boot.mjs')"
          out := out.replace "from \"/runtime/boot.mjs\"" s!"from \"{runtimePrefix}/boot.mjs\""
          out := out.replace "from '/runtime/boot.mjs'" s!"from '{runtimePrefix}/boot.mjs'"
        let aDir := relParentDir a.sourceRel
        for b in assetsRes.assets do
          if b.sourceRel != a.sourceRel && relParentDir b.sourceRel == aDir then
            let base := relBaseName b.sourceRel
            out := out.replace s!"import(\"./{base}\")" s!"import(\"{b.publicUrl}\")"
            out := out.replace s!"import('./{base}')" s!"import('{b.publicUrl}')"
            out := out.replace s!"from \"./{base}\"" s!"from \"{b.publicUrl}\""
            out := out.replace s!"from './{base}'" s!"from '{b.publicUrl}'"
        if out != txt then
          changedAny := true
          let newSha := Ffi.sha256Str out
          let newOutRel := if doHash then Assets.hashedRelPath a.sourceRel newSha else a.outputRel
          if newOutRel != a.outputRel && (← fp.pathExists) then
            IO.FS.removeFile fp
          let newFp := dist / newOutRel
          if let some par := newFp.parent then
            IO.FS.createDirAll par
          IO.FS.writeFile newFp out
          updated := updated.push {
            a with
            outputRel := newOutRel
            publicUrl := "/" ++ newOutRel
            sha256 := newSha
            bytes := out.toUTF8.size
          }
        else
          updated := updated.push a
      else
        updated := updated.push a
    else
      updated := updated.push a
  let res := { assetsRes with assets := updated }
  if changedAny then
    if let some mf := assetsRes.manifestPath then
      Toolchain.saveJson mf (res.toManifestJson "web")
  return res

private def nonEmptyOpt (o : Option String) : Option String :=
  match o with
  | some s => if (strTrim s).isEmpty then none else some s
  | none => none

private def readSsgRouteTitles (dist : System.FilePath) (ssgResult : Lean.Json) :
    IO (Std.HashMap String String) := do
  let mut titles : Std.HashMap String String := {}
  let mf := (ssgResult.getObjValAs? String "manifest").toOption.getD "ssg-manifest.json"
  if !isSafeRelFile mf then
    return titles
  let fp := dist / mf
  if !(← fp.pathExists) then
    return titles
  let raw ← try IO.FS.readFile fp catch _ => return titles
  match Lean.Json.parse raw with
  | .error _ => return titles
  | .ok parsed =>
    match parsed.getObjVal? "pages" with
    | .ok (.arr pages) =>
      for p in pages do
        match (p.getObjValAs? String "route").toOption, (p.getObjValAs? String "title").toOption with
        | some route, some t =>
          if !(strTrim t).isEmpty then
            titles := titles.insert route t
        | _, _ => pure ()
    | _ => pure ()
  return titles

private def applyWebRouteSeo (html : String) (webCfg : WebConfig) (siteName defaultTitle defaultDesc : String)
    (route : String) (ssgTitle? : Option String := none) : String := Id.run do
  let metaOpt := webCfg.routes.find? (fun m => m.route == route)
  let ssgTitle := nonEmptyOpt ssgTitle?
  let routeTitle := nonEmptyOpt (metaOpt.bind (·.title))
  let rTitle := match ssgTitle with
    | some t => t
    | none => routeTitle.getD defaultTitle
  let rDesc := (metaOpt.bind (·.description)).getD defaultDesc
  let escTitle := htmlEscape rTitle
  let escDesc := htmlEscape rDesc
  let mut out := html
  if ssgTitle.isNone && routeTitle.isSome then
    out := replaceBetween out "<title>" "</title>" s!"<title>{escTitle}</title>"
  out := replaceBetween out "<meta name=\"description\" content=\"" "\">"
    s!"<meta name=\"description\" content=\"{escDesc}\">"
  if let some rawOrigin := webCfg.siteOrigin then
    let origin := strDropRightWhile rawOrigin (· == '/')
    if !origin.isEmpty then
      match out.splitOn "</head>" with
      | headPart :: restParts =>
        if !restParts.isEmpty && (headPart.splitOn "rel=\"canonical\"").length == 1 then
          let canonical := origin ++ (if route == "/" then "/" else route)
          let mut extra : Array String := #[
            s!"  <link rel=\"canonical\" href=\"{htmlEscape canonical}\">",
            "  <meta property=\"og:type\" content=\"website\">",
            s!"  <meta property=\"og:site_name\" content=\"{htmlEscape siteName}\">",
            s!"  <meta property=\"og:url\" content=\"{htmlEscape canonical}\">",
            s!"  <meta property=\"og:title\" content=\"{escTitle}\">",
            s!"  <meta property=\"og:description\" content=\"{escDesc}\">",
            "  <meta name=\"twitter:card\" content=\"summary_large_image\">",
            s!"  <meta name=\"twitter:title\" content=\"{escTitle}\">",
            s!"  <meta name=\"twitter:description\" content=\"{escDesc}\">"
          ]
          if let some rawImg := webCfg.ogImage then
            let imgUrl :=
              if rawImg.startsWith "http://" || rawImg.startsWith "https://" then rawImg
              else if rawImg.startsWith "/" then origin ++ rawImg
              else origin ++ "/" ++ rawImg
            extra := extra.push s!"  <meta property=\"og:image\" content=\"{htmlEscape imgUrl}\">"
            extra := extra.push s!"  <meta name=\"twitter:image\" content=\"{htmlEscape imgUrl}\">"
          let block := "\n".intercalate extra.toList ++ "\n</head>"
          out := headPart ++ block ++ "</head>".intercalate restParts
      | [] => pure ()
  return out

private def emitStaticWebEdgeFiles (dist : System.FilePath) (webCfg : WebConfig)
    (routes : Array String) (bundleCssUrl wasmJsUrl wasmBinUrl runtimePrefix : String)
    (assetsRes : Assets.AssetStageResult) (release : Bool) : IO Unit := do
  -- 1. Automatic sitemap.xml and robots.txt when siteOrigin is configured (unless supplied in public/)
  if let some rawOrigin := webCfg.siteOrigin then
    let origin := strDropRightWhile rawOrigin (· == '/')
    if !origin.isEmpty then
      let sitemapPath := dist / "sitemap.xml"
      if !(← sitemapPath.pathExists) then
        let urlLines := routes.toList.map fun r =>
          let loc := origin ++ (if r == "/" then "/" else r)
          s!"  <url><loc>{htmlEscape loc}</loc></url>"
        let xml := "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
          "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n" ++
          "\n".intercalate urlLines ++ "\n</urlset>\n"
        IO.FS.writeFile sitemapPath xml
      let robotsPath := dist / "robots.txt"
      if !(← robotsPath.pathExists) then
        IO.FS.writeFile robotsPath s!"User-agent: *\nAllow: /\n\nSitemap: {origin}/sitemap.xml\n"

  -- 2. Static edge `_headers` + `.assetsignore` for zero-JS deploys (Cloudflare Workers Assets / Pages / Netlify)
  if release then
    let headersPath := dist / "_headers"
    if !(← headersPath.pathExists) then
      let scriptSrc :=
        if webCfg.entry.isSome then "script-src 'self' 'wasm-unsafe-eval'"
        else "script-src 'self' 'wasm-unsafe-eval' 'unsafe-inline'"
      let csp := "; ".intercalate [
        "default-src 'none'",
        scriptSrc,
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data:",
        "font-src 'self'",
        "connect-src 'self'",
        "manifest-src 'self'",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-ancestors 'none'",
        "object-src 'none'"
      ]
      let mut lines : Array String := #[
        "# Generated by lakeport build web --release (override by adding public/_headers)",
        "/*",
        s!"  Content-Security-Policy: {csp}",
        "  X-Content-Type-Options: nosniff",
        "  Referrer-Policy: strict-origin-when-cross-origin",
        "  X-Frame-Options: DENY",
        "  Cross-Origin-Opener-Policy: same-origin",
        "  Cross-Origin-Embedder-Policy: require-corp",
        "  Cross-Origin-Resource-Policy: same-origin",
        "  Permissions-Policy: accelerometer=(), camera=(), geolocation=(), gyroscope=(), magnetometer=(), microphone=(), payment=(), usb=()",
        "  Strict-Transport-Security: max-age=31536000; includeSubDomains; preload",
        "  Cache-Control: public, max-age=0, must-revalidate",
        ""
      ]
      let addImmutable (arr : Array String) (pat : String) (extraHdr : Option String := none) : Array String :=
        let base := arr ++ #[
          pat,
          "  ! Cache-Control",
          "  Cache-Control: public, max-age=31536000, immutable"
        ]
        match extraHdr with
        | some h => base ++ #[h, ""]
        | none => base ++ #[""]
      if bundleCssUrl != "/bundle.css" then
        lines := addImmutable lines bundleCssUrl
      if wasmJsUrl != "/wasm/app_lp2.js" then
        lines := addImmutable lines wasmJsUrl
      if wasmBinUrl != "/wasm/app_lp2.wasm" then
        lines := addImmutable lines wasmBinUrl (some "  Content-Type: application/wasm")
      if runtimePrefix != "/runtime" then
        lines := addImmutable lines s!"{runtimePrefix}/*"
      lines := addImmutable lines "/fonts/*"
      if assetsRes.assets.any (fun a => a.hashed) then
        lines := addImmutable lines "/assets/*"
      -- Ensure any unhashed public files under `/assets/` revalidate rather than inheriting immutable.
      let mut pubAssetDirs : Array String := #[]
      for pf in assetsRes.publicFiles do
        if pf.outputRel.startsWith "assets/" then
          let segs := pf.outputRel.splitOn "/"
          let rulePat :=
            if segs.length >= 3 then s!"/assets/{segs[1]!}/*"
            else "/" ++ pf.outputRel
          if !pubAssetDirs.contains rulePat then
            pubAssetDirs := pubAssetDirs.push rulePat
      for pat in pubAssetDirs do
        lines := lines ++ #[
          pat,
          "  ! Cache-Control",
          "  Cache-Control: public, max-age=0, must-revalidate"
        ]
        if pat == "/assets/social/*" then
          lines := lines ++ #[
            "  ! Cross-Origin-Resource-Policy",
            "  Cross-Origin-Resource-Policy: cross-origin"
          ]
        lines := lines ++ #[""]
      if ← (dist / "llms.txt").pathExists then
        lines := lines ++ #["/llms.txt", "  Content-Type: text/markdown; charset=utf-8", ""]
      if ← (dist / ".well-known/ard.json").pathExists then
        lines := lines ++ #["/.well-known/ard.json", "  Content-Type: application/ai-catalog+json; charset=utf-8", ""]
      if ← (dist / "sitemap.xml").pathExists then
        lines := lines ++ #["/sitemap.xml", "  Content-Type: application/xml; charset=utf-8", ""]
      IO.FS.writeFile headersPath ("\n".intercalate lines.toList)

    let ignorePath := dist / ".assetsignore"
    if !(← ignorePath.pathExists) then
      IO.FS.writeFile ignorePath
        "*.gz\n*.br\n/asset-manifest.json\n/bundle.lpcss\n/ssg-manifest.json\n"

/-- Web-only deferred route activation shim. Bridges `LP_ROOT_CREATE` / `LP_ROOT_STEP` without
    modifying `packages/lakeport-web/host/lakeport_runtime.c` and keeps `lakeport_activate_deferred`
    out of `lp_dispatch`'s static call/table closure until `lp_activate_deferred` is invoked after
    verified `chunk-deferred.wasm` instantiation. -/
private def lpWebDeferredShimC : String :=
  "#include <stdint.h>\n" ++
  "#include <lean/lean.h>\n" ++
  "#ifdef __EMSCRIPTEN__\n" ++
  "#include <emscripten/emscripten.h>\n" ++
  "#define LP_WEB_DEFERRED_EXPORT EMSCRIPTEN_KEEPALIVE\n" ++
  "#else\n" ++
  "#define LP_WEB_DEFERRED_EXPORT\n" ++
  "#endif\n\n" ++
  "lean_object *lakeport_create(lean_object *unit);\n" ++
  "lean_object *lakeport_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap);\n" ++
  "#if defined(__GNUC__) || defined(__clang__)\n" ++
  "extern lean_object *lakeport_activate_deferred(lean_object *ctx, uint32_t routeTag) __attribute__((weak));\n" ++
  "#endif\n\n" ++
  "static lean_object *(* volatile g_lp_deferred_activator)(lean_object *, uint32_t) = 0;\n" ++
  "static uint32_t g_lp_deferred_tag = 0;\n\n" ++
  "lean_object *lp_web_root_create(lean_object *unit);\n" ++
  "lean_object *lp_web_root_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap);\n" ++
  "int32_t lp_activate_deferred(uint32_t routeTag);\n\n" ++
  "lean_object *lp_web_root_create(lean_object *unit) {\n" ++
  "  return lakeport_create(unit);\n" ++
  "}\n\n" ++
  "lean_object *lp_web_root_step(lean_object *ctx, lean_object *req, uint32_t publicCap, uint32_t heldCap) {\n" ++
  "  if (g_lp_deferred_activator != 0) {\n" ++
  "    lean_object *(*fn)(lean_object *, uint32_t) = g_lp_deferred_activator;\n" ++
  "    g_lp_deferred_activator = 0;\n" ++
  "    ctx = fn(ctx, g_lp_deferred_tag);\n" ++
  "  }\n" ++
  "  return lakeport_step(ctx, req, publicCap, heldCap);\n" ++
  "}\n\n" ++
  "LP_WEB_DEFERRED_EXPORT int32_t lp_activate_deferred(uint32_t routeTag) {\n" ++
  "#if defined(__GNUC__) || defined(__clang__)\n" ++
  "  if (lakeport_activate_deferred != 0) {\n" ++
  "    g_lp_deferred_tag = routeTag;\n" ++
  "    g_lp_deferred_activator = lakeport_activate_deferred;\n" ++
  "    return 1;\n" ++
  "  }\n" ++
  "#endif\n" ++
  "  (void)routeTag;\n" ++
  "  return 0;\n" ++
  "}\n"

/-- Only compiler-owned split file names are retired between local builds. -/
private def generatedSplitArtifactName (name : String) : Bool := Id.run do
  let bare := if name.endsWith ".gz" then strTake name (name.length - 3)
    else if name.endsWith ".br" then strTake name (name.length - 3) else name
  if #["core.wasm", "chunk-deferred.wasm", "core.wasm.placeholders"].contains bare then return true
  for (stem, suffix) in #[("core-", ".wasm"), ("deferred-", ".wasm"),
      ("factory-", ".mjs"), ("placeholders-", ".map")] do
    if bare.startsWith stem && bare.endsWith suffix && bare.length == stem.length + 64 + suffix.length then
      if WasmSplit.validSplitManifestDigest (strTake (strDrop bare stem.length) 64) then return true
  return false

/-- Run `lakeport build web <project>`. -/
def buildWeb (projectDir : System.FilePath) (distOverride : Option System.FilePath := none)
    (quiet : Bool := false) (release : Bool := false) (modeOverride : Option String := none)
    (command : String := "build") (splitOverride : Option Bool := none) (sizeMax : Bool := false)
    (noLto : Bool := false) :
    IO (Except CliError BuildResult) := do
  -- Fail fast on invalid common worker budget (`LAKEPORT_JOBS`) before any mutation or Lean work.
  match ← WasmCache.resolveCommonWorkerBudgetEnv with
  | .ok _ => pure ()
  | .error msg => return .error (.toolError msg)
  let st0 ← match ← initPipeline projectDir "web" true true quiet (command := command) (release := release) with
    | .ok s => pure s
    | .error e => return .error e
  let effectiveSplitOverride := match splitOverride with
    | some value => some value
    | none => st0.app.lakeport.web.split
  if effectiveSplitOverride == some true then
    for name in splitRuntimeFiles do
      if !(← (Toolchain.webRuntimeDir / name).pathExists) then
        return .error (.toolError "verified split frontend is unavailable; update the SDK or use --no-split")
  let stCheck ← match ← runCheckPipeline st0 with
    | .ok s => pure s
    | .error e => return .error e
  let t0 ← Ffi.nowMs
  let dist := distOverride.getD (stCheck.app.root / stCheck.app.lakeport.outDir / "web")
  let stNat ← match ← stepNatlit stCheck (stCheck.buildDir / "w32") with
    | .ok s => pure s
    | .error e => return .error e
  let linkMods := computeClosure stNat rootModuleName

  let _ ← Toolchain.checkPins Toolchain.webrtPins "web runtime"
  let profile := if release then "release" else "debug"
  let cacheDir := stNat.dotDir / "cache" / s!"obj-web-{profile}"
  let rootFlag := "-DLP_ROOT_INIT=initialize_" ++ rootModuleName
  let wasmDir := dist / "wasm"
  let outJs := wasmDir / "app_lp2.js"
  let expArg := "-sEXPORTED_FUNCTIONS=" ++ ",".intercalate (Toolchain.wasmRuntimeExports.toList.map ("_" ++ ·))

  for archive in #[Toolchain.closureArchive, Toolchain.stdArchive] do
    Toolchain.validateResource archive

  -- Ensure Emscripten sysroot archives are pre-seeded from persistent runtime-cache and that their
  -- sanity record matches this toolchain (otherwise Emscripten erases them and rebuilds the sysroot).
  let (emCacheOk, emCacheHow, emSanity) ← WasmCache.ensureWarmEmCacheStatus
  if !emCacheOk then
    logLine stNat s!"  warning: em-cache not reusable ({emCacheHow}; sanity={emSanity.status}{if emSanity.detail.isEmpty then "" else ": " ++ emSanity.detail}); Emscripten will build sysroot libraries during this build (several minutes, once per install)"
  let emCacheJson := Lean.Json.mkObj [("reusable", .bool emCacheOk), ("seed", .str emCacheHow), ("sanity", emSanity.toJson)]

  -- Release post-link Binaryen step. Emscripten's link already runs `wasm-opt -Oz` (with names kept by
  -- `--profiling-funcs`); by default Lakeport only regenerates the symbol map and strips names/producers.
  -- `--size-max` (and `--distribute`) adds a second full `-Oz` pass: measured 2 258 550 B vs 2 270 980 B
  -- (gzip 416 631 vs 417 360) for ~10 s on the mobile template (t3-dev, 2026-11-29).
  let postOptLevel : Array String := if sizeMax then #["-Oz"] else #[]
  let postLinkDesc := s!"wasm-opt {" ".intercalate (postOptLevel ++ Toolchain.wasmOptFeatureFlags).toList} --strip-debug --strip-producers"
  -- Compile (header-verified L1+L2 content-addressed cache, parallel misses) + tree-shake + link.
  -- Release links are content-addressed (`WasmCache.linkCacheKey`): a hit restores the post-processed
  -- wasm/js/symbol map and skips em++ and wasm-opt; every audit below still runs on the restored bytes.
  let compileAndLink (lto : Bool) : IO (Except CliError (WasmCache.FastObjOutcome × Toolchain.RunEmResult × Lean.Json × Option String × Bool)) := do
    let baseFl ← if release then Toolchain.cflagsWasmRelease lto else WasmCache.cflagsWasmDev
    let fl := baseFl ++ #["-DLEAN_EMSCRIPTEN"]
    let strict := (← Toolchain.strictShimFlags).map fun f =>
      if f == "-O3" then (if release then "-Oz" else "-O1") else f
    let hostFlags := strict ++ (if release && lto then #["-flto"] else #[])
    let shimFl := hostFlags ++ #["-I", Toolchain.hostDir.toString, rootFlag,
      "-DLP_ROOT_CREATE=lp_web_root_create", "-DLP_ROOT_STEP=lp_web_root_step"]
    let deferredShimSrc := stNat.buildDir / "w32" / "lp_web_deferred_shim.c"
    IO.FS.createDirAll (stNat.buildDir / "w32")
    let writeDeferredShim ←
      if ← deferredShimSrc.pathExists then
        pure ((← IO.FS.readFile deferredShimSrc) != lpWebDeferredShimC)
      else
        pure true
    if writeDeferredShim then
      IO.FS.writeFile deferredShimSrc lpWebDeferredShimC
    let jobs : Array WasmCache.FastObjJob := ((linkMods.map fun name =>
        ({ name, src := stNat.buildDir / "w32" / (name ++ ".w32.c"), flags := fl } : WasmCache.FastObjJob))).push
      { name := "lakeport_runtime", src := Toolchain.shimPath, flags := shimFl }
    let commonHost := Toolchain.repoDir / "packages/lakeport-host/native"
    let jobs := jobs ++ #[
      { name := "lp_web_deferred_shim", src := deferredShimSrc, flags := fl },
      { name := "canonical_wire", src := Toolchain.repoDir / "packages/lakeport-desktop/linux/lp2_wire_native.c", flags := hostFlags },
      { name := "canonical_web_host", src := commonHost / "web_host.c", flags := hostFlags },
      { name := "canonical_web_codec", src := commonHost / "web_codec.c", flags := hostFlags },
      { name := "canonical_web_codec_values", src := commonHost / "web_codec_values.c", flags := hostFlags },
      { name := "canonical_web_projection", src := commonHost / "web_projection.c", flags := hostFlags }
    ]
    let outcome ← match ← Progress.withWorkHeartbeat "wasm:link" "emcc" s!"{jobs.size} units"
        (WasmCache.compileObjectsFast cacheDir profile jobs none (logLine stNat)) with
      | .ok o => pure o
      | .error e => return .error e
    let (tsObjs, tsJson, tsInputPins) ← match ← WasmCache.buildWasmInitTreeshake cacheDir profile outcome.objects release (release && lto) with
      | .ok (some ts) =>
        match ts.stubObj with
        | some objPath => pure (#[objPath.toString], ts.json, ts.inputPins)
        | none => pure (#[], ts.json, [])
      | .ok none => pure (#[], Lean.Json.mkObj [("enabled", .bool false), ("decision", .str "fallback_reference")], [])
      | .error err =>
        logLine stNat s!"  warning: init tree-shaker skipped ({headStr err 200})"
        pure (#[], Lean.Json.mkObj [("enabled", .bool false), ("decision", .str "rejected"), ("error", .str err)], [])
    removeDirRecursiveIfExists wasmDir
    IO.FS.createDirAll wasmDir
    let ld := (if release then Toolchain.ldflagsWasmRelease lto else WasmCache.ldflagsWasmDev)
    let linkArgs := ld ++ #[expArg] ++ (outcome.objects.map (·.toString)) ++ tsObjs ++ (Toolchain.baseLibs.map (·.toString)) ++ #["-o", outJs.toString]
    WasmCache.verifyInputPins tsInputPins
    let linkKey? ← if release then
        some <$> WasmCache.linkCacheKey linkArgs outJs.toString postLinkDesc
      else pure none
    if let some key := linkKey? then
      let symbolsOut := stNat.buildDir / "link-aux" / "app_lp2.js.symbols"
      IO.FS.createDirAll (stNat.buildDir / "link-aux")
      if ← WasmCache.linkCacheRestore profile key wasmDir symbolsOut then
        let (cmd, fullArgs) := Toolchain.lockedArgv Toolchain.emxxBin.toString linkArgs 3600
        return .ok (outcome, { exitCode := 0, stdout := "", stderr := "", seconds := 0.0, argv := #[cmd] ++ fullArgs }, tsJson, some key, true)
    let linkRes ← try
      Progress.withSubprocessHeartbeat "wasm:link" "em++" (if lto then s!"{profile} lto" else profile)
        (fun r => r.exitCode.toNat) (Toolchain.runEm Toolchain.emxxBin linkArgs)
    catch e =>
      if Toolchain.isLockTimeoutError e then return .error (.lockTimeout e.toString)
      throw e
    WasmCache.verifyInputPins tsInputPins
    if linkRes.exitCode != 0 then
      if Toolchain.isToolLockTimeout linkRes.exitCode linkRes.stderr then
        return .error (.lockTimeout (strTrim linkRes.stderr))
      return .error (.buildFailed #[{ file := "link", line := 1, col := 1, message := "em++ link failed: " ++ summarizeStderr linkRes.stderr 2000 }] "link")
    return .ok (outcome, linkRes, tsJson, linkKey?, false)

  let tLink0 ← Ffi.nowMs
  Progress.phaseStart "wasm:link" profile (if release then "measured 25–45 s release link, ~0 s on a link-cache hit" else "measured 2–6 s dev link")
  -- LTO is never dropped automatically: a failed release build fails. `--no-lto` is the explicit
  -- opt-out, and the choice is recorded in the report and the final summary line.
  let ltoUsed := release && !noLto
  let ltoReason :=
    if ltoUsed then
      "release: app/shim compiled with -Oz -flto -ffunction-sections -fdata-sections (LLVM bitcode LTO in wasm-ld) + -Wl,--gc-sections"
    else if release then
      "release without LTO (--no-lto): -Oz -ffunction-sections -fdata-sections + -Wl,--gc-sections"
    else
      "debug profile (-O1 fast link, no LTO)"
  let ltoFallbackDiag : Option String := none
  let (objOutcome, linkRes, treeshakeJson, linkKey?, linkCacheHit) ← match ← compileAndLink ltoUsed with
    | .ok r => pure r
    | .error e =>
      if ltoUsed then
        logLine stNat "  hint: this release build used -flto; if the failure is LTO-specific (e.g. a bitcode/codegen error), rebuild with `--no-lto`"
      return .error e
  let objRows := objOutcome.json

  let auxDir := stNat.buildDir / "link-aux"
  IO.FS.createDirAll auxDir
  let symRaw : System.FilePath := outJs.toString ++ ".symbols"
  let symMoved := auxDir / "app_lp2.js.symbols"
  if !linkCacheHit then
    if ← symMoved.pathExists then IO.FS.removeFile symMoved
    IO.FS.rename symRaw symMoved

  let outWasm := wasmDir / "app_lp2.wasm"
  let linkedWasmBytes ← fileSize outWasm

  -- Release: post-link wasm-opt (validated by its own exit status), replacing the linked module
  let mut wasmOptJson : Lean.Json := .null
  if release && linkCacheHit then
    wasmOptJson := Lean.Json.mkObj [("cached", .bool true), ("step", .str postLinkDesc), ("bytes_after", .num linkedWasmBytes)]
  if release && !linkCacheHit then
    let optOut := wasmDir / "app_lp2.opt.wasm"
    let optArgs := postOptLevel ++ Toolchain.wasmOptFeatureFlags ++
      #[s!"--symbolmap={symMoved}", "--strip-debug", "--strip-producers", outWasm.toString, "-o", optOut.toString]
    let optEnv ← Toolchain.buildEnv
    let ot0 ← Ffi.nowMs
    let optRes ← match ← Toolchain.withCompileLocksExcept (timeoutSec := 2400) (do
      Progress.withSubprocessHeartbeat "wasm:link" "wasm-opt" (if sizeMax then "-Oz" else "strip")
        (fun o => o.exitCode.toNat)
        (Toolchain.runCancellableProcess "/usr/bin/timeout"
          (#["--kill-after=5", "1800", Toolchain.wasmOptBin.toString] ++ optArgs)
          (env := optEnv) (timeoutSec := 1815))
    ) with
    | .ok r => pure r
    | .error e => return .error e
    let ot1 ← Ffi.nowMs
    if optRes.exitCode != 0 then
      if Toolchain.isToolLockTimeout optRes.exitCode optRes.stderr then
        return .error (.lockTimeout (strTrim optRes.stderr))
      return .error (.buildFailed #[{ file := outWasm.toString, line := 1, col := 1, message := s!"wasm-opt failed (exit {optRes.exitCode}): " ++ summarizeStderr optRes.stderr 2000, code := "wasm-opt" }] "wasm-opt")
    IO.FS.rename optOut outWasm
    wasmOptJson := Lean.Json.mkObj [
      ("tool", .str Toolchain.wasmOptBin.toString),
      ("argv", .arr ((#[Toolchain.wasmOptBin.toString] ++ optArgs).map Lean.Json.str)),
      ("bytes_before", .num linkedWasmBytes),
      ("bytes_after", .num (← fileSize outWasm)),
      ("seconds", jsonFloat (Float.ofNat (ot1 - ot0).toNat / 1000.0)),
      ("size_max", .bool sizeMax)
    ]
    if let some key := linkKey? then
      WasmCache.linkCacheStore profile key wasmDir symMoved

  let wasmBytes ← IO.FS.readBinFile outWasm
  let mjsText ← IO.FS.readFile outJs
  let symText ← IO.FS.readFile symMoved
  let wasmSha := Ffi.sha256Bytes wasmBytes
  let mjsSha := Ffi.sha256Str mjsText
  let symSha := Ffi.sha256Str symText

  -- Every current runtime export and runtime method must survive linking and wasm-opt
  let exportsJson ← match verifyLp2Exports wasmBytes mjsText with
    | .ok j => pure j
    | .error msg =>
      return .error (.buildFailed #[{ file := outWasm.toString, line := 1, col := 1, message := msg, code := "exports" }] "exports")

  -- Sync Emscripten symbol_lists back to persistent runtime cache so future cold tasks skip sysroot re-indexing
  WasmCache.syncEmSymbolListsBack

  let tLink1 ← Ffi.nowMs
  stNat.pipeline.recordPhase "wasm:link" (tLink1 - tLink0).toNat s!"{wasmBytes.size} B ({profile}, cache {objOutcome.hits}/{objOutcome.hits + objOutcome.misses})"
  logLine stNat s!"  link app_lp2.wasm {wasmBytes.size} bytes ({profile}, lto={ltoUsed}, cache {objOutcome.hits} hit/{objOutcome.misses} miss{if linkCacheHit then ", linked output cache hit" else ""}) {linkRes.seconds}s"

  -- Production + P2-1 symbol audit (in release, normalize Binaryen `byn$<pass>$<sym>` wrappers on an audit copy)
  let symAuditPath ←
    if release then
      let p := auxDir / "app_lp2.js.symbols.audit"
      IO.FS.writeFile p (normalizeBinaryenSymbolMap symText)
      pure p
    else
      pure symMoved
  let prodAudit ← VerifyStage3b.auditBundleSymbols symAuditPath outWasm outJs linkRes.argv
  let mut p21Pass := true
  let mut p21SymPairs : Array (String × Lean.Json) := #[]
  for s in Toolchain.p21Symbols do
    let sc := countSubstrStr symText s
    let wc := countSubBytes wasmBytes s.toUTF8
    let mc := countSubstrStr mjsText s
    if sc != 0 || wc != 0 || mc != 0 then p21Pass := false
    p21SymPairs := p21SymPairs.push (s, Lean.Json.mkObj [("symbol_map", .num sc), ("wasm_bytes", .num wc), ("mjs", .num mc)])
  let mut p21StrPairs : Array (String × Lean.Json) := #[]
  for s in Toolchain.p21Strings do
    let wc := countSubBytes wasmBytes s.toUTF8
    let sc := countSubstrStr symText s
    let mc := countSubstrStr mjsText s
    if wc != 0 || sc != 0 || mc != 0 then p21Pass := false
    p21StrPairs := p21StrPairs.push (s, Lean.Json.mkObj [("wasm_bytes", .num wc), ("symbol_map", .num sc), ("mjs", .num mc)])

  if !prodAudit.zeroForbidden || !p21Pass then
    return .error (.buildFailed #[{
      file := "audit", line := 1, col := 1, message := s!"production symbol audit failed: zeroForbidden={prodAudit.zeroForbidden}, p21Pass={p21Pass}; {prodAudit.summaryJson.compress}"
    }] "audit")

  -- Stage `dist/web/` (remove stale top-level routes/manifests/gzips while keeping freshly linked `wasm/`)
  let tStage0 ← Ffi.nowMs
  Progress.phaseStart "assets+bundle"
  if ← dist.pathExists then
    for e in (← dist.readDir) do
      if e.fileName != "wasm" then
        removeDirRecursiveIfExists e.path
  -- Clean stale hashed copies inside `wasm/` from prior builds while preserving fresh `app_lp2.{js,wasm}`
  if ← wasmDir.pathExists then
    for e in (← wasmDir.readDir) do
      if e.fileName.startsWith "app_lp2-" then
        removeDirRecursiveIfExists e.path
      else if generatedSplitArtifactName e.fileName then
        if (← Ffi.isSymlink e.path.toString) || !(← e.path.isDir) then
          IO.FS.removeFile e.path
  let rtDir := dist / "runtime"
  IO.FS.createDirAll rtDir
  let mut rtHashes : Array (String × Lean.Json) := #[]
  let mut rtHashInput := ""
  let mut stagedRuntimeFiles : Array String := #[]
  for f in runtimeFiles do
    if (← (Toolchain.webRuntimeDir / f).pathExists) || !splitRuntimeFiles.contains f then
      Toolchain.copyFileVerified (Toolchain.webRuntimeDir / f) (rtDir / f)
      stagedRuntimeFiles := stagedRuntimeFiles.push f
      let h ← Ffi.sha256File (rtDir / f).toString
      rtHashes := rtHashes.push (f, .str h)
      rtHashInput := rtHashInput ++ s!"{f}:{h}\n"

  Toolchain.copyFileVerified (stNat.cssOutDir / "bundle.css") (dist / "bundle.css")
  Toolchain.copyFileVerified (stNat.cssOutDir / "bundle.lpcss") (dist / "bundle.lpcss")

  -- Stage SDK fonts, project `assets/` (with optional content-hashing), custom fonts, and `public/`
  let assetsRes0 ← try
      Assets.stageProjectAssets stNat.app.root stNat.config.assets dist "web" none
    catch e =>
      return .error (.buildFailed #[{
        file := "assets", line := 1, col := 1, message := e.toString, code := "assets"
      }] "assets")

  -- Rewrite CSS `url(...)` references to hashed asset URLs when content-hashing is enabled (before gzip)
  let mut finalCssSha := stNat.bundleCssSha256
  if !assetsRes0.urlMap.isEmpty then
    let cssRawText ← IO.FS.readFile (dist / "bundle.css")
    let cssRewritten := Assets.rewriteCssAssetUrls cssRawText assetsRes0.urlMap
    if cssRewritten != cssRawText then
      IO.FS.writeFile (dist / "bundle.css") cssRewritten
      finalCssSha := Ffi.sha256Str cssRewritten

  -- Built-in content hashing for core web bundles in release builds so normal reloads never hit stale Wasm/CSS/runtime.
  let hashCoreBundles := release && stNat.config.assets.hash
  let mut bundleCssUrl := "/bundle.css"
  let mut hashedCssRel : Option String := none
  let mut wasmJsUrl := "/wasm/app_lp2.js"
  let mut wasmBinUrl := "/wasm/app_lp2.wasm"
  let mut hashedWasmJsRel : Option String := none
  let mut hashedWasmBinRel : Option String := none
  let mut runtimePrefix := "/runtime"
  if hashCoreBundles then
    let cssHash8 := strTake finalCssSha 8
    let cssRel := s!"bundle-{cssHash8}.css"
    Toolchain.copyFileVerified (dist / "bundle.css") (dist / cssRel)
    bundleCssUrl := "/" ++ cssRel
    hashedCssRel := some cssRel

    let wasmStemHash8 := strTake (Ffi.sha256Bytes (mjsText.toUTF8 ++ wasmBytes)) 8
    let jsRel := s!"wasm/app_lp2-{wasmStemHash8}.js"
    let binRel := s!"wasm/app_lp2-{wasmStemHash8}.wasm"
    Toolchain.copyFileVerified outJs (dist / jsRel)
    Toolchain.copyFileVerified outWasm (dist / binRel)
    wasmJsUrl := "/" ++ jsRel
    wasmBinUrl := "/" ++ binRel
    hashedWasmJsRel := some jsRel
    hashedWasmBinRel := some binRel

    let rtHash8 := strTake (Ffi.sha256Str rtHashInput) 8
    let hashedRtDir := dist / s!"runtime-{rtHash8}"
    IO.FS.createDirAll hashedRtDir
    for f in stagedRuntimeFiles do
      Toolchain.copyFileVerified (rtDir / f) (hashedRtDir / f)
    runtimePrefix := s!"/runtime-{rtHash8}"

  -- Rewrite sibling ESM imports + `/runtime/boot.mjs` inside staged `assets/*.mjs` and re-hash.
  let assetsRes ← rewriteAndRehashMjsAssets dist assetsRes0 runtimePrefix stNat.config.assets.hash

  -- Preserve each plugin's public web directory for relative ESM imports and assets.
  let webPluginsJson ← try
      Project.stageWebPlugins (Project.discoverPlugins stNat.app) dist
    catch e =>
      return .error (.buildFailed #[{
        file := "lakefile.toml", line := 1, col := 1, message := e.toString, code := "plugin"
      }] "dist")

  let lk := stNat.app.lakeport
  let webCfg := lk.web
  let mode := modeOverride.getD webCfg.mode
  let ssgRoutesEff := Project.effectiveSsgRoutes webCfg
  -- Compress before freezing split aliases so their metadata and .gz/.br variants
  -- describe the same available transfer artifacts as the ordinary factory.
  let brQuality : Nat := if release then 11 else 4
  let mut sizePairs : Array (String × Lean.Json) := #[]
  let mut wasmGz : Nat := 0
  let mut wasmBr : Nat := 0
  let mut jsRaw : Nat := 0
  let mut jsGz : Nat := 0
  let mut jsBr : Nat := 0
  let mut cssRaw : Nat := 0
  let mut cssGz : Nat := 0
  let mut cssBr : Nat := 0
  for (label, rel) in #[("wasm", "wasm/app_lp2.wasm"), ("js", "wasm/app_lp2.js"), ("css", "bundle.css")] do
    match ← gzipKeep (dist / rel) with
    | .ok (raw, gz) =>
      if label == "wasm" then wasmGz := gz
      else if label == "js" then jsRaw := raw; jsGz := gz
      else if label == "css" then cssRaw := raw; cssGz := gz
      sizePairs := sizePairs ++ #[(s!"{label}Bytes", Lean.Json.num raw), (s!"{label}GzipBytes", Lean.Json.num gz)]
    | .error msg =>
      return .error (.buildFailed #[{ file := (dist / rel).toString, line := 1, col := 1, message := msg, code := "gzip" }] "gzip")
    if let some (_, br) ← WasmCache.brotliKeep (dist / rel) brQuality then
      if label == "wasm" then wasmBr := br
      else if label == "js" then jsBr := br
      else if label == "css" then cssBr := br
      sizePairs := sizePairs.push (s!"{label}BrotliBytes", Lean.Json.num br)
  for (hRelOpt, srcRel) in #[(hashedWasmBinRel, "wasm/app_lp2.wasm"), (hashedWasmJsRel, "wasm/app_lp2.js"), (hashedCssRel, "bundle.css")] do
    if let some hRel := hRelOpt then
      -- A content-hashed copy has the same bytes as its source: copy the compressed siblings
      -- instead of compressing again (brotli q11 of the wasm alone is ~7 s).
      let same ← try pure ((← IO.FS.readBinFile (dist / hRel)) == (← IO.FS.readBinFile (dist / srcRel))) catch _ => pure false
      let srcGz : System.FilePath := (dist / srcRel).toString ++ ".gz"
      let srcBr : System.FilePath := (dist / srcRel).toString ++ ".br"
      if same && (← srcGz.pathExists) then
        Toolchain.copyFileVerified srcGz ((dist / hRel).toString ++ ".gz")
      else
        let _ ← gzipKeep (dist / hRel)
      if same && (← srcBr.pathExists) then
        Toolchain.copyFileVerified srcBr ((dist / hRel).toString ++ ".br")
      else
        let _ ← WasmCache.brotliKeep (dist / hRel) brQuality

  -- Emit the split artifact manifest (`dist/web/hydration-manifest.json`)
  -- and run real Binaryen `wasm-split` when splitting is enabled (`--split` or multi-route deferred config).
  let hydRoutes : Array WasmSplit.RouteHydrationEntry :=
    if mode == "ssg" then
      ssgRoutesEff.map fun r =>
        let isStatic := webCfg.staticOnlyRoutes.contains r
        let isDeferred := webCfg.deferredRoutes.contains r
        let htmlRel := if r == "/" then "index.html" else (strDropWhile r (· == '/')) ++ "/index.html"
        { route := r, htmlFile := htmlRel, staticOnly := isStatic,
          strategy := if isStatic then "static-only" else if isDeferred then "deferred" else "eager" }
    else
      let base := #[{ route := "/", htmlFile := "index.html", staticOnly := false, strategy := "eager" }]
      base ++ (webCfg.deferredRoutes.filter (· != "/")).map fun r =>
        let htmlRel := (strDropWhile r (· == '/')) ++ "/index.html"
        { route := r, htmlFile := htmlRel, staticOnly := false, strategy := "deferred" }
  let splitOpts : WasmSplit.SplitOptions := {
    splitOverride := effectiveSplitOverride
    deferredModules := webCfg.deferredModules
    deferredRoutes := webCfg.deferredRoutes
    verifyWithNode := true
    hostEpoch := lk.hostEpoch
  }
  let (hydrationManifestPath, hydrationManifestJson) ← match ← WasmSplit.emitHydrationManifest dist stNat.app.name mode release linkMods stNat.deps hydRoutes (some symMoved) splitOpts (contentAddressed := true) with
    | .ok result => pure result
    | .error err => return .error (.toolError s!"hydration manifest failed: {err}")

  let mut splitStartup : Option Lean.Json := none
  if effectiveSplitOverride == some true &&
      (hydrationManifestJson.getObjValAs? String "splitting_mode").toOption == some "wasm-split-deferred" then
    if !splitRuntimeFiles.all stagedRuntimeFiles.contains then
      return .error (.toolError "verified split frontend changed while staging")
    let contractText ← IO.FS.readFile (rtDir / "split-startup-contract.mjs")
    let manifestSha ← Ffi.sha256File hydrationManifestPath.toString
    let loadingMode := (hydrationManifestJson.getObjValAs? String "loading_mode").toOption.getD "verified-eager-joint"
    let descriptor ← match WasmSplit.makeSplitStartupDescriptorForMode contractText manifestSha loadingMode with
      | .ok value => pure value
      | .error err => return .error (.toolError s!"split startup contract failed: {err}")
    Toolchain.copyFileVerified hydrationManifestPath (dist / s!"hydration-manifest-{manifestSha}.json")
    splitStartup := some descriptor

  let title := webCfg.title.getD stNat.app.name
  let desc := webCfg.description.getD title
  let ep0 := lk.hostEpoch[0]?.getD 42
  let ep1 := lk.hostEpoch[1]?.getD 1
  let ep2 := lk.hostEpoch[2]?.getD 1
  let cmdAckJson : Lean.Json := match webCfg.commandAck with
    | none => .null
    | some ca => Lean.Json.mkObj [("messageId", .num ca.messageId), ("delayMs", .num ca.delayMs)]
  let mut cfgPairs : Array (String × Lean.Json) := #[
    ("app", .str stNat.app.name),
    ("title", .str title),
    ("wasm", .str wasmJsUrl),
    ("hostEpoch", Lean.Json.mkObj [("owner", .num ep0), ("lifetime", .num ep1), ("reload", .num ep2)]),
    ("caps", Lean.Json.mkObj [("publicCap", .num webCfg.caps.publicCap), ("heldCap", .num webCfg.caps.heldCap)]),
    ("glueAbi", .num 5),
    ("wireSchema", .num 3),
    ("commandAck", cmdAckJson),
    ("dragDrop", Lean.Json.mkObj [("messageId", .num 2)]),
    ("hmr", .bool (!release)),
    ("loading", .str webCfg.loading),
    ("failure", .str webCfg.failure)
  ]
  if let some descriptor := splitStartup then
    cfgPairs := cfgPairs.push ("splitStartup", descriptor)
  if !webPluginsJson.isEmpty then
    cfgPairs := cfgPairs.push ("plugins", .arr webPluginsJson)
  -- Inject strictly public (`LAKEPORT_PUBLIC_*`) env variables into `#lakeport-config` (never private secrets)
  let pubEnvPairs := stNat.config.env.publicVars.toList.map fun (k, v) => (k, Lean.Json.str v)
  if !pubEnvPairs.isEmpty then
    cfgPairs := cfgPairs.push ("env", Lean.Json.mkObj pubEnvPairs)
  if !webCfg.routes.isEmpty then
    let mut rtPairs : List (String × Lean.Json) := [("/", .str title)]
    for rm in webCfg.routes do
      if let some rt := rm.title then
        rtPairs := rtPairs.filter (fun p => p.1 != rm.route) ++ [(rm.route, .str rt)]
    cfgPairs := cfgPairs.push ("defaultTitle", .str title)
    cfgPairs := cfgPairs.push ("routeTitles", Lean.Json.mkObj rtPairs)
  let cfgJson := Lean.Json.mkObj cfgPairs.toList
  let mut iconTags : Array String := #[]
  match webCfg.favicon with
  | some favRel =>
    let favUrl := lookupStagedAssetUrl assetsRes favRel
    let favMime := Assets.assetMimeType favRel
    iconTags := iconTags.push s!"  <link rel=\"icon\" type=\"{favMime}\" href=\"{htmlEscape favUrl}\">"
  | none =>
    iconTags := iconTags.push "  <link rel=\"icon\" href=\"data:,\">"
  if ← (dist / "favicon.ico").pathExists then
    iconTags := iconTags.push "  <link rel=\"icon\" href=\"/favicon.ico\" sizes=\"any\">"
  if ← (dist / "apple-touch-icon.png").pathExists then
    iconTags := iconTags.push "  <link rel=\"apple-touch-icon\" href=\"/apple-touch-icon.png\">"
  let tpl ← IO.FS.readFile (Toolchain.cliDir / "templates/index.html")
  let mut html := tpl.replace "{{TITLE}}" (htmlEscape title)
  html := html.replace "{{DESCRIPTION}}" (htmlEscape desc)
  html := html.replace
    ("<meta name=\"theme-color\" content=\"{{THEME_COLOR}}\">")
    ("<meta name=\"theme-color\" content=\"" ++ htmlEscape webCfg.themeColor ++ "\">\n" ++ "\n".intercalate iconTags.toList)
  html := html.replace "{{THEME_COLOR}}" (htmlEscape webCfg.themeColor)
  html := html.replace "{{LOADING}}" (htmlEscape webCfg.loading)
  html := html.replace "{{CONFIG}}" (cfgJson.compress.replace "</" "<\\/")
  if splitStartup.isSome then
    -- No legacy monolithic or unverified factory preload on verified split startup.
    html := html.replace "  <link rel=\"preload\" href=\"/wasm/app_lp2.wasm\" as=\"fetch\" type=\"application/wasm\" crossorigin>\n" ""
    html := html.replace "  <link rel=\"modulepreload\" href=\"/wasm/app_lp2.js\">\n" ""
  html := html.replace "href=\"/wasm/app_lp2.wasm\"" s!"href=\"{wasmBinUrl}\""
  html := html.replace "href=\"/wasm/app_lp2.js\"" s!"href=\"{wasmJsUrl}\""
  html := html.replace "href=\"/bundle.css\"" s!"href=\"{bundleCssUrl}\""
  html := html.replace "href=\"/runtime/" s!"href=\"{runtimePrefix}/"
  html := html.replace "from '/runtime/boot.mjs'" s!"from '{runtimePrefix}/boot.mjs'"
  if let some entryRel := webCfg.entry then
    let entryUrl := lookupStagedAssetUrl assetsRes entryRel
    html := replaceBetween html "<script type=\"module\">" "</script>"
      s!"<script type=\"module\" src=\"{htmlEscape entryUrl}\"></script>"
  IO.FS.writeFile (dist / "index.html") html

  -- Gatsby-style multi-entry SSG (build-time pre-render only, ZERO SSR); runs AFTER the gzip step
  let siteDisplayName :=
    match title.splitOn "|" with
    | first :: _ => let s := strTrim first; if s.isEmpty then stNat.app.name else s
    | [] => stNat.app.name
  let ssgJson : Lean.Json ←
    if mode == "ssg" then
      match ← runSsgPrerender dist ssgRoutesEff webCfg.staticOnlyRoutes with
      | .ok j =>
        if webCfg.siteOrigin.isSome || !webCfg.routes.isEmpty then
          let ssgTitles ← readSsgRouteTitles dist j
          for r in ssgRoutesEff do
            let htmlRel := if r == "/" then "index.html" else (strDropWhile r (· == '/')) ++ "/index.html"
            let fp := dist / htmlRel
            if ← fp.pathExists then
              let rawHtml ← IO.FS.readFile fp
              let seoHtml := applyWebRouteSeo rawHtml webCfg siteDisplayName title desc r (ssgTitles.get? r)
              if seoHtml != rawHtml then
                IO.FS.writeFile fp seoHtml
                let _ ← gzipKeep fp
                let _ ← WasmCache.brotliKeep fp brQuality
        pure j
      | .error e => return .error e
    else
      if webCfg.siteOrigin.isSome || !webCfg.routes.isEmpty then
        let seoHtml := applyWebRouteSeo html webCfg siteDisplayName title desc "/"
        if seoHtml != html then
          html := seoHtml
          IO.FS.writeFile (dist / "index.html") html
      match ← gzipKeep (dist / "index.html") with
      | .ok (raw, gz) =>
        sizePairs := sizePairs ++ #[("htmlBytes", Lean.Json.num raw), ("htmlGzipBytes", Lean.Json.num gz)]
        if let some (_, br) ← WasmCache.brotliKeep (dist / "index.html") brQuality then
          sizePairs := sizePairs.push ("htmlBrotliBytes", Lean.Json.num br)
        pure .null
      | .error msg =>
        return .error (.buildFailed #[{ file := (dist / "index.html").toString, line := 1, col := 1, message := msg, code := "gzip" }] "gzip")

  let edgeRoutes := if mode == "ssg" then ssgRoutesEff else #["/"]
  emitStaticWebEdgeFiles dist webCfg edgeRoutes bundleCssUrl wasmJsUrl wasmBinUrl runtimePrefix assetsRes release

  -- Run Vite-style `optimizeBundle` -> `generateBundle` -> `writeBundle` hooks
  let tBund0 ← Ffi.nowMs
  let mut bundleState : PluginHooks.BundleState := {
    target := "web"
    distDir := dist
    artifacts := #[
      { fileName := "wasm/app_lp2.wasm", kind := "wasm", sha256 := wasmSha, bytes := wasmBytes.size },
      { fileName := "wasm/app_lp2.js", kind := "js", sha256 := mjsSha, bytes := mjsText.toUTF8.size },
      { fileName := "bundle.css", kind := "css", sha256 := finalCssSha, bytes := cssRaw },
      { fileName := "bundle.lpcss", kind := "lpcss", sha256 := stNat.bundleLpcssSha256, bytes := (← fileSize (dist / "bundle.lpcss")) },
      { fileName := "index.html", kind := "html", sha256 := Ffi.sha256Str html, bytes := html.toUTF8.size }
    ] ++ (assetsRes.assets.map fun a => {
      fileName := a.outputRel, kind := a.kind, sha256 := a.sha256, bytes := a.bytes, sourcePath := some a.sourceRel
    }) ++ (assetsRes.fonts.map fun f => {
      fileName := f.outputRel, kind := "font", sha256 := f.sha256, bytes := f.bytes, sourcePath := some f.sourceRel
    })
  }
  bundleState ← match ← stNat.pipeline.runOptimizeBundle bundleState with
    | .ok b => pure b
    | .error e => return .error e
  bundleState ← match ← stNat.pipeline.runGenerateBundle bundleState with
    | .ok b => pure b
    | .error e => return .error e
  match ← stNat.pipeline.runWriteBundle bundleState with
    | .ok () => pure ()
    | .error e => return .error e
  let tBund1 ← Ffi.nowMs
  stNat.pipeline.recordPhase "assets+bundle" (tBund1 - tStage0).toNat
    s!"{assetsRes.assets.size} assets, {assetsRes.fonts.size} fonts, {assetsRes.publicFiles.size} public, {bundleState.extraFiles.size} plugin file(s)"
  let _ := tBund0

  if let some descriptor := splitStartup then
    let manifestSha ← match descriptor.getObjValAs? String "sha256" with
      | .ok value => pure value
      | .error err => return .error (.toolError err)
    match ← WasmSplit.verifySplitStartupArtifacts dist manifestSha with
    | .ok () => pure ()
    | .error err => return .error (.toolError s!"final split artifact admission failed: {err}")

  let distListing ← listFilesRelSorted dist
  let mut distHashes : Array (String × Lean.Json) := #[]
  for relF in distListing do
    let fh ← Ffi.sha256File (dist / relF).toString
    distHashes := distHashes.push (relF, .str fh)

  let hasImportMetaWasmUrl :=
    countSubstrStr mjsText "new URL(\"app_lp2.wasm\",import.meta.url)" == 1 ||
    countSubstrStr mjsText "new URL('app_lp2.wasm', import.meta.url)" == 1 ||
    countSubstrStr mjsText "new URL('app_lp2.wasm',import.meta.url)" == 1
  let linkPhase := Lean.Json.mkObj [
    ("lean_emscripten_define", .bool true),
    ("profile", .str profile),
    ("lto", .bool ltoUsed),
    ("lto_reason", .str ltoReason),
    ("lto_fallback_error", match ltoFallbackDiag with | some s => .str s | none => .null),
    ("init_treeshake", treeshakeJson),
    ("link_argv", .arr (linkRes.argv.map Lean.Json.str)),
    ("mjs", .str outJs.toString),
    ("mjs_sha256", .str mjsSha),
    ("mjs_bytes", .num mjsText.toUTF8.size),
    ("wasm", .str outWasm.toString),
    ("wasm_sha256", .str wasmSha),
    ("wasm_bytes", .num wasmBytes.size),
    ("wasm_bytes_linked", .num linkedWasmBytes),
    ("wasm_opt", wasmOptJson),
    ("symbols", .str symMoved.toString),
    ("symbols_sha256", .str symSha),
    ("symbols_note", .str (if release then "symbol map is from the em++ link output (pre-wasm-opt indices)" else "symbol map matches the shipped wasm")),
    ("link_modules", .arr (linkMods.map Lean.Json.str)),
    ("objects", objRows),
    ("exports_check", exportsJson),
    ("js_references_wasm_via_import_meta_url", .bool hasImportMetaWasmUrl)
  ]
  let auditPhase := Lean.Json.mkObj [
    ("_zero_forbidden", .bool prodAudit.zeroForbidden),
    ("summary", prodAudit.summaryJson),
    ("P2_1", Lean.Json.mkObj [
      ("pass", .bool p21Pass),
      ("symbols", Lean.Json.mkObj p21SymPairs.toList),
      ("strings", Lean.Json.mkObj p21StrPairs.toList)
    ])
  ]
  let distWebPhase := Lean.Json.mkObj [
    ("dir", .str dist.toString),
    ("listing", .arr (distListing.map Lean.Json.str)),
    ("config", cfgJson),
    ("runtime_sha256", Lean.Json.mkObj rtHashes.toList),
    ("files_sha256", Lean.Json.mkObj distHashes.toList),
    ("assets_manifest", assetsRes.toManifestJson "web"),
    ("hydration_manifest", hydrationManifestJson),
    ("bundle_hooks", bundleState.toJson)
  ]
  let t1 ← Ffi.nowMs
  let webSecs := Float.ofNat (t1 - t0).toNat / 1000.0
  let mut stFinal := { stNat with bundleCssSha256 := finalCssSha }
  stFinal := setPhase stFinal "link" linkPhase
  stFinal := setPhase stFinal "audit" auditPhase
  stFinal := setPhase stFinal "dist_web" distWebPhase
  stFinal := setPhase stFinal "web_seconds" (jsonFloat webSecs)
  stFinal := setPhase stFinal "object_cache" objRows
  stFinal := setPhase stFinal "sizes" (Lean.Json.mkObj sizePairs.toList)
  stFinal := setPhase stFinal "ssg" ssgJson

  let timings ← stFinal.pipeline.getTimings
  let sizesJson := Lean.Json.mkObj sizePairs.toList
  let mut repJson := buildReportJson stFinal timings
  repJson := setTop repJson "profile" (.str profile)
  repJson := setTop repJson "release" (.bool release)
  repJson := setTop repJson "mode" (.str mode)
  repJson := setTop repJson "lto" (Lean.Json.mkObj [("enabled", .bool ltoUsed), ("reason", .str ltoReason)])
  repJson := setTop repJson "initTreeshake" treeshakeJson
  repJson := setTop repJson "emCache" emCacheJson
  let linkKeyJson : Lean.Json := match linkKey? with
    | some k => .str k
    | none => .null
  repJson := setTop repJson "linkCache" (Lean.Json.mkObj [("enabled", .bool linkKey?.isSome),
    ("hit", .bool linkCacheHit), ("key", linkKeyJson)])
  repJson := setTop repJson "sizes" sizesJson
  repJson := setTop repJson "wasmBytes" (.num wasmBytes.size)
  repJson := setTop repJson "wasmGzipBytes" (.num wasmGz)
  repJson := setTop repJson "wasmBrotliBytes" (.num wasmBr)
  repJson := setTop repJson "jsBytes" (.num jsRaw)
  repJson := setTop repJson "jsGzipBytes" (.num jsGz)
  repJson := setTop repJson "jsBrotliBytes" (.num jsBr)
  repJson := setTop repJson "cssBytes" (.num cssRaw)
  repJson := setTop repJson "cssGzipBytes" (.num cssGz)
  repJson := setTop repJson "cssBrotliBytes" (.num cssBr)
  repJson := setTop repJson "objectCache" (Lean.Json.mkObj [
    ("dir", .str cacheDir.toString), ("hits", .num objOutcome.hits), ("misses", .num objOutcome.misses)])
  repJson := setTop repJson "exportsCheck" exportsJson
  repJson := setTop repJson "ssg" ssgJson
  Toolchain.saveJson (stFinal.buildDir / "build-manifest.json") repJson
  if !quiet then
    logLine stFinal (Pipeline.formatPhaseReport timings)
  let baseRes := finalizeResult stFinal dist timings
  let ssgCount := match ssgJson.getObjVal? "routes" with
    | .ok (.arr xs) => xs.size
    | _ => 0
  return .ok { baseRes with
    reportJson := repJson
    wasmPath := some outWasm
    wasmBytes := wasmBytes.size
    wasmSha256 := wasmSha
    wasmGzipBytes := wasmGz
    ltoEnabled := ltoUsed
    release := release
    objCacheHits := objOutcome.hits
    objCacheMisses := objOutcome.misses
    ssgRoutes := ssgCount
  }


end LakeportCli.Build
