import LakeportCli.NativeInputs
import LakeportCli.NativeDeps.XmlMerge
import Std.Data.HashMap
import LakeportCli.LpCss
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.ApiCheck
import LakeportCli.NativeOpt
import LakeportCli.Progress

namespace LakeportCli.ApkPackager

structure ApkBuildSpec where
  appName : String
  applicationId : String
  title : String
  minSdk : Nat := 24
  targetSdk : Nat := 35
  versionCode : Nat := 1
  versionName : String := "1.0"
  abis : Array String := #["x86_64", "arm64-v8a"]
  lpcss : System.FilePath
  generatedCDir : Option System.FilePath := none
  rootSymbol : Option String := none
  hostEpoch : Array Nat := #[42, 1, 1]
  nodeCapacity : Nat := 65536
  appAssetsDir : Option System.FilePath := none
  plugins : Array PluginConfig := #[]
  outApk : System.FilePath
  release : Bool := false
  distribute : Bool := false
  releaseKeystore : Option System.FilePath := none
  releaseKeyAlias : Option String := none
  releaseStorePassword : Option String := none
  releaseKeyPassword : Option String := none
  devModule : Bool := false
  devPublicKey : Option System.FilePath := none
  projectRoot : Option System.FilePath := none
  allowNetworkResolve : Bool := false
  packageFormat : Option String := none
  deriving Repr, Inhabited

private def ndkSourcePropertiesSha256 : String :=
  "c00aa236fdb205e9be9edd9e2169763e48aca52735efff4e16f34205d49783b5"


private def abiTriple (abi : String) : Option String :=
  match abi with
  | "arm64-v8a" => some "aarch64-linux-android"
  | "x86_64"    => some "x86_64-linux-android"
  | _           => none

private def abiMachine (abi : String) : Option String :=
  match abi with
  | "arm64-v8a" => some "AArch64"
  | "x86_64"    => some "Advanced Micro Devices X86-64"
  | _           => none

private def isIdentStart (c : Char) : Bool :=
  c.isAlpha || c == '_'

private def isIdentChar (c : Char) : Bool :=
  c.isAlphanum || c == '_'

private def isValidApplicationId (pkg : String) : Bool :=
  let segs := pkg.splitOn "."
  segs.length >= 2 && segs.all fun seg =>
    match seg.toList with
    | [] => false
    | c :: cs => c.isAlpha && cs.all isIdentChar

private def sanitizeSlug (s : String) : String :=
  let chars := s.toList.filter fun c => c.isAlphanum || c == '_' || c == '-'
  let out := String.ofList chars
  if out.isEmpty then "app" else out

private def xmlEscapeAndroidString (s : String) : String :=
  let e := (((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;")
  (e.replace "'" "\\'").replace "\"" "\\\""

private def readU16LE (ba : ByteArray) (off : Nat) : Nat :=
  (ba.get! off).toNat + ((ba.get! (off + 1)).toNat <<< 8)

private def readU32LE (ba : ByteArray) (off : Nat) : Nat :=
  (ba.get! off).toNat +
  ((ba.get! (off + 1)).toNat <<< 8) +
  ((ba.get! (off + 2)).toNat <<< 16) +
  ((ba.get! (off + 3)).toNat <<< 24)

private def checkLpcssHeader (path : System.FilePath) : IO Lean.Json := do
  if !(← path.pathExists) then
    throw <| IO.userError s!"missing .lpcss file: {path}"
  let ba ← IO.FS.readBinFile path
  if ba.size < 24 then
    throw <| IO.userError s!".lpcss file too short (< 24 bytes): {path}"
  let magic := readU32LE ba 0
  let ver   := readU16LE ba 4
  let flags := readU16LE ba 6
  let strs  := readU32LE ba 8
  let rules := readU32LE ba 12
  let kfs   := readU32LE ba 16
  let resv  := readU32LE ba 20
  if magic != 0x5343504C || ver != 1 || !LpCss.nativeReaderAccepts flags || ((flags &&& 1) == 0 && resv != 0) then
    throw <| IO.userError s!"invalid .lpcss v1 header in {path} (magic=0x{String.ofList (Nat.toDigits 16 magic)}, ver={ver}, flags={flags}, reserved={resv})"
  match LpCss.decode ba with
  | .error e => throw <| IO.userError s!"invalid .lpcss bundle {path}: {e}"
  | .ok _ => pure ()
  let sha ← Ffi.sha256File path.toString
  pure <| Lean.Json.mkObj [
    ("path", .str path.toString),
    ("sha256", .str sha),
    ("bytes", .num ba.size),
    ("strings", .num strs),
    ("rules", .num rules),
    ("keyframes", .num kfs)
  ]

private def locateAndroidSdk : IO System.FilePath := do
  let mut candidates ← Toolchain.discoverAndroidSdkCandidates
  let legacyCache := Toolchain.cacheHome / "lakeport-android-sdk"
  if !candidates.contains legacyCache then
    candidates := candidates.push legacyCache
  for c in candidates do
    if ← (c / "platforms/android-35/android.jar").pathExists then
      return c
  throw <| IO.userError "Android SDK (with platforms/android-35/android.jar) not found in ANDROID_HOME, ANDROID_SDK_ROOT, ~/Android/Sdk, ~/Library/Android/sdk, or %LOCALAPPDATA%/Android/Sdk"

private def isSafeRelAndroidPath (rel : String) : Bool :=
  !rel.isEmpty && !rel.startsWith "/" &&
  !(rel.splitOn "/").any (fun s => s.isEmpty || s == "." || s == "..") &&
  (rel.splitOn "\\").length == 1

private def isV2RuntimeBundleWithoutAndroid (expRt : System.FilePath) : IO Bool := do
  if (Toolchain.config.resources.getObjValAs? String "runtimeBundleSchema").toOption == some "lakeport.runtime-bundle/2" then
    if !(← (Toolchain.toolchainsDir / "runtime/android").pathExists) then
      return true
  let mut manifests : Array System.FilePath := #[Toolchain.toolchainsDir / "runtime/manifest.json"]
  if let some par := expRt.parent then
    let m := par / "manifest.json"
    if !manifests.contains m then
      manifests := manifests.push m
  for m in manifests do
    if ← m.pathExists then
      try
        let j ← Toolchain.loadJson m
        if (j.getObjValAs? String "schema").toOption == some "lakeport.runtime-bundle/2" then
          let parentDir := m.parent.getD "."
          if !(← (parentDir / "android").pathExists) then
            return true
      catch _ => pure ()
  return false

private def parseReceiptFileHashes (recJson : Lean.Json) : Except String (Std.HashMap String String) := do
  let obj : Lean.Json ← match recJson.getObjVal? "files" with
    | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
    | _ =>
      match recJson.getObjVal? "hashes" with
      | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
      | _ =>
        match recJson.getObjVal? "outputs" with
        | .ok (.obj kvs) => pure (Lean.Json.obj kvs)
        | _ => throw "receipt missing 'files' (or 'hashes'/'outputs') object"
  let mut m : Std.HashMap String String := {}
  for (k, v) in jsonObjToArray obj do
    match v.getStr? with
    | .ok s => m := m.insert k s.toLower
    | .error _ =>
      match v.getObjValAs? String "sha256" with
      | .ok s => m := m.insert k s.toLower
      | .error _ => throw s!"receipt entry '{k}' has non-string sha256"
  if m.isEmpty then
    throw "receipt file hash map is empty"
  pure m

/-- Resolve NDK directory, host-aware `prebuilt/<host>/bin` directory, NDK version, and expected
    `source.properties` SHA-256 from `release-inputs.lock.json` (with safe fallback). -/
def resolveNdkDirAndBin (sdkDir : System.FilePath) (ndkOverride? : Option System.FilePath := none) :
    IO (System.FilePath × System.FilePath × String × String × String) := do
  let plat ← Toolchain.detectHostPlatformKey
  let mut ndkVer := "28.2.13676358"
  let mut srcPropsSha := ndkSourcePropertiesSha256
  let mut prebuilt ← Toolchain.resolveHostNdkPrebuilt plat
  if let some (_, lock) ← Toolchain.loadReleaseInputsLock? then
    if !(strTrim lock.androidNdk.version).isEmpty then
      ndkVer := lock.androidNdk.version
    match lock.resolveAndroidNdkHost plat with
    | .ok (v, sp, hostEntry) =>
      ndkVer := v
      srcPropsSha := sp
      prebuilt := hostEntry.prebuilt
    | .error _ =>
      if let some (_, hostEntry) := lock.androidNdk.hosts.find? (fun (h, _) => h == plat) then
        if !(strTrim hostEntry.prebuilt).isEmpty then
          prebuilt := hostEntry.prebuilt
  let ndkDir ← match ndkOverride? with
    | some p => pure p
    | none =>
      if let some p := ((← IO.getEnv "LAKEPORT_ANDROID_NDK_DIR").map strTrim).filter (!·.isEmpty) then
        pure (System.FilePath.mk p)
      else if let .ok p := Toolchain.config.resources.getObjValAs? String "androidNdkDir" then
        pure (System.FilePath.mk p)
      else
        pure (sdkDir / "ndk" / ndkVer)
  let ndkBin := ndkDir / "toolchains/llvm/prebuilt" / prebuilt / "bin"
  pure (ndkDir, ndkBin, ndkVer, prebuilt, srcPropsSha)

private structure AndroidRuntimeAbi where
  includeDirs  : Array System.FilePath
  baseArchives : Array System.FilePath
  closureArchives : Array System.FilePath
  prebuiltFrameworkArchive : Option System.FilePath := none
  prebuiltFrameworkInfo : Lean.Json := Lean.Json.null
  receiptJson  : Lean.Json

/-- Verify a relocatable `lakeport.android-runtime/2` receipt under `<expRt>/<abi>/receipt.json`. -/
def loadAndroidRuntimeV2 (expRt : System.FilePath) (abi : String) (needClosure : Bool) :
    IO (Array System.FilePath × Array System.FilePath × Array System.FilePath × Option System.FilePath × Lean.Json × Lean.Json) := do
  let abiDir := expRt / abi
  let recPath := abiDir / "receipt.json"
  let recJson ← Toolchain.loadJson recPath
  let schema := (recJson.getObjValAs? String "schema").toOption.getD ""
  if schema != "lakeport.android-runtime/2" then
    throw <| IO.userError s!"unsupported Android runtime receipt schema '{schema}' in {recPath} (expected 'lakeport.android-runtime/2')"
  if let .ok recAbi := recJson.getObjValAs? String "abi" then
    if recAbi != abi then
      throw <| IO.userError s!"android-runtime/2 receipt ABI mismatch in {recPath}: got '{recAbi}', expected '{abi}'"
  let fileMap ← match parseReceiptFileHashes recJson with
    | .ok m => pure m
    | .error e => throw <| IO.userError s!"invalid android-runtime/2 receipt {recPath}: {e}"
  let mut verifiedPairs : Array (String × Lean.Json) := #[]
  for (rel, wantSha) in fileMap.toList do
    if !isSafeRelAndroidPath rel then
      throw <| IO.userError s!"android-runtime/2 receipt {recPath} contains unsafe path '{rel}'"
    if !Toolchain.isValidLockSha256 wantSha then
      throw <| IO.userError s!"android-runtime/2 receipt {recPath} has invalid sha256 for '{rel}'"
    let p := abiDir / rel
    if !(← p.pathExists) then
      throw <| IO.userError s!"missing android-runtime/2 file {p}"
    let actualSha ← Ffi.sha256File p.toString
    if actualSha.toLower != wantSha then
      throw <| IO.userError s!"android-runtime/2 {p} sha256 mismatch: got {actualSha}, expected {wantSha}"
    verifiedPairs := verifiedPairs.push (rel, Lean.Json.mkObj [("path", .str p.toString), ("sha256", .str actualSha)])

  let uvRel ←
    if fileMap.contains "libuv.a" then pure "libuv.a"
    else if fileMap.contains "uv/libuv.a" then pure "uv/libuv.a"
    else throw <| IO.userError s!"android-runtime/2 receipt {recPath} missing libuv.a"
  let mut requiredRels : Array String := #[
    "libInit_android.a",
    "libleanrt_android.a",
    uvRel,
    "include/lean/lean.h",
    "include/lean/config.h",
    "include/lean/version.h",
    "include/githash.h"
  ]
  if needClosure then
    requiredRels := requiredRels.push "libStd_android.a"
  for req in requiredRels do
    if !fileMap.contains req then
      throw <| IO.userError s!"android-runtime/2 receipt {recPath} missing required file '{req}'"

  let includeDirs := #[abiDir / "include"]
  let baseArchives := #[abiDir / "libInit_android.a", abiDir / "libleanrt_android.a", abiDir / uvRel]
  let closureArchives := if needClosure then #[abiDir / "libStd_android.a"] else #[]

  -- Optional prebuilt verified framework archive `android/<abi>/libLakeportFramework_android.a`
  let fwPath := abiDir / "libLakeportFramework_android.a"
  let mut prebuiltFw? : Option System.FilePath := none
  let mut prebuiltFwInfo : Lean.Json := Lean.Json.null
  if ← fwPath.pathExists then
    let actualFwSha ← Ffi.sha256File fwPath.toString
    let mut expectedFwSha? : Option (String × String) := none
    -- 1. Sidecar framework receipt (`libLakeportFramework_android.a.receipt.json` or `framework-receipt.json`)
    for candName in #["libLakeportFramework_android.a.receipt.json", "framework-receipt.json"] do
      if expectedFwSha?.isNone then
        let fwRec := abiDir / candName
        if ← fwRec.pathExists then
          let fj ← Toolchain.loadJson fwRec
          if (fj.getObjValAs? String "schema").toOption != some "lakeport.android-framework/1" then
            throw <| IO.userError s!"invalid Android framework receipt schema in {fwRec}"
          if let .ok fAbi := fj.getObjValAs? String "abi" then
            if fAbi != abi then
              throw <| IO.userError s!"Android framework receipt ABI mismatch in {fwRec}: got '{fAbi}', expected '{abi}'"
          if let .ok sha := fj.getObjValAs? String "archive_sha256" then
            expectedFwSha? := some (sha.toLower, fwRec.toString)
    -- 2. Main android-runtime/2 receipt `files["libLakeportFramework_android.a"]`
    if expectedFwSha?.isNone then
      if let some sha := fileMap.get? "libLakeportFramework_android.a" then
        expectedFwSha? := some (sha, recPath.toString)
    -- 3. Parent runtime bundle manifest.json (`files["android/<abi>/libLakeportFramework_android.a"]`)
    if expectedFwSha?.isNone then
      if let some rtRoot := expRt.parent then
        let manPath := rtRoot / "manifest.json"
        if ← manPath.pathExists then
          let mj ← Toolchain.loadJson manPath
          if let .ok filesObj := mj.getObjVal? "files" then
            if let .ok sha := filesObj.getObjValAs? String s!"android/{abi}/libLakeportFramework_android.a" then
              expectedFwSha? := some (sha.toLower, manPath.toString)
    -- 4. Toolchain resourcePins
    if expectedFwSha?.isNone then
      if let some (_, sha) := Toolchain.resourcePins.find? (fun (p, _) => p == fwPath.toString) then
        expectedFwSha? := some (sha.toLower, "toolchain.json")

    let some (wantFwSha, boundBy) := expectedFwSha?
      | throw <| IO.userError s!"prebuilt {fwPath} exists without a verified sha256 receipt or manifest binding"
    if !Toolchain.isValidLockSha256 wantFwSha || actualFwSha.toLower != wantFwSha then
      throw <| IO.userError s!"prebuilt {fwPath} sha256 mismatch (bound by {boundBy}): got {actualFwSha}, expected {wantFwSha}"
    prebuiltFw? := some fwPath
    prebuiltFwInfo := Lean.Json.mkObj [
      ("mode", .str "prebuilt"),
      ("archive", .str fwPath.toString),
      ("sha256", .str actualFwSha),
      ("bound_by", .str boundBy)
    ]

  let recSha ← Ffi.sha256File recPath.toString
  let rtInfo := Lean.Json.mkObj [
    ("schema", .str "lakeport.android-runtime/2"),
    ("abi", .str abi),
    ("receipt", .str recPath.toString),
    ("receipt_sha256", .str recSha),
    ("files", Lean.Json.mkObj verifiedPairs.toList),
    ("include", .arr (includeDirs.map (Lean.Json.str ∘ toString))),
    ("archives", .arr (baseArchives.map (Lean.Json.str ∘ toString)))
  ]
  pure (includeDirs, baseArchives, closureArchives, prebuiltFw?, prebuiltFwInfo, rtInfo)

private def resolveAndroidRuntimeDir (runtimeDirOverride? : Option System.FilePath := none) : IO System.FilePath := do
  match runtimeDirOverride? with
  | some p => pure p
  | none =>
    if let some envRt ← IO.getEnv "LAKEPORT_ANDROID_RUNTIME_DIR" then
      let trimmed := strTrim envRt
      if !trimmed.isEmpty then
        pure (System.FilePath.mk trimmed)
      else
        Toolchain.configuredPath "androidRuntimeDir" "LAKEPORT_ANDROID_RUNTIME_DIR"
    else if let .ok p := Toolchain.config.resources.getObjValAs? String "androidRuntimeDir" then
      pure (System.FilePath.mk p)
    else
      let managedAndroid := Toolchain.toolchainsDir / "runtime/android"
      if ← managedAndroid.pathExists then
        pure managedAndroid
      else
        pure (Toolchain.cacheHome / "lakeport/shared/lakeport-android-runtime")

private def locateAndroidRuntime (abi : String) (needClosure : Bool)
    (runtimeDirOverride? : Option System.FilePath := none) : IO AndroidRuntimeAbi := do
  let expRt ← resolveAndroidRuntimeDir runtimeDirOverride?

  -- 1. Preferred relocatable `lakeport.android-runtime/2` layout (`<expRt>/<abi>/receipt.json`)
  let v2RecPath := expRt / abi / "receipt.json"
  if ← v2RecPath.pathExists then
    let (includeDirs, baseArchives, closureArchives, prebuiltFw?, prebuiltFwInfo, rtInfo) ←
      loadAndroidRuntimeV2 expRt abi needClosure
    return {
      includeDirs
      baseArchives
      closureArchives
      prebuiltFrameworkArchive := prebuiltFw?
      prebuiltFrameworkInfo := prebuiltFwInfo
      receiptJson := rtInfo
    }

  -- 2. Legacy v1 developer receipt layout (`<expRt>/<abi>-receipt.json`)
  let recPath := expRt / s!"{abi}-receipt.json"
  let mut includeDirs : Array System.FilePath := #[]
  let mut baseArchives : Array System.FilePath := #[]
  let mut rtInfo := Lean.Json.mkObj []

  if ← recPath.pathExists then
    let recJson ← Toolchain.loadJson recPath
    let wantMap : Std.HashMap String String ← match recJson.getObjVal? "hashes" with
      | .ok hObj =>
        let mut m : Std.HashMap String String := {}
        for (k, v) in jsonObjToArray hObj do
          if let .ok s := v.getStr? then
            m := m.insert k s
        pure m
      | .error e => throw <| IO.userError s!"android-runtime {recPath} missing hashes: {e}"
    let buildAbiDir := expRt / "work" / s!"build-{abi}"
    let mut filesPairs : Array (String × Lean.Json) := #[]
    for rel in #["libInit_android.a", "libleanrt_android.a", "uv/libuv.a", "include/lean/version.h", "include/githash.h"] do
      let p := buildAbiDir / rel
      let pStr := p.toString
      let some wantSha := wantMap.get? pStr
        | throw <| IO.userError s!"android-runtime receipt does not bind {p}"
      if !(← p.pathExists) then
        throw <| IO.userError s!"missing android-runtime file {p}"
      let actualSha ← Ffi.sha256File pStr
      if actualSha != wantSha then
        throw <| IO.userError s!"android-runtime {p} sha256 mismatch: got {actualSha}, expected {wantSha}"
      filesPairs := filesPairs.push (rel, Lean.Json.mkObj [("path", .str pStr), ("sha256", .str actualSha)])
    let cfgPath := expRt / "work/include/lean/config.h"
    let some wantCfg := wantMap.get? cfgPath.toString
      | throw <| IO.userError s!"android-runtime receipt missing {cfgPath}"
    let actualCfg ← Ffi.sha256File cfgPath.toString
    if actualCfg != wantCfg then
      throw <| IO.userError s!"android-runtime config.h sha256 mismatch"
    for rel in #["lean/lean.h", "lean/lean_gmp.h", "lean/lean_libuv.h"] do
      Toolchain.validateResource (expRt / "work/include" / rel)
    includeDirs := #[buildAbiDir / "include", expRt / "work/include"]
    baseArchives := #[buildAbiDir / "libInit_android.a", buildAbiDir / "libleanrt_android.a", buildAbiDir / "uv/libuv.a"]
    let recSha ← Ffi.sha256File recPath.toString
    rtInfo := Lean.Json.mkObj [
      ("receipt", .str recPath.toString),
      ("receipt_sha256", .str recSha),
      ("files", Lean.Json.mkObj filesPairs.toList),
      ("include", .arr (includeDirs.map (Lean.Json.str ∘ toString))),
      ("archives", .arr (baseArchives.map (Lean.Json.str ∘ toString)))
    ]
  else
    if ← isV2RuntimeBundleWithoutAndroid expRt then
      throw <| IO.userError "unsupported: runtime bundle v2 lacks android/ (upgrade to a lakeport.runtime-bundle/3 bundle or configure developer androidRuntimeDir)"
    throw <| IO.userError s!"Android runtime requires byte-bound receipt: {v2RecPath} (or legacy {recPath})"

  let mut closureArchives : Array System.FilePath := #[]
  if needClosure then
    -- Std is upstream trusted native code, never a substitute for framework C.
    let std := (← Toolchain.configuredPath "androidClosureDir" "LAKEPORT_ANDROID_CLOSURE_DIR") / abi / "libStd_android.a"
    Toolchain.validateResource std
    closureArchives := #[std]

  pure { includeDirs, baseArchives, closureArchives, receiptJson := rtInfo }

/-- Validate every selected framework module against its current source and ordinary
C emission in `dir`. Supports both absolute and closure-relative receipt artifact keys. -/
def frameworkSourcesFrom (dir : System.FilePath) : IO (Array System.FilePath × Lean.Json) := do
  let receipt := dir / "receipt.json"
  let j ← Toolchain.loadJson receipt
  let .ok modules := j.getObjValAs? (Array Lean.Json) "modules"
    | throw <| IO.userError "framework receipt missing modules"
  if modules.isEmpty then throw <| IO.userError "framework receipt has no modules"
  let mut files := #[]
  let mut names : Array String := #[]
  let mut inputs : Array (String × Lean.Json) := #[]
  for m in modules do
    let .ok name := m.getObjValAs? String "module"
      | throw <| IO.userError "framework receipt missing module name"
    if name.isEmpty || names.contains name ||
        !(name.splitOn ".").all (fun part => !part.isEmpty && part.toList.all isIdentChar) then
      throw <| IO.userError s!"invalid or duplicate framework module: {name}"
    names := names.push name
    let .ok sourceRaw := m.getObjValAs? String "source"
      | throw <| IO.userError s!"framework {name} missing source"
    let .ok sourceHash := m.getObjValAs? String "source_sha256"
      | throw <| IO.userError s!"framework {name} missing source hash"
    let sourcePath ← do
      let rawFp := System.FilePath.mk sourceRaw
      if ← rawFp.pathExists then
        pure rawFp
      else if !rawFp.isAbsolute && (← (Toolchain.repoDir / sourceRaw).pathExists) then
        pure (Toolchain.repoDir / sourceRaw)
      else
        let parts := (Toolchain.normSlashes sourceRaw).splitOn "/packages/"
        if parts.length >= 2 then
          let relCand := Toolchain.repoDir / ("packages/" ++ parts.getLast!)
          if ← relCand.pathExists then pure relCand else pure rawFp
        else
          pure rawFp
    let cRel := s!"c/{name}.c"
    let oleanRel := "lib/" ++ (name.replace "." "/") ++ ".olean"
    let c := dir / cRel
    let olean := dir / oleanRel
    let .ok artifacts := m.getObjVal? "artifacts"
      | throw <| IO.userError s!"framework {name} missing artifacts"
    for (path, hash) in #[(sourcePath, sourceHash)] do
      if !(← path.pathExists) then
        throw <| IO.userError s!"framework artifact/source missing: {path}"
      if (← Ffi.sha256File path.toString) != hash then
        throw <| IO.userError s!"framework source missing/stale/tampered: {path}"
      inputs := inputs.push (path.toString, .str hash)
    for (path, relKey) in #[(c, cRel), (olean, oleanRel)] do
      let pathPosix := Toolchain.normSlashes path.toString
      let hash ← match artifacts.getObjValAs? String path.toString with
        | .ok h => pure h
        | .error _ =>
          match artifacts.getObjValAs? String pathPosix with
          | .ok h => pure h
          | .error _ =>
            match artifacts.getObjValAs? String relKey with
            | .ok h => pure h
            | .error _ =>
              -- The closure receipt keys artifacts by the producing host's `str(path)`
              -- (all backslashes on Windows), while `path` here may mix separators.
              -- Compare separator-normalized (and, on Windows, case-folded) paths.
              let want := Toolchain.normPathForCompare path.toString
              match (jsonObjToArray artifacts).find? (fun (k, _) => Toolchain.normPathForCompare k == want) with
              | some (_, .str h) => pure h
              | _ => throw <| IO.userError s!"framework receipt does not bind {path} (or {relKey})"
      if !(← path.pathExists) then
        throw <| IO.userError s!"framework artifact/source missing: {path}"
      if (← Ffi.sha256File path.toString) != hash then
        throw <| IO.userError s!"framework artifact missing/stale/tampered: {path}"
      inputs := inputs.push (path.toString, .str hash)
    files := files.push c
  let .ok roots := j.getObjValAs? (Array String) "roots"
    | throw <| IO.userError "framework receipt missing roots"
  if roots.isEmpty || !roots.all names.contains then
    throw <| IO.userError "framework receipt roots missing from modules"
  for m in modules do
    let .ok imports := m.getObjValAs? (Array String) "imports"
      | throw <| IO.userError "framework receipt missing imports"
    for dep in imports do
      if dep != "Init" && !dep.startsWith "Init." && dep != "Std" && !dep.startsWith "Std." &&
          dep != "Lean" && !dep.startsWith "Lean." && !names.contains dep then
        throw <| IO.userError s!"framework receipt missing dependency: {dep}"
  return (files, Lean.Json.mkObj [
    ("receipt", .str receipt.toString),
    ("receipt_sha256", .str (← Ffi.sha256File receipt.toString)),
    ("inputs", Lean.Json.mkObj inputs.toList)])

/-- Validate every selected framework module against its current source and ordinary
C emission. No archived framework binary participates in developer Android packaging. -/
def frameworkSources : IO (Array System.FilePath × Lean.Json) :=
  frameworkSourcesFrom Toolchain.closureReleaseDir

private partial def collectFilesWithExt (root : System.FilePath) (ext : String) : IO (Array System.FilePath) := do
  let rec go (dir : System.FilePath) (acc : Array System.FilePath) : IO (Array System.FilePath) := do
    if !(← dir.pathExists) then return acc
    let entries ← dir.readDir
    let mut cur := acc
    for e in entries do
      let p := e.path
      if ← p.isDir then
        cur ← go p cur
      else if e.fileName.endsWith ext then
        cur := cur.push p
    return cur
  let files ← go root #[]
  return files.qsort fun a b => Toolchain.byteLt a.toString b.toString

private def findSubstrBool (s pat : String) : Bool :=
  (s.splitOn pat).length >= 2

/-- Consume the compiler-generated Lean application root; emit only host metadata. -/
private def prepareRootCSources
    (workDir : System.FilePath)
    (genDirOpt : Option System.FilePath)
    (rootSymOpt : Option String)
    (hostEpoch : Array Nat)
    (nodeCap : Nat) : IO (Array System.FilePath × String × Bool) := do
  let bridgeDir := workDir / "bridge"
  IO.FS.createDirAll bridgeDir
  let bridgeFile := bridgeDir / "lp2_app_root_bridge.c"
  let ep0 := hostEpoch[0]?.getD 42
  let ep1 := hostEpoch[1]?.getD 1
  let ep2 := hostEpoch[2]?.getD 1

  match genDirOpt with
  | none =>
    throw <| IO.userError "Android packaging requires generatedCDir from lakeport build --target android; demo fixture roots are not application builds"

  | some genDir =>
    if !(← genDir.pathExists) then
      throw <| IO.userError s!"generatedCDir does not exist: {genDir}"
    -- Support both `.lakeport/build/<target>/c` and `.lakeport/native/<target>` (which has `manifest.json` + `c/*.c`)
    let mut cFiles : Array System.FilePath := #[]
    let manifestPath := genDir / "manifest.json"
    if ← manifestPath.pathExists then
      let mj ← Toolchain.loadJson manifestPath
      if let .ok (.arr srcs) := mj.getObjVal? "sources" then
        for s in srcs do
          let isRt := (s.getObjValAs? Bool "runtime").toOption.getD true
          if isRt then
            if let .ok relC := s.getObjValAs? String "c" then
              let p := genDir / relC
              if ← p.pathExists then cFiles := cFiles.push p
    if cFiles.isEmpty then
      let direct ← collectFilesWithExt genDir ".c"
      let nonW32 := direct.filter fun p => !(p.toString.endsWith ".w32.c")
      cFiles := if !nonW32.isEmpty then nonW32 else direct
    if cFiles.isEmpty then
      throw <| IO.userError s!"no .c files found under generatedCDir: {genDir}"

    let applicationSources := workDir / "application-source"
    let genNorm := Toolchain.normSlashes genDir.toString
    let genPfx := if genNorm.endsWith "/" then genNorm else genNorm ++ "/"
    let genPfxCmp := Toolchain.normPathForCompare genPfx
    let mut copiedC : Array System.FilePath := #[]
    for source in cFiles do
      let srcNorm := Toolchain.normSlashes source.toString
      let relative := strDrop srcNorm genPfx.length
      if !(Toolchain.normPathForCompare srcNorm).startsWith genPfxCmp || (relative.splitOn "/").contains ".." then
        throw <| IO.userError s!"generated C source escapes generatedCDir: {source}"
      let destination := applicationSources / relative
      Toolchain.copyFileVerified source destination
      copiedC := copiedC.push destination
    for extension in #[".h", ".inc"] do
      for source in (← collectFilesWithExt genDir extension) do
        let srcNorm := Toolchain.normSlashes source.toString
        let relative := strDrop srcNorm genPfx.length
        Toolchain.copyFileVerified source (applicationSources / relative)
    cFiles := copiedC

    let mut hasLp2Exports := false
    let mut initSyms : Array String := #[]
    for cf in cFiles do
      let txt ← IO.FS.readFile cf
      if findSubstrBool txt "lakeport_create(" && findSubstrBool txt "lakeport_step(" then
        hasLp2Exports := true
      for line in txt.splitOn "\n" do
        let t := strTrim line
        if findSubstrBool t "lean_object* initialize_" && findSubstrBool t "(uint8_t" && t.endsWith "{" then
          let afterInit := (t.splitOn "initialize_")[1]!
          let modPart := (afterInit.splitOn "(")[0]!
          let sym := "initialize_" ++ strTrim modPart
          if !initSyms.contains sym then
            initSyms := initSyms.push sym

    if hasLp2Exports then
      let rawSym := rootSymOpt.getD "initialize_LakeportAppRoot"
      let rootInit :=
        if rawSym.startsWith "initialize_" && initSyms.contains rawSym then rawSym
        else if initSyms.contains ("initialize_" ++ rawSym) then "initialize_" ++ rawSym
        else if initSyms.contains "initialize_LakeportAppRoot" then "initialize_LakeportAppRoot"
        else if rawSym.startsWith "initialize_" then rawSym
        else "initialize_" ++ rawSym
      let bridgeCode := String.intercalate "\n" [
        "#include <stdint.h>",
        "typedef struct { const char *root_symbol; uint32_t host_epoch[3]; uint32_t node_capacity; } lp2_root_spec_t;",
        s!"static const lp2_root_spec_t g_lp_root_spec = \{ \"{rootInit}\", \{ {ep0}u, {ep1}u, {ep2}u }, {nodeCap}u };",
        "const lp2_root_spec_t *lp2_root_spec(void) { return &g_lp_root_spec; }",
        ""
      ]
      IO.FS.writeFile bridgeFile bridgeCode
      pure (cFiles.push bridgeFile, rootInit, true)
    else
      throw <| IO.userError "generated C must include the Lean application root exporting lakeport_create and lakeport_step; run lakeport build for this target first"

/-- javac's generated JNI headers are the declaration authority, including escaped names
and overloaded signatures. No hand-maintained class or method allowlist. -/
private def expectedRuntimeJniExports (headers : System.FilePath) : IO (Array String) := do
  let files ← collectFilesWithExt headers ".h"
  let mut out : Array String := #[]
  for header in files do
    let source ← IO.FS.readFile header
    for line in source.splitOn "\n" do
      let tokens := (strTrim line).splitOn " " |>.filter (fun token => !token.isEmpty)
      if tokens.contains "JNIEXPORT" && tokens.contains "JNICALL" then
        let some symbol := tokens.getLast?
          | throw <| IO.userError s!"malformed generated JNI header: {header}"
        if symbol.startsWith "Java_dev_lakeport_runtime_" then
          if out.contains symbol then
            throw <| IO.userError s!"duplicate generated JNI declaration: {symbol}"
          out := out.push symbol
  if out.isEmpty then throw <| IO.userError s!"no runtime JNI declarations generated under {headers}"
  pure (Toolchain.sortByteOrder out)

private def runCmdLogged
    (cmd : String)
    (args : Array String)
    (tmpDir : System.FilePath)
    (logRef : IO.Ref (Array Lean.Json))
    (cwd : Option System.FilePath := none)
    (extraEnv : Array (String × Option String) := #[]) : IO String := do
  let jdkEnv ← Toolchain.jdkEnvOverrides
  let envVars : Array (String × Option String) := #[
    ("TMPDIR", some tmpDir.toString),
    ("TEMP", some tmpDir.toString),
    ("TMP", some tmpDir.toString),
    ("LC_ALL", some "C")
  ] ++ jdkEnv ++ extraEnv
  let (effCmd, effArgs) := Toolchain.spawnSpec cmd args
  let toolLabel := (System.FilePath.mk cmd).fileName.getD cmd
  let res ← Progress.runProcessWithHeartbeat "apk" toolLabel "" {
    cmd := effCmd
    args := effArgs
    cwd := cwd
    env := envVars
  }
  let cmdLine := " ".intercalate (cmd :: args.toList)
  logRef.modify fun arr => arr.push <| Lean.Json.mkObj [
    ("cmd", .str cmdLine),
    ("executable", .str cmd),
    ("args", .arr (args.map Lean.Json.str)),
    ("rc", .num res.exitCode.toNat)
  ]
  if res.exitCode != 0 then
    let tail := res.stdout ++ res.stderr
    throw <| IO.userError s!"APK packager tool '{cmd}' exited {res.exitCode}:\n{tail}"
  pure res.stdout

/-- Compile closure framework C sources from `closureDir` using the exact flags used by APK builds. -/
def compileFrameworkFrom (closureDir : System.FilePath) (cc : String) (flags : Array String)
    (objDir tmpDir : System.FilePath) (_logRef : IO.Ref (Array Lean.Json)) :
    IO (Array String × Lean.Json) := do
  let (sources, info) ← frameworkSourcesFrom closureDir
  IO.FS.createDirAll objDir
  let mut jobs : Array NativeOpt.NativeCompileJob := #[]
  let mut objects := #[]
  let fwFlags := flags ++ #["-w"]
  for src in sources do
    let obj := objDir / s!"framework-{src.fileStem.getD "module"}.o"
    jobs := jobs.push { src, outObj := obj, flags := fwFlags }
    objects := objects.push obj.toString
  match ← NativeOpt.compileNativeCachedBatch "android-fw" cc jobs tmpDir none with
  | .ok _ => pure ()
  | .error err => throw <| IO.userError s!"APK framework compile failed: {err}"
  let mut hashes : Array (String × Lean.Json) := #[]
  for objStr in objects do
    hashes := hashes.push (objStr, .str (← Ffi.sha256File objStr))
  return (objects, Lean.Json.mkObj [("sources", info), ("objects", Lean.Json.mkObj hashes.toList)])

/-- The same source validation and target compilation used by real APK builds.
Exposed for compiler-only verification before an application Android root exists. -/
def compileFramework (cc : String) (flags : Array String) (objDir tmpDir : System.FilePath)
    (logRef : IO.Ref (Array Lean.Json)) : IO (Array String × Lean.Json) :=
  compileFrameworkFrom Toolchain.closureReleaseDir cc flags objDir tmpDir logRef

/-- `lakeport internal android-framework --abi <abi> --closure <dir> --out <file.a>`:
    compile the framework closure C with the exact flags `ApkPackager` uses and write a relocatable receipt. -/
def buildAndroidFrameworkArchive
    (abi : String)
    (closureDir : System.FilePath)
    (outArchive : System.FilePath)
    (androidRuntimeOverride? : Option System.FilePath := none)
    (ndkOverride? : Option System.FilePath := none)
    (minSdk : Nat := 24)
    (receiptOut? : Option System.FilePath := none) : IO Lean.Json := do
  let some triple := abiTriple abi
    | throw <| IO.userError s!"unsupported Android ABI: '{abi}' (expected arm64-v8a|x86_64)"
  let sdkDir ← match ndkOverride? with
    | some _ => pure (System.FilePath.mk "")
    | none =>
      if ((← IO.getEnv "LAKEPORT_ANDROID_NDK_DIR").map strTrim |>.filter (!·.isEmpty)).isSome ||
         (Toolchain.config.resources.getObjValAs? String "androidNdkDir").isOk then
        pure (System.FilePath.mk "")
      else
        locateAndroidSdk
  let (ndkDir, ndkBin, ndkVer, prebuilt, expectedSrcPropsSha) ← resolveNdkDirAndBin sdkDir ndkOverride?
  let ndkProps := ndkDir / "source.properties"
  if !(← ndkProps.pathExists) then
    throw <| IO.userError s!"NDK ({ndkVer}) not found at {ndkDir}"
  let ndkPropsSha ← Ffi.sha256File ndkProps.toString
  if ndkPropsSha != expectedSrcPropsSha then
    throw <| IO.userError s!"NDK source.properties sha256 mismatch: got {ndkPropsSha}, expected {expectedSrcPropsSha}"

  let ccName := s!"{triple}{minSdk}-clang"
  let ccPath := ndkBin / Toolchain.cmdName ccName
  let arPath := ndkBin / Toolchain.exeName "llvm-ar"
  if !(← ccPath.pathExists) then
    throw <| IO.userError s!"missing NDK compiler: {ccPath}"
  if !(← arPath.pathExists) then
    throw <| IO.userError s!"missing NDK archiver: {arPath}"
  -- Verify cc against release-inputs.lock.json when available, else Toolchain.validateResource if configured.
  let plat ← Toolchain.detectHostPlatformKey
  if let some (_, lock) ← Toolchain.loadReleaseInputsLock? then
    if let .ok (_, _, hostEntry) := lock.resolveAndroidNdkHost plat then
      let ccCmdName := Toolchain.cmdName ccName
      if let some (_, wantCcSha) := hostEntry.tools.find? (fun (k, _) => k == ccName || k == ccCmdName) then
        let actualCcSha ← Ffi.sha256File ccPath.toString
        if actualCcSha.toLower != wantCcSha then
          throw <| IO.userError s!"NDK tool {ccPath} sha256 mismatch: got {actualCcSha}, expected {wantCcSha}"
  else if !Toolchain.resourcePins.isEmpty then
    Toolchain.validateResource ccPath

  let rt ← locateAndroidRuntime abi false androidRuntimeOverride?
  let mut incFlags : Array String := #[]
  for d in rt.includeDirs do
    incFlags := incFlags ++ #["-I", d.toString]
  let baseFlags := #["-Oz", "-fPIC", "-DNDEBUG", "-ffunction-sections", "-fdata-sections"] ++ incFlags

  let taskDir ← Toolchain.getTaskDir
  let nowVal ← Ffi.nowMs
  let owner ← IO.Process.getPID
  let workDir := taskDir / s!"android-framework-{abi}-{owner}-{nowVal}"
  let objDir := workDir / "obj"
  let tmpDir := workDir / "tmp"
  IO.FS.createDirAll objDir
  IO.FS.createDirAll tmpDir
  let logRef ← IO.mkRef (#[] : Array Lean.Json)

  try
    let (frameworkObjects, frameworkInfo) ← compileFrameworkFrom closureDir ccPath.toString baseFlags objDir tmpDir logRef
    if let some par := outArchive.parent then
      IO.FS.createDirAll par
    let tmpArchive := System.FilePath.mk (outArchive.toString ++ s!".tmp.{owner}.{nowVal}")
    if ← tmpArchive.pathExists then IO.FS.removeFile tmpArchive
    let rspFile := workDir / "framework-objs.rsp"
    let rspLines := frameworkObjects.toList.map fun o => "\"" ++ (Toolchain.normSlashes o) ++ "\""
    IO.FS.writeFile rspFile ("\n".intercalate rspLines ++ "\n")
    let _ ← runCmdLogged arPath.toString #["rcsD", tmpArchive.toString, s!"@{rspFile}"] tmpDir logRef
    IO.FS.rename tmpArchive outArchive

    let archiveSha ← Ffi.sha256File outArchive.toString
    let archiveBytes := (← IO.FS.readBinFile outArchive).size
    let archiveBase := outArchive.fileName.getD "libLakeportFramework_android.a"
    let ccSha ← Ffi.sha256File ccPath.toString
    let arSha ← Ffi.sha256File arPath.toString
    let closureReceiptSha ← Ffi.sha256File (closureDir / "receipt.json").toString
    let receipt := Lean.Json.mkObj [
      ("schema", .str "lakeport.android-framework/1"),
      ("abi", .str abi),
      ("minSdk", .num minSdk),
      ("ndk_version", .str ndkVer),
      ("ndk_prebuilt", .str prebuilt),
      ("archive", .str archiveBase),
      ("archive_sha256", .str archiveSha),
      ("archive_bytes", .num archiveBytes),
      ("files", Lean.Json.mkObj [(archiveBase, .str archiveSha)]),
      ("closure_receipt_sha256", .str closureReceiptSha),
      ("object_count", .num frameworkObjects.size),
      ("compiler", .str ccName),
      ("compiler_sha256", .str ccSha),
      ("ar", .str "llvm-ar"),
      ("ar_sha256", .str arSha),
      ("flags", .arr ((baseFlags ++ #["-w"]).map Lean.Json.str)),
      ("sources", frameworkInfo)
    ]
    let receiptPath := receiptOut?.getD (System.FilePath.mk (outArchive.toString ++ ".receipt.json"))
    Toolchain.saveJson receiptPath receipt
    Toolchain.removeDirRecursiveSafe workDir
    pure receipt
  catch e =>
    Toolchain.removeDirRecursiveSafe workDir
    throw e

private def parseHexNat (s : String) : Option Nat := Id.run do
  let clean := if s.startsWith "0x" || s.startsWith "0X" then strDrop s 2 else s
  if clean.isEmpty then return none
  let mut acc : Nat := 0
  for c in clean.toList do
    let dOpt : Option Nat :=
      if '0' <= c && c <= '9' then some (c.toNat - '0'.toNat)
      else if 'a' <= c && c <= 'f' then some (c.toNat - 'a'.toNat + 10)
      else if 'A' <= c && c <= 'F' then some (c.toNat - 'A'.toNat + 10)
      else none
    match dOpt with
    | some d => acc := acc * 16 + d
    | none => return none
  return some acc

private def themeXml (variant bgColor : String) : String :=
  s!"<?xml version=\"1.0\" encoding=\"utf-8\"?>
<resources>
    <style name=\"Theme.Lakeport\" parent=\"@android:style/Theme.Material.{variant}NoActionBar\">
        <item name=\"android:windowBackground\">@android:color/{bgColor}</item>
        <item name=\"android:colorAccent\">#FF2563EB</item>
    </style>
</resources>
"

private def iconXml : String :=
  "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<vector xmlns:android=\"http://schemas.android.com/apk/res/android\"
    android:width=\"108dp\" android:height=\"108dp\" android:viewportWidth=\"108\" android:viewportHeight=\"108\">
    <path android:fillColor=\"#FF2563EB\" android:pathData=\"M24,14h60a10,10 0,0 1,10 10v60a10,10 0,0 1,-10 10h-60a10,10 0,0 1,-10 -10v-60a10,10 0,0 1,10 -10z\"/>
    <path android:fillColor=\"#FFFFFFFF\" android:pathData=\"M30,32h48a3,3 0,0 1,3 3v8a3,3 0,0 1,-3 3h-48a3,3 0,0 1,-3 -3v-8a3,3 0,0 1,3 -3z\"/>
    <path android:fillColor=\"#CCFFFFFF\" android:pathData=\"M30,52h22a3,3 0,0 1,3 3v20a3,3 0,0 1,-3 3h-22a3,3 0,0 1,-3 -3v-20a3,3 0,0 1,3 -3z\"/>
    <path android:fillColor=\"#99FFFFFF\" android:pathData=\"M58,52h20a3,3 0,0 1,3 3v20a3,3 0,0 1,-3 3h-20a3,3 0,0 1,-3 -3v-20a3,3 0,0 1,3 -3z\"/>
</vector>
"

private def manifestXml (pkgId : String) (extraPermissions : Array String := #[])
    (applicationClass : Option String := none) : String :=
  let basePerms : Array String := #[
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE"
  ]
  let allPerms := extraPermissions.foldl (init := basePerms) fun acc p =>
    let trimmed := strTrim p
    if trimmed.isEmpty || acc.contains trimmed then acc else acc.push trimmed
  let permLines := "\n".intercalate (allPerms.toList.map fun p =>
    s!"    <uses-permission android:name=\"{xmlEscapeAndroidString p}\" />")
  let appName := applicationClass.map (fun cls => s!" android:name=\"{xmlEscapeAndroidString cls}\"") |>.getD ""
  s!"<?xml version=\"1.0\" encoding=\"utf-8\"?>
<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\" package=\"{pkgId}\">
{permLines}
    <application{appName}
        android:label=\"@string/app_name\"
        android:icon=\"@drawable/ic_launcher\"
        android:roundIcon=\"@drawable/ic_launcher\"
        android:theme=\"@style/Theme.Lakeport\"
        android:allowBackup=\"false\"
        android:extractNativeLibs=\"false\"
        android:usesCleartextTraffic=\"true\"
        android:enableOnBackInvokedCallback=\"true\"
        android:supportsRtl=\"true\">
        <activity
            android:name=\"dev.lakeport.runtime.ui.LakeportActivity\"
            android:exported=\"true\"
            android:launchMode=\"singleTask\"
            android:windowSoftInputMode=\"adjustResize|stateHidden\"
            android:configChanges=\"orientation|screenSize|screenLayout|smallestScreenSize|keyboard|keyboardHidden|navigation|uiMode|density|fontScale|locale|layoutDirection\">
            <intent-filter>
                <action android:name=\"android.intent.action.MAIN\" />
                <category android:name=\"android.intent.category.LAUNCHER\" />
            </intent-filter>
            <intent-filter>
                <action android:name=\"android.intent.action.VIEW\" />
                <category android:name=\"android.intent.category.DEFAULT\" />
                <category android:name=\"android.intent.category.BROWSABLE\" />
                <data android:scheme=\"lakeport\" />
            </intent-filter>
        </activity>
    </application>
</manifest>
"

private def buildNativeAbi
    (abi : String)
    (minSdk : Nat)
    (ndkBin : System.FilePath)
    (sourceRepo : System.FilePath)
    (cSources : Array System.FilePath)
    (rootInit : String)
    (needClosure : Bool)
    (devModule : Bool)
    (moduleOut : System.FilePath)
    (expectedJni : Array String)
    (workDir : System.FilePath)
    (tmpDir : System.FilePath)
    (logRef : IO.Ref (Array Lean.Json)) : IO (System.FilePath × Lean.Json) := do
  let pkgAndroid := sourceRepo / "packages/lakeport-android"
  let some triple := abiTriple abi
    | throw <| IO.userError s!"unsupported Android ABI: {abi}"
  let some wantMachine := abiMachine abi
    | throw <| IO.userError s!"unsupported Android ABI machine: {abi}"
  let rt ← locateAndroidRuntime abi needClosure
  let cc  := (ndkBin / Toolchain.cmdName s!"{triple}{minSdk}-clang").toString
  let cxx := (ndkBin / Toolchain.cmdName s!"{triple}{minSdk}-clang++").toString
  Toolchain.validateResource (System.FilePath.mk cc)
  Toolchain.validateResource (System.FilePath.mk cxx)
  let outDir := workDir / s!"native-{abi}"
  let objDir := outDir / "obj"
  IO.FS.createDirAll objDir

  let mut incFlags : Array String := #[]
  for d in rt.includeDirs do
    incFlags := incFlags ++ #["-I", d.toString]
  let baseFlags := #["-Oz", "-fPIC", "-DNDEBUG", "-ffunction-sections", "-fdata-sections"] ++ incFlags ++
    (if devModule then #["-DLP_NATIVE_DEV=1"] else #[])

  let (fwArchive, frameworkInfo) ← match rt.prebuiltFrameworkArchive with
    | some prebuiltFw =>
      pure (prebuiltFw, rt.prebuiltFrameworkInfo)
    | none =>
      let devCSourcesDir := Toolchain.closureReleaseDir / "c"
      let devReceipt := Toolchain.closureReleaseDir / "receipt.json"
      if !(← devCSourcesDir.pathExists) || !(← devReceipt.pathExists) then
        throw <| IO.userError s!"missing verified prebuilt Android framework archive android/{abi}/libLakeportFramework_android.a (framework C compilation is only available in developer mode)"
      let (frameworkObjects, fwInfo) ← compileFramework cc baseFlags (objDir / "framework") tmpDir logRef
      let builtFw := outDir / "liblakeport_framework.a"
      if ← builtFw.pathExists then IO.FS.removeFile builtFw
      let _ ← runCmdLogged (ndkBin / Toolchain.exeName "llvm-ar").toString (#["rcs", builtFw.toString] ++ frameworkObjects) tmpDir logRef
      pure (builtFw, fwInfo)
  let mut appGenObjs : Array String := #[]
  let mut genJobs : Array NativeOpt.NativeCompileJob := #[]
  let mut idx : Nat := 0
  for src in cSources do
    let stem := src.fileStem.getD s!"tu_{idx}"
    let objPath := objDir / s!"{idx}_{stem}.o"
    genJobs := genJobs.push { src, outObj := objPath, flags := baseFlags ++ #["-w"] }
    appGenObjs := appGenObjs.push objPath.toString
    idx := idx + 1
  match ← NativeOpt.compileNativeCachedBatch s!"android-gen-{abi}" cc genJobs tmpDir none with
  | .ok _ => pure ()
  | .error err => throw <| IO.userError s!"Android generated C compile failed ({abi}): {err}"
  let mut objs : Array String := appGenObjs

  let adapterObj := objDir / "lp2_android_adapter.o"
  let adapterFlags := baseFlags ++ #[
    "-I", (sourceRepo / "packages/lakeport-web/host").toString,
    "-I", (pkgAndroid / "c").toString,
    "-Wall", "-Wextra", "-Wno-unused-function",
    s!"-DLP_ROOT_INIT={rootInit}",
    "-c", (pkgAndroid / "c/lp2_android_adapter.c").toString,
    "-o", adapterObj.toString
  ]
  let _ ← runCmdLogged cc adapterFlags tmpDir logRef
  objs := objs.push adapterObj.toString

  let runtimeObjects := objs ++ #[fwArchive.toString]
  if devModule then
    let loaderObj := objDir / "module_loader.o"
    let _ ← runCmdLogged cc (baseFlags ++ #["-Wall", "-Wextra", "-Werror", "-c",
      (sourceRepo / "packages/lakeport-host/native/dev/module_loader.c").toString,
      "-o", loaderObj.toString]) tmpDir logRef
    objs := objs.push loaderObj.toString

  let jniObj := objDir / "lp2_jni.o"
  let jniFlags := baseFlags ++ #[
    "-I", (sourceRepo / "packages/lakeport-web/host").toString,
    "-I", (pkgAndroid / "c").toString,
    "-Wall", "-Wextra", "-Werror",
    "-c", (pkgAndroid / "c/lp2_jni.c").toString,
    "-o", jniObj.toString
  ]
  let _ ← runCmdLogged cc jniFlags tmpDir logRef
  objs := objs.push jniObj.toString

  -- Compile the canonical pure C11 wire/mirror directly; semantic_props/json_mini
  -- are included by that translation unit and must not be compiled twice.
  for (name, src) in #[("native_wire_jni", pkgAndroid / "c/native_wire_jni.c"),
      ("shared_wire", sourceRepo / "packages/lakeport-desktop/linux/lp2_wire_native.c"),
      ("shared_pure", sourceRepo / "packages/lakeport-desktop/linux/lp_native_pure.c"),
      ("shared_css", sourceRepo / "packages/lakeport-desktop/linux/lpcss_native.c"),
      ("shared_layout", sourceRepo / "packages/lakeport-desktop/linux/layout_native.c"),
      ("shared_text", sourceRepo / "packages/lakeport-host/native/native_text.c"),
      ("shared_engine", sourceRepo / "packages/lakeport-host/native/native_style_engine.c")] do
    let obj := objDir / s!"{name}.o"
    let _ ← runCmdLogged cc (baseFlags ++ #["-Wall", "-Wextra", "-Werror",
      "-c", src.toString, "-o", obj.toString]) tmpDir logRef
    objs := objs.push obj.toString

  let mut taggedArchives : Array (String × System.FilePath) := #[("closure", fwArchive)]
  for a in rt.closureArchives do
    taggedArchives := taggedArchives.push ("Std", a)
  for a in rt.baseArchives do
    let fn := a.fileName.getD ""
    if fn.startsWith "libInit" then taggedArchives := taggedArchives.push ("Init", a)
    else if fn.startsWith "libleanrt" then taggedArchives := taggedArchives.push ("leanrt", a)
  let tsObjs : Array String ← match ← NativeOpt.buildNativeInitTreeshake
      s!"android-{abi}" (ndkBin / Toolchain.exeName "llvm-nm") cc baseFlags
      (objs.map System.FilePath.mk) taggedArchives outDir tmpDir with
    | .ok (some p) => pure #[p.toString]
    | _ => pure #[]

  let unstripped := outDir / "liblakeport_lp2.so"
  let allArchives := #[fwArchive.toString] ++ (rt.closureArchives ++ rt.baseArchives).map (·.toString)
  let linkArgs := #[
    "-shared", "-o", unstripped.toString
  ] ++ objs ++ tsObjs ++ #[
    "-Wl,--start-group"
  ] ++ allArchives ++ #[
    "-Wl,--end-group",
    "-llog", "-ldl", "-lm", "-static-libstdc++",
    "-Wl,--no-undefined",
    "-Wl,--gc-sections",
    "-Wl,-z,max-page-size=16384",
    "-Wl,-soname,liblakeport_lp2.so",
    "-Wl,--version-script=" ++ (pkgAndroid / "c/jni-exports.map").toString
  ]
  let _ ← runCmdLogged cxx linkArgs tmpDir logRef

  let moduleInfo ← if devModule then do
    let apiObj := objDir / "runtime_module.o"
    let _ ← runCmdLogged cc (baseFlags ++ #["-fvisibility=hidden", "-Wall", "-Wextra", "-Werror", "-c",
      (sourceRepo / "packages/lakeport-host/native/dev/runtime_module.c").toString,
      "-o", apiObj.toString]) tmpDir logRef
    let unstrippedModule := outDir / "generation-unstripped.so"
    let candidate := outDir / "generation.so"
    let _ ← runCmdLogged cxx (#["-shared", "-o", unstrippedModule.toString] ++ runtimeObjects ++ #[apiObj.toString,
      "-Wl,--start-group"] ++ allArchives ++ #["-Wl,--end-group", "-llog", "-ldl", "-lm", "-static-libstdc++",
      "-Wl,--no-undefined", "-Wl,--gc-sections", "-Wl,-Bsymbolic", "-Wl,-z,max-page-size=16384",
      "-Wl,--version-script=" ++ (sourceRepo / "packages/lakeport-host/native/dev/module.exports").toString]) tmpDir logRef
    let _ ← runCmdLogged (ndkBin / "llvm-strip").toString #["--strip-unneeded", "-o", candidate.toString, unstrippedModule.toString] tmpDir logRef
    let exported ← runCmdLogged (ndkBin / "llvm-nm").toString #["-D", "--defined-only", "--format=posix", candidate.toString] tmpDir logRef
    let names := ((exported.splitOn "\n").filter (fun line => !(strTrim line).isEmpty)).map
      (fun line => ((strTrim line).splitOn " ")[0]!)
    if names != ["lp_dev_module_api"] then
      throw <| IO.userError s!"{abi}: native generation exports must be exactly lp_dev_module_api: {names}"
    let header ← runCmdLogged (ndkBin / "llvm-readelf").toString #["-h", candidate.toString] tmpDir logRef
    if !findSubstrBool header wantMachine || !findSubstrBool header "ELF64" then
      throw <| IO.userError s!"{abi}: native generation machine/width mismatch"
    let dynamic ← runCmdLogged (ndkBin / "llvm-readelf").toString #["-d", candidate.toString] tmpDir logRef
    let mut dependencies : Array Lean.Json := #[]
    for line in dynamic.splitOn "\n" do
      if findSubstrBool line "(NEEDED)" && findSubstrBool line "[" then
        let library := ((line.splitOn "[")[1]!.splitOn "]")[0]!
        if !#["libc.so", "libdl.so", "libm.so", "liblog.so"].contains library then
          throw <| IO.userError s!"{abi}: native generation forbidden dependency: {library}"
        dependencies := dependencies.push (.str library)
    let segments ← runCmdLogged (ndkBin / Toolchain.exeName "llvm-readelf").toString #["-l", "-W", candidate.toString] tmpDir logRef
    let mut alignments : Array Nat := #[]
    for rawLine in segments.splitOn "\n" do
      let line := rawLine.replace "\r" ""
      if (strTrim line).startsWith "LOAD" then
        let tokens := ((strTrim line).splitOn " ").filter (fun token => !token.isEmpty)
        if let some token := tokens.getLast? then
          if let some alignment := parseHexNat token then alignments := alignments.push alignment
    if alignments.isEmpty || alignments.any (· < 0x4000) then
      throw <| IO.userError s!"{abi}: native generation lacks 16KiB LOAD alignment"
    if let some parent := moduleOut.parent then IO.FS.createDirAll parent
    Toolchain.copyFileVerified candidate moduleOut
    pure <| Lean.Json.mkObj [
      ("moduleAbi", .num 2), ("path", .str moduleOut.toString),
      ("machine", .str wantMachine), ("needed", .arr dependencies),
      ("load_align", .arr (alignments.map fun (n : Nat) => .num n)),
      ("sha256", .str (← Ffi.sha256File moduleOut.toString)),
      ("bytes", .num (← IO.FS.readBinFile moduleOut).size),
      ("isolation", .str "localized app, ABI instances and static Lean runtime; byte-only module API"),
      ("reclamation", .str "initialized libraries retained until process exit; bounded attempts")]
  else pure Lean.Json.null

  let strippedDir := outDir / "stripped"
  IO.FS.createDirAll strippedDir
  let stripped := strippedDir / "liblakeport_lp2.so"
  let _ ← runCmdLogged (ndkBin / Toolchain.exeName "llvm-strip").toString #["--strip-unneeded", "-o", stripped.toString, unstripped.toString] tmpDir logRef

  -- ELF & symbol checks (`llvm-readelf` & `llvm-nm`)
  let readelfExe := (ndkBin / Toolchain.exeName "llvm-readelf").toString
  let nmExe := (ndkBin / Toolchain.exeName "llvm-nm").toString
  let hdrOut ← runCmdLogged readelfExe #["-h", stripped.toString] tmpDir logRef
  let mut machine := ""
  let mut elfClass := ""
  for rawLine in hdrOut.splitOn "\n" do
    let t := strTrim (rawLine.replace "\r" "")
    if t.startsWith "Machine:" then
      machine := strTrim (strDrop t ("Machine:".length))
    else if t.startsWith "Class:" then
      elfClass := strTrim (strDrop t ("Class:".length))

  if machine != wantMachine || elfClass != "ELF64" then
    throw <| IO.userError s!"{abi}: expected ELF64 / '{wantMachine}', got '{elfClass}' / '{machine}'"

  let dynOut ← runCmdLogged readelfExe #["--dyn-syms", "-W", stripped.toString] tmpDir logRef
  let mut dynExports : Array String := #[]
  for rawLine in dynOut.splitOn "\n" do
    let line := rawLine.replace "\r" ""
    let fields := (line.splitOn " ").filter (fun x => !x.isEmpty)
    if fields.length >= 8 then
      let f0 := fields[0]!
      let f4 := fields[4]!
      let f6 := fields[6]!
      let f7 := fields[7]!
      if f0.endsWith ":" && f6 != "UND" && (f4 == "GLOBAL" || f4 == "WEAK") then
        let cleanSym := (f7.splitOn "@")[0]!
        dynExports := dynExports.push cleanSym
  dynExports := Toolchain.sortByteOrder dynExports
  if dynExports != expectedJni then
    throw <| IO.userError s!"{abi}: dynamic JNI export mismatch: got {dynExports}, expected {expectedJni}"

  let dOut ← runCmdLogged readelfExe #["-d", stripped.toString] tmpDir logRef
  let allowedNeeded := #["libc.so", "libdl.so", "libm.so", "liblog.so"]
  let mut neededLibs : Array String := #[]
  for rawLine in dOut.splitOn "\n" do
    let line := rawLine.replace "\r" ""
    if findSubstrBool line "(NEEDED)" && findSubstrBool line "[" then
      let inside := ((line.splitOn "[")[1]!.splitOn "]")[0]!
      neededLibs := neededLibs.push inside
      if !allowedNeeded.contains inside then
        throw <| IO.userError s!"{abi}: disallowed NEEDED shared library: {inside}"

  let phOut ← runCmdLogged readelfExe #["-l", "-W", stripped.toString] tmpDir logRef
  let mut loadAligns : Array Nat := #[]
  for rawLine in phOut.splitOn "\n" do
    let t := strTrim (rawLine.replace "\r" "")
    if t.startsWith "LOAD" then
      let toks := (t.splitOn " ").filter (fun x => !x.isEmpty)
      if let some lastTok := toks.getLast? then
        if let some alignVal := parseHexNat lastTok then
          loadAligns := loadAligns.push alignVal
  if loadAligns.isEmpty || loadAligns.any (· < 0x4000) then
    throw <| IO.userError s!"{abi}: LOAD p_align check failed (require >= 0x4000, got {loadAligns})"

  let nmOut ← runCmdLogged nmExe #["--defined-only", unstripped.toString] tmpDir logRef
  let mut definedNames : Array String := #[]
  for rawLine in nmOut.splitOn "\n" do
    let line := rawLine.replace "\r" ""
    let toks := (line.splitOn " ").filter (fun x => !x.isEmpty)
    if let some sym := toks.getLast? then
      definedNames := definedNames.push sym

  let hasRootInit := definedNames.contains rootInit
  let hasCreate   := definedNames.contains "lakeport_create"
  let hasStep     := definedNames.contains "lakeport_step"
  let hasDispatch := definedNames.contains "lp_dispatch"
  if !hasRootInit || !hasCreate || !hasStep || !hasDispatch then
    throw <| IO.userError s!"{abi}: missing required LP2 root/shim symbols (rootInit={hasRootInit}, create={hasCreate}, step={hasStep}, dispatch={hasDispatch})"

  let initLeanCnt := (definedNames.filter fun n => n.startsWith "initialize_Lean" && !(n.startsWith "initialize_Lakeport")).size
  let initLakeCnt := (definedNames.filter fun n => n == "initialize_Lake" || n.startsWith "initialize_Lake_").size
  if initLeanCnt != 0 || initLakeCnt != 0 then
    throw <| IO.userError s!"{abi}: forbidden compiler initializers linked (initialize_Lean={initLeanCnt}, initialize_Lake={initLakeCnt})"

  let unstrippedBytes := (← IO.FS.readBinFile unstripped).size
  let strippedBytes   := (← IO.FS.readBinFile stripped).size
  let unstrippedSha   ← Ffi.sha256File unstripped.toString
  let strippedSha     ← Ffi.sha256File stripped.toString
  let mut archHashes : Array (String × Lean.Json) := #[]
  for a in rt.closureArchives do
    let h ← Ffi.sha256File a.toString
    archHashes := archHashes.push (a.toString, .str h)

  let info := Lean.Json.mkObj [
    ("devModule", moduleInfo),
    ("machine", .str machine),
    ("class", .str elfClass),
    ("exports", .arr (dynExports.map Lean.Json.str)),
    ("needed", .arr (neededLibs.map Lean.Json.str)),
    ("load_align", .arr (loadAligns.map fun (n : Nat) => .num n)),
    ("root_init_linked", .bool hasRootInit),
    ("lakeport_create", .bool hasCreate),
    ("lakeport_step", .bool hasStep),
    ("lp_dispatch", .bool hasDispatch),
    ("initialize_Lean", .num initLeanCnt),
    ("initialize_Lake", .num initLakeCnt),
    ("unstripped_sha256", .str unstrippedSha),
    ("unstripped_bytes", .num unstrippedBytes),
    ("sha256", .str strippedSha),
    ("bytes", .num strippedBytes),
    ("runtime", rt.receiptJson),
    ("framework", frameworkInfo),
    ("archives", Lean.Json.mkObj archHashes.toList)
  ]
  pure (stripped, info)

/-- Android signing validator (Expo-style intent separation):
    - `--distribute` always requires complete release credentials and fails closed;
    - `--release` with no credentials at all is an optimized, locally debug-signed build
      (`signingStatus = debug-key`, `distributionVerified = false`, announced on stderr);
    - partially supplied credentials are always an error (no guessing). Never prints secrets. -/
def validateDistribution (spec : ApkBuildSpec) : IO (Option (System.FilePath × String × String × String)) := do
  if !spec.release && !spec.distribute then
    return none
  if spec.devModule then
    throw <| IO.userError "Android --release/--distribute cannot be combined with development hot-reload modules"
  let ksOpt := spec.releaseKeystore.filter (fun p => !(strTrim p.toString).isEmpty)
  let aliasOpt := spec.releaseKeyAlias.map strTrim |>.filter (fun s => !s.isEmpty)
  let storePassOpt := spec.releaseStorePassword.filter (fun s => !s.isEmpty)
  let keyPassOpt := spec.releaseKeyPassword.filter (fun s => !s.isEmpty)
  let modeLabel := if spec.distribute then "--distribute" else "--release"
  if !spec.distribute && ksOpt.isNone && aliasOpt.isNone && storePassOpt.isNone && keyPassOpt.isNone then
    return none
  let (some ksPath, some keyAlias, some storePass, some keyPass) := (ksOpt, aliasOpt, storePassOpt, keyPassOpt)
    | throw <| IO.userError (
        s!"Android {modeLabel} requires verified release signing credentials " ++
        "(keystore path, key alias, store password, and key password via " ++
        "--keystore / --key-alias / --keystore-password-env / --key-password-env, " ++
        "LAKEPORT_ANDROID_KEYSTORE / LAKEPORT_ANDROID_KEY_ALIAS / LAKEPORT_ANDROID_STORE_PASSWORD / " ++
        "LAKEPORT_ANDROID_KEY_PASSWORD, [android.signing] in lakefile.toml, or lakeport.json distribution.android); " ++
        "refusing silent fallback to debug.keystore. " ++
        "Supply all four, or omit them with --release for a locally debug-signed optimized build.")
  if !(← ksPath.pathExists) then
    throw <| IO.userError s!"Android {modeLabel} release keystore does not exist: {ksPath}; refusing silent fallback to debug.keystore"
  return some (ksPath, keyAlias, storePass, keyPass)

private def commandExistsInPath (tool : String) : IO Bool := do
  let pathVal := (← IO.getEnv "PATH").getD ""
  let exts : Array String := if System.Platform.isWindows then #["", ".exe", ".cmd", ".bat"] else #[""]
  for rawDir in pathVal.splitOn Toolchain.pathSep do
    let dir := strTrim rawDir
    if !dir.isEmpty then
      for ext in exts do
        let cand := System.FilePath.mk dir / (tool ++ ext)
        if (← cand.pathExists) && !(← cand.isDir) then
          return true
  return false

/-- Fail-closed validator for Android `--package` formats (`apk` vs `aab`).
    Refuses unverified `.aab` stub emission when `bundletool` or `--distribute` signing credentials are absent. -/
def validateAndroidPackageFormat (spec : ApkBuildSpec) : IO Unit := do
  match spec.packageFormat with
  | none | some "apk" => pure ()
  | some "aab" =>
    if spec.distribute then
      let _ ← validateDistribution spec
    let jarEnv ← IO.getEnv "LAKEPORT_BUNDLETOOL_JAR"
    let hasJar ← match jarEnv.map strTrim |>.filter (!·.isEmpty) with
      | some jp => (System.FilePath.mk jp).pathExists
      | none => pure false
    let hasCli ← commandExistsInPath "bundletool"
    if !hasJar && !hasCli then
      throw <| IO.userError (
        "Android --package aab requires Google 'bundletool' " ++
        "(install 'bundletool' in PATH or set LAKEPORT_BUNDLETOOL_JAR to a verified bundletool.jar); " ++
        "refusing unverified AAB stub emission.")
    if !spec.distribute then
      throw <| IO.userError (
        "Android --package aab requires verified release signing credentials (--distribute with " ++
        "LAKEPORT_ANDROID_KEYSTORE / LAKEPORT_ANDROID_KEY_ALIAS / store & key passwords); " ++
        "refusing unsigned/debug-signed Play App Bundle.")
    throw <| IO.userError (
      "Android --package aab proto-resource bundle assembly (aapt2 --proto-format + bundletool build-bundle) " ++
      "is not yet enabled; refusing unverified AAB output.")
  | some other =>
    throw <| IO.userError s!"Android packager does not support --package '{other}' (expected apk|aab)"

/-- Pure Lean Android NDK + `aapt2` + `d8` + `zipalign` + `apksigner` + `ApiCheck` APK packager. -/
def packageApk (spec : ApkBuildSpec) : IO Lean.Json := do
  validateAndroidPackageFormat spec
  if spec.generatedCDir.isNone then
    throw <| IO.userError "application packaging requires generatedCDir from lakeport build; fixture roots are not application builds"
  let releaseSigning? ← validateDistribution spec
  if !isValidApplicationId spec.applicationId then
    throw <| IO.userError s!"invalid Android applicationId: '{spec.applicationId}'"
  if spec.hostEpoch.size != 3 then
    throw <| IO.userError s!"hostEpoch must have 3 elements, got {spec.hostEpoch.size}"
  if spec.hostEpoch.any (fun n => n > 4294967295) || spec.nodeCapacity > 4294967295 then
    throw <| IO.userError "Android epoch/node capacity exceeds the uint32 runtime representation"
  if spec.minSdk == 0 || spec.targetSdk == 0 || spec.versionCode == 0 ||
      spec.minSdk > 2147483647 || spec.targetSdk > 2147483647 || spec.versionCode > 2147483647 then
    throw <| IO.userError "Android SDK/version numbers must be in 1..2147483647"
  if spec.abis.isEmpty then
    throw <| IO.userError "abis must not be empty"
  for abi in spec.abis do
    if (abiTriple abi).isNone then
      throw <| IO.userError s!"unsupported Android ABI '{abi}'"

  let lpcssInfo ← checkLpcssHeader spec.lpcss

  let sdkDir ← locateAndroidSdk
  let (ndkDir, ndkBin, ndkVer, _ndkPrebuilt, expectedNdkPropsSha) ← resolveNdkDirAndBin sdkDir
  let btDir  := sdkDir / "build-tools/35.0.0"
  let androidJar := sdkDir / "platforms/android-35/android.jar"
  let apiXml ← do
    if let some p ← IO.getEnv "LAKEPORT_ANDROID_API_VERSIONS_XML" then
      pure (System.FilePath.mk p)
    else if let .ok p := Toolchain.config.resources.getObjValAs? String "androidApiVersionsXml" then
      pure (System.FilePath.mk p)
    else pure (sdkDir / "platforms/android-35/data/api-versions.xml")
  let pkgAndroid := Toolchain.repoDir / "packages/lakeport-android"

  let ndkProps := ndkDir / "source.properties"
  if !(← ndkProps.pathExists) then
    throw <| IO.userError s!"NDK ({ndkVer}) not found at {ndkDir}"
  let ndkPropsSha ← Ffi.sha256File ndkProps.toString
  if ndkPropsSha != expectedNdkPropsSha then
    throw <| IO.userError s!"NDK source.properties sha256 mismatch: got {ndkPropsSha}, expected {expectedNdkPropsSha}"

  for tool in #["clang", "ld.lld", "llvm-strip", "llvm-readelf", "llvm-nm"] do
    Toolchain.validateResource (ndkBin / Toolchain.exeName tool)
  if !(← apiXml.pathExists) then
    throw <| IO.userError s!"missing Android API database: {apiXml}; configure androidApiVersionsXml"

  let expRt ← resolveAndroidRuntimeDir none
  let mut hasAnyAbiReceipt := false
  for abi in spec.abis do
    if (← (expRt / abi / "receipt.json").pathExists) || (← (expRt / s!"{abi}-receipt.json").pathExists) then
      hasAnyAbiReceipt := true
  if !hasAnyAbiReceipt && (← isV2RuntimeBundleWithoutAndroid expRt) then
    throw <| IO.userError "unsupported: runtime bundle v2 lacks android/ (upgrade to a lakeport.runtime-bundle/3 bundle or configure developer androidRuntimeDir)"

  if spec.devModule && spec.release then
    throw <| IO.userError "native development code loading cannot be enabled in a release APK"
  let taskDir ← Toolchain.getTaskDir
  let nowVal ← Ffi.nowMs
  let owner ← IO.Process.getPID
  let workDir := taskDir / s!"apk-build-{sanitizeSlug spec.appName}-{owner}-{nowVal}"
  let tmpDir  := workDir / "tmp"
  IO.FS.createDirAll tmpDir

  let freeBytes ← Ffi.diskFreeBytes workDir.toString
  if freeBytes.toNat < 2 * 1024 * 1024 * 1024 then
    throw <| IO.userError s!"insufficient free disk space under {workDir} ({freeBytes} bytes)"

  let logRef ← IO.mkRef (#[] : Array Lean.Json)

  try
    let (cSources, rootInit, needClosure) ← prepareRootCSources
      workDir spec.generatedCDir spec.rootSymbol spec.hostEpoch spec.nodeCapacity
    let effProjectRoot := NativeInputs.inferProjectRoot spec.projectRoot spec.appAssetsDir spec.generatedCDir
    let nativeInputs ← NativeInputs.stageAndroidProject
      effProjectRoot spec.plugins spec.applicationId spec.abis (workDir / "native-inputs") spec.allowNetworkResolve
    let effMinSdk := match nativeInputs.effectiveMinSdk with
      | some ms => max ms spec.minSdk
      | none => spec.minSdk
    let effTargetSdk := nativeInputs.effectiveTargetSdk.getD spec.targetSdk
    let effAbis : Array String ← do
      if nativeInputs.effectiveAbiFilters.isEmpty then
        pure spec.abis
      else
        for abi in nativeInputs.effectiveAbiFilters do
          if (abiTriple abi).isNone then
            throw <| IO.userError s!"unsupported Android ABI filter in manifest: '{abi}'"
        let filtered := spec.abis.filter fun a => nativeInputs.effectiveAbiFilters.contains a
        if !filtered.isEmpty then pure filtered
        else pure nativeInputs.effectiveAbiFilters

    -- Compile immutable task-local source bytes. Shared checkout edits cannot rewrite
    -- the subject between compilation and receipt hashing.
    let sourceRepo := workDir / "native-source"
    let mut sourceSnapshot : Array (String × Lean.Json) := #[]
    for relativeDir in #["packages/lakeport-android/c", "packages/lakeport-desktop/linux",
        "packages/lakeport-host/native", "packages/lakeport-web/host"] do
      for extension in #[".c", ".h", ".inc", ".map", ".exports"] do
        for source in (← collectFilesWithExt (Toolchain.repoDir / relativeDir) extension) do
          let relative := strDrop source.toString (Toolchain.repoDir.toString.length + 1)
          let destination := sourceRepo / relative
          Toolchain.copyFileVerified source destination
          sourceSnapshot := sourceSnapshot.push (relative, .str (← Ffi.sha256File destination.toString))
    let snapshotAndroid := sourceRepo / "packages/lakeport-android"

    let javaWork := workDir / "java"
    let classesDir := javaWork / "classes"
    let jniHeaders := javaWork / "jni-headers"
    IO.FS.createDirAll jniHeaders
    let dexDir := javaWork / "dex"
    IO.FS.createDirAll classesDir
    IO.FS.createDirAll dexDir
    let baseJavaFiles ← collectFilesWithExt (pkgAndroid / "java") ".java"
    if baseJavaFiles.isEmpty then
      throw <| IO.userError s!"no Java sources found in {pkgAndroid / "java"}"
    let mut pluginJavaFiles : Array System.FilePath := #[]
    let mut pluginClasses : Array String := #[]
    let mut extraPerms : Array String := #[]
    let mut applicationClass : Option String := none
    for pl in spec.plugins do
      if let some cls := pl.androidApplicationClass then
        if applicationClass.isSome && applicationClass != some cls then
          throw <| IO.userError "conflicting Android Application classes"
        applicationClass := some cls
      for relJ in pl.androidJava do
        let p := pl.pkgRoot / relJ
        if !(← p.pathExists) then
          throw <| IO.userError s!"plugin '{pl.id}' missing androidJava file: {p}"
        if ← p.isDir then
          let nested ← collectFilesWithExt p ".java"
          pluginJavaFiles := pluginJavaFiles ++ nested
        else
          pluginJavaFiles := pluginJavaFiles.push p
      for cls in pl.androidClasses do
        let c := strTrim cls
        if !c.isEmpty && !pluginClasses.contains c then
          pluginClasses := pluginClasses.push c
      for perm in pl.androidPermissions do
        let pr := strTrim perm
        if !pr.isEmpty && !extraPerms.contains pr then
          extraPerms := extraPerms.push pr
    -- Stage resources, manifest, bundle.lpcss, lakeport-app.json, and optional fonts/*.ttf
    let resWork := workDir / "res-build"
    let resDir  := resWork / "res"
    let assetsDir := resWork / "assets"
    for sub in #["res/values", "res/values-night", "res/drawable", "assets"] do
      IO.FS.createDirAll (resWork / sub)

    let displayTitle := if (strTrim spec.title).isEmpty then spec.appName else spec.title
    let stringsXml := s!"<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<resources>\n    <string name=\"app_name\">{xmlEscapeAndroidString displayTitle}</string>\n</resources>\n"
    IO.FS.writeFile (resDir / "values/strings.xml") stringsXml
    IO.FS.writeFile (resDir / "values/themes.xml") (themeXml "Light." "white")
    IO.FS.writeFile (resDir / "values-night/themes.xml") (themeXml "" "black")
    IO.FS.writeFile (resDir / "drawable/ic_launcher.xml") iconXml
    let mut reviewedManifest : Option System.FilePath := none
    for pl in spec.plugins do
      if let some rel := pl.androidManifest then
        let path ← NativeInputs.checkedPath pl.pkgRoot rel
        if reviewedManifest.isSome then
          throw <| IO.userError "conflicting application-reviewed Android manifests"
        reviewedManifest := some path
    if !nativeInputs.v1ReviewedManifests.isEmpty && reviewedManifest.isNone then
      throw <| IO.userError "AAR manifests require an application-reviewed androidManifest"
    let mut allResourcePackages := nativeInputs.resourcePackages
    let mut manifestMergeReport : Lean.Json := Lean.Json.null
    match reviewedManifest with
    | some path =>
      if applicationClass.isSome then
        throw <| IO.userError "androidApplicationClass cannot be combined with a complete reviewed androidManifest"
      Toolchain.copyFileVerified path (resWork / "AndroidManifest.xml")
    | none =>
      let baseManifestStr := manifestXml spec.applicationId extraPerms applicationClass
      if nativeInputs.mergeManifestSources.isEmpty then
        IO.FS.writeFile (resWork / "AndroidManifest.xml") baseManifestStr
      else
        let baseNode ← match NativeDeps.XmlMerge.parseXml baseManifestStr with
          | .ok n => pure n
          | .error e => throw <| IO.userError s!"internal error parsing generated base AndroidManifest.xml: {e}"
        let mergeCfg : NativeDeps.XmlMerge.AndroidMergeConfig := {
          applicationId := spec.applicationId
          minSdk := effMinSdk
          targetSdk := effTargetSdk
          placeholders := nativeInputs.placeholders
        }
        let allSources : Array NativeDeps.XmlMerge.ManifestSource :=
          #[{ label := "app:base", xml := baseNode, isApp := true, packageName := some spec.applicationId }] ++
          nativeInputs.mergeManifestSources
        let merged ← match NativeDeps.XmlMerge.mergeAndroidManifests mergeCfg allSources with
          | .ok m => pure m
          | .error e => throw <| IO.userError e
        IO.FS.writeFile (resWork / "AndroidManifest.xml") merged.manifestXml
        for ep in merged.extraPackages do
          if !allResourcePackages.contains ep && ep != spec.applicationId then
            allResourcePackages := allResourcePackages.push ep
        manifestMergeReport := merged.reportJson
    for (rel, src) in nativeInputs.assets do
      let dest := assetsDir / rel
      if ← dest.pathExists then throw <| IO.userError s!"native asset conflict: {rel}"
      if let some par := dest.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified src dest

    if let some srcAssets := spec.appAssetsDir then
      if (← srcAssets.pathExists) && (← srcAssets.isDir) then
        let walked ← Toolchain.walkTree srcAssets
        for (rel, _) in walked do
          let dstFile := assetsDir / rel
          if let some par := dstFile.parent then
            IO.FS.createDirAll par
          Toolchain.copyFileVerified (srcAssets / rel) dstFile

    Toolchain.copyFileVerified spec.lpcss (assetsDir / "bundle.lpcss")

    let fontsSrcDir := Toolchain.repoDir / "packages/lakeport-style/fonts"
    let mut stagedFontEntries : Array String := #[]
    if ← fontsSrcDir.pathExists then
      let ttfFiles ← collectFilesWithExt fontsSrcDir ".ttf"
      if !ttfFiles.isEmpty then
        let fontsDstDir := assetsDir / "fonts"
        IO.FS.createDirAll fontsDstDir
        for tf in ttfFiles do
          if let some fname := tf.fileName then
            Toolchain.copyFileVerified tf (fontsDstDir / fname)
            stagedFontEntries := stagedFontEntries.push s!"assets/fonts/{fname}"

    let mut appJsonPairs : Array (String × Lean.Json) := #[
      ("appName", .str displayTitle),
      ("hostEpoch", .arr (spec.hostEpoch.map fun (n : Nat) => .num n)),
      ("nodeCapacity", .num spec.nodeCapacity),
      ("rootInit", .str rootInit),
      ("schema", .str "lakeport.android-app/1"),
      ("stylesheet", .str "bundle.lpcss")
    ]
    if !pluginClasses.isEmpty then
      appJsonPairs := appJsonPairs.push ("pluginClasses", .arr (pluginClasses.map Lean.Json.str))
    if let some publicKey := spec.devPublicKey then
      if !spec.devModule || spec.release then
        throw <| IO.userError "developer bootstrap key requires a native development APK"
      Toolchain.copyFileVerified publicKey (assetsDir / "lakeport-dev-public.der")
    let appJson := Lean.Json.mkObj appJsonPairs.toList
    IO.FS.writeFile (assetsDir / "lakeport-app.json") (appJson.pretty 2 ++ "\n")

    let aapt2Bin := (btDir / Toolchain.exeName "aapt2").toString
    let d8Bin := (btDir / Toolchain.batName "d8").toString
    let zipalignBin := (btDir / Toolchain.exeName "zipalign").toString
    let apksignerBin := (btDir / Toolchain.batName "apksigner").toString
    let resZip := resWork / "res.zip"
    let _ ← runCmdLogged aapt2Bin #["compile", "--dir", resDir.toString, "-o", resZip.toString] tmpDir logRef

    let mut libraryRes : Array String := #[]
    for i in [:nativeInputs.resources.size] do
      let zip := resWork / s!"library-{i}.zip"
      let _ ← runCmdLogged aapt2Bin
        #["compile", "--dir", nativeInputs.resources[i]!.toString, "-o", zip.toString] tmpDir logRef
      libraryRes := libraryRes.push zip.toString
    let rJavaDir := resWork / "r-java"
    IO.FS.createDirAll rJavaDir
    let baseApk := resWork / "base.apk"
    -- Overlay semantics: libraries first, app resources last (`-R` lets later resources override earlier ones).
    let resourceLinkArgs : Array String :=
      if libraryRes.isEmpty then
        #[resZip.toString]
      else
        let firstLib := libraryRes[0]!
        let restLibs := (libraryRes.toList.drop 1).foldl (init := #[]) fun acc z => acc ++ #["-R", z]
        #["--auto-add-overlay", firstLib] ++ restLibs ++ #["-R", resZip.toString]
    let aaptLinkArgs := #[
      "link",
      "-I", androidJar.toString,
      "--manifest", (resWork / "AndroidManifest.xml").toString,
      "--java", rJavaDir.toString,
      "-A", assetsDir.toString,
      "-0", "lpcss",
      "-0", "ttf",
      "-0", "png",
      "-0", "jpg",
      "-0", "jpeg",
      "-0", "webp",
      "-0", "gif",
      "-0", "svg",
      "--min-sdk-version", toString effMinSdk,
      "--target-sdk-version", toString effTargetSdk,
      "--version-code", toString spec.versionCode,
      "--version-name", spec.versionName,
      "-o", baseApk.toString
    ] ++ (if allResourcePackages.isEmpty then #[] else
      #["--extra-packages", ":".intercalate allResourcePackages.toList]) ++ resourceLinkArgs
    let _ ← runCmdLogged aapt2Bin aaptLinkArgs tmpDir logRef
    -- A complete reviewed manifest must not silently drop a plugin's declarations.
    let declaredPermissions ← runCmdLogged aapt2Bin
      #["dump", "permissions", baseApk.toString] tmpDir logRef
    NativeInputs.requireAndroidPermissions extraPerms declaredPermissions

    let rJavaFiles ← collectFilesWithExt rJavaDir ".java"
    let originalJavaFiles := baseJavaFiles ++ pluginJavaFiles ++ rJavaFiles
    let mut javaFiles : Array System.FilePath := #[]
    let mut javaSourceHashes : Array (String × Lean.Json) := #[]
    for index in [:originalJavaFiles.size] do
      let source := originalJavaFiles[index]!
      let destination := javaWork / "sources" / toString index / (source.fileName.getD s!"Source{index}.java")
      Toolchain.copyFileVerified source destination
      javaFiles := javaFiles.push destination
      javaSourceHashes := javaSourceHashes.push (source.toString, .str (← Ffi.sha256File destination.toString))
    let dependencyClasspath := Toolchain.pathSep.intercalate ((#[androidJar] ++ nativeInputs.jars).map (·.toString)).toList
    let javacBin := ((← Toolchain.discoverJdkTool "javac").map (·.toString)).getD (Toolchain.exeName "javac")
    let javacArgs := #[
      "-Xlint:all,-serial,-options", "-Werror", "--release", "11",
      "-encoding", "UTF-8", "-classpath", dependencyClasspath,
      "-d", classesDir.toString, "-h", jniHeaders.toString
    ] ++ javaFiles.map (·.toString)
    let _ ← runCmdLogged javacBin javacArgs tmpDir logRef

    let expectedJni ← expectedRuntimeJniExports jniHeaders
    let mut abiLibs : Array (String × System.FilePath) := #[]
    let mut nativePairs : Array (String × Lean.Json) := #[]
    for abi in effAbis do
      let (strippedSo, infoJson) ← buildNativeAbi
        abi effMinSdk ndkBin sourceRepo cSources rootInit needClosure spec.devModule
          ((spec.outApk.parent.getD spec.outApk) / "dev" / abi / "generation.so") expectedJni workDir tmpDir logRef
      abiLibs := abiLibs.push (abi, strippedSo)
      nativePairs := nativePairs.push (abi, infoJson)


    if let some cls := applicationClass then
      let classFile := classesDir / ((cls.replace "." "/") ++ ".class")
      if !(← classFile.pathExists) then
        throw <| IO.userError s!"Android Application class did not compile from app/plugin sources: {cls}"
    let classFiles ← collectFilesWithExt classesDir ".class"
    let javaBin := ((← Toolchain.discoverJdkTool "java").map (·.toString)).getD (Toolchain.exeName "java")
    let jarBin := ((← Toolchain.discoverJdkTool "jar").map (·.toString)).getD (Toolchain.exeName "jar")
    let d8Jar := btDir / "lib/d8.jar"
    if System.Platform.isWindows && (← d8Jar.pathExists) then
      -- Bypass d8.bat's 8,191-char cmd.exe limit by archiving compiled .class files into classes.jar
      -- and invoking D8 directly via java.exe.
      let classesJar := workDir / "classes.jar"
      let _ ← runCmdLogged jarBin #["cfM", classesJar.toString, "-C", classesDir.toString, "."] tmpDir logRef
      let d8Args := #[
        "-Xmx1024M", "-Xss1m", "-cp", d8Jar.toString, "com.android.tools.r8.D8",
        "--release", "--min-api", toString effMinSdk,
        "--lib", androidJar.toString,
        "--output", dexDir.toString,
        classesJar.toString
      ] ++ nativeInputs.jars.map (·.toString)
      let _ ← runCmdLogged javaBin d8Args tmpDir logRef
    else
      let d8Args := #[
        "--release", "--min-api", toString effMinSdk,
        "--lib", androidJar.toString,
        "--output", dexDir.toString
      ] ++ classFiles.map (·.toString) ++ nativeInputs.jars.map (·.toString)
      let _ ← runCmdLogged d8Bin d8Args tmpDir logRef
    let dexPath := dexDir / "classes.dex"
    if !(← dexPath.pathExists) then
      throw <| IO.userError s!"d8 did not produce classes.dex in {dexDir}"
    let allDexFiles ← collectFilesWithExt dexDir ".dex"

    -- Build unaligned APK via Ffi.zipBuildApk (classes*.dex deflated, lib/<abi>/*.so STORED)
    let unalignedApk := resWork / "unaligned.apk"
    let alignedApk   := resWork / "aligned.apk"
    let mut zipExtras : Array (String × System.FilePath × Bool) := #[]
    for df in allDexFiles do
      let dname := df.fileName.getD "classes.dex"
      zipExtras := zipExtras.push (dname, df, true)
    for (abi, soPath) in abiLibs do
      zipExtras := zipExtras.push (s!"lib/{abi}/liblakeport_lp2.so", soPath, false)
    for (name, path) in nativeInputs.jni do
      if zipExtras.any (fun (n, _, _) => n == name) then
        throw <| IO.userError s!"native JNI conflict: {name}"
      let segments := name.splitOn "/"
      if segments.length != 3 || !effAbis.contains (segments[1]!) then
        throw <| IO.userError s!"JNI ABI not selected by application: {name}"
      zipExtras := zipExtras.push (name, path, false)
    Ffi.zipBuildApk baseApk unalignedApk zipExtras

    let _ ← runCmdLogged zipalignBin #["-P", "16", "-f", "4", unalignedApk.toString, alignedApk.toString] tmpDir logRef
    let _ ← runCmdLogged zipalignBin #["-c", "-P", "16", "4", alignedApk.toString] tmpDir logRef
    let _ ← runCmdLogged zipalignBin #["-c", "-p", "4", alignedApk.toString] tmpDir logRef

    if let some outParent := spec.outApk.parent then
      IO.FS.createDirAll outParent

    let apksignerJar := btDir / "lib/apksigner.jar"
    let runApksigner (args : Array String) (extraEnv : Array (String × Option String) := #[]) : IO String := do
      if System.Platform.isWindows && (← apksignerJar.pathExists) then
        runCmdLogged javaBin (#["-Xmx1024M", "-Xss1m", "-jar", apksignerJar.toString] ++ args) tmpDir logRef none extraEnv
      else
        runCmdLogged apksignerBin args tmpDir logRef none extraEnv

    match releaseSigning? with
    | some (ksPath, keyAlias, storePass, keyPass) =>
      let _ ← runApksigner #[
        "sign",
        "--ks", ksPath.toString,
        "--ks-pass", "env:LAKEPORT_APKSIGNER_STORE_PASS",
        "--key-pass", "env:LAKEPORT_APKSIGNER_KEY_PASS",
        "--ks-key-alias", keyAlias,
        "--v1-signing-enabled", "false",
        "--v2-signing-enabled", "true",
        "--v3-signing-enabled", "true",
        "--v4-signing-enabled", "false",
        "--min-sdk-version", toString effMinSdk,
        "--out", spec.outApk.toString,
        alignedApk.toString
      ] #[
        ("LAKEPORT_APKSIGNER_STORE_PASS", some storePass),
        ("LAKEPORT_APKSIGNER_KEY_PASS", some keyPass)
      ]
    | none =>
      if spec.distribute then
        throw <| IO.userError "Android --distribute signing configuration missing; refusing fallback to debug.keystore"
      if spec.release then
        IO.eprintln ("lakeport build android --release: no signing credentials; signing with the project debug keystore " ++
          "(signing=debug-key, not distributable). Pass --keystore/--key-alias/--keystore-password-env/--key-password-env " ++
          "for release signing, or use --distribute for store builds.")
      -- Per-project debug keystore (`.lakeport/debug.keystore`) for dev builds, generated via JDK keytool
      let ksPath := match effProjectRoot with
        | some pr =>
          if pr.toString != "." && !pr.toString.isEmpty then
            pr / ".lakeport/debug.keystore"
          else
            taskDir / "keystore/debug.keystore"
        | none =>
          taskDir / "keystore/debug.keystore"
      if !(← ksPath.pathExists) then
        if let some kp := ksPath.parent then IO.FS.createDirAll kp
        let keytoolBin := ((← Toolchain.discoverJdkTool "keytool").map (·.toString)).getD (Toolchain.exeName "keytool")
        let _ ← runCmdLogged keytoolBin #[
          "-genkeypair",
          "-keystore", ksPath.toString,
          "-storepass", "android",
          "-keypass", "android",
          "-alias", "lakeport",
          "-keyalg", "RSA",
          "-keysize", "2048",
          "-validity", "10000",
          "-dname", "CN=Lakeport Debug, O=Lakeport, C=US"
        ] tmpDir logRef
      let _ ← runApksigner #[
        "sign",
        "--ks", ksPath.toString,
        "--ks-pass", "pass:android",
        "--key-pass", "pass:android",
        "--ks-key-alias", "lakeport",
        "--v1-signing-enabled", "false",
        "--v2-signing-enabled", "true",
        "--v3-signing-enabled", "true",
        "--v4-signing-enabled", "false",
        "--min-sdk-version", toString effMinSdk,
        "--out", spec.outApk.toString,
        alignedApk.toString
      ]

    let verOut ← runApksigner #[
      "verify", "--verbose", "--min-sdk-version", toString effMinSdk, spec.outApk.toString
    ]
    if !(findSubstrBool verOut "Verifies") ||
       !(findSubstrBool verOut "Verified using v2 scheme (APK Signature Scheme v2): true") ||
       !(findSubstrBool verOut "Verified using v3 scheme (APK Signature Scheme v3): true") then
      throw <| IO.userError s!"apksigner v2+v3 verification failed:\n{verOut}"

    let badgingOut ← runCmdLogged aapt2Bin #["dump", "badging", spec.outApk.toString] tmpDir logRef
    if !(findSubstrBool badgingOut s!"minSdkVersion:'{effMinSdk}'") ||
       !(findSubstrBool badgingOut s!"targetSdkVersion:'{effTargetSdk}'") then
      throw <| IO.userError s!"APK badging SDK version mismatch:\n{badgingOut}"

    -- Inspect ZIP entries via Ffi.zipReadEntries & verify byte-identity via Ffi.zipExtractEntry
    let zipEntries ← Ffi.zipReadEntries spec.outApk
    let mut entryMap : Std.HashMap String Ffi.ZipEntryInfo := {}
    for ze in zipEntries do
      entryMap := entryMap.insert ze.name ze

    let some lpcssZe := entryMap.get? "assets/bundle.lpcss"
      | throw <| IO.userError "APK missing assets/bundle.lpcss"
    if lpcssZe.compressType != 0 then
      throw <| IO.userError s!"assets/bundle.lpcss must be ZIP_STORED (0), got {lpcssZe.compressType}"
    let extractedLpcss ← Ffi.zipExtractEntry spec.outApk.toString "assets/bundle.lpcss"
    let diskLpcss ← IO.FS.readBinFile spec.lpcss
    if extractedLpcss != diskLpcss then
      throw <| IO.userError "assets/bundle.lpcss inside APK is not byte-identical to input .lpcss"

    if !entryMap.contains "assets/lakeport-app.json" then
      throw <| IO.userError "APK missing assets/lakeport-app.json"

    for fe in stagedFontEntries do
      let some fze := entryMap.get? fe
        | throw <| IO.userError s!"APK missing staged font {fe}"
      if fze.compressType != 0 then
        throw <| IO.userError s!"{fe} must be ZIP_STORED (0), got {fze.compressType}"

    for (abi, soPath) in abiLibs do
      let ename := s!"lib/{abi}/liblakeport_lp2.so"
      let some soZe := entryMap.get? ename
        | throw <| IO.userError s!"APK missing {ename}"
      if soZe.compressType != 0 || soZe.dataOffset % 16384 != 0 then
        throw <| IO.userError s!"{ename} alignment/compression violation: compressType={soZe.compressType}, dataOffset={soZe.dataOffset}"
      let extractedSo ← Ffi.zipExtractEntry spec.outApk.toString ename
      let diskSo ← IO.FS.readBinFile soPath
      if extractedSo != diskSo then
        throw <| IO.userError s!"{ename} inside APK differs from stripped library"

    for df in allDexFiles do
      let dname := df.fileName.getD "classes.dex"
      let extractedDex ← Ffi.zipExtractEntry spec.outApk.toString dname
      let diskDexFile ← IO.FS.readBinFile df
      if extractedDex != diskDexFile then
        throw <| IO.userError s!"{dname} inside APK differs from compiled {dname}"
    let diskDex ← IO.FS.readBinFile dexPath

    -- Emit merged ProGuard/R8 consumer rules sidecar when present
    let mut proguardReceipt : Lean.Json := Lean.Json.null
    if !nativeInputs.proguardRules.isEmpty then
      let pgPath : System.FilePath := spec.outApk.toString ++ ".proguard-rules.pro"
      let sections := nativeInputs.proguardRules.toList.map fun (src, txt) =>
        s!"# --- Source: {src} ---\n{txt}\n"
      IO.FS.writeFile pgPath ("\n".intercalate sections)
      proguardReceipt := Lean.Json.mkObj [
        ("path", .str pgPath.toString),
        ("sources", .arr (nativeInputs.proguardRules.map fun (s, _) => .str s)),
        ("sha256", .str (← Ffi.sha256File pgPath.toString))
      ]

    -- Static Android API & Activity ordering check
    let apiJson ← ApiCheck.checkApkDexApi
      (btDir / Toolchain.exeName "dexdump")
      apiXml
      spec.outApk
      effMinSdk
      (some (pkgAndroid / "java/dev/lakeport/runtime/ui/LakeportActivity.java"))

    -- Assemble & write `<outApk>.receipt.json`
    let mut cSrcHashes : Array (String × Lean.Json) := #[]
    for cs in cSources do
      let h ← Ffi.sha256File cs.toString
      cSrcHashes := cSrcHashes.push (cs.toString, .str h)

    let mut jniHashes : Array (String × Lean.Json) := #[]
    for jf in #["lp2_jni.c", "native_wire_jni.c", "native_style_jni.inc", "lp2_android_adapter.c", "lp2_android_adapter.h", "jni-exports.map"] do
      let h ← Ffi.sha256File (snapshotAndroid / "c" / jf).toString
      jniHashes := jniHashes.push (jf, .str h)

    -- Shared production engine and portable headers are part of the APK subject.
    for shared in #["lakeport-desktop/linux/lp2_wire_native.c",
        "lakeport-desktop/linux/lp2_wire_native.h", "lakeport-desktop/linux/lp_native_pure.c",
        "lakeport-desktop/linux/lp_native_pure.h", "lakeport-desktop/linux/lpcss_native.c",
        "lakeport-desktop/linux/lpcss_native.h", "lakeport-desktop/linux/layout_native.c",
        "lakeport-desktop/linux/layout_native.h", "lakeport-desktop/linux/lp_color_gradient.h",
        "lakeport-desktop/linux/lp_color_gradient_impl.h", "lakeport-desktop/linux/lp_css_token_boundary.h",
        "lakeport-host/native/native_text.c", "lakeport-host/native/native_text.h",
        "lakeport-host/native/native_text_internal.h", "lakeport-host/native/native_style_engine.c",
        "lakeport-host/native/native_style_engine.h",
        "lakeport-host/native/dev/runtime_module.h", "lakeport-host/native/dev/runtime_module.c",
        "lakeport-host/native/dev/module_loader.c", "lakeport-host/native/dev/module.exports"] do
      let h ← Ffi.sha256File (sourceRepo / "packages" / shared).toString
      jniHashes := jniHashes.push (shared, .str h)

    let dexSha ← Ffi.sha256File dexPath.toString
    let apkSha ← Ffi.sha256File spec.outApk.toString
    let apkBytes := (← IO.FS.readBinFile spec.outApk).size
    let entryNames := Toolchain.sortByteOrder (zipEntries.map (·.name))
    let badgingHead := ((badgingOut.splitOn "\n").take 3).toArray.map Lean.Json.str
    let cmds ← logRef.get

    let aboveCnt := match apiJson.getObjVal? "above_min_sdk" with
      | .ok (.arr a) => a.size
      | _ => 0
    let fwRefs := (apiJson.getObjValAs? Nat "framework_refs").toOption.getD 0
    let ordJson := (apiJson.getObjVal? "ordering").toOption.getD (Lean.Json.mkObj [])

    let developerKeySha ← match spec.devPublicKey with
      | some key => pure (Lean.Json.str (← Ffi.sha256File key.toString))
      | none => pure Lean.Json.null
    let receipt := Lean.Json.mkObj [
      ("schema", .str "lakeport.android-package/1"),
      ("development", if spec.devModule then Lean.Json.mkObj [
        ("nativeModuleAbi", .num 2),
        ("developerPublicKeySha256", developerKeySha),
        ("scope", .str "development host; local compiler authority, not an executable sandbox")]
        else .null),
      ("app", Lean.Json.mkObj [
        ("name", .str spec.appName),
        ("title", .str displayTitle),
        ("package", .str spec.applicationId),
        ("versionCode", .num spec.versionCode),
        ("versionName", .str spec.versionName),
        ("minSdk", .num effMinSdk),
        ("targetSdk", .num effTargetSdk),
        ("activity", .str "dev.lakeport.runtime.ui.LakeportActivity"),
        ("hostEpoch", .arr (spec.hostEpoch.map fun (n : Nat) => .num n)),
        ("nodeCapacity", .num spec.nodeCapacity),
        ("rootInit", .str rootInit)
      ]),
      ("native_dependencies", .arr nativeInputs.receipts),
      ("manifest_merge", manifestMergeReport),
      ("proguard_rules", proguardReceipt),
      ("native_lockfile_digest", match nativeInputs.lockfileDigest with | some d => .str d | none => .null),
      ("inputs", Lean.Json.mkObj [
        ("c_sources", Lean.Json.mkObj cSrcHashes.toList),
        ("native_source_snapshot", Lean.Json.mkObj sourceSnapshot.toList),
        ("java_sources", Lean.Json.mkObj javaSourceHashes.toList),
        ("lpcss", lpcssInfo),
        ("jni", Lean.Json.mkObj jniHashes.toList),
        ("fonts", .arr (stagedFontEntries.map Lean.Json.str))
      ]),
      ("native", Lean.Json.mkObj nativePairs.toList),
      ("dex", Lean.Json.mkObj [
        ("sha256", .str dexSha),
        ("bytes", .num diskDex.size),
        ("dex_files", .num allDexFiles.size),
        ("java_sources", .num javaFiles.size)
      ]),
      ("api_check", Lean.Json.mkObj [
        ("framework_refs", .num fwRefs),
        ("above_min_sdk", .num aboveCnt),
        ("problems", .arr #[]),
        ("ordering", ordJson),
        ("pass", .bool true)
      ]),
      ("apk", Lean.Json.mkObj [
        ("path", .str spec.outApk.toString),
        ("sha256", .str apkSha),
        ("bytes", .num apkBytes),
        ("signing", .str (if releaseSigning?.isSome then "v2+v3 (verified release keystore)" else "v2+v3 (debug-key)")),
        ("signingStatus", .str (if releaseSigning?.isSome then "verified-release" else "debug-key")),
        ("distributionVerified", .bool releaseSigning?.isSome),
        ("release_requested", .bool spec.release),
        ("distribute_requested", .bool spec.distribute),
        ("zipalign", .str "-P 16 4 (16 KB / 4 KB page aligned)"),
        ("badging", .arr badgingHead),
        ("entries", .arr (entryNames.map Lean.Json.str))
      ]),
      ("signingStatus", .str (if releaseSigning?.isSome then "verified-release" else "debug-key")),
      ("distributionVerified", .bool releaseSigning?.isSome),
      ("release_requested", .bool spec.release),
      ("distribute_requested", .bool spec.distribute),
      ("tools", Lean.Json.mkObj [
        ("ndk", .str "r28c (28.2.13676358)"),
        ("build_tools", .str "35.0.0"),
        ("platform", .str "android-35")
      ]),
      ("commands", .arr cmds)
    ]

    let receiptPath : System.FilePath := spec.outApk.toString ++ ".receipt.json"
    Toolchain.saveJson receiptPath receipt

    -- Retain source snapshots for development generation receipts/review. Ordinary
    -- package builds may reclaim their owned compiler work after recording hashes.
    if !spec.devModule then
      Toolchain.removeDirRecursiveSafe workDir
      pure ()
    pure receipt
  catch e =>
    Toolchain.removeDirRecursiveSafe workDir
    throw e

end LakeportCli.ApkPackager
