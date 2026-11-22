import Lean.Data.Json
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeDeps.XmlMerge
import LakeportCli.NativeDeps.AppleMerge

namespace LakeportCli.NativeDeps.Schema

open LakeportCli.NativeDeps.XmlMerge
open LakeportCli.NativeDeps.AppleMerge

/-! ## Declarative Native Dependencies Manifest Schema (`lakeport.json` / `lakeport.native-deps/2`) -/

def isValidSha256 (s : String) : Bool :=
  s.length == 64 && s.toList.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')

def isSafeRelPath (rel : String) : Bool :=
  !rel.isEmpty && !rel.startsWith "/" && !(rel.splitOn "/").contains ".." &&
    !rel.toList.any fun c => c == '\\' || c == ':' || c.toNat < 32

def isValidMavenCoordinate (coord : String) : Bool :=
  let parts := coord.splitOn ":"
  parts.length == 3 &&
  parts.all (fun s => !s.isEmpty && s.toList.all fun c => c.isAlphanum || c == '.' || c == '_' || c == '-') &&
  !(coord.toLower.endsWith "-snapshot")

def isValidMavenGroupArtifact (ga : String) : Bool :=
  let parts := ga.splitOn ":"
  parts.length == 2 &&
  parts.all (fun s => !s.isEmpty && s.toList.all fun c => c.isAlphanum || c == '.' || c == '_' || c == '-')

structure MavenRepository where
  name : String
  url : String
  deriving Repr, Inhabited, BEq

def defaultMavenRepositories : Array MavenRepository := #[
  { name := "google", url := "https://dl.google.com/dl/android/maven2" },
  { name := "mavenCentral", url := "https://repo1.maven.org/maven2" }
]

structure MavenDepSpec where
  coordinate : String
  packaging : String := "auto"     -- "auto" | "aar" | "jar" | "pom"
  exclusions : Array String := #[] -- ["group:artifact", ...]
  transitive : Bool := true
  optional : Bool := false
  deriving Repr, Inhabited, BEq

structure LocalAndroidArtifact where
  coordinate : String
  origin : String := "local"
  path : String
  sha256 : String
  kind : String                    -- "aar" | "jar"
  requires : Array String := #[]
  manifestPolicy : String := "merge" -- "merge" | "application-reviewed"
  resourcePackage : Option String := none
  deriving Repr, Inhabited, BEq

structure IntentFilterDecl where
  actions : Array String := #[]
  categories : Array String := #[]
  schemes : Array String := #[]
  hosts : Array String := #[]
  pathPrefixes : Array String := #[]
  mimeTypes : Array String := #[]
  autoVerify : Bool := false
  deriving Repr, Inhabited, BEq

structure AndroidComponentDecl where
  tag : String                     -- "activity" | "service" | "receiver" | "provider"
  name : String
  exported : Option Bool := none
  authorities : Option String := none
  permission : Option String := none
  attributes : Array (String × String) := #[]
  metadata : Array (String × String) := #[]
  intentFilters : Array IntentFilterDecl := #[]
  deriving Repr, Inhabited, BEq

structure AndroidFeatureDecl where
  name : String
  required : Bool := true
  deriving Repr, Inhabited, BEq

structure AndroidManifestDecl where
  permissions : Array String := #[]
  features : Array AndroidFeatureDecl := #[]
  applicationAttributes : Array (String × String) := #[]
  metadata : Array (String × String) := #[]
  components : Array AndroidComponentDecl := #[]
  queriesPackages : Array String := #[]
  queriesSchemes : Array String := #[]
  placeholders : Array (String × String) := #[]
  manifestFile : Option String := none
  deriving Repr, Inhabited, BEq

structure ResourceCopyDecl where
  path : String
  sha256 : Option String := none
  destination : String
  deriving Repr, Inhabited, BEq

structure AndroidDepsDecl where
  resolver : String := "builtin"   -- "builtin" | "gradle"
  minSdk : Option Nat := none
  compileSdk : Option Nat := none
  targetSdk : Option Nat := none
  abiFilters : Array String := #[]
  repositories : Array MavenRepository := #[]
  maven : Array MavenDepSpec := #[]
  localArtifacts : Array LocalAndroidArtifact := #[]
  proguardRules : Array String := #[]
  manifest : Option AndroidManifestDecl := none
  resources : Array String := #[]
  assets : Array ResourceCopyDecl := #[]
  deriving Repr, Inhabited, BEq

structure SwiftPackageSpec where
  name : String
  url : Option String := none
  path : Option String := none
  version : Option String := none
  exactVersion : Option String := none
  branch : Option String := none
  revision : Option String := none
  products : Array String := #[]
  deriving Repr, Inhabited, BEq

structure XcframeworkSpec where
  name : String
  path : Option String := none
  url : Option String := none
  sha256 : String := ""
  embed : Bool := false
  deriving Repr, Inhabited, BEq

structure AppleResourceBundleSpec where
  name : String
  path : String
  sha256 : Option String := none
  destination : Option String := none
  deriving Repr, Inhabited, BEq

structure AppleEntitlementsDecl where
  filePath : Option String := none
  fileSha256 : Option String := none
  appGroups : Array String := #[]
  apsEnvironment : Option String := none
  keychainAccessGroups : Array String := #[]
  associatedDomains : Array String := #[]
  custom : Array (String × PlistValue) := #[]
  deriving Repr, Inhabited

structure ApplePrivacyDecl where
  filePath : Option String := none
  fileSha256 : Option String := none
  inlineManifest : Option PrivacyManifest := none
  deriving Repr, Inhabited

structure AppleDepsDecl where
  resolver : String := "builtin"   -- "builtin" | "swiftpm"
  deploymentTarget : Option String := none
  swiftPackages : Array SwiftPackageSpec := #[]
  xcframeworks : Array XcframeworkSpec := #[]
  frameworks : Array String := #[]
  weakFrameworks : Array String := #[]
  libraries : Array String := #[]
  resourceBundles : Array AppleResourceBundleSpec := #[]
  resources : Array ResourceCopyDecl := #[]
  infoPlist : Array (String × PlistValue) := #[]
  requiredInfoPlistKeys : Array String := #[]
  requiredBackgroundModes : Array String := #[]
  entitlements : Option AppleEntitlementsDecl := none
  privacyManifest : Option ApplePrivacyDecl := none
  deriving Repr, Inhabited

structure PkgConfigSpec where
  name : String
  minVersion : Option String := none
  optional : Bool := false
  deriving Repr, Inhabited, BEq

structure BundledSharedLibSpec where
  path : String
  sha256 : String
  soname : Option String := none
  destination : Option String := none
  deriving Repr, Inhabited, BEq

structure DesktopDepsDecl where
  pkgConfig : Array PkgConfigSpec := #[]
  systemLibs : Array String := #[]
  includeDirs : Array String := #[]
  libDirs : Array String := #[]
  bundledLibs : Array BundledSharedLibSpec := #[]
  resources : Array ResourceCopyDecl := #[]
  deriving Repr, Inhabited, BEq

structure NativeDepsManifest where
  schema : String := "lakeport.native-deps/2"
  cacheDir : Option String := none
  lockfile : Option String := none
  android : AndroidDepsDecl := {}
  apple : AppleDepsDecl := {}
  ios : AppleDepsDecl := {}
  macos : AppleDepsDecl := {}
  linux : DesktopDepsDecl := {}
  windows : DesktopDepsDecl := {}
  deriving Repr, Inhabited

/-! ## Strict Closed-Schema JSON Parsers -/

private def checkAllowedKeys (ctx : String) (j : Lean.Json) (allowed : Array String) : Except String Unit := do
  let .obj obj := j | throw s!"{ctx}: expected JSON object"
  for (k, _) in obj.toArray do
    if !allowed.contains k then
      throw s!"{ctx}: unsupported field '{k}'"

private def reqStr (ctx : String) (j : Lean.Json) (k : String) : Except String String :=
  match j.getObjValAs? String k with
  | .ok s => if s.isEmpty then throw s!"{ctx}.{k}: must not be empty" else pure s
  | .error e => throw s!"{ctx}: missing or invalid string '{k}': {e}"

private def optStr (ctx : String) (j : Lean.Json) (k : String) : Except String (Option String) :=
  match j.getObjVal? k with
  | .error _ => pure none
  | .ok (.str s) => if s.isEmpty then throw s!"{ctx}.{k}: must not be empty" else pure (some s)
  | .ok _ => throw s!"{ctx}.{k}: expected string"

private def optNat (ctx : String) (j : Lean.Json) (k : String) : Except String (Option Nat) :=
  match j.getObjVal? k with
  | .error _ => pure none
  | .ok v =>
    match v.getNat? with
    | .ok n => pure (some n)
    | .error _ => throw s!"{ctx}.{k}: expected non-negative integer"

private def optBool (ctx : String) (j : Lean.Json) (k : String) (dflt : Bool := false) : Except String Bool :=
  match j.getObjVal? k with
  | .error _ => pure dflt
  | .ok (.bool b) => pure b
  | .ok _ => throw s!"{ctx}.{k}: expected boolean"

private def optBoolOpt (ctx : String) (j : Lean.Json) (k : String) : Except String (Option Bool) :=
  match j.getObjVal? k with
  | .error _ => pure none
  | .ok (.bool b) => pure (some b)
  | .ok _ => throw s!"{ctx}.{k}: expected boolean"

private def optArr (ctx : String) (j : Lean.Json) (k : String) : Except String (Array Lean.Json) :=
  match j.getObjVal? k with
  | .error _ => pure #[]
  | .ok (.arr xs) => pure xs
  | .ok _ => throw s!"{ctx}.{k}: expected array"

private def optStrArr (ctx : String) (j : Lean.Json) (k : String) : Except String (Array String) := do
  let xs ← optArr ctx j k
  let mut out : Array String := #[]
  for x in xs do
    match x.getStr? with
    | .ok s => if s.isEmpty then throw s!"{ctx}.{k}: empty string entry" else out := out.push s
    | .error _ => throw s!"{ctx}.{k}: expected array of strings"
  return out

private def optStrMap (ctx : String) (j : Lean.Json) (k : String) : Except String (Array (String × String)) := do
  match j.getObjVal? k with
  | .error _ => return #[]
  | .ok (.obj _) =>
    let pairs := (jsonObjToArray (j.getObjVal? k |>.toOption.getD (.mkObj []))).qsort fun a b =>
      Toolchain.byteLt a.1 b.1
    let mut out : Array (String × String) := #[]
    for (mk, mv) in pairs do
      match mv.getStr? with
      | .ok s => out := out.push (mk, s)
      | .error _ => throw s!"{ctx}.{k}.{mk}: expected string value"
    return out
  | .ok _ => throw s!"{ctx}.{k}: expected string map object"

private def parseMavenRepo (ctx : String) (j : Lean.Json) : Except String MavenRepository := do
  match j with
  | .str url =>
    if !url.startsWith "https://" && !url.startsWith "http://" && !url.startsWith "file://" then
      throw s!"{ctx}: repository URL must start with https://, http://, or file://: '{url}'"
    return { name := url, url }
  | .obj _ =>
    checkAllowedKeys ctx j #["name", "url"]
    let url ← reqStr ctx j "url"
    if !url.startsWith "https://" && !url.startsWith "http://" && !url.startsWith "file://" then
      throw s!"{ctx}.url: must start with https://, http://, or file://: '{url}'"
    let name := (← optStr ctx j "name").getD url
    return { name, url }
  | _ => throw s!"{ctx}: expected repository URL string or object"

private def parseMavenDep (ctx : String) (j : Lean.Json) : Except String MavenDepSpec := do
  match j with
  | .str coord =>
    if !isValidMavenCoordinate coord then
      throw s!"{ctx}: invalid Maven coordinate (expected exact group:artifact:version, no SNAPSHOT): '{coord}'"
    return { coordinate := coord }
  | .obj _ =>
    checkAllowedKeys ctx j #["coordinate", "packaging", "exclusions", "transitive", "optional"]
    let coord ← reqStr ctx j "coordinate"
    if !isValidMavenCoordinate coord then
      throw s!"{ctx}.coordinate: invalid Maven coordinate '{coord}'"
    let packaging := (← optStr ctx j "packaging").getD "auto"
    if !#["auto", "aar", "jar", "pom"].contains packaging then
      throw s!"{ctx}.packaging: unsupported packaging '{packaging}'"
    let exclusions ← optStrArr ctx j "exclusions"
    for ex in exclusions do
      if !isValidMavenGroupArtifact ex then
        throw s!"{ctx}.exclusions: invalid exclusion '{ex}' (expected group:artifact)"
    let transitive ← optBool ctx j "transitive" true
    let optional ← optBool ctx j "optional" false
    return { coordinate := coord, packaging, exclusions, transitive, optional }
  | _ => throw s!"{ctx}: expected Maven coordinate string or object"

private def parseLocalAndroidArtifact (ctx : String) (j : Lean.Json) : Except String LocalAndroidArtifact := do
  checkAllowedKeys ctx j #["coordinate", "origin", "path", "sha256", "kind", "requires", "manifestPolicy", "resourcePackage"]
  let coordinate ← reqStr ctx j "coordinate"
  if !isValidMavenCoordinate coordinate then
    throw s!"{ctx}.coordinate: requires exact group:artifact:version: '{coordinate}'"
  let origin := (← optStr ctx j "origin").getD "local"
  let path ← reqStr ctx j "path"
  if !isSafeRelPath path then
    throw s!"{ctx}.path: unsafe relative path '{path}'"
  let sha256 ← reqStr ctx j "sha256"
  if !isValidSha256 sha256 then
    throw s!"{ctx}.sha256: must be 64 lowercase hex digits"
  let kind ← reqStr ctx j "kind"
  if kind != "aar" && kind != "jar" then
    throw s!"{ctx}.kind: expected 'aar' or 'jar', got '{kind}'"
  let requires ← optStrArr ctx j "requires"
  let manifestPolicy := (← optStr ctx j "manifestPolicy").getD "merge"
  if manifestPolicy != "merge" && manifestPolicy != "application-reviewed" then
    throw s!"{ctx}.manifestPolicy: expected 'merge' or 'application-reviewed'"
  let resourcePackage ← optStr ctx j "resourcePackage"
  return { coordinate, origin, path, sha256, kind, requires, manifestPolicy, resourcePackage }

private def parseIntentFilter (ctx : String) (j : Lean.Json) : Except String IntentFilterDecl := do
  checkAllowedKeys ctx j #["actions", "categories", "schemes", "hosts", "pathPrefixes", "mimeTypes", "autoVerify"]
  let actions ← optStrArr ctx j "actions"
  let categories ← optStrArr ctx j "categories"
  let schemes ← optStrArr ctx j "schemes"
  let hosts ← optStrArr ctx j "hosts"
  let pathPrefixes ← optStrArr ctx j "pathPrefixes"
  let mimeTypes ← optStrArr ctx j "mimeTypes"
  let autoVerify ← optBool ctx j "autoVerify" false
  return { actions, categories, schemes, hosts, pathPrefixes, mimeTypes, autoVerify }

private def parseAndroidComponent (ctx : String) (tag : String) (j : Lean.Json) : Except String AndroidComponentDecl := do
  checkAllowedKeys ctx j #["name", "exported", "authorities", "permission", "attributes", "metadata", "intentFilters"]
  let name ← reqStr ctx j "name"
  let exported ← optBoolOpt ctx j "exported"
  let authorities ← optStr ctx j "authorities"
  let permission ← optStr ctx j "permission"
  let attributes ← optStrMap ctx j "attributes"
  let metadata ← optStrMap ctx j "metadata"
  let rawFilters ← optArr ctx j "intentFilters"
  let mut intentFilters : Array IntentFilterDecl := #[]
  for f in rawFilters do
    intentFilters := intentFilters.push (← parseIntentFilter s!"{ctx}.intentFilters" f)
  return { tag, name, exported, authorities, permission, attributes, metadata, intentFilters }

private def parseAndroidManifestDecl (ctx : String) (j : Lean.Json) : Except String AndroidManifestDecl := do
  checkAllowedKeys ctx j #[
    "permissions", "usesFeatures", "applicationAttributes", "metadata",
    "activities", "services", "receivers", "providers",
    "queriesPackages", "queriesSchemes", "placeholders", "manifestFile"
  ]
  let permissions ← optStrArr ctx j "permissions"
  let rawFeats ← optArr ctx j "usesFeatures"
  let mut features : Array AndroidFeatureDecl := #[]
  for f in rawFeats do
    match f with
    | .str nm => features := features.push { name := nm, required := true }
    | .obj _ =>
      checkAllowedKeys s!"{ctx}.usesFeatures" f #["name", "required"]
      let nm ← reqStr s!"{ctx}.usesFeatures" f "name"
      let req ← optBool s!"{ctx}.usesFeatures" f "required" true
      features := features.push { name := nm, required := req }
    | _ => throw s!"{ctx}.usesFeatures: expected string or object"
  let applicationAttributes ← optStrMap ctx j "applicationAttributes"
  let metadata ← optStrMap ctx j "metadata"
  let mut components : Array AndroidComponentDecl := #[]
  for (field, tag) in #[("activities", "activity"), ("services", "service"),
                        ("receivers", "receiver"), ("providers", "provider")] do
    for item in (← optArr ctx j field) do
      components := components.push (← parseAndroidComponent s!"{ctx}.{field}" tag item)
  let queriesPackages ← optStrArr ctx j "queriesPackages"
  let queriesSchemes ← optStrArr ctx j "queriesSchemes"
  let placeholders ← optStrMap ctx j "placeholders"
  let manifestFile ← optStr ctx j "manifestFile"
  if let some mf := manifestFile then
    if !isSafeRelPath mf then throw s!"{ctx}.manifestFile: unsafe relative path '{mf}'"
  return {
    permissions, features, applicationAttributes, metadata, components,
    queriesPackages, queriesSchemes, placeholders, manifestFile
  }

private def parseResourceCopy (ctx : String) (j : Lean.Json) : Except String ResourceCopyDecl := do
  checkAllowedKeys ctx j #["path", "sha256", "destination"]
  let path ← reqStr ctx j "path"
  if !isSafeRelPath path then throw s!"{ctx}.path: unsafe relative path '{path}'"
  let sha256 ← optStr ctx j "sha256"
  if let some h := sha256 then
    if !isValidSha256 h then throw s!"{ctx}.sha256: must be 64 lowercase hex digits"
  let destination ← reqStr ctx j "destination"
  if !isSafeRelPath destination then throw s!"{ctx}.destination: unsafe destination '{destination}'"
  return { path, sha256, destination }

private def parseAndroidDeps (ctx : String) (j : Lean.Json) : Except String AndroidDepsDecl := do
  checkAllowedKeys ctx j #[
    "resolver", "minSdk", "compileSdk", "targetSdk", "abiFilters",
    "repositories", "maven", "localArtifacts", "artifacts",
    "proguardRules", "manifest", "resources", "assets"
  ]
  let resolver := (← optStr ctx j "resolver").getD "builtin"
  if resolver != "builtin" && resolver != "gradle" then
    throw s!"{ctx}.resolver: expected 'builtin' or 'gradle', got '{resolver}'"
  let minSdk ← optNat ctx j "minSdk"
  let compileSdk ← optNat ctx j "compileSdk"
  let targetSdk ← optNat ctx j "targetSdk"
  let abiFilters ← optStrArr ctx j "abiFilters"
  for abi in abiFilters do
    if !#["arm64-v8a", "x86_64", "armeabi-v7a", "x86"].contains abi then
      throw s!"{ctx}.abiFilters: unsupported ABI '{abi}'"
  let mut repositories : Array MavenRepository := #[]
  for r in (← optArr ctx j "repositories") do
    repositories := repositories.push (← parseMavenRepo s!"{ctx}.repositories" r)
  let mut maven : Array MavenDepSpec := #[]
  for m in (← optArr ctx j "maven") do
    maven := maven.push (← parseMavenDep s!"{ctx}.maven" m)
  let mut localArtifacts : Array LocalAndroidArtifact := #[]
  for a in (← optArr ctx j "localArtifacts") do
    localArtifacts := localArtifacts.push (← parseLocalAndroidArtifact s!"{ctx}.localArtifacts" a)
  for a in (← optArr ctx j "artifacts") do
    localArtifacts := localArtifacts.push (← parseLocalAndroidArtifact s!"{ctx}.artifacts" a)
  let proguardRules ← optStrArr ctx j "proguardRules"
  for p in proguardRules do
    if !isSafeRelPath p then throw s!"{ctx}.proguardRules: unsafe relative path '{p}'"
  let manifest ← match j.getObjVal? "manifest" with
    | .error _ => pure none
    | .ok mj => some <$> parseAndroidManifestDecl s!"{ctx}.manifest" mj
  let resources ← optStrArr ctx j "resources"
  for r in resources do
    if !isSafeRelPath r then throw s!"{ctx}.resources: unsafe relative path '{r}'"
  let mut assets : Array ResourceCopyDecl := #[]
  for a in (← optArr ctx j "assets") do
    assets := assets.push (← parseResourceCopy s!"{ctx}.assets" a)
  return {
    resolver, minSdk, compileSdk, targetSdk, abiFilters, repositories, maven, localArtifacts,
    proguardRules, manifest, resources, assets
  }

private def parseSwiftPackage (ctx : String) (j : Lean.Json) : Except String SwiftPackageSpec := do
  checkAllowedKeys ctx j #["name", "url", "path", "version", "exactVersion", "branch", "revision", "products"]
  let name ← reqStr ctx j "name"
  let url ← optStr ctx j "url"
  let path ← optStr ctx j "path"
  if url.isNone && path.isNone then
    throw s!"{ctx} ({name}): must specify either 'url' or 'path'"
  if url.isSome && path.isSome then
    throw s!"{ctx} ({name}): cannot specify both 'url' and 'path'"
  if let some p := path then
    if !isSafeRelPath p then throw s!"{ctx}.path: unsafe relative path '{p}'"
  let version ← optStr ctx j "version"
  let exactVersion ← optStr ctx j "exactVersion"
  let branch ← optStr ctx j "branch"
  let revision ← optStr ctx j "revision"
  if url.isSome && version.isNone && exactVersion.isNone && branch.isNone && revision.isNone then
    throw s!"{ctx} ({name}): remote SwiftPM package requires version, exactVersion, branch, or revision"
  let products ← optStrArr ctx j "products"
  if products.isEmpty then
    throw s!"{ctx} ({name}): must declare at least one product in 'products'"
  return { name, url, path, version, exactVersion, branch, revision, products }

private def parseXcframework (ctx : String) (j : Lean.Json) : Except String XcframeworkSpec := do
  checkAllowedKeys ctx j #["name", "path", "url", "sha256", "embed"]
  let name ← reqStr ctx j "name"
  let path ← optStr ctx j "path"
  let url ← optStr ctx j "url"
  if path.isNone && url.isNone then
    throw s!"{ctx} ({name}): must specify either 'path' or 'url'"
  if let some p := path then
    if !isSafeRelPath p then throw s!"{ctx}.path: unsafe relative path '{p}'"
  let sha256 := (← optStr ctx j "sha256").getD ""
  if url.isSome && !isValidSha256 sha256 then
    throw s!"{ctx} ({name}): remote xcframework requires 64-hex-char sha256"
  if !sha256.isEmpty && !isValidSha256 sha256 then
    throw s!"{ctx} ({name}).sha256: must be 64 lowercase hex digits"
  let embed ← optBool ctx j "embed" false
  return { name, path, url, sha256, embed }

private def parseAppleResourceBundle (ctx : String) (j : Lean.Json) : Except String AppleResourceBundleSpec := do
  checkAllowedKeys ctx j #["name", "path", "sha256", "destination"]
  let name ← reqStr ctx j "name"
  let path ← reqStr ctx j "path"
  if !isSafeRelPath path then throw s!"{ctx}.path: unsafe relative path '{path}'"
  let sha256 ← optStr ctx j "sha256"
  if let some h := sha256 then
    if !isValidSha256 h then throw s!"{ctx}.sha256: must be 64 lowercase hex digits"
  let destination ← optStr ctx j "destination"
  if let some d := destination then
    if !isSafeRelPath d then throw s!"{ctx}.destination: unsafe relative path '{d}'"
  return { name, path, sha256, destination }

private def parseAppleEntitlements (ctx : String) (j : Lean.Json) : Except String AppleEntitlementsDecl := do
  checkAllowedKeys ctx j #["path", "sha256", "appGroups", "apsEnvironment", "keychainAccessGroups", "associatedDomains", "custom"]
  let filePath ← optStr ctx j "path"
  let fileSha256 ← optStr ctx j "sha256"
  if let some p := filePath then
    if !isSafeRelPath p then throw s!"{ctx}.path: unsafe relative path '{p}'"
  if let some h := fileSha256 then
    if !isValidSha256 h then throw s!"{ctx}.sha256: must be 64 lowercase hex digits"
  let appGroups ← optStrArr ctx j "appGroups"
  let apsEnvironment ← optStr ctx j "apsEnvironment"
  if let some env := apsEnvironment then
    if env != "development" && env != "production" then
      throw s!"{ctx}.apsEnvironment: expected 'development' or 'production', got '{env}'"
  let keychainAccessGroups ← optStrArr ctx j "keychainAccessGroups"
  let associatedDomains ← optStrArr ctx j "associatedDomains"
  let mut custom : Array (String × PlistValue) := #[]
  if let .ok cj := j.getObjVal? "custom" then
    match ← jsonToPlistValue cj with
    | .dict es => custom := es
    | _ => throw s!"{ctx}.custom: expected JSON object"
  return { filePath, fileSha256, appGroups, apsEnvironment, keychainAccessGroups, associatedDomains, custom }

private def parseApplePrivacy (ctx : String) (j : Lean.Json) : Except String ApplePrivacyDecl := do
  checkAllowedKeys ctx j #["path", "sha256", "tracking", "trackingDomains", "collectedDataTypes", "accessedApiTypes"]
  let filePath ← optStr ctx j "path"
  let fileSha256 ← optStr ctx j "sha256"
  if let some p := filePath then
    if !isSafeRelPath p then throw s!"{ctx}.path: unsafe relative path '{p}'"
  if let some h := fileSha256 then
    if !isValidSha256 h then throw s!"{ctx}.sha256: must be 64 lowercase hex digits"
  let hasInline := (j.getObjVal? "tracking").isOk || (j.getObjVal? "trackingDomains").isOk ||
    (j.getObjVal? "collectedDataTypes").isOk || (j.getObjVal? "accessedApiTypes").isOk
  let inlineManifest ← if !hasInline then pure none else do
    let tracking ← optBool ctx j "tracking" false
    let trackingDomains ← optStrArr ctx j "trackingDomains"
    let mut collected : Array PrivacyCollectedDataEntry := #[]
    for c in (← optArr ctx j "collectedDataTypes") do
      checkAllowedKeys s!"{ctx}.collectedDataTypes" c #["type", "linked", "tracking", "purposes"]
      let dataType ← reqStr s!"{ctx}.collectedDataTypes" c "type"
      let linked ← optBool s!"{ctx}.collectedDataTypes" c "linked" false
      let cTrack ← optBool s!"{ctx}.collectedDataTypes" c "tracking" false
      let purposes ← optStrArr s!"{ctx}.collectedDataTypes" c "purposes"
      collected := collected.push { dataType, linked, tracking := cTrack, purposes }
    let mut apis : Array PrivacyApiEntry := #[]
    for a in (← optArr ctx j "accessedApiTypes") do
      checkAllowedKeys s!"{ctx}.accessedApiTypes" a #["type", "reasons"]
      let apiType ← reqStr s!"{ctx}.accessedApiTypes" a "type"
      let reasons ← optStrArr s!"{ctx}.accessedApiTypes" a "reasons"
      apis := apis.push { apiType, reasons }
    pure (some { tracking, trackingDomains, collectedDataTypes := collected, accessedApiTypes := apis })
  return { filePath, fileSha256, inlineManifest }

private def parseAppleDeps (ctx : String) (j : Lean.Json) : Except String AppleDepsDecl := do
  checkAllowedKeys ctx j #[
    "resolver", "deploymentTarget", "swiftPackages", "xcframeworks",
    "frameworks", "weakFrameworks", "libraries",
    "resourceBundles", "resources", "infoPlist",
    "requiredInfoPlistKeys", "requiredBackgroundModes",
    "entitlements", "privacyManifest"
  ]
  let resolver := (← optStr ctx j "resolver").getD "builtin"
  if resolver != "builtin" && resolver != "swiftpm" then
    throw s!"{ctx}.resolver: expected 'builtin' or 'swiftpm', got '{resolver}'"
  let deploymentTarget ← optStr ctx j "deploymentTarget"
  let mut swiftPackages : Array SwiftPackageSpec := #[]
  for sp in (← optArr ctx j "swiftPackages") do
    swiftPackages := swiftPackages.push (← parseSwiftPackage s!"{ctx}.swiftPackages" sp)
  let mut xcframeworks : Array XcframeworkSpec := #[]
  for xf in (← optArr ctx j "xcframeworks") do
    xcframeworks := xcframeworks.push (← parseXcframework s!"{ctx}.xcframeworks" xf)
  let frameworks ← optStrArr ctx j "frameworks"
  let weakFrameworks ← optStrArr ctx j "weakFrameworks"
  let libraries ← optStrArr ctx j "libraries"
  let mut resourceBundles : Array AppleResourceBundleSpec := #[]
  for rb in (← optArr ctx j "resourceBundles") do
    resourceBundles := resourceBundles.push (← parseAppleResourceBundle s!"{ctx}.resourceBundles" rb)
  let mut resources : Array ResourceCopyDecl := #[]
  for r in (← optArr ctx j "resources") do
    resources := resources.push (← parseResourceCopy s!"{ctx}.resources" r)
  let infoPlist ← match j.getObjVal? "infoPlist" with
    | .error _ => pure #[]
    | .ok ip =>
      match ← jsonToPlistValue ip with
      | .dict es => pure es
      | _ => throw s!"{ctx}.infoPlist: expected JSON object"
  let requiredInfoPlistKeys ← optStrArr ctx j "requiredInfoPlistKeys"
  let requiredBackgroundModes ← optStrArr ctx j "requiredBackgroundModes"
  let entitlements ← match j.getObjVal? "entitlements" with
    | .error _ => pure none
    | .ok ej => some <$> parseAppleEntitlements s!"{ctx}.entitlements" ej
  let privacyManifest ← match j.getObjVal? "privacyManifest" with
    | .error _ => pure none
    | .ok pj => some <$> parseApplePrivacy s!"{ctx}.privacyManifest" pj
  return {
    resolver, deploymentTarget, swiftPackages, xcframeworks, frameworks, weakFrameworks, libraries,
    resourceBundles, resources, infoPlist, requiredInfoPlistKeys, requiredBackgroundModes,
    entitlements, privacyManifest
  }

private def parsePkgConfig (ctx : String) (j : Lean.Json) : Except String PkgConfigSpec := do
  match j with
  | .str name =>
    if name.isEmpty then throw s!"{ctx}: pkg-config name must not be empty"
    return { name }
  | .obj _ =>
    checkAllowedKeys ctx j #["name", "minVersion", "optional"]
    let name ← reqStr ctx j "name"
    let minVersion ← optStr ctx j "minVersion"
    let optional ← optBool ctx j "optional" false
    return { name, minVersion, optional }
  | _ => throw s!"{ctx}: expected pkg-config string or object"

private def parseBundledLib (ctx : String) (j : Lean.Json) : Except String BundledSharedLibSpec := do
  checkAllowedKeys ctx j #["path", "sha256", "soname", "destination"]
  let path ← reqStr ctx j "path"
  if !isSafeRelPath path then throw s!"{ctx}.path: unsafe relative path '{path}'"
  let sha256 ← reqStr ctx j "sha256"
  if !isValidSha256 sha256 then throw s!"{ctx}.sha256: must be 64 lowercase hex digits"
  let soname ← optStr ctx j "soname"
  let destination ← optStr ctx j "destination"
  if let some d := destination then
    if !isSafeRelPath d then throw s!"{ctx}.destination: unsafe destination '{d}'"
  return { path, sha256, soname, destination }

private def parseDesktopDeps (ctx : String) (j : Lean.Json) : Except String DesktopDepsDecl := do
  checkAllowedKeys ctx j #["pkgConfig", "systemLibs", "includeDirs", "libDirs", "bundledLibs", "resources"]
  let mut pkgConfig : Array PkgConfigSpec := #[]
  for pc in (← optArr ctx j "pkgConfig") do
    pkgConfig := pkgConfig.push (← parsePkgConfig s!"{ctx}.pkgConfig" pc)
  let systemLibs ← optStrArr ctx j "systemLibs"
  let includeDirs ← optStrArr ctx j "includeDirs"
  for d in includeDirs do
    if !isSafeRelPath d then throw s!"{ctx}.includeDirs: unsafe relative path '{d}'"
  let libDirs ← optStrArr ctx j "libDirs"
  for d in libDirs do
    if !isSafeRelPath d then throw s!"{ctx}.libDirs: unsafe relative path '{d}'"
  let mut bundledLibs : Array BundledSharedLibSpec := #[]
  for bl in (← optArr ctx j "bundledLibs") do
    bundledLibs := bundledLibs.push (← parseBundledLib s!"{ctx}.bundledLibs" bl)
  let mut resources : Array ResourceCopyDecl := #[]
  for r in (← optArr ctx j "resources") do
    resources := resources.push (← parseResourceCopy s!"{ctx}.resources" r)
  return { pkgConfig, systemLibs, includeDirs, libDirs, bundledLibs, resources }

/-- Parse a `lakeport.json` or v2 `nativeInputs` manifest into `NativeDepsManifest`.
    Supports both top-level `lakeport.native-deps/2` (`lakeport.native-inputs/2`) documents
    and app `lakeport.json` documents wrapping a `"nativeDependencies"` section. -/
def parseManifest (ctx : String) (j : Lean.Json) : Except String NativeDepsManifest := do
  -- Support wrapper object `{ ..., "nativeDependencies": { ... } }` inside `lakeport.json`
  let body := match j.getObjVal? "nativeDependencies" with
    | .ok inner => inner
    | .error _ => j
  checkAllowedKeys ctx body #["schema", "cacheDir", "lockfile", "android", "apple", "ios", "macos", "linux", "windows"]
  let schema := (← optStr ctx body "schema").getD "lakeport.native-deps/2"
  if schema != "lakeport.native-deps/2" && schema != "lakeport.native-inputs/2" && schema != "lakeport.native-inputs/1" then
    throw s!"{ctx}: unsupported native dependencies schema '{schema}'"
  let cacheDir ← optStr ctx body "cacheDir"
  let lockfile ← optStr ctx body "lockfile"
  if let some lf := lockfile then
    if !isSafeRelPath lf then throw s!"{ctx}.lockfile: unsafe relative path '{lf}'"
  let android ← match body.getObjVal? "android" with
    | .error _ => pure {}
    | .ok aj => parseAndroidDeps s!"{ctx}.android" aj
  let apple ← match body.getObjVal? "apple" with
    | .error _ => pure {}
    | .ok aj => parseAppleDeps s!"{ctx}.apple" aj
  let ios ← match body.getObjVal? "ios" with
    | .error _ => pure {}
    | .ok ij => parseAppleDeps s!"{ctx}.ios" ij
  let macos ← match body.getObjVal? "macos" with
    | .error _ => pure {}
    | .ok mj => parseAppleDeps s!"{ctx}.macos" mj
  let linux ← match body.getObjVal? "linux" with
    | .error _ => pure {}
    | .ok lj => parseDesktopDeps s!"{ctx}.linux" lj
  let windows ← match body.getObjVal? "windows" with
    | .error _ => pure {}
    | .ok wj => parseDesktopDeps s!"{ctx}.windows" wj
  return { schema, cacheDir, lockfile, android, apple, ios, macos, linux, windows }

/-- Render a declarative `AndroidManifestDecl` into an `XmlNode` `<manifest>` fragment
    ready to feed into `XmlMerge.mergeAndroidManifests`. -/
def androidManifestDeclToXml (applicationId : String) (decl : AndroidManifestDecl) : XmlNode := Id.run do
  let mut rootChildren : Array XmlNode := #[]
  for p in decl.permissions do
    rootChildren := rootChildren.push (.elem "uses-permission" #[{ name := "android:name", value := p }] #[])
  for f in decl.features do
    rootChildren := rootChildren.push (.elem "uses-feature" #[
      { name := "android:name", value := f.name },
      { name := "android:required", value := if f.required then "true" else "false" }
    ] #[])
  if !decl.queriesPackages.isEmpty || !decl.queriesSchemes.isEmpty then
    let mut qChildren : Array XmlNode := #[]
    for pkg in decl.queriesPackages do
      qChildren := qChildren.push (.elem "package" #[{ name := "android:name", value := pkg }] #[])
    for sch in decl.queriesSchemes do
      qChildren := qChildren.push (.elem "intent" #[] #[
        .elem "action" #[{ name := "android:name", value := "android.intent.action.VIEW" }] #[],
        .elem "data" #[{ name := "android:scheme", value := sch }] #[]
      ])
    rootChildren := rootChildren.push (.elem "queries" #[] qChildren)

  let mut appAttrs : Array XmlAttr := #[]
  for (k, v) in decl.applicationAttributes do
    let attrName := if k.contains ':' then k else "android:" ++ k
    appAttrs := appAttrs.push { name := attrName, value := v }

  let mut appChildren : Array XmlNode := #[]
  for (k, v) in decl.metadata do
    appChildren := appChildren.push (.elem "meta-data" #[
      { name := "android:name", value := k },
      { name := "android:value", value := v }
    ] #[])
  for comp in decl.components do
    let mut cAttrs : Array XmlAttr := #[{ name := "android:name", value := comp.name }]
    if let some exp := comp.exported then
      cAttrs := cAttrs.push { name := "android:exported", value := if exp then "true" else "false" }
    if let some auth := comp.authorities then
      cAttrs := cAttrs.push { name := "android:authorities", value := auth }
    if let some perm := comp.permission then
      cAttrs := cAttrs.push { name := "android:permission", value := perm }
    for (k, v) in comp.attributes do
      let attrName := if k.contains ':' then k else "android:" ++ k
      cAttrs := cAttrs.push { name := attrName, value := v }
    let mut cChildren : Array XmlNode := #[]
    for (mk, mv) in comp.metadata do
      cChildren := cChildren.push (.elem "meta-data" #[
        { name := "android:name", value := mk },
        { name := "android:value", value := mv }
      ] #[])
    for flt in comp.intentFilters do
      let mut fAttrs : Array XmlAttr := #[]
      if flt.autoVerify then
        fAttrs := fAttrs.push { name := "android:autoVerify", value := "true" }
      let mut fChildren : Array XmlNode := #[]
      for a in flt.actions do
        fChildren := fChildren.push (.elem "action" #[{ name := "android:name", value := a }] #[])
      for c in flt.categories do
        fChildren := fChildren.push (.elem "category" #[{ name := "android:name", value := c }] #[])
      for s in flt.schemes do
        if flt.hosts.isEmpty then
          fChildren := fChildren.push (.elem "data" #[{ name := "android:scheme", value := s }] #[])
        else
          for h in flt.hosts do
            if flt.pathPrefixes.isEmpty then
              fChildren := fChildren.push (.elem "data" #[
                { name := "android:scheme", value := s },
                { name := "android:host", value := h }
              ] #[])
            else
              for pp in flt.pathPrefixes do
                fChildren := fChildren.push (.elem "data" #[
                  { name := "android:scheme", value := s },
                  { name := "android:host", value := h },
                  { name := "android:pathPrefix", value := pp }
                ] #[])
      for mt in flt.mimeTypes do
        fChildren := fChildren.push (.elem "data" #[{ name := "android:mimeType", value := mt }] #[])
      cChildren := cChildren.push (.elem "intent-filter" fAttrs fChildren)
    appChildren := appChildren.push (.elem comp.tag cAttrs cChildren)

  rootChildren := rootChildren.push (.elem "application" appAttrs appChildren)
  return .elem "manifest" #[
    { name := "xmlns:android", value := "http://schemas.android.com/apk/res/android" },
    { name := "package", value := applicationId }
  ] rootChildren

/-- Convert structured `AppleEntitlementsDecl` fields (excluding external file) into plist entries. -/
def appleEntitlementsDeclToEntries (decl : AppleEntitlementsDecl) : Array (String × PlistValue) := Id.run do
  let mut out : Array (String × PlistValue) := #[]
  if !decl.appGroups.isEmpty then
    out := out.push ("com.apple.security.application-groups", .arr (decl.appGroups.map PlistValue.str))
  if let some aps := decl.apsEnvironment then
    out := out.push ("aps-environment", .str aps)
  if !decl.keychainAccessGroups.isEmpty then
    out := out.push ("keychain-access-groups", .arr (decl.keychainAccessGroups.map PlistValue.str))
  if !decl.associatedDomains.isEmpty then
    out := out.push ("com.apple.developer.associated-domains", .arr (decl.associatedDomains.map PlistValue.str))
  for (k, v) in decl.custom do
    out := PlistValue.setKey out k v
  return out

end LakeportCli.NativeDeps.Schema
