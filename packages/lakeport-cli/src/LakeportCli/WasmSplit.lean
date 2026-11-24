import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.WasmCache
import LakeportCli.SizeReport

namespace LakeportCli.WasmSplit

/-! ## Progressive Hydration Manifest & Real Binaryen `wasm-split` Code-Splitting

Implements real Binaryen `wasm-split` multi-chunk emission and deterministic
`dist/web/hydration-manifest.json` generation:
- Inspects the linked Wasm module (imports, exports, defined functions, `name` section,
  and `.symbols` map) together with the Lean module dependency DAG (`moduleOrder`, `moduleDeps`).
- When splitting is enabled (`--split`, `[lakeport.web].split = true`, or multi-route deferred
  config when `--no-split` is not set) and Binaryen `wasm-split` is available:
  - Computes the deferred function set (excluding runtime exports, initializers, and C host glue).
  - Invokes `wasm-split --split --split-funcs=@...` with Emscripten/Lean EH flags
    (`--enable-exception-handling --enable-sign-ext --enable-mutable-globals`),
    `--placeholder-namespace=lakeport_placeholders`, `--import-namespace=lakeport_primary`,
    `--export-prefix=lp_split_`, and `--placeholdermap`.
  - Emits real `wasm/core.wasm`, `wasm/chunk-deferred.wasm`, and `wasm/core.wasm.placeholders`
    (plus pre-compressed `.gz` / `.br` variants) with exact SHA-256 digests and sizes recorded in
    `hydration-manifest.json` (`"splitting_mode": "wasm-split-deferred"`).
- Falls back cleanly and honestly to `"splitting_mode": "eager-core"` when single-route without
  `--split`, explicitly disabled via `--no-split`, or when `wasm-split` is absent. -/

structure RouteHydrationEntry where
  route : String
  htmlFile : String
  staticOnly : Bool
  strategy : String -- "eager" | "visible" | "interaction" | "idle" | "static-only"
  deriving Repr, Inhabited

structure SplitOptions where
  /-- `some true` forces splitting (`--split`), `some false` disables (`--no-split`), `none` = auto. -/
  splitOverride : Option Bool := none
  /-- Explicitly deferred Lean module names (from `[lakeport.web].deferredModules`). -/
  deferredModules : Array String := #[]
  /-- Explicitly deferred route paths (from `[lakeport.web].deferredRoutes`). -/
  deferredRoutes : Array String := #[]
  /-- Optional explicit Binaryen function IDs/names to split (primarily for deterministic testing). -/
  explicitSplitFuncs : Array String := #[]
  /-- When true, also validates emitted primary + secondary chunks with Node `WebAssembly.compile`. -/
  verifyWithNode : Bool := false
  deriving Repr, Inhabited

structure WasmFuncTable where
  numFuncImports : Nat
  numDefinedFuncs : Nat
  exportedFuncIdxs : Std.HashSet Nat
  nameSectionFuncs : Std.HashMap Nat String
  symbolMapFuncs : Std.HashMap Nat String
  hasNameSection : Bool
  deriving Inhabited

structure SplitExecutionResult where
  coreWasmPath : System.FilePath
  deferredWasmPath : System.FilePath
  placeholderMapPath : System.FilePath
  placeholderCount : Nat
  splitFuncCount : Nat
  deferredModules : Array String
  nodeVerified : Bool
  argv : Array String
  deriving Repr, Inhabited

private def readUleb128 (bs : ByteArray) (pos0 : Nat) : Nat × Nat := Id.run do
  let mut result : Nat := 0
  let mut shift : Nat := 0
  let mut pos := pos0
  while pos < bs.size do
    let b := (bs.get! pos).toNat
    pos := pos + 1
    result := result ||| ((b &&& 0x7f) <<< shift)
    if (b &&& 0x80) == 0 then break
    shift := shift + 7
    if shift >= 63 then break
  return (result, pos)

private def readWasmStr (bs : ByteArray) (pos0 : Nat) : String × Nat :=
  let (len, p1) := readUleb128 bs pos0
  let p2 := min bs.size (p1 + len)
  ((String.fromUTF8? (bs.extract p1 p2)).getD "", p2)

private def parseNameSection (bs : ByteArray) (secStart secEnd : Nat) : Std.HashMap Nat String := Id.run do
  let mut m : Std.HashMap Nat String := {}
  let mut pos := secStart
  while pos < secEnd do
    let subId := (bs.get! pos).toNat
    pos := pos + 1
    let (subLen, p1) := readUleb128 bs pos
    let subEnd := min secEnd (p1 + subLen)
    if subId == 1 then
      let (cnt, p2) := readUleb128 bs p1
      let mut fp := p2
      for _ in [0:cnt] do
        if fp >= subEnd then break
        let (idx, p3) := readUleb128 bs fp
        let (nm, p4) := readWasmStr bs p3
        m := m.insert idx nm
        fp := p4
    pos := subEnd
  return m

private def loadSymbolsFile (symPath? : Option System.FilePath) (wasmPath : System.FilePath) : IO (Std.HashMap Nat String) := do
  let mut cands : Array System.FilePath := #[]
  if let some p := symPath? then cands := cands.push p
  cands := cands.push (System.FilePath.mk (wasmPath.toString ++ ".symbols"))
  let mut m : Std.HashMap Nat String := {}
  for sp in cands do
    if ← sp.pathExists then
      let text ← IO.FS.readFile sp
      for line in text.splitOn "\n" do
        let t := strTrim line
        if t.isEmpty then continue
        match t.splitOn ":" with
        | idxStr :: rest =>
          if let some idx := idxStr.toNat? then
            if !m.contains idx then
              m := m.insert idx (":".intercalate rest)
        | _ => pure ()
      if !m.isEmpty then break
  pure m

/-- Inspect a `.wasm` binary to extract imported function count, defined function count,
    exported function indices, custom `name` section entries, and optional `.symbols` map. -/
def inspectWasmFuncs (wasmPath : System.FilePath) (extraSymPath : Option System.FilePath := none) :
    IO (Except String WasmFuncTable) := do
  if !(← wasmPath.pathExists) then
    return .error s!"Wasm file not found: {wasmPath}"
  let bs ← IO.FS.readBinFile wasmPath
  if bs.size < 8 || bs.get! 0 != 0x00 || bs.get! 1 != 0x61 || bs.get! 2 != 0x73 || bs.get! 3 != 0x6d then
    return .error s!"Not a valid Wasm binary: {wasmPath}"
  let mut numFuncImports : Nat := 0
  let mut numDefinedFuncs : Nat := 0
  let mut exportedFuncIdxs : Std.HashSet Nat := {}
  let mut nameSectionFuncs : Std.HashMap Nat String := {}
  let mut hasNameSection : Bool := false

  let mut pos : Nat := 8
  while pos < bs.size do
    let secId := (bs.get! pos).toNat
    pos := pos + 1
    let (secLen, payloadStart) := readUleb128 bs pos
    let payloadEnd := min bs.size (payloadStart + secLen)
    if secId == 0 then
      let (cname, pAfter) := readWasmStr bs payloadStart
      if cname == "name" then
        hasNameSection := true
        nameSectionFuncs := parseNameSection bs pAfter payloadEnd
    else if secId == 2 then
      let (cnt, p1) := readUleb128 bs payloadStart
      let mut ip := p1
      for _ in [0:cnt] do
        if ip >= payloadEnd then break
        let (_, p2) := readWasmStr bs ip
        let (_, p3) := readWasmStr bs p2
        if p3 >= payloadEnd then break
        let kind := (bs.get! p3).toNat
        ip := p3 + 1
        if kind == 0 then
          numFuncImports := numFuncImports + 1
          let (_, p4) := readUleb128 bs ip; ip := p4
        else if kind == 1 then
          ip := ip + 1
          if ip < payloadEnd then
            let flags := (bs.get! ip).toNat; ip := ip + 1
            let (_, p4) := readUleb128 bs ip; ip := p4
            if (flags &&& 1) != 0 then
              let (_, p5) := readUleb128 bs ip; ip := p5
        else if kind == 2 then
          if ip < payloadEnd then
            let flags := (bs.get! ip).toNat; ip := ip + 1
            let (_, p4) := readUleb128 bs ip; ip := p4
            if (flags &&& 1) != 0 then
              let (_, p5) := readUleb128 bs ip; ip := p5
        else if kind == 3 then
          ip := ip + 2
        else if kind == 4 then
          ip := ip + 1
          let (_, p4) := readUleb128 bs ip; ip := p4
        else
          break
    else if secId == 3 then
      let (cnt, _) := readUleb128 bs payloadStart
      numDefinedFuncs := cnt
    else if secId == 7 then
      let (cnt, p1) := readUleb128 bs payloadStart
      let mut ep := p1
      for _ in [0:cnt] do
        if ep >= payloadEnd then break
        let (_, p2) := readWasmStr bs ep
        if p2 >= payloadEnd then break
        let kind := (bs.get! p2).toNat
        let (idx, p3) := readUleb128 bs (p2 + 1)
        if kind == 0 then
          exportedFuncIdxs := exportedFuncIdxs.insert idx
        ep := p3
    pos := payloadEnd

  let symbolMapFuncs ← loadSymbolsFile extraSymPath wasmPath
  return .ok {
    numFuncImports, numDefinedFuncs, exportedFuncIdxs,
    nameSectionFuncs, symbolMapFuncs, hasNameSection
  }

/-- Probe whether Binaryen `wasm-split` is present in the configured Emscripten toolchain. -/
def probeWasmSplit : IO (Bool × String) := do
  let bin := Toolchain.wasmSplitBin
  if !(← bin.pathExists) then
    return (false, "not-installed")
  let r ← try IO.Process.output { cmd := bin.toString, args := #["--version"] }
    catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
  if r.exitCode == 0 then
    return (true, strTrim r.stdout)
  else
    return (true, bin.toString)

private def isCoreRuntimeModule (modName : String) : Bool :=
  modName == "LakeportAppRoot" ||
  modName == "Init" || modName.startsWith "Init." ||
  modName == "Std" || modName.startsWith "Std." ||
  modName == "Lakeport" || modName.startsWith "Lakeport." ||
  modName == "LakeportStyle" || modName.startsWith "LakeportStyle." ||
  modName == "LakeportWeb" || modName.startsWith "LakeportWeb." ||
  modName == "LakeportHost" || modName.startsWith "LakeportHost." ||
  modName == "LakeportRouter" || modName.startsWith "LakeportRouter." ||
  modName == "LakeportEffects" || modName.startsWith "LakeportEffects." ||
  modName == "LakeportSignals" || modName.startsWith "LakeportSignals." ||
  modName == "LakeportCodec" || modName.startsWith "LakeportCodec." ||
  modName == "LakeportDataCodec" || modName.startsWith "LakeportDataCodec." ||
  modName == "LakeportJson" || modName.startsWith "LakeportJson." ||
  modName == "LakeportXml" || modName.startsWith "LakeportXml."

/-- Mangle a Lean module name (`Foo.Bar`) to its Lean C symbol prefix (`l_Foo_Bar_`). -/
def leanModuleSymbolPrefix (modName : String) : String :=
  "l_" ++ (modName.replace "." "_") ++ "_"

private def isProtectedSymbol (sym : String) : Bool :=
  let s := if sym.startsWith "_" then strDrop sym 1 else sym
  s.isEmpty ||
  s.startsWith "lp_" ||
  s.startsWith "lean_" ||
  s.startsWith "__" ||
  s.startsWith "initialize_" ||
  s.startsWith "runtime_initialize_" ||
  s.startsWith "builtin_initialize_" ||
  s.startsWith "l_LakeportAppRoot_" ||
  s.startsWith "_start" ||
  s == "main" ||
  s.startsWith "emscripten_" ||
  s.startsWith "dlmalloc" || s.startsWith "dlfree" ||
  s.startsWith "malloc" || s.startsWith "free" ||
  s.startsWith "stackSave" || s.startsWith "stackRestore" || s.startsWith "stackAlloc"

/-- Determine which Lean modules and Wasm function identifiers should be moved to the deferred chunk. -/
def computeDeferredTargets
    (ft : WasmFuncTable)
    (moduleOrder : Array String)
    (moduleDeps : Std.HashMap String (Array String))
    (routes : Array RouteHydrationEntry)
    (opts : SplitOptions) : Array String × Array String := Id.run do
  -- 1. Explicit function list override (used for deterministic tests or CLI overrides)
  if !opts.explicitSplitFuncs.isEmpty then
    return (opts.deferredModules, opts.explicitSplitFuncs)

  -- 2. Select candidate deferred Lean modules from DAG
  let userMods := moduleOrder.filter fun m => !isCoreRuntimeModule m
  let routeHints : Array String := (opts.deferredRoutes ++ (routes.filter (fun r => !r.staticOnly && r.route != "/")).map (·.route)).filterMap fun r =>
    let seg := strTrim (strDropWhile r (· == '/'))
    let head := (seg.splitOn "/")[0]?.getD ""
    if head.isEmpty then none else some head.toLower

  let mut deferredMods : Array String := #[]
  for m in opts.deferredModules do
    if moduleOrder.contains m && !isCoreRuntimeModule m && !deferredMods.contains m then
      deferredMods := deferredMods.push m

  if deferredMods.isEmpty && !routeHints.isEmpty then
    for m in userMods do
      let low := m.toLower
      if routeHints.any (fun h => (low.splitOn h).length > 1) then
        if !deferredMods.contains m then
          deferredMods := deferredMods.push m

  -- If forced (`--split`) and still no route-matched modules, pick leaf user modules
  -- (not depended on by other non-root core modules) or all user modules.
  if deferredMods.isEmpty && opts.splitOverride == some true then
    let mut reverseDepCount : Std.HashMap String Nat := {}
    for m in userMods do
      for dep in moduleDeps.getD m #[] do
        if userMods.contains dep then
          reverseDepCount := reverseDepCount.insert dep (reverseDepCount.getD dep 0 + 1)
    let leaves := userMods.filter fun m => reverseDepCount.getD m 0 == 0
    deferredMods := if !leaves.isEmpty then leaves else userMods

  -- 3. Map deferred modules -> Binaryen `--split-funcs` identifiers
  let prefixes := deferredMods.map leanModuleSymbolPrefix
  let mut splitIds : Array String := #[]
  let mut seen : Std.HashSet String := {}
  let totalFuncs := ft.numFuncImports + ft.numDefinedFuncs

  for funcIdx in [ft.numFuncImports : totalFuncs] do
    if ft.exportedFuncIdxs.contains funcIdx then continue
    let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
    if isProtectedSymbol sym then continue
    let matchesMod := prefixes.any fun pfx =>
      sym.startsWith pfx || (sym.startsWith "_" && (strDrop sym 1).startsWith pfx)
    if matchesMod then
      let binId :=
        if ft.hasNameSection then
          match ft.nameSectionFuncs.get? funcIdx with
          | some nm => if nm.isEmpty then toString funcIdx else nm
          | none => toString funcIdx
        else
          toString funcIdx
      if !seen.contains binId then
        seen := seen.insert binId
        splitIds := splitIds.push binId

  -- 4. Fallback when `--split` is explicitly forced on a stripped binary with no matching `.symbols`:
  -- pick deterministic non-exported user-space defined functions (skipping lowest runtime indices)
  if splitIds.isEmpty && opts.splitOverride == some true && ft.numDefinedFuncs >= 8 then
    -- Prefer symbols classified as User App or Lakeport SDK if symbol table exists
    for funcIdx in [ft.numFuncImports : totalFuncs] do
      if ft.exportedFuncIdxs.contains funcIdx then continue
      let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
      if !sym.isEmpty && !isProtectedSymbol sym then
        let bucket := SizeReport.classifySymbol sym
        if bucket == "User App (Lean)" then
          let binId :=
            if ft.hasNameSection then
              (ft.nameSectionFuncs.get? funcIdx).getD (toString funcIdx)
            else toString funcIdx
          if !seen.contains binId then
            seen := seen.insert binId
            splitIds := splitIds.push binId

  -- Final fallback for forced `--split` on synthetic/stripped minimal Wasm (no symbol map at all):
  -- split up to 16 non-exported defined functions from the upper half of the function table.
  if splitIds.isEmpty && opts.splitOverride == some true && ft.numDefinedFuncs >= 4 then
    let startIdx := ft.numFuncImports + (ft.numDefinedFuncs / 2)
    let mut picked : Nat := 0
    for funcIdx in [startIdx : totalFuncs] do
      if picked >= 16 then break
      if ft.exportedFuncIdxs.contains funcIdx then continue
      let sym := ft.symbolMapFuncs.getD funcIdx (ft.nameSectionFuncs.getD funcIdx "")
      if !sym.isEmpty && isProtectedSymbol sym then continue
      let binId :=
        if ft.hasNameSection then
          (ft.nameSectionFuncs.get? funcIdx).getD (toString funcIdx)
        else toString funcIdx
      if !seen.contains binId then
        seen := seen.insert binId
        splitIds := splitIds.push binId
        picked := picked + 1

  return (deferredMods, splitIds)

private def isValidWasmMagic (p : System.FilePath) : IO Bool := do
  if !(← p.pathExists) then return false
  let bs ← IO.FS.readBinFile p
  return bs.size >= 8 && bs.get! 0 == 0x00 && bs.get! 1 == 0x61 && bs.get! 2 == 0x73 && bs.get! 3 == 0x6d

/-- Verify that both split Wasm chunks (`core.wasm` and `chunk-deferred.wasm`) pass V8/Node
    `WebAssembly.compile` structural & type validation. -/
def verifySplitModulesInNode (corePath deferredPath : System.FilePath) : IO (Except String Unit) := do
  let nodeCmd := ((← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty)).getD "node"
  let script :=
    "const fs=require('fs');" ++
    "(async()=>{" ++
    "const c=await WebAssembly.compile(fs.readFileSync(process.argv[1]));" ++
    "const d=await WebAssembly.compile(fs.readFileSync(process.argv[2]));" ++
    "const ph=WebAssembly.Module.imports(c).filter(i=>i.module==='lakeport_placeholders').length;" ++
    "const di=WebAssembly.Module.imports(d).length;" ++
    "console.log(JSON.stringify({ok:true,placeholderImports:ph,deferredImports:di}));" ++
    "})().catch(e=>{console.error(e.message||String(e));process.exit(1);});"
  let r ← try
      IO.Process.output { cmd := nodeCmd, args := #["-e", script, corePath.toString, deferredPath.toString] }
    catch e =>
      return .error s!"node WebAssembly.compile invocation failed: {e}"
  if r.exitCode != 0 then
    return .error s!"Node WebAssembly.compile validation failed: {strTrim r.stderr}"
  return .ok ()

/-- Invoke Binaryen `wasm-split` on `inputWasm` to emit real `coreWasmPath` + `deferredWasmPath`
    plus `placeholderMapPath`. -/
def runBinaryenWasmSplit
    (inputWasm : System.FilePath)
    (coreWasmPath : System.FilePath)
    (deferredWasmPath : System.FilePath)
    (splitFuncs : Array String)
    (deferredModules : Array String := #[])
    (verifyWithNode : Bool := false) : IO (Except String SplitExecutionResult) := do
  let bin := Toolchain.wasmSplitBin
  if !(← bin.pathExists) then
    return .error s!"Binaryen wasm-split not found at {bin}"
  if splitFuncs.isEmpty then
    return .error "empty split function list"
  if let some par := coreWasmPath.parent then IO.FS.createDirAll par
  if let some par := deferredWasmPath.parent then IO.FS.createDirAll par

  let listFile := System.FilePath.mk (coreWasmPath.toString ++ ".split-funcs.txt")
  IO.FS.writeFile listFile ("\n".intercalate splitFuncs.toList ++ "\n")

  let splitArgs : Array String := #[
    "--split",
    s!"--split-funcs=@{listFile}",
    "--placeholder-namespace=lakeport_placeholders",
    "--import-namespace=lakeport_primary",
    "--export-prefix=lp_split_",
    "--placeholdermap",
    "-o1", coreWasmPath.toString,
    "-o2", deferredWasmPath.toString
  ] ++ Toolchain.wasmOptFeatureFlags ++ #[inputWasm.toString]

  let r ← try
      IO.Process.output { cmd := bin.toString, args := splitArgs }
    catch e =>
      try IO.FS.removeFile listFile catch _ => pure ()
      return .error s!"wasm-split spawn failed: {e}"
  try IO.FS.removeFile listFile catch _ => pure ()

  if r.exitCode != 0 then
    return .error s!"wasm-split failed (exit {r.exitCode}): {strTrim r.stderr}"
  if !(← isValidWasmMagic coreWasmPath) || !(← isValidWasmMagic deferredWasmPath) then
    return .error "wasm-split did not produce valid primary and secondary Wasm binaries"

  let placeholderMapPath := System.FilePath.mk (coreWasmPath.toString ++ ".placeholders")
  let placeholderCount ←
    if ← placeholderMapPath.pathExists then
      let txt ← IO.FS.readFile placeholderMapPath
      pure ((txt.splitOn "\n").filter (fun l => !(strTrim l).isEmpty)).length
    else
      pure 0

  let mut nodeVerified := false
  if verifyWithNode then
    match ← verifySplitModulesInNode coreWasmPath deferredWasmPath with
    | .ok () => nodeVerified := true
    | .error e => return .error e

  return .ok {
    coreWasmPath, deferredWasmPath, placeholderMapPath,
    placeholderCount,
    splitFuncCount := splitFuncs.size,
    deferredModules,
    nodeVerified,
    argv := #[bin.toString] ++ splitArgs
  }

private def compressChunkArtifacts (p : System.FilePath) (release : Bool) : IO Unit := do
  let brQ : Nat := if release then 11 else 4
  let _ ← IO.Process.output { cmd := "sh", args := #["-c", "gzip -c -9 \"$1\" > \"$1.gz\"", "_", p.toString] }
  let _ ← WasmCache.brotliKeep p brQ

private def shouldEnableSplitting (routes : Array RouteHydrationEntry) (opts : SplitOptions) : Bool :=
  match opts.splitOverride with
  | some true => true
  | some false => false
  | none =>
    !opts.explicitSplitFuncs.isEmpty ||
    !opts.deferredModules.isEmpty ||
    !opts.deferredRoutes.isEmpty ||
    (routes.filter fun r => !r.staticOnly && r.strategy != "eager").size > 0 ||
    (routes.filter fun r => !r.staticOnly).size > 1

/-- An explicit split request succeeds only when a real split was produced. -/
def admitSplitOutcome (requested : Option Bool) (produced : Bool) (status : String) : Except String Unit :=
  if requested == some true && !produced then
    .error s!"required Wasm split was not produced: {status}"
  else .ok ()

theorem admitSplitOutcome_required_failure (status : String) :
    admitSplitOutcome (some true) false status =
      .error s!"required Wasm split was not produced: {status}" := by rfl

theorem admitSplitOutcome_required_success (status : String) :
    admitSplitOutcome (some true) true status = .ok () := by rfl

theorem admitSplitOutcome_auto (produced : Bool) (status : String) :
    admitSplitOutcome none produced status = .ok () := by
  cases produced <;> rfl

def validSplitManifestDigest (value : String) : Bool :=
  value.length == 64 && value.toList.all (fun c => ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f'))

/-- Decode the shared, data-only ESM contract. The admitted mode installs the
    entire split pair before initialization; this never certifies lazy roots. -/
def makeSplitStartupDescriptor (contractText manifestSha : String) : Except String Lean.Json := do
  if !validSplitManifestDigest manifestSha then
    throw "invalid split startup manifest digest"
  let raw := strTrim contractText
  let contractPrefix := "export default Object.freeze("
  if !raw.startsWith contractPrefix || !raw.endsWith ");" then
    throw "invalid split startup contract encoding"
  let contract ← Lean.Json.parse (strTake (strDrop raw contractPrefix.length) (raw.length - contractPrefix.length - 2))
  let schema ← contract.getObjValAs? String "schema"
  let mode ← contract.getObjValAs? String "mode"
  let manifestSchema ← contract.getObjValAs? String "manifestSchema"
  let chunks ← contract.getObjVal? "initializationChunks"
  let progressive ← contract.getObjValAs? Bool "progressive"
  if schema != "lakeport-split-startup/1" || mode != "verified-eager" ||
      manifestSchema != "lakeport-hydration-manifest/1" || progressive ||
      chunks != Lean.Json.arr #[.str "core", .str "deferred"] then
    throw "unsupported split startup contract"
  return Lean.Json.mkObj [
    ("schema", .str schema), ("mode", .str mode),
    ("url", .str s!"/hydration-manifest-{manifestSha}.json"), ("sha256", .str manifestSha),
    ("initializationChunks", chunks), ("progressive", .bool false)]

theorem makeSplitStartupDescriptor_rejects_bad_digest (contractText manifestSha : String)
    (h : validSplitManifestDigest manifestSha = false) :
    makeSplitStartupDescriptor contractText manifestSha = .error "invalid split startup manifest digest" := by
  unfold makeSplitStartupDescriptor
  rw [h]
  rfl

/-- Final transport bytes remain pinned after bundle hooks have settled. -/
def verifySplitStartupArtifacts (webDir : System.FilePath) (manifestSha : String) : IO (Except String Unit) := do
  if !validSplitManifestDigest manifestSha then
    return .error "invalid final split manifest digest"
  let pinned := webDir / s!"hydration-manifest-{manifestSha}.json"
  if !(← pinned.pathExists) || (← Ffi.sha256File pinned.toString) != manifestSha then
    return .error "pinned split manifest changed after emission"
  if (← Ffi.sha256File (webDir / "hydration-manifest.json").toString) != manifestSha then
    return .error "split manifest alias changed after emission"
  let manifest ← match Lean.Json.parse (← IO.FS.readFile pinned) with
    | .ok value => pure value
    | .error err => return .error err
  let entries : Except String (Array (String × String)) := do
    let core ← manifest.getObjVal? "core_chunk"
    let secondary ← manifest.getObjValAs? (Array Lean.Json) "deferred_chunks"
    if secondary.size != 1 then throw "unsupported final split partition count"
    let deferred := secondary[0]!
    let mut pins := #[]
    for (entry, pathKey, shaKey) in #[(core, "wasm", "wasm_sha256"),
        (core, "js", "js_sha256"), (core, "monolithic_fallback_wasm", "monolithic_fallback_sha256"),
        (deferred, "wasm", "wasm_sha256"), (deferred, "placeholder_map", "placeholder_map_sha256")] do
      pins := pins.push (← entry.getObjValAs? String pathKey, ← entry.getObjValAs? String shaKey)
    pins := pins.push ("/wasm/app_lp2.js", ← core.getObjValAs? String "js_sha256")
    return pins
  let pins ← match entries with
    | .ok value => pure value
    | .error err => return .error err
  for (path, expected) in pins do
    if !validSplitManifestDigest expected then
      return .error "invalid final split artifact digest"
    if !path.startsWith "/wasm/" ||
        !(path.splitOn "/" |>.drop 1).all (fun part => !part.isEmpty && part != "." && part != "..") then
      return .error "noncanonical final split artifact path"
    let file := webDir / strDrop path 1
    if !(← file.pathExists) || (← Ffi.sha256File file.toString) != expected then
      return .error s!"split artifact changed after emission: {path}"
  return .ok ()

/-- Emit deterministic `dist/web/hydration-manifest.json` and, when code-splitting is enabled and
    Binaryen `wasm-split` is available, execute real Wasm splitting into `wasm/core.wasm` and
    `wasm/chunk-deferred.wasm` with full SHA-256 digests and compressed sizes. -/
def emitHydrationManifest
    (webDir : System.FilePath)
    (appName : String)
    (webMode : String)
    (release : Bool)
    (moduleOrder : Array String)
    (moduleDeps : Std.HashMap String (Array String))
    (routes : Array RouteHydrationEntry)
    (extraSymPath : Option System.FilePath := none)
    (splitOpts : SplitOptions := {})
    (contentAddressed : Bool := false)
    : IO (Except String (System.FilePath × Lean.Json)) := do
  let wasmPath ← do
    if ← (webDir / "wasm/app_lp2.wasm").pathExists then pure (webDir / "wasm/app_lp2.wasm")
    else pure (webDir / "app_lp2.wasm")
  let jsPath ← do
    if ← (webDir / "wasm/app_lp2.js").pathExists then pure (webDir / "wasm/app_lp2.js")
    else pure (webDir / "app_lp2.js")
  if !(← wasmPath.pathExists) then
    return .error s!"Wasm artifact missing for hydration manifest: {wasmPath}"
  let wasmDir := wasmPath.parent.getD webDir

  let jsSha ← if ← jsPath.pathExists then Ffi.sha256File jsPath.toString else pure ""
  let (jsRaw, jsGz, jsBr) ← if ← jsPath.pathExists then SizeReport.measureCompressedSizes jsPath else pure (0, 0, 0)
  let (wasmSplitAvail, wasmSplitVer) ← probeWasmSplit

  let wantSplit := shouldEnableSplitting routes splitOpts
  let mut splitStatus : String :=
    if splitOpts.splitOverride == some false then "disabled-by-flag"
    else if !wantSplit then "eager-single-route"
    else if !wasmSplitAvail then "wasm-split-not-installed"
    else "pending"

  let mut splitResOpt : Option SplitExecutionResult := none
  if wantSplit && wasmSplitAvail then
    match ← inspectWasmFuncs wasmPath extraSymPath with
    | .error err =>
      splitStatus := s!"inspect-failed: {err}"
    | .ok ft =>
      let (defMods, splitFuncs) := computeDeferredTargets ft moduleOrder moduleDeps routes splitOpts
      if splitFuncs.isEmpty then
        splitStatus := "no-splittable-deferred-functions"
      else
        let coreOut := wasmDir / "core.wasm"
        let defOut := wasmDir / "chunk-deferred.wasm"
        match ← runBinaryenWasmSplit wasmPath coreOut defOut splitFuncs defMods splitOpts.verifyWithNode with
        | .ok sr =>
          compressChunkArtifacts sr.coreWasmPath release
          compressChunkArtifacts sr.deferredWasmPath release
          splitResOpt := some sr
          splitStatus := "split-active"
        | .error err =>
          splitStatus := s!"split-failed: {err}"

  match admitSplitOutcome splitOpts.splitOverride splitResOpt.isSome splitStatus with
  | .error err => return .error err
  | .ok () => pure ()

  let analyzeStructureJson (p : System.FilePath) (sym? : Option System.FilePath) : IO Lean.Json := do
    match ← SizeReport.analyzeWasm p 0 sym? with
    | .ok wb =>
      pure <| Lean.Json.mkObj [
        ("defined_functions", .num wb.numDefinedFuncs),
        ("imports", .num wb.numImports),
        ("exports", .num wb.numExports),
        ("indirect_table_size", .num wb.tableMaxOrInit),
        ("elem_segments", .num wb.elemCount),
        ("subsystems", .arr (wb.subsystems.map fun (nm, cnt, b) => Lean.Json.mkObj [
          ("name", .str nm), ("functions", .num cnt), ("code_bytes", .num b)
        ]))
      ]
    | .error _ =>
      pure <| Lean.Json.mkObj []

  let (splittingMode, coreChunkJson, deferredChunksJson, deferredModSet) ← match splitResOpt with
    | some sr =>
      let coreSha ← Ffi.sha256File sr.coreWasmPath.toString
      let (coreRaw, coreGz, coreBr) ← SizeReport.measureCompressedSizes sr.coreWasmPath
      let coreMeta ← analyzeStructureJson sr.coreWasmPath none
      let defSha ← Ffi.sha256File sr.deferredWasmPath.toString
      let (defRaw, defGz, defBr) ← SizeReport.measureCompressedSizes sr.deferredWasmPath
      let defMeta ← analyzeStructureJson sr.deferredWasmPath none
      let monoSha ← Ffi.sha256File wasmPath.toString
      let phSha ← if ← sr.placeholderMapPath.pathExists then Ffi.sha256File sr.placeholderMapPath.toString else pure ""
      let coreRel := if contentAddressed then s!"/wasm/core-{coreSha}.wasm" else "/wasm/core.wasm"
      let defRel := if contentAddressed then s!"/wasm/deferred-{defSha}.wasm" else "/wasm/chunk-deferred.wasm"
      let jsRel := if contentAddressed then s!"/wasm/factory-{jsSha}.mjs" else "/wasm/app_lp2.js"
      let mapRel := if contentAddressed then s!"/wasm/placeholders-{phSha}.map" else "/wasm/core.wasm.placeholders"
      if contentAddressed then
        for (src, rel) in #[(sr.coreWasmPath, coreRel), (sr.deferredWasmPath, defRel),
            (jsPath, jsRel), (sr.placeholderMapPath, mapRel)] do
          let dest := webDir / strDrop rel 1
          for suffix in #["", ".gz", ".br"] do
            let artifactSource := System.FilePath.mk (src.toString ++ suffix)
            if ← artifactSource.pathExists then
              Toolchain.copyFileVerified artifactSource (System.FilePath.mk (dest.toString ++ suffix))
      let coreObj := Lean.Json.mkObj [
        ("id", .str "core"),
        ("wasm", .str coreRel),
        ("wasm_sha256", .str coreSha),
        ("wasm_raw_bytes", .num coreRaw),
        ("wasm_gzip_bytes", .num coreGz),
        ("wasm_brotli_bytes", .num coreBr),
        ("monolithic_fallback_wasm", .str "/wasm/app_lp2.wasm"),
        ("monolithic_fallback_sha256", .str monoSha),
        ("js", .str jsRel),
        ("js_sha256", .str jsSha),
        ("js_raw_bytes", .num jsRaw),
        ("js_gzip_bytes", .num jsGz),
        ("js_brotli_bytes", .num jsBr),
        ("wasm_structure", coreMeta)
      ]
      let defObj := Lean.Json.mkObj [
        ("id", .str "deferred"),
        ("wasm", .str defRel),
        ("wasm_sha256", .str defSha),
        ("wasm_raw_bytes", .num defRaw),
        ("wasm_gzip_bytes", .num defGz),
        ("wasm_brotli_bytes", .num defBr),
        ("placeholder_map", .str mapRel),
        ("placeholder_map_sha256", .str phSha),
        ("placeholder_count", .num sr.placeholderCount),
        ("placeholder_namespace", .str "lakeport_placeholders"),
        ("import_namespace", .str "lakeport_primary"),
        ("export_prefix", .str "lp_split_"),
        ("split_function_count", .num sr.splitFuncCount),
        ("node_wasm_validated", .bool sr.nodeVerified),
        ("modules", .arr (sr.deferredModules.map Lean.Json.str)),
        ("wasm_structure", defMeta)
      ]
      pure ("wasm-split-deferred", coreObj, Lean.Json.arr #[defObj], sr.deferredModules)
    | none =>
      let wasmSha ← Ffi.sha256File wasmPath.toString
      let (wasmRaw, wasmGz, wasmBr) ← SizeReport.measureCompressedSizes wasmPath
      let wasmMetaJson ← analyzeStructureJson wasmPath extraSymPath
      let coreObj := Lean.Json.mkObj [
        ("id", .str "core"),
        ("wasm", .str "/wasm/app_lp2.wasm"),
        ("wasm_sha256", .str wasmSha),
        ("wasm_raw_bytes", .num wasmRaw),
        ("wasm_gzip_bytes", .num wasmGz),
        ("wasm_brotli_bytes", .num wasmBr),
        ("js", .str "/wasm/app_lp2.js"),
        ("js_sha256", .str jsSha),
        ("js_raw_bytes", .num jsRaw),
        ("js_gzip_bytes", .num jsGz),
        ("js_brotli_bytes", .num jsBr),
        ("wasm_structure", wasmMetaJson)
      ]
      pure ("eager-core", coreObj, Lean.Json.arr #[], #[])

  let hasDeferredChunk := splitResOpt.isSome
  let modEntries : Array Lean.Json := moduleOrder.map fun m =>
    let deps := Toolchain.sortByteOrder (moduleDeps.getD m #[])
    let chunkId := if hasDeferredChunk && deferredModSet.contains m then "deferred" else "core"
    Lean.Json.mkObj [
      ("module", .str m),
      ("chunk", .str chunkId),
      ("deps", .arr (deps.map Lean.Json.str))
    ]

  let routeEntries : Array Lean.Json := routes.map fun r =>
    let isDeferredRoute := hasDeferredChunk && !r.staticOnly &&
      (splitOpts.deferredRoutes.contains r.route || r.route != "/" || splitOpts.splitOverride == some true)
    let chunksJson : Lean.Json :=
      if r.staticOnly then .arr #[]
      else if isDeferredRoute then .arr #[.str "core", .str "deferred"]
      else .arr #[.str "core"]
    Lean.Json.mkObj [
      ("route", .str r.route),
      ("html", .str r.htmlFile),
      ("static_only", .bool r.staticOnly),
      ("strategy", .str r.strategy),
      ("chunks", chunksJson)
    ]

  let manifest := Lean.Json.mkObj [
    ("schema", .str "lakeport-hydration-manifest/1"),
    ("app", .str appName),
    ("web_mode", .str webMode),
    ("release", .bool release),
    ("splitting_mode", .str splittingMode),
    ("streaming_instantiation", .bool true),
    ("scheduler", Lean.Json.mkObj [
      ("module", .str "/runtime/hydration-scheduler.mjs"),
      ("priorities", .arr #[.str "interaction", .str "visible", .str "nearby", .str "below-fold", .str "idle"]),
      ("root_margin", .str "200px 0px"),
      ("proactive_drain_budget_ms", .num 8)
    ]),
    ("core_chunk", coreChunkJson),
    ("deferred_chunks", deferredChunksJson),
    ("toolchain_capabilities", Lean.Json.mkObj [
      ("wasm_split_available", .bool wasmSplitAvail),
      ("wasm_split_version", .str wasmSplitVer),
      ("secondary_module_split_status", .str splitStatus)
    ]),
    ("modules", .arr modEntries),
    ("routes", .arr routeEntries)
  ]

  let outPath := webDir / "hydration-manifest.json"
  Toolchain.saveJson outPath manifest
  return .ok (outPath, manifest)

end LakeportCli.WasmSplit
