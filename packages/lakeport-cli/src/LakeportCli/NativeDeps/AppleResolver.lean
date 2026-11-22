import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeDeps.AppleMerge
import LakeportCli.NativeDeps.Schema
import LakeportCli.NativeDeps.Lockfile
import LakeportCli.NativeDeps.MavenResolver

namespace LakeportCli.NativeDeps.AppleResolver

open LakeportCli.NativeDeps.AppleMerge
open LakeportCli.NativeDeps.Schema
open LakeportCli.NativeDeps.Lockfile

/-! ## Apple `.xcframework` Slice Selector, SwiftPM Wiring & Resource Bundle Resolver -/

structure XcframeworkSlice where
  libraryIdentifier : String
  libraryPath : String
  headersPath : Option String := none
  supportedArchitectures : Array String := #[]
  supportedPlatform : String
  supportedPlatformVariant : Option String := none
  deriving Repr, Inhabited, BEq

/-- Parse `AvailableLibraries` from an `.xcframework/Info.plist` document. -/
def parseXcframeworkInfoPlist (plistText : String) : Except String (Array XcframeworkSlice) := do
  let root ← parsePlist plistText
  let some (.arr libs) := root.getKey? "AvailableLibraries"
    | throw "xcframework Info.plist missing AvailableLibraries array"
  let mut out : Array XcframeworkSlice := #[]
  for lib in libs do
    let some libId := lib.getKey? "LibraryIdentifier" |>.bind PlistValue.getStr?
      | throw "xcframework AvailableLibraries item missing LibraryIdentifier"
    let some libPath := lib.getKey? "LibraryPath" |>.bind PlistValue.getStr?
      | throw s!"xcframework slice '{libId}' missing LibraryPath"
    let headersPath := lib.getKey? "HeadersPath" |>.bind PlistValue.getStr?
    let some platform := lib.getKey? "SupportedPlatform" |>.bind PlistValue.getStr?
      | throw s!"xcframework slice '{libId}' missing SupportedPlatform"
    let variant := lib.getKey? "SupportedPlatformVariant" |>.bind PlistValue.getStr?
    let mut archs : Array String := #[]
    if let some (.arr rawArchs) := lib.getKey? "SupportedArchitectures" then
      for a in rawArchs do
        if let some s := a.getStr? then
          archs := archs.push s
    out := out.push {
      libraryIdentifier := libId
      libraryPath := libPath
      headersPath := headersPath
      supportedArchitectures := archs
      supportedPlatform := platform
      supportedPlatformVariant := variant
    }
  if out.isEmpty then
    throw "xcframework Info.plist has no AvailableLibraries entries"
  return out

/-- Select the exact matching `.xcframework` slice for `target` (`"ios"` simulator or `"macos"`)
    and required architectures. Fails closed if no compatible slice exists. -/
def selectXcframeworkSlice (name : String) (slices : Array XcframeworkSlice)
    (target : String) (archs : Array String) : Except String XcframeworkSlice := do
  let wantPlatform := if target == "ios" then "ios" else "macos"
  let wantVariant : Option String := if target == "ios" then some "simulator" else none
  let candidates := slices.filter fun s =>
    s.supportedPlatform == wantPlatform && s.supportedPlatformVariant == wantVariant
  if candidates.isEmpty then
    let avail := ", ".intercalate (slices.toList.map fun s =>
      match s.supportedPlatformVariant with
      | some v => s!"{s.supportedPlatform}-{v}({",".intercalate s.supportedArchitectures.toList})"
      | none => s!"{s.supportedPlatform}({",".intercalate s.supportedArchitectures.toList})")
    throw s!"xcframework '{name}' has no slice for target '{target}' (available: {avail})"
  -- Prefer a slice covering ALL requested architectures
  for cand in candidates do
    if archs.isEmpty || archs.all (fun a => cand.supportedArchitectures.contains a) then
      return cand
  -- Otherwise, for macOS host-arch builds where archs may be ["arm64", "x86_64"], allow single-arch host match
  if target == "macos" then
    for cand in candidates do
      if archs.any (fun a => cand.supportedArchitectures.contains a) then
        return cand
  let avail := ", ".intercalate (candidates.toList.map fun s =>
    s!"{s.libraryIdentifier}[{",".intercalate s.supportedArchitectures.toList}]")
  throw s!"xcframework '{name}' slice for '{target}' does not support requested archs {archs.toList} (found: {avail})"

/-- Compute a deterministic SHA-256 digest over a directory tree (sorted relative paths + file SHA-256s). -/
def hashDirectoryDeterministic (dir : System.FilePath) : IO String := do
  let walked ← Toolchain.walkTree dir
  let sorted := walked.qsort fun a b => Toolchain.byteLt a.1 b.1
  let lines := sorted.toList.map fun (rel, h) => s!"{rel}\t{h}"
  return Ffi.sha256Str ("\n".intercalate lines ++ "\n")

/-- Fetch a remote `.xcframework.zip` into the disk cache, verify SHA-256, and extract it. -/
def fetchAndExtractXcframework (cacheRoot : System.FilePath) (spec : XcframeworkSpec)
    (allowNetwork : Bool) : IO (System.FilePath × String) := do
  let some url := spec.url
    | throw <| IO.userError s!"xcframework '{spec.name}' missing url"
  if !isValidSha256 spec.sha256 then
    throw <| IO.userError s!"xcframework '{spec.name}' requires 64-hex-char sha256"
  let xcfCacheDir := cacheRoot / "apple" / "xcframeworks" / s!"{spec.name}-{strTake spec.sha256 16}"
  let zipFile := xcfCacheDir / s!"{spec.name}.xcframework.zip"
  let extractDir := xcfCacheDir / "extracted"
  IO.FS.createDirAll xcfCacheDir

  if !(← zipFile.pathExists) then
    if url.startsWith "file://" then
      let localSrc := System.FilePath.mk (strDrop url 7)
      if !(← localSrc.pathExists) then
        throw <| IO.userError s!"xcframework '{spec.name}' not found at {localSrc}"
      Toolchain.copyFileVerified localSrc zipFile
    else if allowNetwork then
      let tmpZip := System.FilePath.mk (zipFile.toString ++ s!".tmp.{← IO.Process.getPID}")
      let r ← IO.Process.output {
        cmd := "curl"
        args := #["-fsSL", "--retry", "2", "--connect-timeout", "15", "--max-time", "180",
                  "-o", tmpZip.toString, url]
      }
      if r.exitCode != 0 then
        try IO.FS.removeFile tmpZip catch _ => pure ()
        throw <| IO.userError s!"failed to download xcframework '{spec.name}' from {url}: {r.stderr}"
      IO.FS.rename tmpZip zipFile
    else
      throw <| IO.userError s!"xcframework '{spec.name}' not cached at {zipFile} and network fetch is disabled"

  let actualSha ← Ffi.sha256File zipFile.toString
  if actualSha != spec.sha256 then
    throw <| IO.userError s!"xcframework '{spec.name}' sha256 mismatch: expected {spec.sha256}, got {actualSha}"

  -- Extract deterministically using Ffi.zipReadEntries + Ffi.zipExtractEntry if not already extracted
  let xcfDir := extractDir / s!"{spec.name}.xcframework"
  if !(← (xcfDir / "Info.plist").pathExists) then
    if ← extractDir.pathExists then
      IO.FS.removeDirAll extractDir
    IO.FS.createDirAll extractDir
    for entry in (← Ffi.zipReadEntries zipFile) do
      let ename := entry.name
      if ename.startsWith "/" || (ename.splitOn "/").contains ".." ||
          ename.toList.any (fun c => c == '\\' || c == ':' || c.toNat < 32) then
        throw <| IO.userError s!"unsafe xcframework zip entry: {ename}"
      if ename.endsWith "/" then continue
      if entry.uncompSize > 512 * 1024 * 1024 then
        throw <| IO.userError s!"xcframework zip entry too large: {ename}"
      let dest := extractDir / ename
      if let some par := dest.parent then IO.FS.createDirAll par
      IO.FS.writeBinFile dest (← Ffi.zipExtractEntry zipFile.toString ename)

  -- Locate Info.plist either at `<extractDir>/<name>.xcframework/Info.plist` or `<extractDir>/Info.plist`
  if ← (xcfDir / "Info.plist").pathExists then
    return (xcfDir, actualSha)
  else if ← (extractDir / "Info.plist").pathExists then
    return (extractDir, actualSha)
  else
    -- Search one level deep for `*.xcframework/Info.plist`
    let entries ← extractDir.readDir
    for e in entries do
      if e.fileName.endsWith ".xcframework" then
        if ← (e.path / "Info.plist").pathExists then
          return (e.path, actualSha)
    throw <| IO.userError s!"extracted xcframework archive for '{spec.name}' does not contain Info.plist"

structure StagedXcframework where
  name : String
  origin : String
  sha256 : String
  slice : XcframeworkSlice
  allSliceIds : Array String
  /-- Relative path under `<stageDir>/xcframeworks/` containing the selected slice. -/
  stagedSliceRelDir : String
  /-- `"framework"` or `"static-lib"` -/
  libraryKind : String
  /-- Framework name (without `.framework`) or static library filename (e.g. `libFoo.a`). -/
  libraryName : String
  headersRelDir : Option String := none
  embed : Bool := false
  privacyManifestPath : Option System.FilePath := none
  deriving Repr, Inhabited

/-- Resolve, verify, select the target slice, and stage a single `.xcframework` into `<stageDir>/xcframeworks/<name>/`. -/
def resolveAndStageXcframework
    (pkgRoot : System.FilePath)
    (spec : XcframeworkSpec)
    (target : String)
    (archs : Array String)
    (stageDir : System.FilePath)
    (cacheRoot : System.FilePath)
    (lockfileOpt : Option NativeLockfile)
    (allowNetwork : Bool) : IO StagedXcframework := do
  let (xcfRoot, origin, actualSha) ← match spec.path, spec.url with
    | some relPath, none =>
      if !isSafeRelPath relPath then
        throw <| IO.userError s!"unsafe xcframework path: {relPath}"
      let base ← IO.FS.realPath pkgRoot
      let full ← IO.FS.realPath (pkgRoot / relPath)
      if !full.toString.startsWith (base.toString ++ "/") then
        throw <| IO.userError s!"xcframework path escapes package root: {relPath}"
      if full.toString.endsWith ".zip" then
        let fileSha ← Ffi.sha256File full.toString
        if !spec.sha256.isEmpty && spec.sha256 != fileSha then
          throw <| IO.userError s!"local xcframework zip '{spec.name}' sha256 mismatch: expected {spec.sha256}, got {fileSha}"
        let localSpec := { spec with path := none, url := some ("file://" ++ full.toString), sha256 := fileSha }
        let (dir, sha) ← fetchAndExtractXcframework cacheRoot localSpec false
        pure (dir, relPath, sha)
      else
        if !(← (full / "Info.plist").pathExists) then
          throw <| IO.userError s!"local xcframework '{spec.name}' missing Info.plist at {full}"
        let dirSha ← hashDirectoryDeterministic full
        if !spec.sha256.isEmpty && spec.sha256 != dirSha then
          throw <| IO.userError s!"local xcframework '{spec.name}' directory sha256 mismatch: expected {spec.sha256}, got {dirSha}"
        pure (full, relPath, dirSha)
    | none, some url =>
      let (dir, sha) ← fetchAndExtractXcframework cacheRoot spec allowNetwork
      pure (dir, url, sha)
    | _, _ =>
      throw <| IO.userError s!"xcframework '{spec.name}' must specify exactly one of 'path' or 'url'"

  -- Verify against lockfile if present
  if let some lf := lockfileOpt then
    if let some locked := lf.findXcframework? spec.name then
      if locked.sha256 != actualSha then
        throw <| IO.userError s!"xcframework '{spec.name}' sha256 mismatch against lakeport.native.lock: lockfile={locked.sha256}, actual={actualSha}"

  let plistText ← IO.FS.readFile (xcfRoot / "Info.plist")
  let slices ← match parseXcframeworkInfoPlist plistText with
    | .ok ss => pure ss
    | .error e => throw <| IO.userError s!"xcframework '{spec.name}': {e}"
  let chosen ← match selectXcframeworkSlice spec.name slices target archs with
    | .ok s => pure s
    | .error e => throw <| IO.userError e

  let sliceSrcDir := xcfRoot / chosen.libraryIdentifier
  if !(← sliceSrcDir.pathExists) then
    throw <| IO.userError s!"xcframework '{spec.name}' missing slice directory {sliceSrcDir}"

  let stagedRel := s!"xcframeworks/{spec.name}/{chosen.libraryIdentifier}"
  let stagedAbs := stageDir / stagedRel
  IO.FS.createDirAll stagedAbs
  let walked ← Toolchain.walkTree sliceSrcDir
  for (rel, _) in walked do
    let dst := stagedAbs / rel
    if let some par := dst.parent then IO.FS.createDirAll par
    Toolchain.copyFileVerified (sliceSrcDir / rel) dst

  let isFramework := chosen.libraryPath.endsWith ".framework"
  let libKind := if isFramework then "framework" else "static-lib"
  let libName :=
    if isFramework then
      let fname := (System.FilePath.mk chosen.libraryPath).fileName.getD spec.name
      if fname.endsWith ".framework" then strTake fname (fname.length - 10) else fname
    else
      chosen.libraryPath
  let headersRel := chosen.headersPath.map fun hp => s!"{stagedRel}/{hp}"

  -- Discover any PrivacyInfo.xcprivacy inside the staged slice
  let mut privPath : Option System.FilePath := none
  for (rel, _) in walked do
    if rel.endsWith "PrivacyInfo.xcprivacy" then
      privPath := some (stagedAbs / rel)
      break

  return {
    name := spec.name
    origin := origin
    sha256 := actualSha
    slice := chosen
    allSliceIds := Toolchain.sortByteOrder (slices.map (·.libraryIdentifier))
    stagedSliceRelDir := stagedRel
    libraryKind := libKind
    libraryName := libName
    headersRelDir := headersRel
    embed := spec.embed
    privacyManifestPath := privPath
  }

/-! ## SwiftPM Manifest Generator & Staging -/

structure StagedSwiftPackage where
  spec : SwiftPackageSpec
  /-- Relative path under `<stageDir>/swiftpm-local/<name>` when local, or `none` when remote URL. -/
  stagedLocalRelPath : Option String := none
  pinnedRevision : Option String := none
  deriving Repr, Inhabited

/-- Render a deterministic `Package.swift` for `LakeportSwiftPMDeps` that resolves and compiles
    all declared SwiftPM packages and exposes their requested products. -/
def renderSwiftPmPackageManifest (target : String) (minVersion : String)
    (packages : Array StagedSwiftPackage) : String := Id.run do
  let majorMin := (minVersion.splitOn ".")[0]?.getD (if target == "ios" then "17" else "14")
  let platformDecl :=
    if target == "ios" then s!".iOS(.v{majorMin}), .macOS(.v14)"
    else s!".macOS(.v{majorMin}), .iOS(.v17)"
  let mut depLines : Array String := #[]
  let mut targetDepLines : Array String := #[]
  for sp in packages do
    let depExpr := match sp.stagedLocalRelPath, sp.spec.url with
      | some rel, _ =>
        s!"        .package(path: \"../{rel}\")"
      | none, some url =>
        let validGitRev (s : String) : Bool :=
          s.length == 40 && s.toList.all fun c => ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f')
        let revOpt := (sp.pinnedRevision.filter validGitRev).orElse fun () => sp.spec.revision
        match revOpt, sp.spec.exactVersion, sp.spec.version, sp.spec.branch with
        | some rev, _, _, _ => s!"        .package(url: \"{url}\", revision: \"{rev}\")"
        | none, some exact, _, _ => s!"        .package(url: \"{url}\", exact: \"{exact}\")"
        | none, none, some ver, _ => s!"        .package(url: \"{url}\", from: \"{ver}\")"
        | none, none, none, some br => s!"        .package(url: \"{url}\", branch: \"{br}\")"
        | none, none, none, none => s!"        .package(url: \"{url}\", from: \"1.0.0\")"
      | none, none => ""
    if !depExpr.isEmpty then
      depLines := depLines.push depExpr
    let pkgRef := match sp.stagedLocalRelPath, sp.spec.url with
      | some rel, _ => (System.FilePath.mk rel).fileName.getD sp.spec.name
      | none, some url =>
        let base := (url.splitOn "/").getLast?.getD sp.spec.name
        if base.endsWith ".git" then strTake base (base.length - 4) else base
      | _, _ => sp.spec.name
    for prod in sp.spec.products do
      targetDepLines := targetDepLines.push s!"                .product(name: \"{prod}\", package: \"{pkgRef}\")"

  let depsBlock := ",\n".intercalate depLines.toList
  let tDepsBlock := ",\n".intercalate targetDepLines.toList
  String.intercalate "\n" [
    "// swift-tools-version: 5.9",
    "import PackageDescription",
    "",
    "let package = Package(",
    "    name: \"LakeportSwiftPMDeps\",",
    s!"    platforms: [{platformDecl}],",
    "    products: [",
    "        .library(name: \"LakeportSwiftPMDeps\", type: .static, targets: [\"LakeportSwiftPMDeps\"])",
    "    ],",
    "    dependencies: [",
    depsBlock,
    "    ],",
    "    targets: [",
    "        .target(",
    "            name: \"LakeportSwiftPMDeps\",",
    "            dependencies: [",
    tDepsBlock,
    "            ]",
    "        )",
    "    ]",
    ")",
    ""
  ]

/-- Render the minimal Swift source stub inside `Sources/LakeportSwiftPMDeps/Exports.swift`
    that imports every requested product module so SwiftPM builds all transitive targets. -/
def renderSwiftPmBridgeStub (packages : Array StagedSwiftPackage) : String := Id.run do
  let mut imports : Array String := #[]
  for sp in packages do
    for prod in sp.spec.products do
      if !imports.contains prod then
        imports := imports.push prod
  let lines := imports.toList.map fun p => s!"import {p}"
  String.intercalate "\n" (lines ++ ["", "public enum _LakeportSwiftPMDepsAnchor {}", ""])

/-- Stage local SwiftPM packages and emit `<stageDir>/swiftpm/Package.swift` + bridge source
    whenever `packages` is non-empty. -/
def stageSwiftPmWorkspace
    (pkgsWithRoots : Array (System.FilePath × SwiftPackageSpec))
    (target : String)
    (minVersion : String)
    (stageDir : System.FilePath)
    (lockfileOpt : Option NativeLockfile) : IO (Array StagedSwiftPackage × Option System.FilePath) := do
  if pkgsWithRoots.isEmpty then
    return (#[], none)
  let mut staged : Array StagedSwiftPackage := #[]
  let mut seenNames : Array String := #[]
  for (pkgRoot, spec) in pkgsWithRoots do
    if seenNames.contains spec.name then
      -- Deduplicate identical specs; fail on conflicting specs for the same SwiftPM package name
      if let some prev := staged.find? (fun s => s.spec.name == spec.name) then
        if prev.spec != spec then
          throw <| IO.userError s!"conflicting SwiftPM package declarations for '{spec.name}'"
      continue
    seenNames := seenNames.push spec.name
    let pinnedRev := lockfileOpt.bind fun lf => (lf.findSwiftPackage? spec.name).map (·.revision)
    let localRel ← match spec.path with
      | some relPath =>
        if !isSafeRelPath relPath then
          throw <| IO.userError s!"unsafe SwiftPM local path: {relPath}"
        let base ← IO.FS.realPath pkgRoot
        let full ← IO.FS.realPath (pkgRoot / relPath)
        if !full.toString.startsWith (base.toString ++ "/") then
          throw <| IO.userError s!"SwiftPM local package escapes package root: {relPath}"
        if !(← (full / "Package.swift").pathExists) then
          throw <| IO.userError s!"local SwiftPM package '{spec.name}' missing Package.swift at {full}"
        let relDst := s!"swiftpm-local/{spec.name}"
        let absDst := stageDir / relDst
        IO.FS.createDirAll absDst
        let walked ← Toolchain.walkTree full #[".git", ".build", ".swiftpm"]
        for (rel, h) in walked do
          if h.startsWith "symlink:" then
            throw <| IO.userError s!"SwiftPM local package '{spec.name}' contains unsupported symlink: {rel}"
          let dst := absDst / rel
          if let some par := dst.parent then IO.FS.createDirAll par
          Toolchain.copyFileVerified (full / rel) dst
        pure (some relDst)
      | none => pure none
    staged := staged.push { spec, stagedLocalRelPath := localRel, pinnedRevision := pinnedRev }

  let spmDir := stageDir / "swiftpm"
  let srcDir := spmDir / "Sources/LakeportSwiftPMDeps"
  IO.FS.createDirAll srcDir
  let manifestPath := spmDir / "Package.swift"
  IO.FS.writeFile manifestPath (renderSwiftPmPackageManifest target minVersion staged)
  IO.FS.writeFile (srcDir / "Exports.swift") (renderSwiftPmBridgeStub staged)
  return (staged, some manifestPath)

/-- Parse `Package.resolved` (v2 or v3) produced by `swift package resolve` into `LockedSwiftPackage` entries. -/
def parsePackageResolved (resolvedJsonText : String) (specs : Array SwiftPackageSpec) :
    Except String (Array LockedSwiftPackage) := do
  let j ← Lean.Json.parse resolvedJsonText
  let pins ← match j.getObjVal? "pins" with
    | .ok (.arr xs) => pure xs
    | _ => throw "Package.resolved missing 'pins' array"
  let resolvedSha := Ffi.sha256Str resolvedJsonText
  let mut out : Array LockedSwiftPackage := #[]
  for pin in pins do
    let identity := (pin.getObjValAs? String "identity").toOption.getD ""
    let location := (pin.getObjValAs? String "location").toOption.getD ""
    let state := (pin.getObjVal? "state").toOption.getD (.mkObj [])
    let revision := (state.getObjValAs? String "revision").toOption.getD ""
    let version := (state.getObjValAs? String "version").toOption
    if !identity.isEmpty && !revision.isEmpty then
      let matchingProds := match specs.find? (fun s => s.name.toLower == identity.toLower || s.url == some location) with
        | some sp => sp.products
        | none => #[]
      out := out.push {
        name := identity
        origin := location
        revision := revision
        version := version
        products := matchingProds
        packageResolvedSha256 := some resolvedSha
      }
  return out

/-- Locate a `swift` executable via `LAKEPORT_SWIFT_BIN` or PATH. -/
def findSwiftBinary : IO (Option String) := do
  if let some envBin := ((← IO.getEnv "LAKEPORT_SWIFT_BIN").map strTrim).filter (!·.isEmpty) then
    if ← (System.FilePath.mk envBin).pathExists then
      return some envBin
  let probeCmd := if System.Platform.isWindows then "where" else "which"
  let r ← try IO.Process.output { cmd := probeCmd, args := #["swift"] } catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
  if r.exitCode == 0 then
    let line := strTrim ((r.stdout.splitOn "\n")[0]?.getD "")
    if !line.isEmpty then return some line
  return none

/-- Delegate SwiftPM dependency graph resolution to `swift package resolve`, parsing the resulting
    `Package.resolved`, pinning exact git revisions & `Package.resolved` SHA-256, and verifying
    against any existing entries in `lakeport.native.lock`. -/
def resolveSwiftPmPackages
    (spmDir : System.FilePath)
    (staged : Array StagedSwiftPackage)
    (lockfileOpt : Option NativeLockfile)
    (allowNetwork : Bool)
    (swiftBinOverride : Option String := none) : IO (Array LockedSwiftPackage × Option System.FilePath) := do
  let manifestPath := spmDir / "Package.swift"
  if !(← manifestPath.pathExists) then
    throw <| IO.userError s!"SwiftPM resolver expected generated Package.swift at {manifestPath}"
  let swiftBinOpt ← match swiftBinOverride with
    | some p => pure (some p)
    | none => findSwiftBinary
  let some swiftBin := swiftBinOpt
    | throw <| IO.userError s!"apple.resolver = \"swiftpm\" generated {manifestPath}, but `swift` was not found on PATH (install Xcode/Swift toolchain, set LAKEPORT_SWIFT_BIN, or use apple.resolver = \"builtin\")"

  let resolvedPath := spmDir / "Package.resolved"
  let mut args : Array String := #["package", "resolve"]
  if !allowNetwork && (← resolvedPath.pathExists) then
    args := args.push "--skip-update"

  let res ← IO.Process.output {
    cmd := swiftBin
    args := args
    cwd := some spmDir
  }
  if res.exitCode != 0 then
    throw <| IO.userError s!"`swift package resolve` failed (exit {res.exitCode}) in {spmDir}:\n{res.stderr}\n{res.stdout}"

  let specs := staged.map (·.spec)
  let mut locked : Array LockedSwiftPackage := #[]
  let mut resolvedOpt : Option System.FilePath := none

  if ← resolvedPath.pathExists then
    resolvedOpt := some resolvedPath
    let resolvedText ← IO.FS.readFile resolvedPath
    let parsed ← match parsePackageResolved resolvedText specs with
      | .ok xs => pure xs
      | .error e => throw <| IO.userError s!"failed to parse {resolvedPath}: {e}"
    for entry in parsed do
      if let some lf := lockfileOpt then
        if let some prev := lf.findSwiftPackage? entry.name then
          if !prev.revision.isEmpty && prev.revision != "local" && prev.revision != entry.revision then
            throw <| IO.userError s!"SwiftPM revision mismatch for '{entry.name}': lakeport.native.lock pins {prev.revision}, Package.resolved produced {entry.revision}"
      locked := locked.push entry

  -- Also pin deterministic directory SHA-256 for any local SwiftPM packages not emitted in Package.resolved
  for sp in staged do
    if let some relLocal := sp.stagedLocalRelPath then
      if !locked.any (fun l => l.name.toLower == sp.spec.name.toLower) then
        let localDir := (spmDir.parent.getD spmDir) / relLocal
        let dirSha ← if ← localDir.pathExists then hashDirectoryDeterministic localDir else pure "local"
        if let some lf := lockfileOpt then
          if let some prev := lf.findSwiftPackage? sp.spec.name then
            if !prev.revision.isEmpty && prev.revision != "local" && prev.revision != dirSha then
              throw <| IO.userError s!"local SwiftPM package '{sp.spec.name}' digest mismatch: lakeport.native.lock pins {prev.revision}, staged directory has {dirSha}"
        locked := locked.push {
          name := sp.spec.name
          origin := sp.spec.path.getD sp.spec.name
          revision := dirSha
          version := sp.spec.exactVersion.orElse fun () => sp.spec.version
          products := sp.spec.products
          packageResolvedSha256 := none
        }

  return (locked, resolvedOpt)

end LakeportCli.NativeDeps.AppleResolver
