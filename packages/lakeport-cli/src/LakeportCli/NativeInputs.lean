import LakeportCli.Toolchain
import LakeportCli.NativeDeps.XmlMerge
import LakeportCli.NativeDeps.AppleMerge
import LakeportCli.NativeDeps.Schema
import LakeportCli.NativeDeps.Lockfile
import LakeportCli.NativeDeps.MavenResolver
import LakeportCli.NativeDeps.AppleResolver
import LakeportCli.NativeDeps.DesktopResolver

namespace LakeportCli.NativeInputs

open LakeportCli
open LakeportCli.NativeDeps
open LakeportCli.NativeDeps.XmlMerge
open LakeportCli.NativeDeps.AppleMerge
open LakeportCli.NativeDeps.Schema
open LakeportCli.NativeDeps.Lockfile
open LakeportCli.NativeDeps.MavenResolver
open LakeportCli.NativeDeps.AppleResolver
open LakeportCli.NativeDeps.DesktopResolver

/-- Check the actual linked aapt2 permission dump, including reviewed manifests. -/
def requireAndroidPermissions (required : Array String) (dump : String) : IO Unit := do
  for permission in required do
    if !(dump.splitOn "\n").any (fun line => strTrim line == s!"uses-permission: name='{permission}'") then
      throw <| IO.userError s!"compiled Android manifest is missing required permission '{permission}'"

/-- Package-relative inputs only; canonical containment also rejects symlink escapes. -/
def checkedPath (root : System.FilePath) (rel : String) : IO System.FilePath := do
  if rel.isEmpty || rel.startsWith "/" || (rel.splitOn "/").contains ".." ||
      rel.toList.any (fun c => c == '\\' || c == ':' || c.toNat < 32) then
    throw <| IO.userError s!"unsafe native input path: {rel}"
  let base ← IO.FS.realPath root
  let path ← IO.FS.realPath (root / rel)
  let baseNorm := Toolchain.normPathForCompare base.toString
  let basePfx := if baseNorm.endsWith "/" then baseNorm else baseNorm ++ "/"
  if !(Toolchain.normPathForCompare path.toString).startsWith basePfx then
    throw <| IO.userError s!"native input escapes package: {rel}"
  return path

private def str (j : Lean.Json) (k : String) : IO String :=
  match j.getObjValAs? String k with
  | .ok s => pure s
  | .error e => throw <| IO.userError s!"native input requires {k}: {e}"

/-- An input is an exact file identity, never an implicitly downloaded dependency. -/
def lockedFile (root : System.FilePath) (j : Lean.Json) : IO System.FilePath := do
  let p ← checkedPath root (← str j "path")
  let expected ← str j "sha256"
  if expected.length != 64 || !expected.toList.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')) then
    throw <| IO.userError "native input sha256 must be 64 lowercase hex digits"
  if (← Ffi.sha256File p.toString) != expected then
    throw <| IO.userError s!"native input sha256 mismatch: {p}"
  return p

structure Staged where
  jars : Array System.FilePath := #[]
  resources : Array System.FilePath := #[]
  assets : Array (String × System.FilePath) := #[]
  jni : Array (String × System.FilePath) := #[]
  manifests : Array System.FilePath := #[]
  resourcePackages : Array String := #[]
  receipts : Array Lean.Json := #[]

private def arr (j : Lean.Json) (key : String) : IO (Array Lean.Json) := do
  match j.getObjVal? key with
  | .error _ => return #[]
  | .ok (.arr xs) => return xs
  | _ => throw <| IO.userError s!"native inputs {key} must be an array"

/-- Closed schema: a misspelled or future required field must never disappear. -/
def checkKeys (j : Lean.Json) (keys : Array String) : IO Unit := do
  let .obj obj := j | throw <| IO.userError "native inputs expected object"
  for (k, _) in obj.toArray do
    if !keys.contains k then throw <| IO.userError s!"unsupported native input field: {k}"

/-- Locked closure is supplied explicitly (v1 schema `lakeport.native-inputs/1`).
    No Maven version selection or network fallback.
    Every declared transitive identity must occur at the same version in the union. -/
def stageAndroid (plugins : Array PluginConfig) (work : System.FilePath) : IO Staged := do
  let mut out : Staged := {}
  let mut identities : Array (String × String × String) := #[]
  let mut required : Array String := #[]
  for pl in plugins do
    if let some rel := pl.nativeInputs then
      let config ← checkedPath pl.pkgRoot rel
      let j ← match Lean.Json.parse (← IO.FS.readFile config) with
        | .ok j => pure j
        | .error e => throw <| IO.userError e
      let schema := (j.getObjValAs? String "schema").toOption.getD ""
      if schema != "lakeport.native-inputs/1" then
        if schema == "lakeport.native-deps/2" || schema == "lakeport.native-inputs/2" then
          continue
        throw <| IO.userError "unsupported native input schema"
      checkKeys j #["schema", "android", "ios", "macos"]
      let android := (j.getObjVal? "android").toOption.getD (Lean.Json.mkObj [])
      checkKeys android #["artifacts"]
      for a in (← arr android "artifacts") do
        checkKeys a #["coordinate", "origin", "path", "sha256", "kind", "requires", "manifestPolicy", "resourcePackage"]
        let coordinate ← str a "coordinate"
        let parts := coordinate.splitOn ":"
        if parts.length != 3 || parts.any (fun s => s.isEmpty || s.toList.any (fun c => !(c.isAlphanum || c == '.' || c == '_' || c == '-'))) ||
            coordinate.toLower.endsWith "snapshot" then
          throw <| IO.userError s!"native dependency requires exact group:artifact:version: {coordinate}"
        let key := ":".intercalate (parts.take 2)
        let hash ← str a "sha256"
        if let some (_, old, oldHash) := identities.find? (fun (k, _, _) => k == key) then
          if old != coordinate || oldHash != hash then
            throw <| IO.userError s!"native dependency conflict: {old} vs {coordinate}"
          continue
        let origin ← str a "origin"
        if origin.isEmpty then throw <| IO.userError "native dependency origin is required"
        let file ← lockedFile pl.pkgRoot a
        identities := identities.push (key, coordinate, hash)
        for r in (← arr a "requires") do
          match r.getStr? with
          | .ok s => required := required.push s
          | .error _ => throw <| IO.userError "requires must contain exact coordinate strings"
        out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
          ("plugin", .str pl.id), ("coordinate", .str coordinate), ("origin", .str origin),
          ("sha256", .str hash), ("path", .str file.toString)]) }
        let kind ← str a "kind"
        if kind == "jar" then
          out := { out with jars := out.jars.push file }
        else if kind == "aar" then
          if let .ok rp := a.getObjValAs? String "resourcePackage" then
            if rp.isEmpty || !rp.toList.all (fun c => c.isAlphanum || c == '_' || c == '.') then
              throw <| IO.userError "invalid AAR resourcePackage"
            out := { out with resourcePackages := out.resourcePackages.push rp }
          let dir := work / s!"aar-{identities.size}"
          IO.FS.createDirAll dir
          let mut names : Array String := #[]
          for entry in (← Ffi.zipReadEntries file) do
            let name := entry.name
            if names.contains name then throw <| IO.userError s!"duplicate AAR entry: {name}"
            names := names.push name
            if name.startsWith "/" || (name.splitOn "/").contains ".." ||
                name.toList.any (fun c => c == '\\' || c == ':' || c.toNat < 32) then
              throw <| IO.userError s!"unsafe AAR entry: {name}"
            if name.endsWith "/" then continue
            if entry.uncompSize > 256 * 1024 * 1024 then throw <| IO.userError "AAR entry too large"
            let dest := dir / name
            if let some parent := dest.parent then IO.FS.createDirAll parent
            IO.FS.writeBinFile dest (← Ffi.zipExtractEntry file.toString name)
            if name == "classes.jar" || (name.startsWith "libs/" && name.endsWith ".jar") then
              out := { out with jars := out.jars.push dest }
            else if name.startsWith "res/" then
              if !out.resources.contains (dir / "res") then
                out := { out with resources := out.resources.push (dir / "res") }
            else if name.startsWith "assets/" then
              out := { out with assets := out.assets.push (strDrop name 7, dest) }
            else if name.startsWith "jni/" && name.endsWith ".so" then
              out := { out with jni := out.jni.push ("lib/" ++ strDrop name 4, dest) }
            else if name == "AndroidManifest.xml" then
              -- App supplies a reviewed complete merged manifest; never silently discard library declarations.
              if (a.getObjValAs? String "manifestPolicy").toOption != some "application-reviewed" then
                throw <| IO.userError s!"{coordinate}: AAR manifest requires explicit application-reviewed policy and androidManifest input"
              out := { out with manifests := out.manifests.push dest }
            else if name == "R.txt" || name == "public.txt" || name == "annotations.zip" || name == "lint.jar" ||
                name == "proguard.txt" || name.startsWith "META-INF/" then
              pure ()
            else
              throw <| IO.userError s!"unsupported required AAR input: {name}"
        else
          throw <| IO.userError s!"unsupported native artifact kind: {kind}"
  for r in required do
    if !identities.any (fun (_, c, _) => c == r) then
      throw <| IO.userError s!"missing locked transitive dependency: {r}"
  return out

private def xml (s : String) : String :=
  (((s.replace "&" "&amp;").replace "<" "&lt;").replace ">" "&gt;").replace "\"" "&quot;"

private partial def plistValue (j : Lean.Json) : IO String := do
  match j with
  | .str s => return "<string>" ++ xml s ++ "</string>"
  | .bool true => return "<true/>"
  | .bool false => return "<false/>"
  | .arr xs => return "<array>" ++ "".intercalate (← xs.toList.mapM plistValue) ++ "</array>"
  | _ => throw <| IO.userError "configuration accepts only strings, booleans and arrays"

/-- Deterministic equal-value merging for v1 `lakeport.native-inputs/1`; differing package declarations are errors.
    Signing entitlements are explicit inputs and never inferred from framework linkage. -/
def stageApple (plugins : Array PluginConfig) (target : String)
    (resources : System.FilePath) (plist : System.FilePath) : IO (Array Lean.Json) := do
  let mut info : Array (String × Lean.Json) := #[]
  let mut requiredKeys : Array (String × String) := #[]
  let mut requiredModes : Array (String × String) := #[]
  let mut receipts : Array Lean.Json := #[]
  for pl in plugins do
    if let some rel := pl.nativeInputs then
      let config ← checkedPath pl.pkgRoot rel
      let j ← Toolchain.loadJson config
      let schema := (j.getObjValAs? String "schema").toOption.getD ""
      if schema != "lakeport.native-inputs/1" then
        if schema == "lakeport.native-deps/2" || schema == "lakeport.native-inputs/2" then
          continue
        throw <| IO.userError "unsupported native input schema"
      checkKeys j #["schema", "android", "ios", "macos"]
      let platform := (j.getObjVal? target).toOption.getD (Lean.Json.mkObj [])
      checkKeys platform #["infoPlist", "resources", "entitlements", "requiredInfoPlistKeys", "requiredBackgroundModes"]
      for required in (← arr platform "requiredInfoPlistKeys") do
        let .str key := required | throw <| IO.userError "requiredInfoPlistKeys must contain strings"
        if key.isEmpty then throw <| IO.userError "required Info.plist key must not be empty"
        requiredKeys := requiredKeys.push (pl.id, key)
      for required in (← arr platform "requiredBackgroundModes") do
        let .str mode := required | throw <| IO.userError "requiredBackgroundModes must contain strings"
        if mode.isEmpty then throw <| IO.userError "required background mode must not be empty"
        requiredModes := requiredModes.push (pl.id, mode)
      if let .ok entitlement := platform.getObjVal? "entitlements" then
        checkKeys entitlement #["path", "sha256"]
        let source ← lockedFile pl.pkgRoot entitlement
        let dest := resources / "lakeport-signing.entitlements"
        if ← dest.pathExists then throw <| IO.userError "conflicting signing entitlements"
        IO.FS.createDirAll resources
        Toolchain.copyFileVerified source dest
        receipts := receipts.push entitlement
      if let .ok (.obj fields) := platform.getObjVal? "infoPlist" then
        for (key, value) in fields.toArray do
          if !(#["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSLocationWhenInUseUsageDescription",
              "NSLocationAlwaysAndWhenInUseUsageDescription", "NSPhotoLibraryUsageDescription",
              "NSPhotoLibraryAddUsageDescription", "NSBluetoothAlwaysUsageDescription", "UIBackgroundModes", "LakeportIAPProductIDs"].contains key) then
            throw <| IO.userError s!"unsupported plugin Info.plist key: {key}"
          if key != "UIBackgroundModes" && key != "LakeportIAPProductIDs" then
            match value with
            | .str text => if (strTrim text).isEmpty then throw <| IO.userError s!"empty usage description: {key}"
            | _ => throw <| IO.userError s!"usage description must be string: {key}"
          else
            let .arr modes := value | throw <| IO.userError s!"{key} must be string array"
            for mode in modes do
              let .str text := mode | throw <| IO.userError "background mode must be string"
              if text.isEmpty then throw <| IO.userError "empty background mode"
          if let some (_, old) := info.find? (fun (k, _) => k == key) then
            if old != value then throw <| IO.userError s!"plugin Info.plist conflict: {key}"
          else info := info.push (key, value)
      else if (platform.getObjVal? "infoPlist").isOk then
        throw <| IO.userError "infoPlist must be object"
      for resource in (← arr platform "resources") do
        checkKeys resource #["path", "sha256", "destination"]
        let source ← lockedFile pl.pkgRoot resource
        let destination ← str resource "destination"
        -- Resources are rooted below assets; cannot overwrite executable/plist/signature.
        if destination.isEmpty || destination.startsWith "/" || (destination.splitOn "/").contains ".." ||
            destination.toList.any (fun c => c == '\\' || c == ':' || c.toNat < 32) then
          throw <| IO.userError "unsafe resource destination"
        let dest := resources / destination
        if ← dest.pathExists then throw <| IO.userError s!"native resource conflict: {destination}"
        if let some parent := dest.parent then IO.FS.createDirAll parent
        Toolchain.copyFileVerified source dest
        receipts := receipts.push resource
      receipts := receipts.push (Lean.Json.mkObj [("plugin", .str pl.id),
        ("configuration_sha256", .str (← Ffi.sha256File config.toString))])
  for (plugin, key) in requiredKeys do
    if !info.any (fun (k, _) => k == key) then
      throw <| IO.userError s!"plugin '{plugin}' requires explicit Info.plist input '{key}'"
  for (plugin, mode) in requiredModes do
    let modes := (info.find? (fun (k, _) => k == "UIBackgroundModes")).map (·.2)
    let present := match modes with
      | some (.arr values) => values.contains (.str mode)
      | _ => false
    if !present then
      throw <| IO.userError s!"plugin '{plugin}' requires explicit UIBackgroundModes value '{mode}'"
  let original ← IO.FS.readFile plist
  let mut additions := ""
  for (key, value) in info do
    if (original.splitOn ("<key>" ++ key ++ "</key>")).length > 1 then
      throw <| IO.userError s!"application already owns Info.plist key: {key}"
    additions := additions ++ "<key>" ++ key ++ "</key>" ++ (← plistValue value) ++ "\n"
  let marker := "</dict>"
  -- Insert at outermost dictionary end; nested dictionaries remain untouched.
  let parts := original.splitOn marker
  if parts.length < 2 then throw <| IO.userError "invalid base Info.plist"
  let plistHead := marker.intercalate (parts.take (parts.length - 1))
  IO.FS.writeFile plist (plistHead ++ additions ++ marker ++ parts.getLast!)
  return receipts

/-! ## v2 Unified Native Dependency Pipeline (`lakeport.json` / `lakeport.native-deps/2` + `lakeport.native.lock`) -/

/-- Infer the app project root when callers (e.g. `Build.lean`) pass `appAssetsDir` or `generatedCDir`
    without an explicit `projectRoot` override. -/
def inferProjectRoot (explicitRoot : Option System.FilePath)
    (appAssetsDir : Option System.FilePath)
    (generatedCDir : Option System.FilePath) : Option System.FilePath :=
  match explicitRoot with
  | some r => some r
  | none =>
    match appAssetsDir with
    | some ad =>
      if ad.fileName == some "assets" then ad.parent else none
    | none =>
      match generatedCDir with
      | some gd =>
        let parts := gd.toString.splitOn "/.lakeport/native/"
        if parts.length >= 2 && !(parts[0]!).isEmpty then
          some (System.FilePath.mk parts[0]!)
        else none
      | none => none

private structure LoadedManifestSource where
  label : String
  root : System.FilePath
  isApp : Bool
  manifest : NativeDepsManifest
  configSha256 : String
  deriving Inhabited

private def loadV2Manifests (projectRoot : Option System.FilePath) (plugins : Array PluginConfig) :
    IO (Array LoadedManifestSource) := do
  let mut out : Array LoadedManifestSource := #[]
  -- Plugins first (in deterministic post-order), app last (so app can explicitly override)
  for pl in plugins do
    let cfgOpt : Option System.FilePath ← match pl.nativeInputs with
      | some rel => some <$> checkedPath pl.pkgRoot rel
      | none =>
        let candidate := pl.pkgRoot / "lakeport.json"
        if ← candidate.pathExists then pure (some candidate) else pure none
    if let some cfgPath := cfgOpt then
      let j ← Toolchain.loadJson cfgPath
      let schema := (j.getObjValAs? String "schema").toOption.getD ""
      if schema == "lakeport.native-inputs/1" then
        continue -- handled by strict v1 stager
      let parsed ← match Schema.parseManifest s!"plugin:{pl.id} ({cfgPath})" j with
        | .ok m => pure m
        | .error e => throw <| IO.userError e
      out := out.push {
        label := s!"plugin:{pl.id}"
        root := pl.pkgRoot
        isApp := false
        manifest := parsed
        configSha256 := ← Ffi.sha256File cfgPath.toString
      }
  if let some appRoot := projectRoot then
    let appJson := appRoot / "lakeport.json"
    if ← appJson.pathExists then
      let j ← Toolchain.loadJson appJson
      let parsed ← match Schema.parseManifest s!"app ({appJson})" j with
        | .ok m => pure m
        | .error e => throw <| IO.userError e
      out := out.push {
        label := "app:lakeport.json"
        root := appRoot
        isApp := true
        manifest := parsed
        configSha256 := ← Ffi.sha256File appJson.toString
      }
  return out

private def networkResolutionAllowed (explicitFlag : Bool) : IO Bool := do
  if explicitFlag then return true
  match ← IO.getEnv "LAKEPORT_NATIVE_DEPS_RESOLVE" with
  | some v => return v == "1" || v.toLower == "true"
  | none => return false

private def resolveLockfilePath (projectRoot : Option System.FilePath)
    (sources : Array LoadedManifestSource) : Option System.FilePath :=
  let explicitLock := (sources.reverse.find? fun s => s.manifest.lockfile.isSome).bind fun s =>
    s.manifest.lockfile.map fun rel => s.root / rel
  explicitLock.orElse fun () => projectRoot.map fun r => r / "lakeport.native.lock"

private def resolveCacheOverride (sources : Array LoadedManifestSource) : Option String :=
  (sources.reverse.find? fun s => s.manifest.cacheDir.isSome).bind fun s => s.manifest.cacheDir

/-! ### Android v2 Unified Stager -/

structure AndroidStagedV2 where
  jars : Array System.FilePath := #[]
  resources : Array System.FilePath := #[]
  assets : Array (String × System.FilePath) := #[]
  jni : Array (String × System.FilePath) := #[]
  /-- V1 manifests requiring `application-reviewed` complete manifest policy. -/
  v1ReviewedManifests : Array System.FilePath := #[]
  /-- Manifest fragments (from AARs + declarative `lakeport.json`/plugin manifests) to merge deterministically. -/
  mergeManifestSources : Array ManifestSource := #[]
  placeholders : Array (String × String) := #[]
  resourcePackages : Array String := #[]
  proguardRules : Array (String × String) := #[] -- (sourceLabel, rulesText)
  effectiveMinSdk : Option Nat := none
  effectiveTargetSdk : Option Nat := none
  effectiveAbiFilters : Array String := #[]
  lockfilePath : Option System.FilePath := none
  lockfileDigest : Option String := none
  receipts : Array Lean.Json := #[]
  deriving Inhabited

/-- Stage all Android native dependencies (v1 `native-inputs/1` + v2 `lakeport.json`/plugins Maven/AAR/local +
    `lakeport.native.lock` verification/pinning). -/
def stageAndroidProject
    (projectRoot : Option System.FilePath)
    (plugins : Array PluginConfig)
    (applicationId : String)
    (targetAbis : Array String)
    (work : System.FilePath)
    (allowNetworkFlag : Bool := false) : IO AndroidStagedV2 := do
  -- 1. Preserve strict v1 behavior for any v1 plugin manifests
  let v1 ← stageAndroid plugins (work / "v1")
  let mut out : AndroidStagedV2 := {
    jars := v1.jars
    resources := v1.resources
    assets := v1.assets
    jni := v1.jni
    v1ReviewedManifests := v1.manifests
    resourcePackages := v1.resourcePackages
    receipts := v1.receipts
  }

  -- 2. Load v2 manifests from plugins + app `lakeport.json`
  let sources ← loadV2Manifests projectRoot plugins
  if sources.isEmpty then
    return out

  let cacheRoot ← MavenResolver.defaultCacheRoot (resolveCacheOverride sources)
  let lockPathOpt := resolveLockfilePath projectRoot sources
  let existingLock ← match lockPathOpt with
    | some lp => Lockfile.loadLockfile lp
    | none => pure none
  let allowNet ← networkResolutionAllowed allowNetworkFlag

  let mut allRepos : Array MavenRepository := #[]
  let mut allMavenDeps : Array MavenDepSpec := #[]
  let mut androidResolver : String := "builtin"
  let mut effMinSdk : Option Nat := none
  let mut effTargetSdk : Option Nat := none
  let mut effAbis : Array String := #[]
  let mut aarIdx : Nat := 0
  let mut updatedLock : NativeLockfile := existingLock.getD {}
  let mut lockModified := false

  for src in sources do
    let a := src.manifest.android
    if a.resolver == "gradle" then
      androidResolver := "gradle"
    if let some ms := a.minSdk then
      effMinSdk := some (max ms (effMinSdk.getD 0))
    if let some ts := a.targetSdk then
      effTargetSdk := some ts
    if !a.abiFilters.isEmpty then
      effAbis := a.abiFilters
    for r in a.repositories do
      if !allRepos.any (fun x => x.url == r.url) then
        allRepos := allRepos.push r
    allMavenDeps := allMavenDeps ++ a.maven

    -- Local v2 `.aar` / `.jar` artifacts
    for loc in a.localArtifacts do
      let fullPath ← checkedPath src.root loc.path
      let actualSha ← Ffi.sha256File fullPath.toString
      if actualSha != loc.sha256 then
        throw <| IO.userError s!"{src.label}: local artifact '{loc.coordinate}' sha256 mismatch: expected {loc.sha256}, got {actualSha}"
      let bytes := (← IO.FS.readBinFile fullPath).size
      if loc.kind == "jar" then
        out := { out with jars := out.jars.push fullPath }
        updatedLock := updatedLock.upsertAndroid {
          coordinate := loc.coordinate, packaging := "jar", repository := loc.origin,
          url := loc.path, sha256 := actualSha, sizeBytes := bytes, requires := loc.requires
        }
        lockModified := true
      else
        aarIdx := aarIdx + 1
        let abis := if !effAbis.isEmpty then effAbis else targetAbis
        let unpacked ← MavenResolver.unpackAar fullPath (work / s!"v2-local-aar-{aarIdx}") abis false
        out := {
          out with
          jars := out.jars ++ unpacked.jars
          assets := out.assets ++ unpacked.assets
          jni := out.jni ++ unpacked.jni
        }
        if let some rd := unpacked.resourcesDir then
          out := { out with resources := out.resources.push rd }
        let resPkg := loc.resourcePackage.orElse fun () => unpacked.resourcePackage
        if let some rp := resPkg then
          if !out.resourcePackages.contains rp then
            out := { out with resourcePackages := out.resourcePackages.push rp }
        if let some mPath := unpacked.manifest then
          if loc.manifestPolicy == "application-reviewed" then
            out := { out with v1ReviewedManifests := out.v1ReviewedManifests.push mPath }
          else
            let xmlText ← IO.FS.readFile mPath
            match parseXml xmlText with
            | .ok node =>
              out := { out with mergeManifestSources := out.mergeManifestSources.push {
                label := s!"aar:{loc.coordinate}", xml := node, isApp := false, packageName := resPkg
              } }
            | .error e =>
              throw <| IO.userError s!"failed to parse AAR manifest for {loc.coordinate}: {e}"
        if let some pgPath := unpacked.proguardFile then
          let pgText ← IO.FS.readFile pgPath
          if !(strTrim pgText).isEmpty then
            out := { out with proguardRules := out.proguardRules.push (s!"aar:{loc.coordinate}", pgText) }
        updatedLock := updatedLock.upsertAndroid {
          coordinate := loc.coordinate, packaging := "aar", repository := loc.origin,
          url := loc.path, sha256 := actualSha, sizeBytes := bytes, requires := loc.requires,
          resourcePackage := resPkg, hasManifest := unpacked.manifest.isSome,
          hasResources := unpacked.resourcesDir.isSome, hasAssets := !unpacked.assets.isEmpty,
          hasProguard := unpacked.proguardFile.isSome, jniAbis := unpacked.allJniAbis
        }
        lockModified := true
      out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
        ("source", .str src.label), ("coordinate", .str loc.coordinate),
        ("origin", .str loc.origin), ("kind", .str loc.kind),
        ("sha256", .str actualSha), ("path", .str fullPath.toString)
      ]) }

    -- ProGuard consumer rules declared in manifest
    for pgRel in a.proguardRules do
      let pgPath ← checkedPath src.root pgRel
      let pgText ← IO.FS.readFile pgPath
      out := { out with proguardRules := out.proguardRules.push (s!"{src.label}:{pgRel}", pgText) }

    -- Overlay Android `res/` directories
    for resRel in a.resources do
      let resPath ← checkedPath src.root resRel
      if !(← resPath.isDir) then
        throw <| IO.userError s!"{src.label}: Android resource overlay '{resRel}' is not a directory"
      out := { out with resources := out.resources.push resPath }

    -- Declared Android assets
    for assetDecl in a.assets do
      let assetPath ← checkedPath src.root assetDecl.path
      if let some expected := assetDecl.sha256 then
        let actual ← Ffi.sha256File assetPath.toString
        if actual != expected then
          throw <| IO.userError s!"{src.label}: Android asset '{assetDecl.path}' sha256 mismatch"
      out := { out with assets := out.assets.push (assetDecl.destination, assetPath) }

    -- Declarative AndroidManifest overlay
    if let some mDecl := a.manifest then
      out := { out with placeholders := out.placeholders ++ mDecl.placeholders }
      let fragXml := Schema.androidManifestDeclToXml applicationId mDecl
      out := { out with mergeManifestSources := out.mergeManifestSources.push {
        label := s!"{src.label}:manifest", xml := fragXml, isApp := src.isApp, packageName := some applicationId
      } }
      if let some mfRel := mDecl.manifestFile then
        let mfPath ← checkedPath src.root mfRel
        let mfText ← IO.FS.readFile mfPath
        match parseXml mfText with
        | .ok mfNode =>
          out := { out with mergeManifestSources := out.mergeManifestSources.push {
            label := s!"{src.label}:{mfRel}", xml := mfNode, isApp := src.isApp, packageName := some applicationId
          } }
        | .error e =>
          throw <| IO.userError s!"{src.label}: failed to parse manifestFile '{mfRel}': {e}"

    out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
      ("source", .str src.label), ("schema", .str src.manifest.schema),
      ("config_sha256", .str src.configSha256)
    ]) }

  -- 3. Resolve Maven transitive graph (when declared)
  if !allMavenDeps.isEmpty then
    -- Allow network resolution if explicitly requested OR if no lockfile exists yet (first resolution)
    let resolveNet := allowNet || existingLock.isNone
    let (graph, gradleScriptOpt) ←
      if androidResolver == "gradle" then
        let (g, scriptPath) ← MavenResolver.resolveMavenGraphViaGradle
          allMavenDeps allRepos work cacheRoot existingLock resolveNet
        pure (g, some scriptPath)
      else
        let g ← MavenResolver.resolveMavenGraph allMavenDeps allRepos cacheRoot existingLock resolveNet
        pure (g, none)
    if let some gp := gradleScriptOpt then
      out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
        ("kind", .str "gradle-resolver"),
        ("resolver", .str "gradle"),
        ("buildGradleKts", .str gp.toString),
        ("sha256", .str (← Ffi.sha256File gp.toString))
      ]) }
    let abis := if !effAbis.isEmpty then effAbis else targetAbis
    for locked in graph.lockedArtifacts do
      if locked.packaging == "pom" then
        updatedLock := updatedLock.upsertAndroid locked
        lockModified := true
        continue
      let some (_, localFile) := graph.artifactFiles.find? (fun (c, _) => c == locked.coordinate)
        | throw <| IO.userError s!"internal error: missing resolved file for {locked.coordinate}"
      let mut enriched := locked
      if locked.packaging == "jar" then
        out := { out with jars := out.jars.push localFile }
      else
        aarIdx := aarIdx + 1
        let unpacked ← MavenResolver.unpackAar localFile (work / s!"maven-aar-{aarIdx}") abis false
        out := {
          out with
          jars := out.jars ++ unpacked.jars
          assets := out.assets ++ unpacked.assets
          jni := out.jni ++ unpacked.jni
        }
        if let some rd := unpacked.resourcesDir then
          out := { out with resources := out.resources.push rd }
        if let some rp := unpacked.resourcePackage then
          if !out.resourcePackages.contains rp then
            out := { out with resourcePackages := out.resourcePackages.push rp }
        if let some mPath := unpacked.manifest then
          let xmlText ← IO.FS.readFile mPath
          match parseXml xmlText with
          | .ok node =>
            out := { out with mergeManifestSources := out.mergeManifestSources.push {
              label := s!"maven-aar:{locked.coordinate}", xml := node, isApp := false,
              packageName := unpacked.resourcePackage
            } }
          | .error e =>
            throw <| IO.userError s!"failed to parse AAR manifest for {locked.coordinate}: {e}"
        if let some pgPath := unpacked.proguardFile then
          let pgText ← IO.FS.readFile pgPath
          if !(strTrim pgText).isEmpty then
            out := { out with proguardRules := out.proguardRules.push (s!"maven-aar:{locked.coordinate}", pgText) }
        enriched := {
          locked with
          resourcePackage := unpacked.resourcePackage
          hasManifest := unpacked.manifest.isSome
          hasResources := unpacked.resourcesDir.isSome
          hasAssets := !unpacked.assets.isEmpty
          hasProguard := unpacked.proguardFile.isSome
          jniAbis := unpacked.allJniAbis
        }
      updatedLock := updatedLock.upsertAndroid enriched
      lockModified := true
      out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
        ("source", .str "maven"),
        ("resolver", .str androidResolver),
        ("coordinate", .str enriched.coordinate),
        ("packaging", .str enriched.packaging),
        ("repository", .str enriched.repository),
        ("url", .str enriched.url),
        ("sha256", .str enriched.sha256),
        ("sizeBytes", .num enriched.sizeBytes),
        ("requires", .arr (enriched.requires.map Lean.Json.str))
      ]) }

  -- 4. Persist or verify lockfile deterministically
  let mut digestOpt : Option String := none
  if let some lp := lockPathOpt then
    if lockModified && (!updatedLock.android.isEmpty || !updatedLock.xcframeworks.isEmpty ||
        !updatedLock.swiftPackages.isEmpty || !updatedLock.desktopLibs.isEmpty) then
      Lockfile.saveLockfile lp updatedLock
      digestOpt := some (Lockfile.graphDigest updatedLock)
    else if let some lf := existingLock then
      digestOpt := some (Lockfile.graphDigest lf)

  return {
    out with
    effectiveMinSdk := effMinSdk
    effectiveTargetSdk := effTargetSdk
    effectiveAbiFilters := effAbis
    lockfilePath := lockPathOpt
    lockfileDigest := digestOpt
  }

/-! ### Apple (iOS & macOS) v2 Unified Stager -/

structure AppleStagedV2 where
  extraFrameworks : Array String := #[]
  extraWeakFrameworks : Array String := #[]
  extraLibraries : Array String := #[]
  xcframeworks : Array StagedXcframework := #[]
  swiftPackages : Array StagedSwiftPackage := #[]
  hasSwiftPm : Bool := false
  resourceBundleRelPaths : Array (String × String) := #[] -- (bundleName, relPathUnderStageDir)
  hasEntitlements : Bool := false
  hasPrivacyManifest : Bool := false
  lockfilePath : Option System.FilePath := none
  lockfileDigest : Option String := none
  receipts : Array Lean.Json := #[]
  deriving Inhabited

/-- Stage all Apple (`"ios"` or `"macos"`) native dependencies (v1 + v2 `lakeport.json`/plugins):
    merges `Info.plist`, merges `.entitlements`, aggregates `PrivacyInfo.xcprivacy`,
    resolves & stages `.xcframework` slices, stages SwiftPM `Package.swift` workspace,
    and stages CocoaPods-compatible resource bundles. -/
def stageAppleProject
    (projectRoot : Option System.FilePath)
    (plugins : Array PluginConfig)
    (target : String)
    (minVersion : String)
    (archs : Array String)
    (stageDir : System.FilePath)
    (plistPath : System.FilePath)
    (allowNetworkFlag : Bool := false) : IO AppleStagedV2 := do
  -- 1. Preserve strict v1 behavior for v1 plugin manifests
  let v1Receipts ← stageApple plugins target (stageDir / "assets") plistPath
  let mut out : AppleStagedV2 := {
    hasEntitlements := ← (stageDir / "assets/lakeport-signing.entitlements").pathExists
    receipts := v1Receipts
  }

  -- 2. Load v2 manifests from plugins + app `lakeport.json`
  let sources ← loadV2Manifests projectRoot plugins
  if sources.isEmpty then
    return out

  let cacheRoot ← MavenResolver.defaultCacheRoot (resolveCacheOverride sources)
  let lockPathOpt := resolveLockfilePath projectRoot sources
  let existingLock ← match lockPathOpt with
    | some lp => Lockfile.loadLockfile lp
    | none => pure none
  let allowNet ← networkResolutionAllowed allowNetworkFlag
  let resolveNet := allowNet || existingLock.isNone
  let mut updatedLock : NativeLockfile := existingLock.getD {}
  let mut lockModified := false

  let mut plistOverlays : Array PlistOverlay := #[]
  let mut entitlementOverlays : Array PlistOverlay := #[]
  let mut privacyManifests : Array PrivacyManifest := #[]
  let mut requiredKeys : Array (String × String) := #[]
  let mut requiredModes : Array (String × String) := #[]
  let mut swiftPkgSpecs : Array (System.FilePath × SwiftPackageSpec) := #[]
  let mut appleResolver : String := "builtin"

  -- If v1 already staged an entitlements file, include it as the base overlay for merging
  let entitlementsDst := stageDir / "assets/lakeport-signing.entitlements"
  if ← entitlementsDst.pathExists then
    let txt ← IO.FS.readFile entitlementsDst
    match AppleMerge.parsePlistDict txt with
    | .ok es => entitlementOverlays := entitlementOverlays.push { source := "v1-entitlements", entries := es, isAppOverride := false }
    | .error e => throw <| IO.userError s!"failed to parse v1 entitlements: {e}"

  for src in sources do
    -- Combine shared `apple` section + target-specific (`ios` or `macos`) section
    let platformDecls : Array (String × AppleDepsDecl) :=
      #[(s!"{src.label}.apple", src.manifest.apple),
        (s!"{src.label}.{target}", if target == "ios" then src.manifest.ios else src.manifest.macos)]
    for (subLabel, decl) in platformDecls do
      if decl.resolver == "swiftpm" then
        appleResolver := "swiftpm"
      for fw in decl.frameworks do
        if !out.extraFrameworks.contains fw then
          out := { out with extraFrameworks := out.extraFrameworks.push fw }
      for wfw in decl.weakFrameworks do
        if !out.extraWeakFrameworks.contains wfw then
          out := { out with extraWeakFrameworks := out.extraWeakFrameworks.push wfw }
      for lb in decl.libraries do
        if !out.extraLibraries.contains lb then
          out := { out with extraLibraries := out.extraLibraries.push lb }

      for sp in decl.swiftPackages do
        swiftPkgSpecs := swiftPkgSpecs.push (src.root, sp)

      -- Resolve & stage `.xcframework`s
      for xcf in decl.xcframeworks do
        let stagedXcf ← AppleResolver.resolveAndStageXcframework
          src.root xcf target archs stageDir cacheRoot existingLock resolveNet
        out := { out with xcframeworks := out.xcframeworks.push stagedXcf }
        if let some privPath := stagedXcf.privacyManifestPath then
          let pText ← IO.FS.readFile privPath
          match AppleMerge.parsePlist pText >>= AppleMerge.parsePrivacyManifestPlist with
          | .ok pm => privacyManifests := privacyManifests.push pm
          | .error e => throw <| IO.userError s!"xcframework '{xcf.name}' invalid PrivacyInfo.xcprivacy: {e}"
        updatedLock := updatedLock.upsertXcframework {
          name := stagedXcf.name
          origin := stagedXcf.origin
          sha256 := stagedXcf.sha256
          slices := stagedXcf.allSliceIds
        }
        lockModified := true
        out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
          ("kind", .str "xcframework"),
          ("source", .str subLabel),
          ("name", .str stagedXcf.name),
          ("origin", .str stagedXcf.origin),
          ("sha256", .str stagedXcf.sha256),
          ("selectedSlice", .str stagedXcf.slice.libraryIdentifier),
          ("libraryKind", .str stagedXcf.libraryKind),
          ("libraryName", .str stagedXcf.libraryName),
          ("embed", .bool stagedXcf.embed)
        ]) }

      -- Stage CocoaPods-compatible resource bundles
      for rb in decl.resourceBundles do
        let srcPath ← checkedPath src.root rb.path
        if let some expected := rb.sha256 then
          let actual ← if ← srcPath.isDir then AppleResolver.hashDirectoryDeterministic srcPath
            else Ffi.sha256File srcPath.toString
          if actual != expected then
            throw <| IO.userError s!"{subLabel}: resourceBundle '{rb.name}' sha256 mismatch"
        let bundleDirName := rb.destination.getD (if rb.name.endsWith ".bundle" then rb.name else s!"{rb.name}.bundle")
        let relDst := s!"resource-bundles/{bundleDirName}"
        let absDst := stageDir / relDst
        if ← absDst.pathExists then
          throw <| IO.userError s!"conflicting Apple resource bundle: {bundleDirName}"
        IO.FS.createDirAll absDst
        if ← srcPath.isDir then
          let walked ← Toolchain.walkTree srcPath
          for (rel, h) in walked do
            if h.startsWith "symlink:" then
              throw <| IO.userError s!"{subLabel}: resourceBundle '{rb.name}' contains unsupported symlink '{rel}'"
            let dst := absDst / rel
            if let some par := dst.parent then IO.FS.createDirAll par
            Toolchain.copyFileVerified (srcPath / rel) dst
            if rel.endsWith "PrivacyInfo.xcprivacy" then
              let pText ← IO.FS.readFile dst
              match AppleMerge.parsePlist pText >>= AppleMerge.parsePrivacyManifestPlist with
              | .ok pm => privacyManifests := privacyManifests.push pm
              | .error e => throw <| IO.userError s!"resourceBundle '{rb.name}' invalid PrivacyInfo.xcprivacy: {e}"
        else
          Toolchain.copyFileVerified srcPath (absDst / (srcPath.fileName.getD rb.name))
        out := {
          out with
          resourceBundleRelPaths := out.resourceBundleRelPaths.push (bundleDirName, relDst)
          receipts := out.receipts.push (Lean.Json.mkObj [
            ("kind", .str "resource-bundle"),
            ("source", .str subLabel),
            ("name", .str rb.name),
            ("staged", .str relDst)
          ])
        }

      -- Stage file-level resources into assets/
      for res in decl.resources do
        let srcFile ← checkedPath src.root res.path
        if let some expected := res.sha256 then
          let actual ← Ffi.sha256File srcFile.toString
          if actual != expected then
            throw <| IO.userError s!"{subLabel}: resource '{res.path}' sha256 mismatch"
        let dst := stageDir / "assets" / res.destination
        if ← dst.pathExists then
          throw <| IO.userError s!"native resource conflict: {res.destination}"
        if let some par := dst.parent then IO.FS.createDirAll par
        Toolchain.copyFileVerified srcFile dst

      -- Collect Info.plist overlay & requirements
      if !decl.infoPlist.isEmpty then
        plistOverlays := plistOverlays.push {
          source := subLabel
          entries := decl.infoPlist
          isAppOverride := src.isApp
        }
      for rk in decl.requiredInfoPlistKeys do
        requiredKeys := requiredKeys.push (subLabel, rk)
      for rm in decl.requiredBackgroundModes do
        requiredModes := requiredModes.push (subLabel, rm)

      -- Collect entitlements (file + declarative structured fields)
      if let some ent := decl.entitlements then
        if let some fp := ent.filePath then
          let full ← checkedPath src.root fp
          if let some expected := ent.fileSha256 then
            let actual ← Ffi.sha256File full.toString
            if actual != expected then
              throw <| IO.userError s!"{subLabel}: entitlements file '{fp}' sha256 mismatch"
          let txt ← IO.FS.readFile full
          match AppleMerge.parsePlistDict txt with
          | .ok es => entitlementOverlays := entitlementOverlays.push {
              source := s!"{subLabel}:{fp}", entries := es, isAppOverride := src.isApp
            }
          | .error e => throw <| IO.userError s!"{subLabel}: invalid entitlements plist '{fp}': {e}"
        let structEntries := Schema.appleEntitlementsDeclToEntries ent
        if !structEntries.isEmpty then
          entitlementOverlays := entitlementOverlays.push {
            source := subLabel, entries := structEntries, isAppOverride := src.isApp
          }

      -- Collect PrivacyInfo.xcprivacy declarations
      if let some priv := decl.privacyManifest then
        if let some fp := priv.filePath then
          let full ← checkedPath src.root fp
          if let some expected := priv.fileSha256 then
            let actual ← Ffi.sha256File full.toString
            if actual != expected then
              throw <| IO.userError s!"{subLabel}: privacyManifest '{fp}' sha256 mismatch"
          let txt ← IO.FS.readFile full
          match AppleMerge.parsePlist txt >>= AppleMerge.parsePrivacyManifestPlist with
          | .ok pm => privacyManifests := privacyManifests.push pm
          | .error e => throw <| IO.userError s!"{subLabel}: invalid PrivacyInfo.xcprivacy '{fp}': {e}"
        if let some inlinePm := priv.inlineManifest then
          privacyManifests := privacyManifests.push inlinePm

    out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
      ("source", .str src.label), ("schema", .str src.manifest.schema),
      ("config_sha256", .str src.configSha256)
    ]) }

  -- 3. Stage SwiftPM workspace when SwiftPM dependencies exist
  if !swiftPkgSpecs.isEmpty then
    let (stagedSpm, manifestOpt) ← AppleResolver.stageSwiftPmWorkspace
      swiftPkgSpecs target minVersion stageDir existingLock
    out := { out with swiftPackages := stagedSpm, hasSwiftPm := manifestOpt.isSome }
    if appleResolver == "swiftpm" then
      let spmDir := stageDir / "swiftpm"
      let (resolvedLocked, resolvedPathOpt) ← AppleResolver.resolveSwiftPmPackages
        spmDir stagedSpm existingLock resolveNet
      for entry in resolvedLocked do
        updatedLock := updatedLock.upsertSwiftPackage entry
        lockModified := true
        out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
          ("kind", .str "swiftpm"),
          ("resolver", .str "swiftpm"),
          ("name", .str entry.name),
          ("origin", .str entry.origin),
          ("revision", .str entry.revision),
          ("products", .arr (entry.products.map Lean.Json.str))
        ]) }
      if let some rp := resolvedPathOpt then
        out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
          ("kind", .str "swiftpm-resolved"),
          ("path", .str rp.toString),
          ("sha256", .str (← Ffi.sha256File rp.toString))
        ]) }
    else
      for sp in stagedSpm do
        let origin := sp.spec.url.getD (sp.spec.path.getD sp.spec.name)
        let rev := sp.pinnedRevision.orElse (fun () => sp.spec.revision) |>.getD (sp.spec.exactVersion.getD (sp.spec.version.getD "local"))
        updatedLock := updatedLock.upsertSwiftPackage {
          name := sp.spec.name
          origin := origin
          revision := rev
          version := sp.spec.exactVersion.orElse fun () => sp.spec.version
          products := sp.spec.products
        }
        lockModified := true
        out := { out with receipts := out.receipts.push (Lean.Json.mkObj [
          ("kind", .str "swiftpm"),
          ("resolver", .str "builtin"),
          ("name", .str sp.spec.name),
          ("origin", .str origin),
          ("products", .arr (sp.spec.products.map Lean.Json.str))
        ]) }

  -- 4. Deterministically merge Info.plist
  let basePlistText ← IO.FS.readFile plistPath
  let baseEntries ← match AppleMerge.parsePlistDict basePlistText with
    | .ok es => pure es
    | .error e => throw <| IO.userError s!"failed to parse base Info.plist: {e}"
  let mergedEntries ← match AppleMerge.mergeInfoPlist baseEntries plistOverlays with
    | .ok es => pure es
    | .error e => throw <| IO.userError e

  -- Enforce required Info.plist keys & background modes against the final merged Info.plist
  for (srcLabel, key) in requiredKeys do
    if !mergedEntries.any (fun (k, _) => k == key) then
      throw <| IO.userError s!"'{srcLabel}' requires explicit Info.plist key '{key}'"
  for (srcLabel, mode) in requiredModes do
    let modesVal := (mergedEntries.find? (fun (k, _) => k == "UIBackgroundModes")).map (·.2)
    let present := match modesVal with
      | some (.arr items) => items.any (fun x => x == .str mode)
      | _ => false
    if !present then
      throw <| IO.userError s!"'{srcLabel}' requires explicit UIBackgroundModes value '{mode}'"

  IO.FS.writeFile plistPath (AppleMerge.renderPlistDocument (.dict mergedEntries))

  -- 5. Deterministically merge entitlements
  if !entitlementOverlays.isEmpty then
    let mergedEnts ← match AppleMerge.mergeEntitlements entitlementOverlays with
      | .ok es => pure es
      | .error e => throw <| IO.userError e
    if let some par := entitlementsDst.parent then IO.FS.createDirAll par
    IO.FS.writeFile entitlementsDst (AppleMerge.renderPlistDocument (.dict mergedEnts))
    out := {
      out with
      hasEntitlements := true
      receipts := out.receipts.push (Lean.Json.mkObj [
        ("kind", .str "merged-entitlements"),
        ("keys", .arr (mergedEnts.map fun (k, _) => .str k)),
        ("sha256", .str (← Ffi.sha256File entitlementsDst.toString))
      ])
    }

  -- 6. Deterministically aggregate PrivacyInfo.xcprivacy
  if !privacyManifests.isEmpty then
    let aggregated := AppleMerge.aggregatePrivacyManifests privacyManifests
    let privDst := stageDir / "PrivacyInfo.xcprivacy"
    IO.FS.writeFile privDst (AppleMerge.renderPrivacyManifest aggregated)
    out := {
      out with
      hasPrivacyManifest := true
      receipts := out.receipts.push (Lean.Json.mkObj [
        ("kind", .str "privacy-manifest"),
        ("sources", .num privacyManifests.size),
        ("tracking", .bool aggregated.tracking),
        ("accessedApiTypes", .arr (aggregated.accessedApiTypes.map fun a => .str a.apiType)),
        ("sha256", .str (← Ffi.sha256File privDst.toString))
      ])
    }

  -- 7. Persist/verify lockfile
  let mut digestOpt : Option String := none
  if let some lp := lockPathOpt then
    if lockModified && (!updatedLock.android.isEmpty || !updatedLock.xcframeworks.isEmpty ||
        !updatedLock.swiftPackages.isEmpty || !updatedLock.desktopLibs.isEmpty) then
      Lockfile.saveLockfile lp updatedLock
      digestOpt := some (Lockfile.graphDigest updatedLock)
    else if let some lf := existingLock then
      digestOpt := some (Lockfile.graphDigest lf)

  return { out with lockfilePath := lockPathOpt, lockfileDigest := digestOpt }

/-! ### Desktop (Linux & Windows) v2 Unified Stager -/

def stageDesktopProject
    (projectRoot : Option System.FilePath)
    (plugins : Array PluginConfig)
    (target : String)
    (stageOutDir : System.FilePath) : IO ResolvedDesktopDeps := do
  let sources ← loadV2Manifests projectRoot plugins
  if sources.isEmpty then return {}
  let lockPathOpt := resolveLockfilePath projectRoot sources
  let existingLock ← match lockPathOpt with
    | some lp => Lockfile.loadLockfile lp
    | none => pure none
  let mut decls : Array (String × System.FilePath × DesktopDepsDecl) := #[]
  for src in sources do
    let d := if target == "linux" then src.manifest.linux else src.manifest.windows
    decls := decls.push (src.label, src.root, d)
  let resolved ← DesktopResolver.resolveDesktopDeps target decls stageOutDir existingLock
  if let some lp := lockPathOpt then
    if !resolved.lockedLibs.isEmpty then
      let mut lf := existingLock.getD {}
      for d in resolved.lockedLibs do
        lf := lf.upsertDesktopLib d
      Lockfile.saveLockfile lp lf
  return resolved

end LakeportCli.NativeInputs
