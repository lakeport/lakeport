import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeDeps.XmlMerge
import LakeportCli.NativeDeps.Schema
import LakeportCli.NativeDeps.Lockfile

namespace LakeportCli.NativeDeps.MavenResolver

open LakeportCli.NativeDeps.XmlMerge
open LakeportCli.NativeDeps.Schema
open LakeportCli.NativeDeps.Lockfile

/-! ## Maven POM Parser, Transitive Graph Resolver, Cache & AAR Unpacker -/

structure PomDependency where
  groupId : String
  artifactId : String
  version : String
  depType : String := "jar"       -- "jar" | "aar" | "pom"
  scope : String := "compile"
  optional : Bool := false
  classifier : String := ""
  exclusions : Array String := #[] -- ["group:artifact", ...]
  deriving Repr, Inhabited, BEq

structure PomInfo where
  groupId : String
  artifactId : String
  version : String
  packaging : String := "jar"
  parentCoord : Option String := none
  properties : Array (String × String) := #[]
  managedVersions : Array (String × String) := #[]
  dependencies : Array PomDependency := #[]
  deriving Repr, Inhabited

def defaultCacheRoot (overrideOpt : Option String := none) : IO System.FilePath := do
  if let some env ← IO.getEnv "LAKEPORT_NATIVE_DEPS_CACHE" then
    let t := strTrim env
    if !t.isEmpty then
      if t.startsWith "/dev/shm" then
        throw <| IO.userError "LAKEPORT_NATIVE_DEPS_CACHE must be disk-backed, never /dev/shm"
      return System.FilePath.mk t
  if let some ov := overrideOpt then
    if ov.startsWith "/dev/shm" then
      throw <| IO.userError "native-deps cacheDir must be disk-backed, never /dev/shm"
    return System.FilePath.mk ov
  return Toolchain.cacheHome / "lakeport/native-deps"

/-- Normalize Maven version specifiers such as `[1.8.0]` or `[1.8.0, 2.0.0)` to a deterministic concrete version. -/
def normalizeMavenVersion (raw : String) : String :=
  let t := strTrim raw
  if (t.startsWith "[" || t.startsWith "(") && (t.endsWith "]" || t.endsWith ")") && t.length >= 3 then
    let inner := strTake (strDrop t 1) (t.length - 2)
    let first := strTrim ((inner.splitOn ",")[0]?.getD inner)
    if first.isEmpty then t else first
  else
    t

/-- Compare two Maven version strings segment-by-segment (numeric segments numerically, text lexicographically).
    Returns `true` iff `a < b`. -/
def versionLt (a b : String) : Bool := Id.run do
  let splitSegs (s : String) : Array String :=
    ((s.replace "-" ".").splitOn ".").toArray
  let sa := splitSegs a
  let sb := splitSegs b
  let n := max sa.size sb.size
  for i in [:n] do
    let xa := sa[i]?.getD "0"
    let xb := sb[i]?.getD "0"
    if xa != xb then
      match xa.toNat?, xb.toNat? with
      | some na, some nb =>
        if na != nb then return na < nb
      | _, _ =>
        return Toolchain.byteLt xa xb
  return false

private def substituteProps (props : Array (String × String)) (raw : String) : String := Id.run do
  let mut cur := raw
  for _ in [:4] do
    if !(cur.contains '$') then break
    let prev := cur
    for (k, v) in props do
      cur := cur.replace ("${" ++ k ++ "}") v
    if cur == prev then break
  return cur

private def childText? (n : XmlNode) (tag : String) : Option String :=
  (n.findChild? tag).map fun c => strTrim c.textContent

/-- Parse a Maven POM XML string into `PomInfo` (with optional inherited parent properties/managedVersions). -/
def parsePomXml (xmlText : String)
    (inheritedProps : Array (String × String) := #[])
    (inheritedManaged : Array (String × String) := #[]) : Except String PomInfo := do
  let root ← parseXml xmlText
  if root.tag? != some "project" then
    throw s!"POM root element must be <project>, got <{root.tag?.getD "text"}>"
  let parentNode := root.findChild? "parent"
  let parentGroup := parentNode.bind fun p => childText? p "groupId"
  let parentArtifact := parentNode.bind fun p => childText? p "artifactId"
  let parentVersion := parentNode.bind fun p => childText? p "version"
  let parentCoord := match parentGroup, parentArtifact, parentVersion with
    | some g, some a, some v => some s!"{g}:{a}:{v}"
    | _, _, _ => none

  let rawGroup := (childText? root "groupId").orElse (fun () => parentGroup) |>.getD ""
  let rawArtifact := (childText? root "artifactId").getD ""
  let rawVersion := (childText? root "version").orElse (fun () => parentVersion) |>.getD ""
  let rawPackaging := (childText? root "packaging").getD "jar"

  let mut props := inheritedProps
  let setProp (arr : Array (String × String)) (k v : String) : Array (String × String) :=
    match arr.findIdx? (fun (ek, _) => ek == k) with
    | some idx => arr.set! idx (k, v)
    | none => arr.push (k, v)

  if !rawGroup.isEmpty then
    props := setProp props "project.groupId" rawGroup
    props := setProp props "pom.groupId" rawGroup
  if !rawArtifact.isEmpty then
    props := setProp props "project.artifactId" rawArtifact
    props := setProp props "pom.artifactId" rawArtifact
  if !rawVersion.isEmpty then
    props := setProp props "project.version" rawVersion
    props := setProp props "pom.version" rawVersion
  if let some pv := parentVersion then
    props := setProp props "project.parent.version" pv
  if let some pg := parentGroup then
    props := setProp props "project.parent.groupId" pg

  if let some propsNode := root.findChild? "properties" then
    for ch in propsNode.childElems do
      if let some k := ch.tag? then
        props := setProp props k (strTrim ch.textContent)

  let groupId := substituteProps props rawGroup
  let artifactId := substituteProps props rawArtifact
  let version := normalizeMavenVersion (substituteProps props rawVersion)
  let packaging := substituteProps props rawPackaging
  props := setProp props "project.groupId" groupId
  props := setProp props "project.version" version

  let mut managed := inheritedManaged
  if let some dmNode := root.findChild? "dependencyManagement" then
    if let some depsNode := dmNode.findChild? "dependencies" then
      for dep in depsNode.findChildren "dependency" do
        let g := substituteProps props ((childText? dep "groupId").getD "")
        let a := substituteProps props ((childText? dep "artifactId").getD "")
        let v := normalizeMavenVersion (substituteProps props ((childText? dep "version").getD ""))
        if !g.isEmpty && !a.isEmpty && !v.isEmpty then
          let key := s!"{g}:{a}"
          managed := setProp managed key v

  let mut dependencies : Array PomDependency := #[]
  if let some depsNode := root.findChild? "dependencies" then
    for dep in depsNode.findChildren "dependency" do
      let g := substituteProps props ((childText? dep "groupId").getD "")
      let a := substituteProps props ((childText? dep "artifactId").getD "")
      if g.isEmpty || a.isEmpty then continue
      let rawV := substituteProps props ((childText? dep "version").getD "")
      let resolvedV :=
        if !rawV.isEmpty then normalizeMavenVersion rawV
        else (managed.find? (fun (k, _) => k == s!"{g}:{a}")).map (·.2) |>.getD ""
      let depType := substituteProps props ((childText? dep "type").getD "jar")
      let scope := (substituteProps props ((childText? dep "scope").getD "compile")).toLower
      let optional := ((childText? dep "optional").getD "false").toLower == "true"
      let classifier := substituteProps props ((childText? dep "classifier").getD "")
      let mut exclusions : Array String := #[]
      if let some exsNode := dep.findChild? "exclusions" then
        for ex in exsNode.findChildren "exclusion" do
          let eg := substituteProps props ((childText? ex "groupId").getD "*")
          let ea := substituteProps props ((childText? ex "artifactId").getD "*")
          exclusions := exclusions.push s!"{eg}:{ea}"
      dependencies := dependencies.push {
        groupId := g, artifactId := a, version := resolvedV,
        depType, scope, optional, classifier, exclusions
      }

  return { groupId, artifactId, version, packaging, parentCoord, properties := props, managedVersions := managed, dependencies }

def isExcluded (exclusions : Array String) (groupId artifactId : String) : Bool :=
  exclusions.any fun ex =>
    let parts := ex.splitOn ":"
    match parts with
    | [eg, ea] => (eg == "*" || eg == groupId) && (ea == "*" || ea == artifactId)
    | _ => false

def mavenRelPath (groupId artifactId version ext : String) : String :=
  let gPath := groupId.replace "." "/"
  s!"{gPath}/{artifactId}/{version}/{artifactId}-{version}.{ext}"

private def splitCoord (coord : String) : Except String (String × String × String) :=
  match coord.splitOn ":" with
  | [g, a, v] =>
    if g.isEmpty || a.isEmpty || v.isEmpty then .error s!"invalid Maven coordinate: '{coord}'"
    else .ok (g, a, v)
  | _ => .error s!"invalid Maven coordinate (expected group:artifact:version): '{coord}'"

/-- Fetch a single Maven file (`.pom`, `.aar`, or `.jar`) into the disk cache, checking `file://` or `https://` repos.
    Returns `(localPath, repoUrl, fullUrl)`. -/
def fetchMavenFile (cacheRoot : System.FilePath) (repos : Array MavenRepository)
    (groupId artifactId version ext : String) (allowNetwork : Bool) :
    IO (System.FilePath × String × String) := do
  let rel := mavenRelPath groupId artifactId version ext
  let dest := cacheRoot / "maven" / rel
  if ← dest.pathExists then
    let sz := (← IO.FS.readBinFile dest).size
    if sz > 0 then
      return (dest, "cache", s!"cache://{rel}")
  if let some par := dest.parent then
    IO.FS.createDirAll par
  let mut lastErr := ""
  for repo in repos do
    let baseUrl := if repo.url.endsWith "/" then strTake repo.url (repo.url.length - 1) else repo.url
    let fullUrl := s!"{baseUrl}/{rel}"
    if baseUrl.startsWith "file://" then
      let localSrc := System.FilePath.mk (strDrop fullUrl 7)
      if ← localSrc.pathExists then
        Toolchain.copyFileVerified localSrc dest
        return (dest, repo.url, fullUrl)
      else
        lastErr := s!"not found in local repo {localSrc}"
    else if allowNetwork then
      let tmpFile := System.FilePath.mk (dest.toString ++ s!".tmp.{← IO.Process.getPID}")
      let r ← IO.Process.output {
        cmd := "curl"
        args := #["-fsSL", "--retry", "2", "--connect-timeout", "15", "--max-time", "120",
                  "-o", tmpFile.toString, fullUrl]
      }
      if r.exitCode == 0 && (← tmpFile.pathExists) then
        let bytes ← IO.FS.readBinFile tmpFile
        if bytes.size > 0 then
          IO.FS.rename tmpFile dest
          return (dest, repo.url, fullUrl)
      try IO.FS.removeFile tmpFile catch _ => pure ()
      lastErr := s!"curl {fullUrl} exited {r.exitCode}: {strTake (strTrim r.stderr) 200}"
    else
      lastErr := s!"artifact not in local cache ({dest}) and network resolution is disabled (set LAKEPORT_NATIVE_DEPS_RESOLVE=1 to fetch)"
  throw <| IO.userError s!"failed to fetch Maven artifact {groupId}:{artifactId}:{version}.{ext}: {lastErr}"

private partial def loadPomWithParents (cacheRoot : System.FilePath) (repos : Array MavenRepository)
    (groupId artifactId version : String) (allowNetwork : Bool) (depth : Nat := 0) :
    IO (PomInfo × System.FilePath × String) := do
  if depth > 12 then
    throw <| IO.userError s!"POM parent inheritance depth > 12 for {groupId}:{artifactId}:{version}"
  let (pomPath, _, _) ← fetchMavenFile cacheRoot repos groupId artifactId version "pom" allowNetwork
  let pomText ← IO.FS.readFile pomPath
  let pomSha ← Ffi.sha256File pomPath.toString
  let rawPom ← match parsePomXml pomText with
    | .ok p => pure p
    | .error e => throw <| IO.userError s!"failed to parse POM {pomPath}: {e}"
  match rawPom.parentCoord with
  | none => return (rawPom, pomPath, pomSha)
  | some pCoord =>
    match splitCoord pCoord with
    | .error _ => return (rawPom, pomPath, pomSha)
    | .ok (pg, pa, pv) =>
      -- Best-effort parent POM inheritance (if parent POM unavailable, fall back to raw POM)
      try
        let (parentPom, _, _) ← loadPomWithParents cacheRoot repos pg pa pv allowNetwork (depth + 1)
        let merged ← match parsePomXml pomText parentPom.properties parentPom.managedVersions with
          | .ok p => pure p
          | .error e => throw <| IO.userError s!"failed to parse POM {pomPath} with parent {pCoord}: {e}"
        return (merged, pomPath, pomSha)
      catch _ =>
        return (rawPom, pomPath, pomSha)

structure UnpackedAar where
  jars : Array System.FilePath := #[]
  resourcesDir : Option System.FilePath := none
  assets : Array (String × System.FilePath) := #[]
  jni : Array (String × System.FilePath) := #[]
  allJniAbis : Array String := #[]
  manifest : Option System.FilePath := none
  resourcePackage : Option String := none
  proguardFile : Option System.FilePath := none
  deriving Repr, Inhabited

/-- Unpack an `.aar` archive deterministically using `Ffi.zipReadEntries` / `Ffi.zipExtractEntry`,
    extracting classes/libs jars, `res/`, `assets/`, ABI-filtered `jni/<abi>/*.so`, `AndroidManifest.xml`
    (with package extraction), and `proguard.txt`. -/
def unpackAar (aarPath : System.FilePath) (destDir : System.FilePath)
    (targetAbis : Array String) (strictV1 : Bool := false) : IO UnpackedAar := do
  IO.FS.createDirAll destDir
  let mut out : UnpackedAar := {}
  let mut names : Array String := #[]
  for entry in (← Ffi.zipReadEntries aarPath) do
    let name := entry.name
    if names.contains name then
      throw <| IO.userError s!"duplicate AAR entry: {name}"
    names := names.push name
    if name.startsWith "/" || (name.splitOn "/").contains ".." ||
        name.toList.any (fun c => c == '\\' || c == ':' || c.toNat < 32) then
      throw <| IO.userError s!"unsafe AAR entry: {name}"
    if name.endsWith "/" then continue
    if entry.uncompSize > 256 * 1024 * 1024 then
      throw <| IO.userError s!"AAR entry too large (>256 MiB): {name}"
    let dest := destDir / name
    if let some parent := dest.parent then IO.FS.createDirAll parent
    let bytes ← Ffi.zipExtractEntry aarPath.toString name
    IO.FS.writeBinFile dest bytes
    if name == "classes.jar" || (name.startsWith "libs/" && name.endsWith ".jar") then
      -- Only include jars that actually contain at least one entry (some AARs ship empty classes.jar)
      let jarEntries ← try Ffi.zipReadEntries dest catch _ => pure #[]
      if jarEntries.any (fun e => e.name.endsWith ".class") then
        out := { out with jars := out.jars.push dest }
    else if name.startsWith "res/" then
      out := { out with resourcesDir := some (destDir / "res") }
    else if name.startsWith "assets/" then
      out := { out with assets := out.assets.push (strDrop name 7, dest) }
    else if name.startsWith "jni/" && name.endsWith ".so" then
      let relJni := strDrop name 4
      let segs := relJni.splitOn "/"
      if segs.length == 2 then
        let abi := segs[0]!
        let allAbis := if out.allJniAbis.contains abi then out.allJniAbis else out.allJniAbis.push abi
        out := { out with allJniAbis := allAbis }
        if targetAbis.isEmpty || targetAbis.contains abi then
          out := { out with jni := out.jni.push ("lib/" ++ relJni, dest) }
    else if name == "AndroidManifest.xml" then
      out := { out with manifest := some dest }
      let xmlStr ← IO.FS.readFile dest
      match parseXml xmlStr with
      | .ok root =>
        if let some pkg := root.getAttr? "package" then
          if !pkg.isEmpty then
            out := { out with resourcePackage := some pkg }
      | .error _ => pure ()
    else if name == "proguard.txt" then
      out := { out with proguardFile := some dest }
    else if name == "R.txt" || name == "public.txt" || name == "annotations.zip" ||
        name == "lint.jar" || name == "api.jar" || name == "navigation.json" ||
        name == "baseline-prof.txt" || name == "startup-prof.txt" ||
        name.startsWith "META-INF/" || name.startsWith "prefab/" ||
        name.startsWith "aidl/" || name.startsWith "rs/" ||
        name.startsWith "renderscript/" || name.startsWith "data-binding" then
      pure ()
    else if strictV1 then
      throw <| IO.userError s!"unsupported required AAR input: {name}"
    else
      pure ()
  return out

structure ResolvedAndroidGraph where
  lockedArtifacts : Array LockedAndroidArtifact
  artifactFiles : Array (String × System.FilePath)  -- (coordinate, localPath)
  deriving Repr, Inhabited

/-- Resolve a list of Maven root dependencies transitively, verifying against `lockfileOpt` when present
    and fetching missing artifacts into `cacheRoot` when `allowNetwork` is enabled. -/
def resolveMavenGraph
    (roots : Array MavenDepSpec)
    (extraRepos : Array MavenRepository)
    (cacheRoot : System.FilePath)
    (lockfileOpt : Option NativeLockfile)
    (allowNetwork : Bool) : IO ResolvedAndroidGraph := do
  let repos := if extraRepos.isEmpty then defaultMavenRepositories else extraRepos ++ defaultMavenRepositories
  -- Check for explicit root conflicts (same group:artifact declared at two different versions)
  let mut rootGA : Array (String × String) := #[]
  for r in roots do
    let (g, a, _) ← match splitCoord r.coordinate with
      | .ok t => pure t
      | .error e => throw <| IO.userError e
    let ga := s!"{g}:{a}"
    if let some (_, prevCoord) := rootGA.find? (fun (k, _) => k == ga) then
      if prevCoord != r.coordinate then
        throw <| IO.userError s!"conflicting root Maven dependencies for '{ga}': '{prevCoord}' vs '{r.coordinate}'"
    else
      rootGA := rootGA.push (ga, r.coordinate)

  -- BFS queue: (coordinate, packagingHint, transitive?, inheritedExclusions)
  let mut queue : Array (String × String × Bool × Array String) := #[]
  for r in roots do
    queue := queue.push (r.coordinate, r.packaging, r.transitive, r.exclusions)

  -- Map group:artifact -> (coordinate, packaging, repoUrl, fullUrl, localPath, sha256, pomSha256, sizeBytes, requires)
  let mut selected : Array (String × LockedAndroidArtifact × System.FilePath) := #[]
  let mut visitedCoords : Array String := #[]
  let mut qIdx : Nat := 0

  while qIdx < queue.size do
    let (coord0, pkgHint, doTrans, excl) := queue[qIdx]!
    qIdx := qIdx + 1
    let (g, a, v0) ← match splitCoord coord0 with
      | .ok t => pure t
      | .error e => throw <| IO.userError e
    let ga := s!"{g}:{a}"

    -- If already selected at a higher or equal version, skip
    let mut skip := false
    if let some (_, existing, _) := selected.find? (fun (k, _, _) => k == ga) then
      let (_, _, ev) ← match splitCoord existing.coordinate with
        | .ok t => pure t
        | .error e => throw <| IO.userError e
      if ev == v0 || !versionLt ev v0 then
        skip := true
    if skip || visitedCoords.contains coord0 then
      continue
    visitedCoords := visitedCoords.push coord0

    -- Fetch & parse POM
    let (pom, _, pomSha) ← loadPomWithParents cacheRoot repos g a v0 allowNetwork
    let pkg :=
      if pkgHint != "auto" then pkgHint
      else if pom.packaging == "aar" || pom.packaging == "jar" || pom.packaging == "pom" then pom.packaging
      else "jar"

    -- Collect direct transitive dependencies from POM
    let mut directReqs : Array String := #[]
    if doTrans then
      for dep in pom.dependencies do
        if dep.optional then continue
        if dep.scope != "compile" && dep.scope != "runtime" && !dep.scope.isEmpty then continue
        if !dep.classifier.isEmpty then continue
        if dep.version.isEmpty then continue
        if isExcluded excl dep.groupId dep.artifactId then continue
        let depCoord := s!"{dep.groupId}:{dep.artifactId}:{dep.version}"
        if !directReqs.contains depCoord then
          directReqs := directReqs.push depCoord
        let childExcl := excl ++ dep.exclusions
        let childPkg := if dep.depType == "aar" || dep.depType == "pom" then dep.depType else "auto"
        queue := queue.push (depCoord, childPkg, true, childExcl)

    -- Fetch artifact binary (unless pure POM meta-package)
    let (artPath, repoUrl, fullUrl, sha256, sz) ←
      if pkg == "pom" then
        pure (System.FilePath.mk "", "pom", s!"pom://{coord0}", pomSha, 0)
      else do
        let (p, rUrl, fUrl) ←
          try
            fetchMavenFile cacheRoot repos g a v0 pkg allowNetwork
          catch e =>
            -- Fallback: if packaging hint was "auto" and POM said jar but repo actually hosts aar (or vice-versa)
            if pkgHint == "auto" then
              let altPkg := if pkg == "aar" then "jar" else "aar"
              fetchMavenFile cacheRoot repos g a v0 altPkg allowNetwork
            else
              throw e
        let actualSha ← Ffi.sha256File p.toString
        let bytes := (← IO.FS.readBinFile p).size
        pure (p, rUrl, fUrl, actualSha, bytes)

    let actualPkg :=
      if pkg == "pom" then "pom"
      else if artPath.toString.endsWith ".aar" then "aar"
      else "jar"

    -- Lockfile SHA-256 verification & origin preservation when coordinate is already pinned in `lakeport.native.lock`
    let mut finalRepoUrl := repoUrl
    let mut finalFullUrl := fullUrl
    if let some lf := lockfileOpt then
      if let some locked := lf.findAndroid? coord0 then
        if actualPkg != "pom" && locked.sha256 != sha256 then
          throw <| IO.userError s!"SHA-256 mismatch for locked Maven artifact '{coord0}': lockfile pins {locked.sha256}, actual file {artPath} has {sha256}"
        if repoUrl == "cache" && !locked.repository.isEmpty && locked.repository != "cache" then
          finalRepoUrl := locked.repository
          finalFullUrl := locked.url

    let lockedEntry : LockedAndroidArtifact := {
      coordinate := coord0
      packaging := actualPkg
      repository := finalRepoUrl
      url := finalFullUrl
      sha256 := sha256
      pomSha256 := some pomSha
      sizeBytes := sz
      requires := Toolchain.sortByteOrder directReqs
    }
    match selected.findIdx? (fun (k, _, _) => k == ga) with
    | some idx => selected := selected.set! idx (ga, lockedEntry, artPath)
    | none => selected := selected.push (ga, lockedEntry, artPath)

  -- Rewrite each entry's `requires` to the mediated winning version for each `group:artifact`
  -- so the lockfile transitive closure is strictly self-consistent!
  let mut gaToCoord : Array (String × String) := #[]
  for (ga, ent, _) in selected do
    gaToCoord := gaToCoord.push (ga, ent.coordinate)

  let mut finalLocked : Array LockedAndroidArtifact := #[]
  let mut finalFiles : Array (String × System.FilePath) := #[]
  for (_, ent, path) in selected do
    let mappedReqs := ent.requires.filterMap fun r =>
      let rga := mavenGroupArtifact r
      (gaToCoord.find? (fun (k, _) => k == rga)).map (·.2)
    let dedupReqs := mappedReqs.foldl (init := #[]) fun acc x => if acc.contains x then acc else acc.push x
    finalLocked := finalLocked.push { ent with requires := Toolchain.sortByteOrder dedupReqs }
    if ent.packaging != "pom" then
      finalFiles := finalFiles.push (ent.coordinate, path)

  let sortedLocked := finalLocked.qsort fun a b => Toolchain.byteLt a.coordinate b.coordinate
  return { lockedArtifacts := sortedLocked, artifactFiles := finalFiles }

/-! ## Gradle Native Resolver Delegation (`resolver = "gradle"`) -/

private def ktsEscape (s : String) : String :=
  (s.replace "\\" "\\\\").replace "\"" "\\\""

/-- Render a deterministic `build.gradle.kts` that delegates transitive Maven/Gradle `.module`
    resolution to official Gradle while emitting machine-readable `LAKEPORT_DEP` lines for
    downstream SHA-256 pinning in `lakeport.native.lock`. -/
def renderGradleResolutionScript (roots : Array MavenDepSpec) (extraRepos : Array MavenRepository) : String := Id.run do
  let repos := if extraRepos.isEmpty then defaultMavenRepositories else extraRepos ++ defaultMavenRepositories
  let mut repoLines : Array String := #[]
  let mut seenUrls : Array String := #[]
  for r in repos do
    if seenUrls.contains r.url then continue
    seenUrls := seenUrls.push r.url
    if r.url == "https://dl.google.com/dl/android/maven2" then
      repoLines := repoLines.push "    google()"
    else if r.url == "https://repo1.maven.org/maven2" then
      repoLines := repoLines.push "    mavenCentral()"
    else
      repoLines := repoLines.push s!"    maven \{ url = uri(\"{ktsEscape r.url}\") }"

  let sortedRoots := roots.qsort fun a b => Toolchain.byteLt a.coordinate b.coordinate
  let mut depLines : Array String := #[]
  for dep in sortedRoots do
    let coord := ktsEscape dep.coordinate
    if dep.exclusions.isEmpty && dep.transitive then
      depLines := depLines.push s!"    lakeportDeps(\"{coord}\")"
    else
      let mut block : Array String := #[s!"    lakeportDeps(\"{coord}\") \{"]
      if !dep.transitive then
        block := block.push "        isTransitive = false"
      for ex in dep.exclusions do
        match ex.splitOn ":" with
        | [eg, ea] =>
          block := block.push s!"        exclude(group = \"{ktsEscape eg}\", module = \"{ktsEscape ea}\")"
        | _ => pure ()
      block := block.push "    }"
      depLines := depLines.push ("\n".intercalate block.toList)

  String.intercalate "\n" [
    "// Generated deterministically by Lakeport CLI (resolver = \"gradle\")",
    "import org.gradle.api.artifacts.component.ModuleComponentIdentifier",
    "",
    "val lakeportDeps by configurations.creating {",
    "    isCanBeConsumed = false",
    "    isCanBeResolved = true",
    "}",
    "",
    "repositories {",
    "\n".intercalate repoLines.toList,
    "}",
    "",
    "dependencies {",
    "\n".intercalate depLines.toList,
    "}",
    "",
    "tasks.register(\"lakeportResolveDeps\") {",
    "    doLast {",
    "        val resolved = lakeportDeps.incoming.artifacts.artifacts",
    "            .mapNotNull { art ->",
    "                val id = art.id.componentIdentifier",
    "                if (id is ModuleComponentIdentifier) {",
    "                    val coord = \"${id.group}:${id.module}:${id.version}\"",
    "                    val ext = art.file.extension.lowercase().ifEmpty { \"jar\" }",
    "                    Triple(coord, ext, art.file.absolutePath)",
    "                } else null",
    "            }",
    "            .sortedBy { it.first }",
    "        for ((coord, ext, filePath) in resolved) {",
    "            println(\"LAKEPORT_DEP\\t$coord\\t$ext\\t$filePath\")",
    "        }",
    "    }",
    "}",
    ""
  ]

/-- Locate a `gradle` executable via `LAKEPORT_GRADLE_BIN` or PATH. -/
def findGradleBinary : IO (Option String) := do
  if let some envBin := ((← IO.getEnv "LAKEPORT_GRADLE_BIN").map strTrim).filter (!·.isEmpty) then
    if ← (System.FilePath.mk envBin).pathExists then
      return some envBin
  let probeCmd := if System.Platform.isWindows then "where" else "which"
  let r ← try IO.Process.output { cmd := probeCmd, args := #["gradle"] } catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
  if r.exitCode == 0 then
    let line := strTrim ((r.stdout.splitOn "\n")[0]?.getD "")
    if !line.isEmpty then return some line
  return none

/-- Parse `LAKEPORT_DEP\t<coord>\t<ext>\t<path>` lines emitted by `lakeportResolveDeps`. -/
def parseGradleDepOutput (stdout : String) : Except String (Array (String × String × String)) := do
  let mut out : Array (String × String × String) := #[]
  for rawLine in stdout.splitOn "\n" do
    let line := strTrim rawLine
    if !line.startsWith "LAKEPORT_DEP\t" then continue
    let parts := line.splitOn "\t"
    if parts.length != 4 then
      throw s!"malformed LAKEPORT_DEP line from Gradle resolver: '{line}'"
    let coord := strTrim parts[1]!
    let ext := (strTrim parts[2]!).toLower
    let filePath := strTrim parts[3]!
    if !isValidMavenCoordinate coord then
      throw s!"Gradle resolver emitted invalid Maven coordinate '{coord}'"
    if ext != "aar" && ext != "jar" && ext != "pom" then
      throw s!"Gradle resolver emitted unsupported artifact extension '{ext}' for '{coord}'"
    if filePath.isEmpty then
      throw s!"Gradle resolver emitted empty file path for '{coord}'"
    out := out.push (coord, ext, filePath)
  return out

/-- Delegate Android Maven/Gradle dependency graph resolution to official `gradle`, caching the
    resolved `.aar`/`.jar` files under `cacheRoot` and verifying/pinning exact SHA-256 checksums
    against `lakeport.native.lock`. -/
def resolveMavenGraphViaGradle
    (roots : Array MavenDepSpec)
    (extraRepos : Array MavenRepository)
    (workDir : System.FilePath)
    (cacheRoot : System.FilePath)
    (lockfileOpt : Option NativeLockfile)
    (allowNetwork : Bool)
    (gradleBinOverride : Option String := none) : IO (ResolvedAndroidGraph × System.FilePath) := do
  let gradleDir := workDir / "gradle-resolver"
  IO.FS.createDirAll gradleDir
  let settingsPath := gradleDir / "settings.gradle.kts"
  let buildScriptPath := gradleDir / "build.gradle.kts"
  IO.FS.writeFile settingsPath "rootProject.name = \"lakeport-native-deps\"\n"
  IO.FS.writeFile buildScriptPath (renderGradleResolutionScript roots extraRepos)

  let gradleBinOpt ← match gradleBinOverride with
    | some p => pure (some p)
    | none => findGradleBinary
  let some gradleBin := gradleBinOpt
    | throw <| IO.userError s!"android.resolver = \"gradle\" generated {buildScriptPath}, but `gradle` was not found on PATH (install Gradle, set LAKEPORT_GRADLE_BIN, or set android.resolver = \"builtin\")"

  let mut args : Array String := #["--no-daemon", "--quiet", "-p", gradleDir.toString, "lakeportResolveDeps"]
  if !allowNetwork then
    args := args.push "--offline"

  let res ← IO.Process.output { cmd := gradleBin, args := args }
  if res.exitCode != 0 then
    throw <| IO.userError s!"Gradle dependency resolution failed (exit {res.exitCode}) using {buildScriptPath}:\n{res.stderr}\n{res.stdout}"

  let parsed ← match parseGradleDepOutput res.stdout with
    | .ok xs => pure xs
    | .error e => throw <| IO.userError e
  if parsed.isEmpty && !roots.isEmpty then
    throw <| IO.userError s!"Gradle resolver produced zero LAKEPORT_DEP entries for {roots.size} declared Maven dependency(ies)"

  let mut lockedEntries : Array LockedAndroidArtifact := #[]
  let mut artifactFiles : Array (String × System.FilePath) := #[]
  let mut seenCoords : Array String := #[]

  for (coord, ext, srcPathStr) in parsed do
    if seenCoords.contains coord then continue
    seenCoords := seenCoords.push coord
    let srcPath := System.FilePath.mk srcPathStr
    if !(← srcPath.pathExists) then
      throw <| IO.userError s!"Gradle resolved artifact missing on disk: {srcPath}"
    let (g, a, v) ← match splitCoord coord with
      | .ok t => pure t
      | .error e => throw <| IO.userError e
    let rel := mavenRelPath g a v ext
    let cachedPath := cacheRoot / "maven" / rel
    if let some par := cachedPath.parent then IO.FS.createDirAll par
    if !(← cachedPath.pathExists) then
      Toolchain.copyFileVerified srcPath cachedPath
    let actualSha ← Ffi.sha256File cachedPath.toString
    let sz := (← IO.FS.readBinFile cachedPath).size
    if let some lf := lockfileOpt then
      if let some locked := lf.findAndroid? coord then
        if ext != "pom" && locked.sha256 != actualSha then
          throw <| IO.userError s!"SHA-256 mismatch for Gradle-resolved artifact '{coord}': lockfile pins {locked.sha256}, actual file {cachedPath} has {actualSha}"
    lockedEntries := lockedEntries.push {
      coordinate := coord
      packaging := ext
      repository := "gradle"
      url := s!"gradle://{coord}"
      sha256 := actualSha
      sizeBytes := sz
      requires := #[]
    }
    if ext != "pom" then
      artifactFiles := artifactFiles.push (coord, cachedPath)

  let sortedLocked := lockedEntries.qsort fun a b => Toolchain.byteLt a.coordinate b.coordinate
  return ({ lockedArtifacts := sortedLocked, artifactFiles := artifactFiles }, buildScriptPath)

end LakeportCli.NativeDeps.MavenResolver
