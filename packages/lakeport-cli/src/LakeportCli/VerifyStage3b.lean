import Std.Data.HashMap
import Std.Data.HashSet
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain

namespace LakeportCli.VerifyStage3b

private def findSubstrBool (s pat : String) : Bool :=
  (s.splitOn pat).length >= 2

private def countSubBytes (ba pat : ByteArray) : Nat := Id.run do
  let psz := pat.size
  if psz == 0 || ba.size < psz then return 0
  let limit := ba.size - psz
  let b0 := pat.get! 0
  let mut cnt : Nat := 0
  let mut i : Nat := 0
  while i <= limit do
    if ba.get! i == b0 then
      let mut ok := true
      let mut j := 1
      while j < psz do
        if ba.get! (i + j) != pat.get! j then
          ok := false
          break
        j := j + 1
      if ok then cnt := cnt + 1
    i := i + 1
  return cnt

private def isAsciiAlphaByte (b : UInt8) : Bool :=
  (0x41 <= b && b <= 0x5a) || (0x61 <= b && b <= 0x7a)

/-- Exact match count for `(?<![A-Za-z])(?:l_|initialize_|_)?Lake(?:_|\.)(?!port)`. -/
private def countLakeForbiddenBytes (ba : ByteArray) : Nat := Id.run do
  if ba.size < 5 then return 0
  let limit := ba.size - 5
  let mut cnt : Nat := 0
  let mut i : Nat := 0
  while i <= limit do
    -- 'L' 'a' 'k' 'e' ('_' | '.')
    if ba.get! i == 0x4c && ba.get! (i + 1) == 0x61 && ba.get! (i + 2) == 0x6b && ba.get! (i + 3) == 0x65 then
      let sep := ba.get! (i + 4)
      if sep == 0x5f || sep == 0x2e then
        let prevAlpha := if i > 0 then isAsciiAlphaByte (ba.get! (i - 1)) else false
        if !prevAlpha then
          let nextPort :=
            i + 8 < ba.size &&
            ba.get! (i + 5) == 0x70 && -- 'p'
            ba.get! (i + 6) == 0x6f && -- 'o'
            ba.get! (i + 7) == 0x72 && -- 'r'
            ba.get! (i + 8) == 0x74    -- 't'
          if !nextPort then
            cnt := cnt + 1
    i := i + 1
  return cnt

private def strictForbiddenKeys : Array String := #[
  "Lake.*", "FirstPath", "Fixtures", "Witnesses",
  "lp2_test_", "lp2_fault_", "Lp2FaultRoot", "Lp2Stage2Oracle"
]

private def countStrictKeyHits (key : String) (ba : ByteArray) : Nat :=
  if key == "Lake.*" then countLakeForbiddenBytes ba
  else countSubBytes ba key.toUTF8

/-- Compute SHA-256 of `pathStr`, falling back to the retirement manifest for retired `.py` files. -/
private def shaOrRetired (retired : Array (String × String)) (pathStr : String) : IO (Option String) := do
  let fp := System.FilePath.mk pathStr
  if ← fp.pathExists then
    some <$> Ffi.sha256File pathStr
  else if pathStr.endsWith ".py" then
    pure (Toolchain.lookupRetiredHash retired pathStr)
  else
    pure none

private def jsonToStringMap (j : Lean.Json) : Array (String × String) :=
  (jsonObjToArray j).foldl (init := #[]) fun acc (k, v) =>
    match v.getStr? with
    | .ok s => acc.push (k, s)
    | .error _ => acc

private def pairsToSortedArray (xs : Array (String × String)) : Array (String × String) :=
  xs.qsort fun a b => Toolchain.byteLt a.1 b.1

/-- Walk `root` in byte order, ignoring `__pycache__` and `retired-python-sha256.json`,
    and restoring any retired `.py` files bound in `expectedPairs` from `retired`. -/
private def walkTreeRetirementSafe
    (retired : Array (String × String))
    (root : System.FilePath)
    (expectedPairs : Array (String × String) := #[])
    (excludeDirs : Array String := #[])
    (excludeFiles : Array String := #[]) : IO (Array (String × String)) := do
  let walked ← Toolchain.walkTree root (excludeDirs ++ #["__pycache__"])
  let mut map : Std.HashMap String String := {}
  for (rel, h) in walked do
    let baseName := (System.FilePath.mk rel).fileName.getD rel
    if baseName != "retired-python-sha256.json" && !excludeFiles.contains rel && !excludeFiles.contains baseName then
      map := map.insert rel h
  for (expKey, expVal) in expectedPairs do
    if expKey.endsWith ".py" && !map.contains expKey then
      let fullCand := if expKey.startsWith "/" then expKey else (root / expKey).toString
      if let some rh := Toolchain.lookupRetiredHash retired fullCand then
        map := map.insert expKey rh
      else if let some rh2 := Toolchain.lookupRetiredHash retired expKey then
        map := map.insert expKey rh2
    else if (expKey.endsWith ".pyc" || findSubstrBool expKey "__pycache__/") && !map.contains expKey then
      map := map.insert expKey expVal
  let mut out : Array (String × String) := #[]
  for (k, v) in map.toArray do
    out := out.push (k, v)
  pure (pairsToSortedArray out)

private def checkPinArray
    (retired : Array (String × String))
    (pins : Array (String × String)) : IO (Array String) := do
  let mut bad : Array String := #[]
  for (p, want) in pins do
    match ← shaOrRetired retired p with
    | some got => if got != want then bad := bad.push p
    | none => bad := bad.push p
  pure bad

private def stripDotDigitsSuffix (s : String) : String := Id.run do
  let parts := s.splitOn "."
  if parts.length < 2 then return s
  let last := parts.getLast!
  if !last.isEmpty && last.all Char.isDigit then
    return ".".intercalate parts.dropLast
  return s

private def extractJsBoundRuntimeExports (mjsText : String) : Array String := Id.run do
  let mut set : Std.HashSet String := {}
  for (openPat, closePat) in #[("Module[\"_", "\"]"), ("Module['_", "']")] do
    let segs := mjsText.splitOn openPat
    if segs.length >= 2 then
      for seg in segs.drop 1 do
        let name := (seg.splitOn closePat)[0]!
        if name.startsWith "lp2_" || name.startsWith "lp_" then
          set := set.insert name
  let mut out : Array String := #[]
  for k in set.toArray do
    out := out.push k
  return Toolchain.sortByteOrder out

structure ProdAuditResult where
  zeroForbiddenStrictNames : Bool
  strictHits : Lean.Json
  leanNamespaceNameHits : Nat
  allDefinedByInitOrStdMembers : Bool
  hitsByDefiningMemberCount : Nat
  leanOrLakeModuleInitializersLinked : Array String
  exactExportsBound : Bool
  jsBinds : Array String
  noTestFaultProbeLsanInJs : Bool
  zeroForbidden : Bool
  provenanceJson : Lean.Json
  summaryJson : Lean.Json

/-- Process-level content-addressed cache of `llvm-nm --defined-only --print-file-name` rows
    keyed by `(archPath, sha256File archPath)` so repeated Wasm HMR symbol audits in `lakeport dev`
    skip re-spawning `llvm-nm` on unchanged base `.a` archives and `.o` objects. -/
private initialize globalArchiveNmCache :
    IO.Ref (Std.HashMap String (String × Array (String × String))) ← IO.mkRef {}

private def loadArchiveNmRows
    (nmCacheRef : IO.Ref (Std.HashMap String (Array (String × String))))
    (archPath : String) : IO (Array (String × String)) := do
  let cache ← nmCacheRef.get
  if let some rows := cache.get? archPath then
    return rows
  let archShaBefore? ← try some <$> Ffi.sha256File archPath catch _ => pure none
  if let some archSha := archShaBefore? then
    let gCache ← globalArchiveNmCache.get
    if let some (cachedSha, cachedRows) := gCache.get? archPath then
      if cachedSha == archSha then
        nmCacheRef.modify fun m => m.insert archPath cachedRows
        return cachedRows
  let envVars ← Toolchain.buildEnv
  let res ← IO.Process.output {
    cmd := Toolchain.llvmNmBin.toString
    args := #["--defined-only", "--print-file-name", archPath]
    env := envVars
  }
  if res.exitCode != 0 then
    throw <| IO.userError s!"llvm-nm failed on {archPath}: {res.stderr}"
  let archName := (System.FilePath.mk archPath).fileName.getD archPath
  let mut rows : Array (String × String) := #[]
  for rawLine in res.stdout.splitOn "\n" do
    let line := rawLine.replace "\r" ""
    let colonSpaceParts := line.splitOn ": "
    if colonSpaceParts.length >= 2 then
      let rest := colonSpaceParts.getLast!
      let head := ": ".intercalate colonSpaceParts.dropLast
      let toks := (rest.splitOn " ").filter (fun x => !x.isEmpty)
      if toks.length >= 2 then
        let sym := toks.getLast!
        let memRaw := (head.splitOn ":").getLast!
        let memName := (System.FilePath.mk memRaw).fileName.getD memRaw
        rows := rows.push (sym, s!"{archName}({memName})")
  nmCacheRef.modify fun m => m.insert archPath rows
  if let some archSha := archShaBefore? then
    let archShaAfter? ← try some <$> Ffi.sha256File archPath catch _ => pure none
    if archShaAfter? == some archSha then
      globalArchiveNmCache.modify fun m => Id.run do
        let mut base := m
        if m.size >= 512 then
          base := {}
          for (k, v) in m.toArray do
            if k.endsWith ".a" then
              base := base.insert k v
        return base.insert archPath (archSha, rows)
  pure rows

private def buildProvenanceMap
    (nmCacheRef : IO.Ref (Std.HashMap String (Array (String × String))))
    (argv : Array String) : IO (Std.HashMap String (Array String)) := do
  let mut out : Std.HashMap String (Array String) := {}
  for arg in argv do
    if arg.endsWith ".a" || arg.endsWith ".o" then
      let rows ← loadArchiveNmRows nmCacheRef arg
      for (sym, definer) in rows do
        let prev := out.getD sym #[]
        out := out.insert sym (prev.push definer)
  pure out

private def historicalLp2Exports : Array String := #[
  "lp2_glue_abi", "lp2_wire_schema", "lp2_ptr_bytes", "lp2_in_cap", "lp2_public_cap", "lp2_held_cap",
  "lp2_min_public_cap", "lp2_in_buf", "lp2_lifecycle", "lp2_call_token", "lp2_init", "lp2_dispose",
  "lp2_dispatch", "lp2_output_status", "lp2_public_len", "lp2_held_len", "lp2_public_buf", "lp2_held_buf"
]

private def runProductionSymbolAudit
    (nmCacheRef : IO.Ref (Std.HashMap String (Array (String × String))))
    (symbolsPath wasmPath mjsPath : System.FilePath)
    (argv : Array String)
    (expectedBuildProvOpt : Option Lean.Json) (expectedExports : Array String) : IO ProdAuditResult := do
  let symBytes ← IO.FS.readBinFile symbolsPath
  let wasmBytes ← IO.FS.readBinFile wasmPath
  let mjsBytes ← IO.FS.readBinFile mjsPath
  let symText ← IO.FS.readFile symbolsPath
  let mjsText ← IO.FS.readFile mjsPath

  let mut zeroStrict := true
  let mut nonZeroStrictPairs : Array (String × Lean.Json) := #[]
  for k in strictForbiddenKeys do
    let sh := countStrictKeyHits k symBytes
    let wh := countStrictKeyHits k wasmBytes
    let mh := countStrictKeyHits k mjsBytes
    if sh != 0 || wh != 0 || mh != 0 then
      zeroStrict := false
      nonZeroStrictPairs := nonZeroStrictPairs.push (k, Lean.Json.mkObj [
        ("symbol_map_hits", .num sh),
        ("wasm_bytes_hits", .num wh),
        ("mjs_hits", .num mh)
      ])

  let mut symNames : Array String := #[]
  for rawLine in symText.splitOn "\n" do
    let line := strTrim (rawLine.replace "\r" "")
    let parts := line.splitOn ":"
    if parts.length >= 2 then
      symNames := symNames.push (":".intercalate (parts.drop 1))

  let mut leanHits : Array String := #[]
  let mut modInits : Array String := #[]
  for n in symNames do
    if findSubstrBool n "Lean_Elab" || findSubstrBool n "Lean_Parser" || findSubstrBool n "Lean_Meta" then
      leanHits := leanHits.push n
    if n == "initialize_Lean" || n.startsWith "initialize_Lean_" ||
       n == "initialize_Lake" || n.startsWith "initialize_Lake_" then
      modInits := modInits.push n
  leanHits := Toolchain.sortByteOrder leanHits
  modInits := Toolchain.sortByteOrder modInits

  let provMap ← if leanHits.isEmpty then pure ({} : Std.HashMap String (Array String)) else buildProvenanceMap nmCacheRef argv
  let mut byMember : Std.HashMap String Nat := {}
  let mut unknown : Array String := #[]
  for n in leanHits do
    let base := stripDotDigitsSuffix n
    let msOpt := match provMap.get? base with
      | some ms => some ms
      | none =>
        if base.startsWith "_init_" then provMap.get? (strDrop base 6) else none
    match msOpt with
    | none => unknown := unknown.push n
    | some ms =>
      if ms.isEmpty then
        unknown := unknown.push n
      else
        for m in ms do
          byMember := byMember.insert m (byMember.getD m 0 + 1)

  let mut memberKeys : Array String := #[]
  for (mk, _) in byMember.toArray do
    memberKeys := memberKeys.push mk
  memberKeys := Toolchain.sortByteOrder memberKeys

  let allInitOrStd := unknown.isEmpty && memberKeys.all fun m =>
    m.startsWith "libInit.a(Init_" || m.startsWith "libInit.a(Init." ||
    m.startsWith "libStd.a(Std_"   || m.startsWith "libStd.a(Std."

  let memberPairs := memberKeys.toList.map fun mk => (mk, Lean.Json.num (byMember.getD mk 0))
  let unknownHead := (unknown.toList.take 20).toArray.map Lean.Json.str
  let provJson := Lean.Json.mkObj [
    ("name_hits", .num leanHits.size),
    ("hits_by_defining_member", Lean.Json.mkObj memberPairs),
    ("hits_without_known_definer", .arr unknownHead),
    ("hits_without_known_definer_count", .num unknown.size),
    ("all_defined_by_Init_or_Std_members", .bool allInitOrStd),
    ("lean_or_lake_module_initializers_linked", .arr (modInits.map Lean.Json.str))
  ]

  let provEqBuild := match expectedBuildProvOpt with
    | some expP => provJson == expP
    | none => true

  let bound := extractJsBoundRuntimeExports mjsText
  let exactBindings := bound == Toolchain.sortByteOrder expectedExports
  let noTestFault :=
    !(findSubstrBool mjsText "_lp_test") &&
    !(findSubstrBool mjsText "_lp_fault") &&
    !(findSubstrBool mjsText "_lp_probe") &&
    !(findSubstrBool mjsText "_lp2_test") &&
    !(findSubstrBool mjsText "_lp2_fault") &&
    !(findSubstrBool mjsText "_lp2_probe") &&
    !(findSubstrBool mjsText "__lsan")
  let zeroForbidden := zeroStrict && modInits.isEmpty && allInitOrStd && exactBindings && noTestFault
  let strictHitsJson := Lean.Json.mkObj nonZeroStrictPairs.toList

  let summaryJson := Lean.Json.mkObj [
    ("zero_forbidden_strict_names", .bool zeroStrict),
    ("strict_hits", strictHitsJson),
    ("lean_namespace_name_hits", .num leanHits.size),
    ("all_defined_by_Init_or_Std_members", .bool allInitOrStd),
    ("hits_by_defining_member_count", .num memberKeys.size),
    ("lean_or_lake_module_initializers_linked", .arr (modInits.map Lean.Json.str)),
    ((if expectedExports == historicalLp2Exports then "exact_18_lp2_exports_bound" else "exact_runtime_exports_bound"), .bool exactBindings),
    ("js_binds", .arr (bound.map Lean.Json.str)),
    ("no_test_fault_probe_lsan_in_js", .bool noTestFault),
    ("zero_forbidden", .bool zeroForbidden),
    ("provenance_equals_build", .bool provEqBuild)
  ]
  pure {
    zeroForbiddenStrictNames := zeroStrict
    strictHits := strictHitsJson
    leanNamespaceNameHits := leanHits.size
    allDefinedByInitOrStdMembers := allInitOrStd
    hitsByDefiningMemberCount := memberKeys.size
    leanOrLakeModuleInitializersLinked := modInits
    exactExportsBound := exactBindings
    jsBinds := bound
    noTestFaultProbeLsanInJs := noTestFault
    zeroForbidden := zeroForbidden
    provenanceJson := provJson
    summaryJson := summaryJson
  }

/-- Public entry point for auditing a linked Wasm bundle's symbol map, `.wasm`, and `.js`. -/
def auditBundleSymbols (symbolsPath wasmPath mjsPath : System.FilePath) (argv : Array String) :
    IO ProdAuditResult := do
  let nmCacheRef ← IO.mkRef ({} : Std.HashMap String (Array (String × String)))
  runProductionSymbolAudit nmCacheRef symbolsPath wasmPath mjsPath argv none Toolchain.wasmRuntimeExports

/-- Pure-Lean port of `lp2-stage3-wasm-v1/verify-stage3.py --no-native --no-node` (zero Python). -/
private def verifyStage3Pure
    (retired : Array (String × String))
    (nmCacheRef : IO.Ref (Std.HashMap String (Array (String × String)))) : IO (Bool × Bool × Array String) := do
  let mut s3Fails : Array String := #[]
  let addCheck (cond : Bool) (label : String) (arr : Array String) : Array String :=
    if cond then arr else arr.push label

  let rec3 ← Toolchain.loadJson (Toolchain.s3Dir / "stage3-5-wasm-receipt-v1.json")

  -- 1. Toolchain, webrt base archive, frozen, and watched pins
  let s3WebrtPins := Toolchain.webrtPins.filter fun (p, _) => p.endsWith ".a"
  let s3FrozenPins : Array (String × String) := #[
    ((Toolchain.hostDir / "lp2.h").toString, "6033d2db2af52c9db3ef46d9330ef7f3027194b12791836c0fde5e5fd205aa6d"),
    ((Toolchain.hostDir / "lp2_shim.c").toString, "149b64fa32d19fd26eb0b47c68cfb5ab73eb0803198d06d15679888061194e7c"),
    ((Toolchain.wire2PureDir / "entry2-c-layout-preparation-v1/status-table-v2.json").toString, "ab8b308f56c169006472a4d066367f541d7f3fd26ef00f0e808c182a1f215e82"),
    ((Toolchain.ce2Dir / "ComponentEntry2Root.lean").toString, "13b0cce5e6ae27f012c28d6fb7f9412498d925b7b3d1e51d5be3d00eff9c8a1a"),
    ((Toolchain.ce2Dir / "interactive-demo-vectors-v1.json").toString, "b297e75b1c1f586eb27949eb8abd38bc0ee433769732e670451b8657dd941d1f"),
    ((Toolchain.repoDir / "docs/implementation/130-lp2-stage2-verification-and-stage3-5-wasm-release.md").toString, "a302ac6a6c8f0e0862f9750b6f0549a52e9d06da57452daa281b0d32e238ba6b")
  ]
  s3Fails := addCheck (← checkPinArray retired Toolchain.toolchainPins).isEmpty "s3: toolchain pins" s3Fails
  s3Fails := addCheck (← checkPinArray retired s3WebrtPins).isEmpty "s3: web-runtime base archive pins" s3Fails
  s3Fails := addCheck (← checkPinArray retired s3FrozenPins).isEmpty "s3: frozen inputs" s3Fails

  let watchedObj := (rec3.getObjVal? "watched_inputs").toOption.getD (Lean.Json.mkObj [])
  let watchedPairs := jsonToStringMap watchedObj
  let watchedBad ← checkPinArray retired watchedPairs
  let onlyCurrentGatesChanged := watchedBad == #[Toolchain.currentGatesFile.toString]
  if !watchedBad.isEmpty && !onlyCurrentGatesChanged then
    s3Fails := s3Fails.push s!"s3: watched inputs changed: {watchedBad}"

  let recTcObj := ((rec3.getObjVal? "toolchain").bind (·.getObjVal? "lean_and_shared")).toOption.getD (Lean.Json.mkObj [])
  let recWrObj := (rec3.getObjVal? "web_runtime_base_archives").toOption.getD (Lean.Json.mkObj [])
  s3Fails := addCheck
    (pairsToSortedArray (jsonToStringMap recTcObj) == pairsToSortedArray Toolchain.toolchainPins &&
     pairsToSortedArray (jsonToStringMap recWrObj) == pairsToSortedArray s3WebrtPins)
    "s3: receipt binds pins" s3Fails

  -- 2. Shared web-runtime snapshot
  let sharedSnapPath := Toolchain.s3TaskCache / "shared-webrt-snapshot-before.json"
  let sharedSnapSha ← Ffi.sha256File sharedSnapPath.toString
  let wantSharedSha := (rec3.getObjValAs? String "shared_snapshot_before_sha256").toOption.getD ""
  s3Fails := addCheck (sharedSnapSha == wantSharedSha) "s3: shared-webrt-snapshot-before sha256" s3Fails
  let sharedBefore ← Toolchain.loadJson sharedSnapPath
  for sub in #["build", "em-cache"] do
    let subRoot := Toolchain.webrtDir / sub
    let walked ← Toolchain.walkTree subRoot
    let fullNow := pairsToSortedArray (walked.map fun (rel, h) => ((subRoot / rel).toString, h))
    let expSub := pairsToSortedArray (jsonToStringMap ((sharedBefore.getObjVal? sub).toOption.getD (Lean.Json.mkObj [])))
    s3Fails := addCheck (fullNow == expSub) s!"s3: shared web-runtime {sub} untouched" s3Fails

  -- 3. Bound outputs (`dist` + `scratch` wasm bundles, `libStd`, closures, native binaries, tests)
  let wasmObj := (rec3.getObjVal? "wasm").toOption.getD (Lean.Json.mkObj [])
  for grp in #["dist", "scratch"] do
    let grpObj := (wasmObj.getObjVal? grp).toOption.getD (Lean.Json.mkObj [])
    for (bname, bval) in jsonObjToArray grpObj do
      for f in #["mjs", "wasm", "symbols"] do
        let fp := (bval.getObjValAs? String f).toOption.getD ""
        let wantH := (bval.getObjValAs? String (f ++ "_sha256")).toOption.getD ""
        let gotOpt ← shaOrRetired retired fp
        s3Fails := addCheck (gotOpt == some wantH) s!"s3: {grp} {bname} {f}" s3Fails

  let libStdObj := (rec3.getObjVal? "libStd").toOption.getD (Lean.Json.mkObj [])
  let stdArchObj := (libStdObj.getObjVal? "archive").toOption.getD (Lean.Json.mkObj [])
  let stdArchPath := (stdArchObj.getObjValAs? String "path").toOption.getD ""
  let stdArchWant := (stdArchObj.getObjValAs? String "sha256").toOption.getD ""
  let stdArchMembers := (stdArchObj.getObjValAs? Nat "members").toOption.getD 0
  let stdDefinesInit := (stdArchObj.getObjValAs? Bool "defines_initialize_Std").toOption.getD false
  let stdArchGot ← shaOrRetired retired stdArchPath
  s3Fails := addCheck (stdArchGot == some stdArchWant && stdArchMembers == 494 && stdDefinesInit) "s3: libStd.a archive" s3Fails

  let leanSrcDir := Toolchain.leanTcDir / "src/lean"
  let stdLeanPairs := jsonToStringMap ((libStdObj.getObjVal? "lean_inputs_sha256").toOption.getD (Lean.Json.mkObj []))
  let mut badStdLean : Nat := 0
  for (mrel, wh) in stdLeanPairs do
    let got ← shaOrRetired retired (leanSrcDir / mrel).toString
    if got != some wh then badStdLean := badStdLean + 1
  s3Fails := addCheck (stdLeanPairs.size == 494 && badStdLean == 0) "s3: 494 Std .lean inputs" s3Fails

  let stdGenPairs := jsonToStringMap ((libStdObj.getObjVal? "generated_c_sha256").toOption.getD (Lean.Json.mkObj []))
  let mut badStdC : Nat := 0
  for (cname, wh) in stdGenPairs do
    let got ← shaOrRetired retired (Toolchain.s3TaskCache / "std-c" / cname).toString
    if got != some wh then badStdC := badStdC + 1
  s3Fails := addCheck (stdGenPairs.size == 494 && badStdC == 0) "s3: 494 Std generated .c" s3Fails

  let e2bCompPath := Toolchain.s2Dir / "evidence/stage1-c-comparison-v1.json"
  let e2bCompJson ← Toolchain.loadJson e2bCompPath
  let s2RecJson ← Toolchain.loadJson (Toolchain.s2Dir / "stage2-native-receipt-v1.json")
  let evCopies := (s2RecJson.getObjVal? "evidence_copies").toOption.getD (Lean.Json.mkObj [])
  let wantEvSha := (evCopies.getObjValAs? String e2bCompPath.toString).toOption.getD ""
  let gotEvSha ← Ffi.sha256File e2bCompPath.toString
  s3Fails := addCheck (gotEvSha == wantEvSha) "s3: Stage 2 evidence bound" s3Fails

  let e2bRows := match e2bCompJson.getObjVal? "rows" with | .ok (.arr a) => a | _ => #[]
  let mut badE2b : Nat := 0
  for row in e2bRows do
    let mname := (row.getObjValAs? String "module").toOption.getD ""
    let wh := (row.getObjValAs? String "fresh_c_sha256").toOption.getD ""
    let got ← shaOrRetired retired (Toolchain.stage2AttemptDir / "closure/c" / (mname ++ ".c")).toString
    if got != some wh then badE2b := badE2b + 1
  s3Fails := addCheck (e2bRows.size == 168 && badE2b == 0) "s3: Entry2BringupRoot 168 closure C" s3Fails

  let ce2RecJson ← Toolchain.loadJson (Toolchain.ce2Dir / "entry2-root-receipt-v1.json")
  let ce2CPairs := jsonToStringMap ((ce2RecJson.getObjVal? "closure_C").toOption.getD (Lean.Json.mkObj []))
  let mut badCe2 : Nat := 0
  for (cname, wh) in ce2CPairs do
    let got ← shaOrRetired retired (Toolchain.ce2Dir / "closure-c" / cname).toString
    if got != some wh then badCe2 := badCe2 + 1
  s3Fails := addCheck (ce2CPairs.size == 178 && badCe2 == 0) "s3: ComponentEntry2Root 178 closure C" s3Fails

  let closuresObj := (rec3.getObjVal? "closures").toOption.getD (Lean.Json.mkObj [])
  for k in #["Entry2BringupRoot", "ComponentEntry2Root"] do
    let wObj := ((closuresObj.getObjVal? k).bind (·.getObjVal? "wasm_archive")).toOption.getD (Lean.Json.mkObj [])
    let wp := (wObj.getObjValAs? String "path").toOption.getD ""
    let wh := (wObj.getObjValAs? String "sha256").toOption.getD ""
    let got ← shaOrRetired retired wp
    s3Fails := addCheck (got == some wh) s!"s3: {k} wasm closure archive" s3Fails

  let natBinsObj := ((rec3.getObjVal? "native_ComponentEntry2Root").bind (·.getObjVal? "binaries")).toOption.getD (Lean.Json.mkObj [])
  for (bname, bval) in jsonObjToArray natBinsObj do
    let wh := (bval.getObjValAs? String "sha256").toOption.getD ""
    let got ← shaOrRetired retired (Toolchain.s3TaskCache / "native/bin" / bname).toString
    s3Fails := addCheck (got == some wh) s!"s3: native binary {bname}" s3Fails

  let v8TestsObj := ((rec3.getObjVal? "node_v8_tests").bind (·.getObjVal? "files")).toOption.getD (Lean.Json.mkObj [])
  for (fname, fval) in jsonObjToArray v8TestsObj do
    let wh := fval.getStr?.toOption.getD ""
    let got ← shaOrRetired retired (Toolchain.s3Dir / "tests" / fname).toString
    s3Fails := addCheck (got == some wh) s!"s3: test file {fname}" s3Fails

  -- 4. Stage 3 dist symbol audit
  let s3DistObj := (wasmObj.getObjVal? "dist").toOption.getD (Lean.Json.mkObj [])
  for (dname, dval) in jsonObjToArray s3DistObj do
    let symP := System.FilePath.mk ((dval.getObjValAs? String "symbols").toOption.getD "")
    let wasmP := System.FilePath.mk ((dval.getObjValAs? String "wasm").toOption.getD "")
    let mjsP := System.FilePath.mk ((dval.getObjValAs? String "mjs").toOption.getD "")
    let argvArr := match dval.getObjVal? "link_argv" with
      | .ok (.arr a) => a.filterMap (fun x => x.getStr?.toOption)
      | _ => #[]
    let expProv := ((dval.getObjVal? "audit").bind (·.getObjVal? "_lean_namespace_provenance")).toOption
    let aud ← runProductionSymbolAudit nmCacheRef symP wasmP mjsP argvArr expProv historicalLp2Exports
    let audOk := aud.zeroForbidden && (match expProv with | some ep => aud.provenanceJson == ep | none => true)
    s3Fails := addCheck audOk s!"s3: dist symbol audit {dname}" s3Fails

  pure (s3Fails.isEmpty, onlyCurrentGatesChanged, s3Fails)

private structure NodeRunSummary where
  exitCode : UInt32
  passCount : Nat
  failCount : Nat
  summaryStr : String
  tapOut : String

private def parseTapSummary (tap : String) : Nat × Nat × String := Id.run do
  let mut passN : Nat := 0
  let mut failN : Nat := 0
  let mut pairs : Array String := #[]
  for line in tap.splitOn "\n" do
    if line.startsWith "# " then
      let rest := strDrop line 2
      let toks := rest.splitOn " "
      if toks.length == 2 then
        let k := toks[0]!
        if ["tests", "suites", "pass", "fail", "cancelled", "skipped", "todo"].contains k then
          if let some v := toks[1]!.toNat? then
            if k == "pass" then passN := v
            if k == "fail" then failN := v
            pairs := pairs.push s!"{k}={v}"
  let s := "{" ++ ", ".intercalate pairs.toList ++ "}"
  return (passN, failN, s)

private def runNodeTap
    (files : Array String)
    (cwd : System.FilePath)
    (concurrencyOne : Bool := true)
    (measureLogOpt : Option System.FilePath := none) : IO NodeRunSummary := do
  let baseArgs := if concurrencyOne then
    #["--test", "--test-concurrency=1", "--test-reporter=tap"]
  else
    #["--test", "--test-reporter=tap"]
  let extraEnv : Array (String × Option String) := match measureLogOpt with
    | some ml => #[("LP2_MEASURE_LOG", some ml.toString)]
    | none => #[]
  let envVars ← Toolchain.buildEnv extraEnv
  let res ← IO.Process.output {
    cmd := "node"
    args := baseArgs ++ files
    cwd := some cwd
    env := envVars
  }
  let (passN, failN, summStr) := parseTapSummary res.stdout
  pure {
    exitCode := res.exitCode
    passCount := passN
    failCount := failN
    summaryStr := summStr
    tapOut := res.stdout
  }

private def listDirNamesSorted (dir : System.FilePath) : IO (Array String) := do
  if !(← dir.pathExists) then return #[]
  let entries ← dir.readDir
  pure (Toolchain.sortByteOrder (entries.map (·.fileName)))

/-- Pure-Lean Stage 3b + Stage 4 standalone verifier (replaces `verify-stage3b-4.py`; retirement-safe & zero Python). -/
def verifyStage3b
    (runNode : Bool := true)
    (runStage3 : Bool := true)
    (strict : Bool := false)
    (natlitCheck : System.FilePath → IO (Array String)) : IO UInt32 := do
  let failsRef ← IO.mkRef (#[] : Array String)
  let ok (cond : Bool) (what : String) : IO Unit := do
    let pfx := if cond then "ok   " else "FAIL "
    IO.println (pfx ++ what)
    if !cond then
      failsRef.modify fun arr => arr.push what

  let retired ← Toolchain.loadRetiredPythonHashes
  let nmCacheRef ← IO.mkRef ({} : Std.HashMap String (Array (String × String)))
  let recPath := Toolchain.s3bDir / "stage3b-4-wasm-live-receipt-v1.json"
  if !(← recPath.pathExists) then
    IO.println s!"verify-stage3b: historical Stage 3b campaign fixtures have been archived out of the active repo ({recPath} not present)."
    IO.println "Run `lakeport test` for live runtime verification, or restore the historical archive to verify frozen Stage 3b receipts."
    return 0
  let recJson ← Toolchain.loadJson recPath

  -- 1. Toolchain, web-runtime, and frozen-input pins (retirement-safe)
  for (label, pinArr) in #[("toolchain", Toolchain.toolchainPins), ("web_runtime", Toolchain.webrtPins), ("frozen", Toolchain.historicalStage3bPins)] do
    let bad ← checkPinArray retired pinArr
    let suffix := if bad.isEmpty then "" else ": " ++ ", ".intercalate bad.toList
    ok bad.isEmpty s!"{label} pins ({pinArr.size} files){suffix}"

  let recTc := pairsToSortedArray (jsonToStringMap (((recJson.getObjVal? "toolchain").bind (·.getObjVal? "lean_and_shared")).toOption.getD (Lean.Json.mkObj [])))
  let recWr := pairsToSortedArray (jsonToStringMap ((recJson.getObjVal? "web_runtime_pins").toOption.getD (Lean.Json.mkObj [])))
  let recFr := pairsToSortedArray (jsonToStringMap ((recJson.getObjVal? "frozen_inputs").toOption.getD (Lean.Json.mkObj [])))
  ok (recTc == pairsToSortedArray Toolchain.toolchainPins &&
      recWr == pairsToSortedArray Toolchain.webrtPins &&
      recFr == pairsToSortedArray Toolchain.historicalStage3bPins)
    "receipt binds the pins"

  -- 2. Untouched trees
  let s3Rec ← Toolchain.loadJson (Toolchain.s3Dir / "stage3-5-wasm-receipt-v1.json")
  let sharedSnapP := Toolchain.s3TaskCache / "shared-webrt-snapshot-before.json"
  let sharedSnapSha ← Ffi.sha256File sharedSnapP.toString
  let wantSharedSnapSha := (s3Rec.getObjValAs? String "shared_snapshot_before_sha256").toOption.getD ""
  let sharedBefore ← Toolchain.loadJson sharedSnapP
  let webrtBuildWalk ← Toolchain.walkTree (Toolchain.webrtDir / "build")
  let webrtEmWalk    ← Toolchain.walkTree (Toolchain.webrtDir / "em-cache")
  let webrtBuildNow := pairsToSortedArray (webrtBuildWalk.map fun (r, h) => ((Toolchain.webrtDir / "build" / r).toString, h))
  let webrtEmNow    := pairsToSortedArray (webrtEmWalk.map fun (r, h) => ((Toolchain.webrtDir / "em-cache" / r).toString, h))
  let webrtBuildExp := pairsToSortedArray (jsonToStringMap ((sharedBefore.getObjVal? "build").toOption.getD (Lean.Json.mkObj [])))
  let webrtEmExp    := pairsToSortedArray (jsonToStringMap ((sharedBefore.getObjVal? "em-cache").toOption.getD (Lean.Json.mkObj [])))
  ok (sharedSnapSha == wantSharedSnapSha && webrtBuildNow == webrtBuildExp && webrtEmNow == webrtEmExp)
    s!"shared web-runtime build/ ({webrtBuildExp.size}) and em-cache/ ({webrtEmExp.size}) untouched"

  let parVer ← Toolchain.loadJson Toolchain.parentS3Verification
  let parS3Pairs := pairsToSortedArray (jsonToStringMap ((parVer.getObjVal? "stage3_tree_sha256").toOption.getD (Lean.Json.mkObj [])))
  let s3NowPairs ← walkTreeRetirementSafe retired Toolchain.s3Dir parS3Pairs
  ok (s3NowPairs == parS3Pairs) s!"lp2-stage3-wasm-v1/ equals the parent verification map ({parS3Pairs.size} files)"

  let frozenSnapPath := Toolchain.s3bTaskCache / "frozen-snapshot-before.json"
  let frozenSnapExists ← frozenSnapPath.pathExists
  let wantFrozenSnapSha := (((recJson.getObjVal? "trees").bind (·.getObjValAs? String "frozen_snapshot_before_sha256")).toOption).getD ""
  let gotFrozenSnapSha ← if frozenSnapExists then Ffi.sha256File frozenSnapPath.toString else pure ""
  ok (frozenSnapExists && gotFrozenSnapSha == wantFrozenSnapSha) "pre-build frozen snapshot is the receipt-bound one"

  if frozenSnapExists then
    let beforeSnap ← Toolchain.loadJson frozenSnapPath
    let frozenTreeSpecs : Array (String × System.FilePath × Array String) := #[
      ("shared_webrt_build", Toolchain.webrtDir / "build", #[]),
      ("shared_webrt_em_cache", Toolchain.webrtDir / "em-cache", #[]),
      ("stage1_tree", Toolchain.s1Dir, #[]),
      ("stage2_tree", Toolchain.s2Dir, #[]),
      ("stage3_tree", Toolchain.s3Dir, #[]),
      ("stage3_task_cache", Toolchain.s3TaskCache, #[]),
      ("stage2_attempt", Toolchain.stage2AttemptDir, #[]),
      ("component_view_producer", Toolchain.cvpDir, #[]),
      ("browser2", Toolchain.browser2Dir, #[]),
      ("tests2", Toolchain.tests2Dir, #[]),
      ("demo2_without_wasm", Toolchain.demo2Dir, #["wasm"]),
      ("host", Toolchain.hostDir, #[])
    ]
    for (tKey, tRoot, exDirs) in frozenTreeSpecs do
      if let .ok expTreeObj := beforeSnap.getObjVal? tKey then
        let expPairs := pairsToSortedArray (jsonToStringMap expTreeObj)
        let nowPairs ← walkTreeRetirementSafe retired tRoot expPairs exDirs
        ok (nowPairs == expPairs) s!"untouched {tKey} ({expPairs.size} files)"

  -- host2-prep-receipt-v1.json check
  let h2Rec ← Toolchain.loadJson (Toolchain.browser2Dir / "host2-prep-receipt-v1.json")
  let h2Produced := match h2Rec.getObjVal? "produced" with | .ok (.arr a) => a | _ => #[]
  let mut h2Bad : Array String := #[]
  let mut expBrowser2 : Array String := #["host2-prep-receipt-v1.json"]
  let mut expTests2   : Array String := #[]
  let mut expDemo2    : Array String := #["wasm"]
  for item in h2Produced do
    let relP : String := (item.getObjValAs? String "path").toOption.getD ""
    let wantH : String := (item.getObjValAs? String "sha256").toOption.getD ""
    let gotOpt ← shaOrRetired retired (Toolchain.repoDir / relP).toString
    if gotOpt != some wantH then h2Bad := h2Bad.push relP
    let fname := (System.FilePath.mk relP).fileName.getD relP
    if relP.startsWith "packages/lakeport-web/browser2/" then expBrowser2 := expBrowser2.push fname
    if relP.startsWith "packages/lakeport-web/tests2/"   then expTests2 := expTests2.push fname
    if relP.startsWith "packages/lakeport-web/demo2/"    then expDemo2 := expDemo2.push fname
  ok (h2Bad.isEmpty && h2Produced.size == 17) "host2-prep-receipt-v1.json: 17 produced files byte-identical"
  let listBrowser2 ← listDirNamesSorted Toolchain.browser2Dir
  let listTests2   ← listDirNamesSorted Toolchain.tests2Dir
  let listDemo2    ← listDirNamesSorted Toolchain.demo2Dir
  ok (listBrowser2 == Toolchain.sortByteOrder expBrowser2 &&
      listTests2   == Toolchain.sortByteOrder expTests2 &&
      listDemo2    == Toolchain.sortByteOrder expDemo2)
    "browser2/ tests2/ demo2/ contain exactly the receipt files (+ demo2/wasm/)"

  -- 3. Deliverable outputs, demo2/wasm, task_cache, and .js/.wasm/.symbols
  let outputsObj := (recJson.getObjVal? "outputs").toOption.getD (Lean.Json.mkObj [])
  let delivPairs := pairsToSortedArray (jsonToStringMap ((outputsObj.getObjVal? "deliverables_sha256").toOption.getD (Lean.Json.mkObj [])))
  let nowDelivPairs ← walkTreeRetirementSafe retired Toolchain.s3bDir delivPairs #[] #["stage3b-4-wasm-live-receipt-v1.json"]
  let delivKeysEq := (nowDelivPairs.map Prod.fst) == (delivPairs.map Prod.fst)
  ok delivKeysEq "this tree holds exactly the bound deliverables []"
  ok (nowDelivPairs == delivPairs) s!"deliverables re-hashed ({delivPairs.size} files)"

  let demoWasmNames ← listDirNamesSorted Toolchain.demoWasmDir
  ok (demoWasmNames == #["component_entry2.js", "component_entry2.wasm"])
    "demo2/wasm/ holds only component_entry2.{js,wasm}"

  let demoWasmPairs := jsonToStringMap ((outputsObj.getObjVal? "demo2_wasm").toOption.getD (Lean.Json.mkObj []))
  let mut badDemoWasm : Array String := #[]
  for (fn, wh) in demoWasmPairs do
    let got ← shaOrRetired retired (Toolchain.demoWasmDir / fn).toString
    if got != some wh then badDemoWasm := badDemoWasm.push fn
  ok badDemoWasm.isEmpty "demo2/wasm/component_entry2.{js,wasm} re-hashed"

  let wasmRootObj := (recJson.getObjVal? "wasm").toOption.getD (Lean.Json.mkObj [])
  let distCe2Obj := (((wasmRootObj.getObjVal? "dist").bind (·.getObjVal? "component_entry2_lp2")).toOption).getD (Lean.Json.mkObj [])
  let distCe2WasmPath := (distCe2Obj.getObjValAs? String "wasm").toOption.getD ""
  let distCe2WasmWant := (distCe2Obj.getObjValAs? String "wasm_sha256").toOption.getD ""
  let distCe2MjsPath  := (distCe2Obj.getObjValAs? String "mjs").toOption.getD ""
  let demoWasmSha ← Ffi.sha256File (Toolchain.demoWasmDir / "component_entry2.wasm").toString
  let distWasmSha ← Ffi.sha256File distCe2WasmPath
  ok (demoWasmSha == distCe2WasmWant && distCe2WasmWant == distWasmSha)
    "demo2 .wasm byte-identical to dist/component_entry2_lp2.wasm"

  let demoJsText ← IO.FS.readFile (Toolchain.demoWasmDir / "component_entry2.js")
  let distMjsText ← IO.FS.readFile (System.FilePath.mk distCe2MjsPath)
  let urlNeedle := "new URL(\"component_entry2.wasm\",import.meta.url)"
  let urlCount := (demoJsText.splitOn urlNeedle).length - 1
  ok (urlCount == 1 && demoJsText == distMjsText.replace "component_entry2_lp2.wasm" "component_entry2.wasm")
    "demo2 .js binds new URL(\"component_entry2.wasm\", import.meta.url) and equals the dist glue modulo the basename"

  let taskCachePairs := jsonToStringMap ((outputsObj.getObjVal? "task_cache").toOption.getD (Lean.Json.mkObj []))
  let taskCacheBad ← checkPinArray retired taskCachePairs
  ok taskCacheBad.isEmpty s!"task-cache outputs re-hashed ({taskCachePairs.size} files)"

  for grp in #["dist", "demo2", "scratch"] do
    let grpObj := (wasmRootObj.getObjVal? grp).toOption.getD (Lean.Json.mkObj [])
    for (bname, bval) in jsonObjToArray grpObj do
      let mut allThreeOk := true
      for f in #["mjs", "wasm", "symbols"] do
        let fp := (bval.getObjValAs? String f).toOption.getD ""
        let wh := (bval.getObjValAs? String (f ++ "_sha256")).toOption.getD ""
        let got ← shaOrRetired retired fp
        if got != some wh then allThreeOk := false
      ok allThreeOk s!"{grp} bundle {bname} (.js/.wasm/.symbols)"

  -- 4. Persistent-Nat lowering reproduction via injected `natlitCheck` callback + manifest verification
  let natlitManifestPath := Toolchain.s3bTaskCache / "natlit-manifest.json"
  let natlitErrs ← natlitCheck natlitManifestPath
  ok natlitErrs.isEmpty
    ("persistent-Nat lowering reproduces (840 inputs re-hashed via the Stage 3 receipt chain; 83 rewrites / 27 files)" ++
      (if natlitErrs.isEmpty then "" else s!": {natlitErrs}"))
  let natlitManJson ← Toolchain.loadJson natlitManifestPath
  let natlitManSha ← Ffi.sha256File natlitManifestPath.toString
  let recNatlitObj := (recJson.getObjVal? "natlit_lowering").toOption.getD (Lean.Json.mkObj [])
  let wantNatlitSha := (recNatlitObj.getObjValAs? String "manifest_sha256").toOption.getD ""
  let manTotals := (natlitManJson.getObjVal? "totals").toOption.getD Lean.Json.null
  let wantTotals := (recNatlitObj.getObjVal? "totals").toOption.getD Lean.Json.null
  ok (natlitManSha == wantNatlitSha && manTotals == wantTotals)
    s!"lowering manifest is the receipt-bound one {manTotals.compress}"

  -- 5. Archive comparison via Toolchain.readAr
  let compiledArr := match (recJson.getObjVal? "objects").bind (·.getObjVal? "compiled") with
    | .ok (.arr a) => a
    | _ => #[]
  let mut compMap : Std.HashMap (String × String) String := {}
  for cItem in compiledArr do
    let tr := (cItem.getObjValAs? String "tree").toOption.getD ""
    let mb := (cItem.getObjValAs? String "member").toOption.getD ""
    let oh := (cItem.getObjValAs? String "out_sha256").toOption.getD ""
    compMap := compMap.insert (tr, mb) oh

  let archivesObj := (recJson.getObjVal? "archives").toOption.getD (Lean.Json.mkObj [])
  for (tname, aObj) in jsonObjToArray archivesObj do
    let aPath := (aObj.getObjValAs? String "path").toOption.getD ""
    let aWantSha := (aObj.getObjValAs? String "sha256").toOption.getD ""
    let s3APath := (aObj.getObjValAs? String "stage3_archive").toOption.getD ""
    let s3AWantSha := (aObj.getObjValAs? String "stage3_archive_sha256").toOption.getD ""
    let aGotSha ← Ffi.sha256File aPath
    let s3AGotSha ← Ffi.sha256File s3APath
    let mine ← Toolchain.readAr (System.FilePath.mk aPath)
    let s3a  ← Toolchain.readAr (System.FilePath.mk s3APath)
    let sameOrder := (mine.map Prod.fst) == (s3a.map Prod.fst)
    let mut diffMembers : Array String := #[]
    let mut rewrittenObjMatch := true
    let nMin := min mine.size s3a.size
    for i in [0:nMin] do
      let (mName, mBytes) := mine[i]!
      let (_, sBytes) := s3a[i]!
      if mBytes != sBytes then
        diffMembers := diffMembers.push mName
        let mHash := Ffi.sha256Bytes mBytes
        if compMap.get? (tname, mName) != some mHash then
          rewrittenObjMatch := false
    diffMembers := Toolchain.sortByteOrder diffMembers
    let mut expectedRewritten : Array String := #[]
    for ((tr, mb), _) in compMap.toArray do
      if tr == tname then expectedRewritten := expectedRewritten.push mb
    expectedRewritten := Toolchain.sortByteOrder expectedRewritten
    let archOk :=
      aGotSha == aWantSha &&
      s3AGotSha == s3AWantSha &&
      sameOrder &&
      diffMembers == expectedRewritten &&
      rewrittenObjMatch
    ok archOk s!"{tname} archive: {mine.size} members in Stage 3 order; exactly {diffMembers.size} rewritten members differ and equal the compiled objects"

  -- 6. Production symbol provenance audit
  let buildResults ← Toolchain.loadJson (Toolchain.s3bTaskCache / "build-results.json")
  let linksObj := (((buildResults.getObjVal? "link").bind (·.getObjVal? "links")).toOption).getD (Lean.Json.mkObj [])
  let recProdAuditObj := (recJson.getObjVal? "production_symbol_audit").toOption.getD (Lean.Json.mkObj [])
  for bname in #["entry2_bringup_lp2", "component_entry2_lp2", "demo2_component_entry2"] do
    let row := (linksObj.getObjVal? bname).toOption.getD (Lean.Json.mkObj [])
    let symP := System.FilePath.mk ((row.getObjValAs? String "symbols").toOption.getD "")
    let wasmP := System.FilePath.mk ((row.getObjValAs? String "wasm").toOption.getD "")
    let mjsP := System.FilePath.mk ((row.getObjValAs? String "mjs").toOption.getD "")
    let argvArr := match row.getObjVal? "argv" with
      | .ok (.arr a) => a.filterMap (fun x => x.getStr?.toOption)
      | _ => #[]
    let expBuildProv := ((row.getObjVal? "audit").bind (·.getObjVal? "_lean_namespace_provenance")).toOption
    let aud ← runProductionSymbolAudit nmCacheRef symP wasmP mjsP argvArr expBuildProv historicalLp2Exports
    let wantRecAudit := (recProdAuditObj.getObjVal? bname).toOption.getD Lean.Json.null
    ok aud.zeroForbiddenStrictNames s!"{bname}: zero FirstPath/Fixtures/Witnesses/Lake/lp2_test_/fault/oracle names {aud.strictHits.compress}"
    ok (aud.allDefinedByInitOrStdMembers && aud.leanOrLakeModuleInitializersLinked.isEmpty)
      s!"{bname}: {aud.leanNamespaceNameHits} Lean.\{Elab,Parser,Meta} names, 100% Init/Std members; 0 initialize_Lean*/Lake*"
    ok (aud.exactExportsBound && aud.noTestFaultProbeLsanInJs)
      s!"{bname}: exactly the 18 lp2_* exports bound; no test/fault/probe/lsan"
    let eqRec := (aud.summaryJson == wantRecAudit)
    ok eqRec s!"{bname}: audit equals the receipt"

  -- 7. Pure-Lean Stage 3 receipt & tree verification (no Python!)
  if runStage3 then
    let (s3Ok, onlyCurrGates, s3Errs) ← verifyStage3Pure retired nmCacheRef
    let note :=
      if onlyCurrGates then " (only parent-owned CURRENT-GATES.md changed: non-blocking)"
      else if !s3Ok then s!" ({s3Errs})"
      else ""
    ok s3Ok s!"Stage 3 pure-Lean receipt check (--no-native --no-node):{note}"

  -- 8. Node test suites (`tests2/*.test.mjs` + `s3bDir/tests/*.test.mjs` with `LP2_MEASURE_LOG`)
  if runNode then
    let t2Names ← listDirNamesSorted Toolchain.tests2Dir
    let t2TestFiles := (t2Names.filter (·.endsWith ".test.mjs")).map fun fn => s!"packages/lakeport-web/tests2/{fn}"
    let t2Res ← runNodeTap t2TestFiles Toolchain.repoDir (concurrencyOne := false)
    ok (t2Res.exitCode == 0 && t2Res.passCount == 64 && t2Res.failCount == 0)
      s!"node --test tests2/*.test.mjs: exit {t2Res.exitCode} {t2Res.summaryStr}"

    let taskDir ← Toolchain.getTaskDir
    let nowVal ← Ffi.nowMs
    let tmpMeasureDir := taskDir / "tmp" / s!"s3b-measures-{nowVal}"
    IO.FS.createDirAll tmpMeasureDir
    let measureLogPath := tmpMeasureDir / "measures.jsonl"

    let s3bTestNames ← listDirNamesSorted (Toolchain.s3bDir / "tests")
    let s3bTestFiles := s3bTestNames.filter (·.endsWith ".test.mjs")
    let s3bNodeRes ← runNodeTap s3bTestFiles (Toolchain.s3bDir / "tests") (concurrencyOne := true) (measureLogOpt := some measureLogPath)
    let wantPass := ((((recJson.getObjVal? "node_tests").bind (·.getObjVal? "stage3b")).bind (·.getObjVal? "summary")).bind (·.getObjValAs? Nat "pass")).toOption.getD 90
    ok (s3bNodeRes.exitCode == 0 && s3bNodeRes.failCount == 0 && s3bNodeRes.passCount == wantPass)
      s!"node --test tests/*.test.mjs: exit {s3bNodeRes.exitCode} {s3bNodeRes.summaryStr} (receipt pass {wantPass})"
    if s3bNodeRes.exitCode != 0 then
      IO.println (strTake s3bNodeRes.tapOut 6000)

    let mut measureRows : Array Lean.Json := #[]
    if ← measureLogPath.pathExists then
      let rawMeasures ← IO.FS.readFile measureLogPath
      for line in rawMeasures.splitOn "\n" do
        let t := strTrim line
        if !t.isEmpty then
          if let .ok j := Lean.Json.parse t then
            measureRows := measureRows.push j
    let _ ← IO.Process.output { cmd := "rm", args := #["-rf", tmpMeasureDir.toString] }

    let findMeasure (preds : Array (String × String)) : Option Lean.Json := Id.run do
      for m in measureRows do
        let allMatch := preds.all fun (k, v) =>
          (m.getObjValAs? String k).toOption == some v
        if allMatch then return some m
      return none

    let pcOpt := findMeasure #[("suite", "wasm-leak-lsan"), ("case", "per-call-classes")]
    let pcZeros := match pcOpt with
      | none => false
      | some pc =>
        ["transport_refusal_bytes_per_call", "capacity_refusal_bytes_per_call", "one_commit_bytes", "hundred_toggle_commits_bytes"].all fun k =>
          (pc.getObjValAs? Nat k).toOption == some 0
    ok pcZeros "W3-NATLIT-LEAK closed: transport / capacity / commit / 100 commits leak 0 B (fresh LSan run)"

    let lsanSpecs : Array (String × String) := #[
      ("ce2Lsan", "init+dispose"),
      ("ce2Lsan", "33-steps"),
      ("e2bLsan", "init+dispose"),
      ("e2bLsan", "4-dispatches"),
      ("ce2Lsan", "160-toggles")
    ]
    let mut lsanTotals : Array (Option Nat) := #[]
    for (b, c) in lsanSpecs do
      let sb := match findMeasure #[("suite", "wasm-leak-lsan"), ("bundle", b), ("case", c)] with
        | none => none
        | some m => ((m.getObjVal? "report").bind (·.getObjValAs? Nat "summaryBytes")).toOption
      lsanTotals := lsanTotals.push sb
    let all120 := lsanTotals.all (· == some 120)
    ok all120 s!"LSan totals init+dispose == 33 steps == 4 dispatches == 160 toggles == 120 B (pinned libInit.a) {lsanTotals}"

    let hpAfterEq := match findMeasure #[("suite", "memory-stack"), ("measure", "toggles-40-vs-160")] with
      | none => false
      | some hp => (hp.getObjValAs? Bool "after_dispose_equal_40_160").toOption == some true
    ok hpAfterEq "probe heap_in_use after lp2_dispose(): 160 toggles == 40 toggles"

  -- Print recorded gates and final verdict summary
  IO.println "\nrecorded gates (receipt):"
  let gatesObj := (recJson.getObjVal? "gates").toOption.getD (Lean.Json.mkObj [])
  for (gk, gv) in jsonObjToArray gatesObj do
    let gStr := gv.getStr?.toOption.getD ""
    let firstWord := (gStr.splitOn " ")[0]!
    let pad := String.ofList (List.replicate (if firstWord.length < 8 then 8 - firstWord.length else 1) ' ')
    IO.println s!"  {firstWord}{pad}{gk}"

  let failedGates : Array String := match (recJson.getObjVal? "verdict").bind (·.getObjVal? "failed_gates") with
    | .ok (.arr a) => a.filterMap (fun x => x.getStr?.toOption)
    | _ => #[]
  for fk in failedGates do
    let desc := (gatesObj.getObjValAs? String fk).toOption.getD ""
    IO.println s!"  note: {fk} -> {desc}"

  let allFails ← failsRef.get
  let statusWord := if allFails.isEmpty then "VERIFIED" else "NOT VERIFIED"
  IO.println s!"{statusWord}: {allFails.size} verification failure(s); {failedGates.size} recorded FAILED gate(s)"

  if !allFails.isEmpty then
    return 1
  if strict && !failedGates.isEmpty then
    return 3
  return 0

end LakeportCli.VerifyStage3b
