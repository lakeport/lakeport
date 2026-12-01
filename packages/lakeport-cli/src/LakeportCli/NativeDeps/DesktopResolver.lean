import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.NativeDeps.Schema
import LakeportCli.NativeDeps.Lockfile
import LakeportCli.NativeDeps.MavenResolver

namespace LakeportCli.NativeDeps.DesktopResolver

open LakeportCli.NativeDeps.Schema
open LakeportCli.NativeDeps.Lockfile
open LakeportCli.NativeDeps.MavenResolver

/-! ## Desktop (`linux` / `windows`) `pkg-config`, System Library & Bundled `.so`/`.dll` Resolver -/

structure ResolvedDesktopDeps where
  cflags : Array String := #[]
  ldflags : Array String := #[]
  rpaths : Array String := #[]
  bundledLibs : Array (String × System.FilePath × String) := #[] -- (stagedRel, absDst, sha256)
  stagedResources : Array (String × System.FilePath) := #[]      -- (destRel, absDst)
  lockedLibs : Array LockedDesktopLib := #[]
  receipts : Array Lean.Json := #[]
  deriving Inhabited

/-- Compare dotted numeric version strings (returns `true` iff `actual >= required`). -/
def versionGe (actual required : String) : Bool :=
  actual == required || !versionLt actual required

private def splitFlags (s : String) : Array String :=
  ((strTrim s).splitOn " ").filter (fun tok => !tok.isEmpty) |>.toArray

private def pushUnique (arr : Array String) (x : String) : Array String :=
  if x.isEmpty || arr.contains x then arr else arr.push x

/-- Resolve a single `pkg-config` dependency on Linux, verifying optional `minVersion`. -/
def resolvePkgConfig (spec : PkgConfigSpec) : IO (Option (Array String × Array String × Lean.Json)) := do
  let verRes ← IO.Process.output { cmd := "pkg-config", args := #["--modversion", spec.name] }
  if verRes.exitCode != 0 then
    if spec.optional then
      return none
    throw <| IO.userError s!"pkg-config package '{spec.name}' not found: {strTrim (verRes.stdout ++ verRes.stderr)}"
  let actualVer := strTrim verRes.stdout
  if let some minV := spec.minVersion then
    if !versionGe actualVer minV then
      throw <| IO.userError s!"pkg-config package '{spec.name}' version {actualVer} is older than required minVersion {minV}"
  let cfRes ← IO.Process.output { cmd := "pkg-config", args := #["--cflags", spec.name] }
  let lfRes ← IO.Process.output { cmd := "pkg-config", args := #["--libs", spec.name] }
  if cfRes.exitCode != 0 || lfRes.exitCode != 0 then
    throw <| IO.userError s!"pkg-config flags query failed for '{spec.name}'"
  let cf := splitFlags cfRes.stdout
  let lf := splitFlags lfRes.stdout
  let receipt := Lean.Json.mkObj [
    ("kind", .str "pkg-config"),
    ("name", .str spec.name),
    ("version", .str actualVer),
    ("cflags", .arr (cf.map Lean.Json.str)),
    ("libs", .arr (lf.map Lean.Json.str))
  ]
  return some (cf, lf, receipt)

private def checkedContainment (pkgRoot : System.FilePath) (rel : String) : IO System.FilePath := do
  if !isSafeRelPath rel then
    throw <| IO.userError s!"unsafe desktop native dependency path: '{rel}'"
  let base ← IO.FS.realPath pkgRoot
  let full ← IO.FS.realPath (pkgRoot / rel)
  let baseCmp := Toolchain.normPathForCompare base.toString
  let fullCmp := Toolchain.normPathForCompare full.toString
  let basePfx := if baseCmp.endsWith "/" then baseCmp else baseCmp ++ "/"
  if fullCmp != baseCmp && !fullCmp.startsWith basePfx then
    throw <| IO.userError s!"desktop native dependency path escapes package root: '{rel}'"
  return full

/-- Resolve and stage desktop (`"linux"` or `"windows"`) native dependencies from one or more `(pkgRoot, DesktopDepsDecl)` pairs. -/
def resolveDesktopDeps
    (target : String)
    (decls : Array (String × System.FilePath × DesktopDepsDecl))
    (stageOutDir : System.FilePath)
    (lockfileOpt : Option NativeLockfile) : IO ResolvedDesktopDeps := do
  let mut out : ResolvedDesktopDeps := {}
  let mut hasLinuxBundled := false
  for (sourceLabel, pkgRoot, decl) in decls do
    -- 1. pkg-config (Linux)
    if target == "linux" then
      for pc in decl.pkgConfig do
        if let some (cf, lf, rc) ← resolvePkgConfig pc then
          for f in cf do out := { out with cflags := pushUnique out.cflags f }
          for f in lf do out := { out with ldflags := pushUnique out.ldflags f }
          out := { out with receipts := out.receipts.push (rc.setObjVal! "source" (.str sourceLabel)) }
    -- 2. Include & library search directories
    for inc in decl.includeDirs do
      let absInc ← checkedContainment pkgRoot inc
      out := { out with cflags := pushUnique out.cflags s!"-I{absInc}" }
    for ld in decl.libDirs do
      let absLd ← checkedContainment pkgRoot ld
      out := { out with ldflags := pushUnique out.ldflags s!"-L{absLd}" }
    -- 3. System libraries
    for lib in decl.systemLibs do
      let flag :=
        if target == "linux" then
          if lib.startsWith "-l" then lib else s!"-l{lib}"
        else
          lib
      out := { out with ldflags := pushUnique out.ldflags flag }
    -- 4. Bundled shared libraries (`.so` on Linux, `.dll` on Windows) with SHA-256 verification
    for bl in decl.bundledLibs do
      let src ← checkedContainment pkgRoot bl.path
      if !(← src.pathExists) then
        throw <| IO.userError s!"bundled shared library missing: {src}"
      let actualSha ← Ffi.sha256File src.toString
      if actualSha != bl.sha256 then
        throw <| IO.userError s!"bundled shared library sha256 mismatch for '{bl.path}': expected {bl.sha256}, got {actualSha}"
      let fname := bl.soname.getD (src.fileName.getD "lib.so")
      if target == "linux" && !fname.contains '.' then
        throw <| IO.userError s!"invalid Linux shared library filename: {fname}"
      if target == "windows" && !fname.toLower.endsWith ".dll" then
        throw <| IO.userError s!"Windows bundled shared library must end with .dll: {fname}"
      -- Verify against lockfile if pinned
      if let some lf := lockfileOpt then
        if let some locked := lf.desktopLibs.find? (fun d => d.platform == target && d.name == fname) then
          if locked.sha256 != actualSha then
            throw <| IO.userError s!"bundled library '{fname}' sha256 mismatch against lockfile"
      let relDest := bl.destination.getD (if target == "linux" then s!"lib/{fname}" else fname)
      let absDest := stageOutDir / relDest
      if let some par := absDest.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified src absDest
      if target == "linux" then
        hasLinuxBundled := true
        let libDir := (stageOutDir / "lib").toString
        out := { out with ldflags := pushUnique out.ldflags s!"-L{libDir}" }
        -- If filename is `libfoo.so*`, add `-l:libfoo.so*` for exact SONAME linking
        out := { out with ldflags := pushUnique out.ldflags s!"-l:{fname}" }
      out := {
        out with
        bundledLibs := out.bundledLibs.push (relDest, absDest, actualSha)
        lockedLibs := out.lockedLibs.push { platform := target, name := fname, path := bl.path, sha256 := actualSha }
        receipts := out.receipts.push (Lean.Json.mkObj [
          ("kind", .str "bundled-shared-lib"),
          ("source", .str sourceLabel),
          ("platform", .str target),
          ("name", .str fname),
          ("staged", .str relDest),
          ("sha256", .str actualSha)
        ])
      }
    -- 5. Desktop resources
    for res in decl.resources do
      let src ← checkedContainment pkgRoot res.path
      if let some expected := res.sha256 then
        let actual ← Ffi.sha256File src.toString
        if actual != expected then
          throw <| IO.userError s!"desktop resource sha256 mismatch: {res.path}"
      let dst := stageOutDir / "assets" / res.destination
      if let some par := dst.parent then IO.FS.createDirAll par
      Toolchain.copyFileVerified src dst
      out := { out with stagedResources := out.stagedResources.push (res.destination, dst) }
  if hasLinuxBundled then
    out := { out with rpaths := pushUnique out.rpaths "-Wl,-rpath,$ORIGIN/lib" }
  return out

end LakeportCli.NativeDeps.DesktopResolver
