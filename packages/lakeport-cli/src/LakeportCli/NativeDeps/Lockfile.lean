import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeDeps.Schema

namespace LakeportCli.NativeDeps.Lockfile

open LakeportCli.NativeDeps.Schema

/-! ## Deterministic Native Dependencies Lockfile (`lakeport.native.lock`, schema `lakeport.native-lock/1`) -/

structure LockedAndroidArtifact where
  coordinate : String
  packaging : String            -- "aar" | "jar" | "pom"
  repository : String
  url : String
  sha256 : String
  pomSha256 : Option String := none
  sizeBytes : Nat := 0
  requires : Array String := #[]
  resourcePackage : Option String := none
  hasManifest : Bool := false
  hasResources : Bool := false
  hasAssets : Bool := false
  hasProguard : Bool := false
  jniAbis : Array String := #[]
  deriving Repr, Inhabited, BEq

structure LockedSwiftPackage where
  name : String
  origin : String               -- git URL or local path
  revision : String             -- commit SHA or local tree hash
  version : Option String := none
  products : Array String := #[]
  packageResolvedSha256 : Option String := none
  deriving Repr, Inhabited, BEq

structure LockedXcframework where
  name : String
  origin : String               -- URL or local path
  sha256 : String
  slices : Array String := #[]
  deriving Repr, Inhabited, BEq

structure LockedDesktopLib where
  platform : String             -- "linux" | "windows"
  name : String
  path : String
  sha256 : String
  deriving Repr, Inhabited, BEq

structure NativeLockfile where
  schema : String := "lakeport.native-lock/1"
  android : Array LockedAndroidArtifact := #[]
  swiftPackages : Array LockedSwiftPackage := #[]
  xcframeworks : Array LockedXcframework := #[]
  desktopLibs : Array LockedDesktopLib := #[]
  deriving Repr, Inhabited, BEq

def mavenGroupArtifact (coord : String) : String :=
  ":".intercalate ((coord.splitOn ":").take 2)

/-- Canonicalize a lockfile by deterministically byte-sorting all collections and inner arrays. -/
def canonicalize (lf : NativeLockfile) : NativeLockfile :=
  let android := (lf.android.map fun a => {
    a with
    requires := Toolchain.sortByteOrder a.requires
    jniAbis := Toolchain.sortByteOrder a.jniAbis
  }).qsort fun a b => Toolchain.byteLt a.coordinate b.coordinate
  let swiftPackages := (lf.swiftPackages.map fun s => {
    s with
    products := Toolchain.sortByteOrder s.products
  }).qsort fun a b => Toolchain.byteLt a.name b.name
  let xcframeworks := (lf.xcframeworks.map fun x => {
    x with
    slices := Toolchain.sortByteOrder x.slices
  }).qsort fun a b => Toolchain.byteLt a.name b.name
  let desktopLibs := lf.desktopLibs.qsort fun a b =>
    if a.platform == b.platform then Toolchain.byteLt a.name b.name
    else Toolchain.byteLt a.platform b.platform
  { schema := "lakeport.native-lock/1", android, swiftPackages, xcframeworks, desktopLibs }

def toJson (lf : NativeLockfile) : Lean.Json :=
  let c := canonicalize lf
  let androidJson := c.android.map fun a => Id.run do
    let mut fields : Array (String × Lean.Json) := #[
      ("coordinate", .str a.coordinate),
      ("packaging", .str a.packaging),
      ("repository", .str a.repository),
      ("url", .str a.url),
      ("sha256", .str a.sha256),
      ("sizeBytes", .num a.sizeBytes),
      ("requires", .arr (a.requires.map Lean.Json.str)),
      ("hasManifest", .bool a.hasManifest),
      ("hasResources", .bool a.hasResources),
      ("hasAssets", .bool a.hasAssets),
      ("hasProguard", .bool a.hasProguard),
      ("jniAbis", .arr (a.jniAbis.map Lean.Json.str))
    ]
    if let some ps := a.pomSha256 then
      fields := fields.push ("pomSha256", .str ps)
    if let some rp := a.resourcePackage then
      fields := fields.push ("resourcePackage", .str rp)
    Lean.Json.mkObj fields.toList
  let swiftJson := c.swiftPackages.map fun s => Id.run do
    let mut fields : Array (String × Lean.Json) := #[
      ("name", .str s.name),
      ("origin", .str s.origin),
      ("revision", .str s.revision),
      ("products", .arr (s.products.map Lean.Json.str))
    ]
    if let some v := s.version then
      fields := fields.push ("version", .str v)
    if let some h := s.packageResolvedSha256 then
      fields := fields.push ("packageResolvedSha256", .str h)
    Lean.Json.mkObj fields.toList
  let xcfJson := c.xcframeworks.map fun x =>
    Lean.Json.mkObj [
      ("name", .str x.name),
      ("origin", .str x.origin),
      ("sha256", .str x.sha256),
      ("slices", .arr (x.slices.map Lean.Json.str))
    ]
  let deskJson := c.desktopLibs.map fun d =>
    Lean.Json.mkObj [
      ("platform", .str d.platform),
      ("name", .str d.name),
      ("path", .str d.path),
      ("sha256", .str d.sha256)
    ]
  Lean.Json.mkObj [
    ("schema", .str c.schema),
    ("android", .arr androidJson),
    ("apple", Lean.Json.mkObj [
      ("swiftPackages", .arr swiftJson),
      ("xcframeworks", .arr xcfJson)
    ]),
    ("desktop", Lean.Json.mkObj [
      ("bundledLibs", .arr deskJson)
    ])
  ]

/-- Deterministic canonical JSON text for `lakeport.native.lock`. -/
def renderCanonical (lf : NativeLockfile) : String :=
  (toJson lf).pretty 2 ++ "\n"

/-- Compute a deterministic SHA-256 digest of the canonicalized lockfile graph. -/
def graphDigest (lf : NativeLockfile) : String :=
  Ffi.sha256Str (renderCanonical lf)

private def reqStr (ctx : String) (j : Lean.Json) (k : String) : Except String String :=
  match j.getObjValAs? String k with
  | .ok s => pure s
  | .error e => throw s!"{ctx}: missing string '{k}': {e}"

private def optStr (j : Lean.Json) (k : String) : Option String :=
  (j.getObjValAs? String k).toOption

private def optStrArr (j : Lean.Json) (k : String) : Array String :=
  match j.getObjVal? k with
  | .ok (.arr xs) => xs.filterMap fun x => x.getStr?.toOption
  | _ => #[]

def fromJson (j : Lean.Json) : Except String NativeLockfile := do
  let schema ← reqStr "lakeport.native.lock" j "schema"
  if schema != "lakeport.native-lock/1" then
    throw s!"unsupported lockfile schema: '{schema}'"
  let mut android : Array LockedAndroidArtifact := #[]
  if let .ok (.arr xs) := j.getObjVal? "android" then
    for a in xs do
      let coordinate ← reqStr "lock.android" a "coordinate"
      let packaging ← reqStr "lock.android" a "packaging"
      let repository ← reqStr "lock.android" a "repository"
      let url ← reqStr "lock.android" a "url"
      let sha256 ← reqStr "lock.android" a "sha256"
      let sizeBytes := (a.getObjValAs? Nat "sizeBytes").toOption.getD 0
      let requires := optStrArr a "requires"
      let pomSha256 := optStr a "pomSha256"
      let resourcePackage := optStr a "resourcePackage"
      let hasManifest := (a.getObjValAs? Bool "hasManifest").toOption.getD false
      let hasResources := (a.getObjValAs? Bool "hasResources").toOption.getD false
      let hasAssets := (a.getObjValAs? Bool "hasAssets").toOption.getD false
      let hasProguard := (a.getObjValAs? Bool "hasProguard").toOption.getD false
      let jniAbis := optStrArr a "jniAbis"
      android := android.push {
        coordinate, packaging, repository, url, sha256, pomSha256, sizeBytes,
        requires, resourcePackage, hasManifest, hasResources, hasAssets, hasProguard, jniAbis
      }
  let mut swiftPackages : Array LockedSwiftPackage := #[]
  let mut xcframeworks : Array LockedXcframework := #[]
  if let .ok apple := j.getObjVal? "apple" then
    if let .ok (.arr xs) := apple.getObjVal? "swiftPackages" then
      for s in xs do
        swiftPackages := swiftPackages.push {
          name := ← reqStr "lock.apple.swiftPackages" s "name"
          origin := ← reqStr "lock.apple.swiftPackages" s "origin"
          revision := ← reqStr "lock.apple.swiftPackages" s "revision"
          version := optStr s "version"
          products := optStrArr s "products"
          packageResolvedSha256 := optStr s "packageResolvedSha256"
        }
    if let .ok (.arr xs) := apple.getObjVal? "xcframeworks" then
      for x in xs do
        xcframeworks := xcframeworks.push {
          name := ← reqStr "lock.apple.xcframeworks" x "name"
          origin := ← reqStr "lock.apple.xcframeworks" x "origin"
          sha256 := ← reqStr "lock.apple.xcframeworks" x "sha256"
          slices := optStrArr x "slices"
        }
  let mut desktopLibs : Array LockedDesktopLib := #[]
  if let .ok desk := j.getObjVal? "desktop" then
    if let .ok (.arr xs) := desk.getObjVal? "bundledLibs" then
      for d in xs do
        desktopLibs := desktopLibs.push {
          platform := ← reqStr "lock.desktop.bundledLibs" d "platform"
          name := ← reqStr "lock.desktop.bundledLibs" d "name"
          path := ← reqStr "lock.desktop.bundledLibs" d "path"
          sha256 := ← reqStr "lock.desktop.bundledLibs" d "sha256"
        }
  return canonicalize { schema, android, swiftPackages, xcframeworks, desktopLibs }

/-- Verify structural & cryptographic invariants of a lockfile:
    - exact non-SNAPSHOT coordinates
    - valid 64-hex-char SHA-256 digests (except POM-only packaging without archive)
    - no duplicate `group:artifact` with conflicting versions or hashes
    - closed transitive `requires` graph within `android` entries. -/
def verifyIntegrity (lf : NativeLockfile) : Except String Unit := do
  if lf.schema != "lakeport.native-lock/1" then
    throw s!"invalid lockfile schema: '{lf.schema}'"
  let mut seenGA : Array (String × String × String) := #[]
  for a in lf.android do
    if !isValidMavenCoordinate a.coordinate then
      throw s!"lockfile Android entry has invalid coordinate: '{a.coordinate}'"
    if a.packaging != "pom" && !isValidSha256 a.sha256 then
      throw s!"lockfile Android entry '{a.coordinate}' has invalid sha256: '{a.sha256}'"
    if let some ps := a.pomSha256 then
      if !isValidSha256 ps then
        throw s!"lockfile Android entry '{a.coordinate}' has invalid pomSha256"
    let ga := mavenGroupArtifact a.coordinate
    if let some (_, prevCoord, prevHash) := seenGA.find? (fun (k, _, _) => k == ga) then
      if prevCoord != a.coordinate || prevHash != a.sha256 then
        throw s!"lockfile Android version/hash conflict for '{ga}': '{prevCoord}' vs '{a.coordinate}'"
    else
      seenGA := seenGA.push (ga, a.coordinate, a.sha256)
  for a in lf.android do
    for req in a.requires do
      if !lf.android.any (fun x => x.coordinate == req) then
        throw s!"lockfile Android entry '{a.coordinate}' requires missing transitive artifact '{req}'"
  for x in lf.xcframeworks do
    if !isValidSha256 x.sha256 then
      throw s!"lockfile xcframework '{x.name}' has invalid sha256"
  for d in lf.desktopLibs do
    if !isValidSha256 d.sha256 then
      throw s!"lockfile desktop lib '{d.name}' has invalid sha256"

def loadLockfile (path : System.FilePath) : IO (Option NativeLockfile) := do
  if !(← path.pathExists) then return none
  let raw ← IO.FS.readFile path
  match Lean.Json.parse raw with
  | .error e => throw <| IO.userError s!"invalid JSON in lockfile {path}: {e}"
  | .ok j =>
    match fromJson j with
    | .error e => throw <| IO.userError s!"invalid lockfile {path}: {e}"
    | .ok lf =>
      match verifyIntegrity lf with
      | .error e => throw <| IO.userError s!"lockfile integrity check failed ({path}): {e}"
      | .ok () => return some lf

def saveLockfile (path : System.FilePath) (lf : NativeLockfile) : IO Unit := do
  match verifyIntegrity lf with
  | .error e => throw <| IO.userError s!"refusing to write invalid lockfile {path}: {e}"
  | .ok () =>
    if let some par := path.parent then IO.FS.createDirAll par
    IO.FS.writeFile path (renderCanonical lf)

def NativeLockfile.findAndroid? (lf : NativeLockfile) (coord : String) : Option LockedAndroidArtifact :=
  lf.android.find? fun a => a.coordinate == coord

def NativeLockfile.findXcframework? (lf : NativeLockfile) (name : String) : Option LockedXcframework :=
  lf.xcframeworks.find? fun x => x.name == name

def NativeLockfile.findSwiftPackage? (lf : NativeLockfile) (name : String) : Option LockedSwiftPackage :=
  lf.swiftPackages.find? fun s => s.name == name

def NativeLockfile.upsertAndroid (lf : NativeLockfile) (entry : LockedAndroidArtifact) : NativeLockfile :=
  let filtered := lf.android.filter fun a => mavenGroupArtifact a.coordinate != mavenGroupArtifact entry.coordinate
  canonicalize { lf with android := filtered.push entry }

def NativeLockfile.upsertXcframework (lf : NativeLockfile) (entry : LockedXcframework) : NativeLockfile :=
  let filtered := lf.xcframeworks.filter fun x => x.name != entry.name
  canonicalize { lf with xcframeworks := filtered.push entry }

def NativeLockfile.upsertSwiftPackage (lf : NativeLockfile) (entry : LockedSwiftPackage) : NativeLockfile :=
  let filtered := lf.swiftPackages.filter fun s => s.name != entry.name
  canonicalize { lf with swiftPackages := filtered.push entry }

def NativeLockfile.upsertDesktopLib (lf : NativeLockfile) (entry : LockedDesktopLib) : NativeLockfile :=
  let filtered := lf.desktopLibs.filter fun d => !(d.platform == entry.platform && d.name == entry.name)
  canonicalize { lf with desktopLibs := filtered.push entry }

end LakeportCli.NativeDeps.Lockfile
