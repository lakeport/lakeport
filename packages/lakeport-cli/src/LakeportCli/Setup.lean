import Init.Data.List.Perm
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.Doctor

namespace LakeportCli.Setup

open LakeportCli.Doctor

/-! ## Setup Options & Result Model -/

structure SetupOptions where
  targets : Array String := #[]
  checkOnly : Bool := false
  dryRun : Bool := false
  offline : Bool := false
  force : Bool := false
  jsonOut : Bool := false
  showHelp : Bool := false
  deriving Repr, Inhabited

inductive ActionOutcome where
  | installed
  | cached
  | wouldInstall
  | osActionRequired
  | needsArtifact
  | failed
  deriving Repr, Inhabited, BEq, DecidableEq

namespace ActionOutcome

def toString : ActionOutcome → String
  | .installed => "installed"
  | .cached => "cached"
  | .wouldInstall => "would_install"
  | .osActionRequired => "os_action_required"
  | .needsArtifact => "needs_artifact"
  | .failed => "failed"

def badge : ActionOutcome → String
  | .installed => "[INSTALLED]"
  | .cached => "[CACHED]   "
  | .wouldInstall => "[PLAN]     "
  | .osActionRequired => "[OS-ACTION]"
  | .needsArtifact => "[ARTIFACT] "
  | .failed => "[FAILED]   "

end ActionOutcome

structure SetupStepResult where
  id : String
  target : String
  name : String
  outcome : ActionOutcome
  detail : String
  path : Option String := none
  command : Option String := none
  deriving Repr, Inhabited

namespace SetupStepResult

def toJson (s : SetupStepResult) : Lean.Json :=
  let fields : List (String × Lean.Json) := [
    ("id", .str s.id),
    ("target", .str s.target),
    ("name", .str s.name),
    ("outcome", .str s.outcome.toString),
    ("detail", .str s.detail)
  ]
  let fields := match s.path with
    | some p => fields ++ [("path", .str p)]
    | none => fields
  let fields := match s.command with
    | some c => fields ++ [("command", .str c)]
    | none => fields
  Lean.Json.mkObj fields

end SetupStepResult

def usageText : String :=
  "Bootstrap pinned Lakeport toolchains and prebuilt runtime caches\n\n" ++
  "Usage:\n" ++
  "  lakeport setup [--web] [--android] [--ios] [--desktop] [--all] [options]\n\n" ++
  "Target flags (defaults to --web if none specified):\n" ++
  "  --web          Pinned Lean 4.35.0, EMSDK 3.1.44, Tailwind CSS v4.3.5 CLI & Wasm runtime cache\n" ++
  "  --android      Verify/guide Android SDK, NDK 28, Build-Tools 35 & prebuilt Android std cache\n" ++
  "  --ios          Verify/guide macOS Xcode 15+ & iOS 17+ Simulator SDK\n" ++
  "  --desktop      Verify/guide native desktop SDK (GTK4 on Linux, AppKit on macOS, Direct2D on Windows)\n" ++
  "  --all          Bootstrap/check all targets\n\n" ++
  "Options:\n" ++
  "  --check        Check readiness without modifying disk; exits non-zero if prerequisites are missing\n" ++
  "  --dry-run      Show the exact bootstrap plan without downloading or modifying files\n" ++
  "  --offline      Use only local caches and local LAKEPORT_RUNTIME_TARBALL / LAKEPORT_TAILWIND_URL files\n" ++
  "  --force        Re-run installation into managed cache directory even if present\n" ++
  "  --json         Emit structured JSON output\n" ++
  "  --help, -h     Show this help message\n"

def parseArgs (args : List String) : Except String SetupOptions := do
  let mut opts : SetupOptions := {}
  let addTarget (ts : Array String) (t : String) : Array String :=
    if ts.contains t then ts else ts.push t
  for a in args do
    match a with
    | "--help" | "-h" => return { opts with showHelp := true }
    | "--web" => opts := { opts with targets := addTarget opts.targets "web" }
    | "--android" => opts := { opts with targets := addTarget opts.targets "android" }
    | "--ios" => opts := { opts with targets := addTarget opts.targets "ios" }
    | "--desktop" => opts := { opts with targets := addTarget opts.targets "desktop" }
    | "--all" =>
      opts := { opts with targets := #["web", "android", "ios", "desktop"] }
    | "--check" => opts := { opts with checkOnly := true }
    | "--dry-run" => opts := { opts with dryRun := true }
    | "--offline" => opts := { opts with offline := true }
    | "--force" => opts := { opts with force := true }
    | "--json" => opts := { opts with jsonOut := true }
    | other => throw s!"unknown option '{other}'"
  let finalTargets := if opts.targets.isEmpty then #["web"] else opts.targets
  return { opts with targets := finalTargets }

/-! ## Shared Versioned Runtime-Bundle Contract (Embedded JSON) -/

/-- Single versioned contract JSON shared between `Setup.lean` and `scripts/release/package-cli.sh`. -/
def embeddedRuntimeBundleContractJson : String :=
  include_str "runtime-bundle-contract.json"

structure RuntimeBundleContract where
  contractSchema : String
  bundleSchema : String
  supportedSchemas : Array String
  legacySchemas : Array String
  releaseRepository : String
  defaultReleaseBaseUrl : String
  assetPrefix : String
  assetSuffix : String
  checksumsFilename : String
  supportedTargets : Array String
  pinLean : String
  pinLeanToolchain : String
  pinEmsdk : String
  pinTailwind : String
  capabilities : Array String
  v3Capabilities : Array String := #[]
  v3DarwinCapabilities : Array String := #["apple-runtime-v1"]
  v3Win32Capabilities : Array String := #["windows-desktop-v1"]
  supportedAndroidAbis : Array String := #["arm64-v8a", "x86_64"]
  supportedAppleTargets : Array String := #["macos-x86_64", "macos-arm64", "ios-sim-x86_64", "ios-sim-arm64", "ios-arm64"]
  supportedWindowsTargets : Array String := #["x64"]
  allowedTopLevelDirs : Array String
  allowedTopLevelFiles : Array String
  requiredFiles : Array String
  requiredArchiveFiles : Array String
  requiredWebrtPins : Array (String × String)
  requiredClosureRoots : Array String
  requiredSdkPackages : Array String
  requiredNonEmptyPrefixes : Array String
  /-- Sysroot archives required per bundle schema (v2: legacy -noexcept set; v3: the -fwasm-exceptions set real builds link). -/
  v2RequiredEmCacheFiles : Array String := #[]
  v3RequiredEmCacheFiles : Array String := #[]
  deriving Repr, Inhabited, BEq

def parseRuntimeBundleContract (raw : String) : Except String RuntimeBundleContract := do
  let j ← Lean.Json.parse raw
  let getStr (obj : Lean.Json) (k : String) : Except String String :=
    obj.getObjValAs? String k
  let getStrArr (obj : Lean.Json) (k : String) : Except String (Array String) :=
    obj.getObjValAs? (Array String) k
  let getOptStrArr (obj : Lean.Json) (k : String) (dflt : Array String) : Except String (Array String) :=
    match obj.getObjVal? k with
    | .ok _ => obj.getObjValAs? (Array String) k
    | .error _ => .ok dflt
  let pinsObj ← j.getObjVal? "pins"
  let webrtPinsObj ← j.getObjVal? "required_webrt_pins"
  let mut webrtPins : Array (String × String) := #[]
  for (k, v) in jsonObjToArray webrtPinsObj do
    match v.getStr? with
    | .ok s => webrtPins := webrtPins.push (k, s.toLower)
    | .error e => throw s!"required_webrt_pins[{k}]: {e}"
  return {
    contractSchema := ← getStr j "contract_schema"
    bundleSchema := ← getStr j "bundle_schema"
    supportedSchemas := ← getStrArr j "supported_schemas"
    legacySchemas := ← getStrArr j "legacy_schemas"
    releaseRepository := ← getStr j "release_repository"
    defaultReleaseBaseUrl := ← getStr j "default_release_base_url"
    assetPrefix := ← getStr j "asset_prefix"
    assetSuffix := ← getStr j "asset_suffix"
    checksumsFilename := ← getStr j "checksums_filename"
    supportedTargets := ← getStrArr j "supported_targets"
    pinLean := ← getStr pinsObj "lean"
    pinLeanToolchain := ← getStr pinsObj "leanToolchain"
    pinEmsdk := ← getStr pinsObj "emsdk"
    pinTailwind := ← getStr pinsObj "tailwind"
    capabilities := ← getStrArr j "capabilities"
    v3Capabilities := ← getOptStrArr j "v3_capabilities" #[]
    v3DarwinCapabilities := ← getOptStrArr j "v3_darwin_capabilities" #["apple-runtime-v1"]
    v3Win32Capabilities := ← getOptStrArr j "v3_win32_capabilities" #["windows-desktop-v1"]
    supportedAndroidAbis := ← getOptStrArr j "supported_android_abis" #["arm64-v8a", "x86_64"]
    supportedAppleTargets := ← getOptStrArr j "supported_apple_targets" #["macos-x86_64", "macos-arm64", "ios-sim-x86_64", "ios-sim-arm64", "ios-arm64"]
    supportedWindowsTargets := ← getOptStrArr j "supported_windows_targets" #["x64"]
    allowedTopLevelDirs := ← getStrArr j "allowed_top_level_dirs"
    allowedTopLevelFiles := ← getStrArr j "allowed_top_level_files"
    requiredFiles := ← getStrArr j "required_files"
    requiredArchiveFiles := ← getStrArr j "required_archive_files"
    requiredWebrtPins := webrtPins
    requiredClosureRoots := ← getStrArr j "required_closure_roots"
    requiredSdkPackages := ← getStrArr j "required_sdk_packages"
    requiredNonEmptyPrefixes := ← getStrArr j "required_non_empty_prefixes"
    v2RequiredEmCacheFiles := ← getOptStrArr j "v2_required_em_cache_files" #[]
    v3RequiredEmCacheFiles := ← getOptStrArr j "v3_required_em_cache_files" #[]
  }

def loadEmbeddedContract : Except String RuntimeBundleContract :=
  parseRuntimeBundleContract embeddedRuntimeBundleContractJson

/-! ## Pure Validation & Release-Resolution Decision Functions (Kernel-Provable) -/

def pureIsWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r'

def pureIsWsByte (b : UInt8) : Bool :=
  b == 32 || b == 9 || b == 10 || b == 13

private def pureBytesToStr (bs : List UInt8) : String :=
  if bs.all (· < 128) then
    String.ofList (bs.map fun b => Char.ofNat b.toNat)
  else
    match String.fromUTF8? (ByteArray.mk bs.toArray) with
    | some s => s
    | none => ""

def dropRightByte (target : UInt8) (bs : List UInt8) : List UInt8 :=
  (bs.reverse.dropWhile (· == target)).reverse

def pureTrim (s : String) : String :=
  let bs := s.toByteArray.data.toList
  match bs with
  | [] => s
  | b0 :: _ =>
    if !pureIsWsByte b0 && (match bs.getLast? with | some bl => !pureIsWsByte bl | none => true) then s
    else if bs.all (· < 128) then
      pureBytesToStr (((bs.dropWhile pureIsWsByte).reverse.dropWhile pureIsWsByte).reverse)
    else
      String.ofList (((s.toList.dropWhile pureIsWs).reverse.dropWhile pureIsWs).reverse)

def pureDrop (s : String) (n : Nat) : String :=
  if n == 0 then s
  else
    let bs := s.toByteArray.data.toList
    if bs.all (· < 128) then pureBytesToStr (bs.drop n)
    else String.ofList (s.toList.drop n)

def pureTake (s : String) (n : Nat) : String :=
  let bs := s.toByteArray.data.toList
  if bs.all (· < 128) then
    if n >= bs.length then s else pureBytesToStr (bs.take n)
  else
    String.ofList (s.toList.take n)

def pureCharLen (s : String) : Nat :=
  let bs := s.toByteArray.data.toList
  if bs.all (· < 128) then bs.length else s.toList.length

def pureToLower (s : String) : String :=
  let bs := s.toByteArray.data.toList
  if bs.all (fun b => !(b >= 65 && b <= 90)) then s
  else if bs.all (· < 128) then
    pureBytesToStr (bs.map fun b => if b >= 65 && b <= 90 then b + 32 else b)
  else
    String.ofList (s.toList.map fun c =>
      if c >= 'A' && c <= 'Z' then Char.ofNat (c.toNat + 32) else c)

def listHasPrefix : List Char → List Char → Bool
  | _, [] => true
  | [], _ :: _ => false
  | x :: xs, y :: ys => x == y && listHasPrefix xs ys

def listHasPrefixBytes : List UInt8 → List UInt8 → Bool
  | _, [] => true
  | [], _ :: _ => false
  | x :: xs, y :: ys => x == y && listHasPrefixBytes xs ys

def bytesMatchAtAux (hay needle : ByteArray) (offset : Nat) : Nat → Nat → Bool
  | 0, _ => true
  | fuel + 1, i =>
    if hay.get! (offset + i) == needle.get! i then
      bytesMatchAtAux hay needle offset fuel (i + 1)
    else
      false

def pureStartsWith (s pfx : String) : Bool :=
  listHasPrefixBytes s.toByteArray.data.toList pfx.toByteArray.data.toList

def pureEndsWith (s sfx : String) : Bool :=
  listHasPrefixBytes s.toByteArray.data.toList.reverse sfx.toByteArray.data.toList.reverse

private def pureSplitByteAux (sep : UInt8) : List UInt8 → List UInt8 → List String
  | [], cur => [pureBytesToStr cur.reverse]
  | b :: bs, cur =>
    if b == sep then
      pureBytesToStr cur.reverse :: pureSplitByteAux sep bs []
    else
      pureSplitByteAux sep bs (b :: cur)

def pureSplitCharAux (sep : Char) : List Char → List Char → List String
  | [], cur => [String.ofList cur.reverse]
  | c :: cs, cur =>
    if c == sep then
      String.ofList cur.reverse :: pureSplitCharAux sep cs []
    else
      pureSplitCharAux sep cs (c :: cur)

def pureSplitChar (s : String) (sep : Char) : List String :=
  if sep.toNat < 128 then
    pureSplitByteAux (UInt8.ofNat sep.toNat) s.toByteArray.data.toList []
  else
    pureSplitCharAux sep s.toList []

def listCharLt : List Char → List Char → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys =>
    if x == y then listCharLt xs ys else x.toNat < y.toNat

def listByteLt : List UInt8 → List UInt8 → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys =>
    if x == y then listByteLt xs ys else x.toNat < y.toNat

def pureStrLt (a b : String) : Bool :=
  listByteLt a.toByteArray.data.toList b.toByteArray.data.toList

def pureDropRightWhile (s : String) (p : Char → Bool) : String :=
  String.ofList ((s.toList.reverse.dropWhile p).reverse)

def pureDropRightAsciiByte (s : String) (target : UInt8) : String :=
  let bs := s.toByteArray.data.toList
  if bs.getLast? != some target then s
  else if bs.all (· < 128) then pureBytesToStr (dropRightByte target bs)
  else pureDropRightWhile s (fun c => c.toNat == target.toNat)

def pureContains [BEq α] (xs : Array α) (x : α) : Bool :=
  xs.toList.any (· == x)

def pureMergeByAux {α : Type} (lt : α → α → Bool) : Nat → List α → List α → List α
  | 0, xs, ys => xs ++ ys
  | _ + 1, [], ys => ys
  | _ + 1, xs, [] => xs
  | fuel + 1, x :: xs, y :: ys =>
    if lt x y then x :: pureMergeByAux lt fuel xs (y :: ys)
    else y :: pureMergeByAux lt fuel (x :: xs) ys

def pureSplitHalf {α : Type} : List α → List α × List α
  | [] => ([], [])
  | [x] => ([x], [])
  | x :: y :: rest =>
    let (a, b) := pureSplitHalf rest
    (x :: a, y :: b)

def pureMergeSortFuel {α : Type} (lt : α → α → Bool) : Nat → List α → List α
  | 0, xs => xs
  | _ + 1, [] => []
  | _ + 1, [x] => [x]
  | fuel + 1, xs =>
    let (a, b) := pureSplitHalf xs
    let sa := pureMergeSortFuel lt fuel a
    let sb := pureMergeSortFuel lt fuel b
    pureMergeByAux lt (sa.length + sb.length) sa sb

def pureMergeSort {α : Type} (lt : α → α → Bool) (xs : Array α) : Array α :=
  (pureMergeSortFuel lt (xs.size + 1) xs.toList).toArray

def pureSortedLookupAux (sorted : Array (String × String)) (key : String) : Nat → Nat → Nat → Option String
  | 0, _, _ => none
  | fuel + 1, lo, hi =>
    if lo >= hi then none
    else
      let mid := (lo + hi) / 2
      let (k, v) := sorted[mid]!
      if k == key then some v
      else if pureStrLt k key then pureSortedLookupAux sorted key fuel (mid + 1) hi
      else pureSortedLookupAux sorted key fuel lo mid

def pureSortedLookup (sorted : Array (String × String)) (key : String) : Option String :=
  pureSortedLookupAux sorted key (sorted.size + 1) 0 sorted.size

def listHasDupKey : List (String × String) → Option String
  | [] => none
  | [_] => none
  | (k1, _) :: (k2, v2) :: rest =>
    if k1 == k2 then some k1 else listHasDupKey ((k2, v2) :: rest)

def listHasDupStr : List String → Option String
  | [] => none
  | [_] => none
  | a :: b :: rest =>
    if a == b then some a else listHasDupStr (b :: rest)

def pureHasDuplicateSortedKeys (sorted : Array (String × String)) : Option String :=
  listHasDupKey sorted.toList

def isHexChar (c : Char) : Bool :=
  (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')

def isHexByte (b : UInt8) : Bool :=
  (b >= 48 && b <= 57) || (b >= 97 && b <= 102) || (b >= 65 && b <= 70)

def isValidHex64 (s : String) : Bool :=
  let bs := s.toByteArray.data.toList
  bs.length == 64 && bs.all isHexByte && bs.any (fun b => b != 48)

def isAsciiAlphaNum (c : Char) : Bool :=
  (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')

def isAllowedVersionChar (c : Char) : Bool :=
  isAsciiAlphaNum c || c == '.' || c == '-' || c == '_' || c == '+'

def hasControlOrWhitespace (s : String) : Bool :=
  s.toByteArray.data.toList.any fun b => b < 33 || b == 127

def hasDoubleDot : List Char → Bool
  | '.' :: '.' :: _ => true
  | _ :: rest => hasDoubleDot rest
  | [] => false

def hasSchemeSepChars : List Char → Bool
  | ':' :: '/' :: '/' :: _ => true
  | _ :: rest => hasSchemeSepChars rest
  | [] => false

/-- Validate a release version token (`"latest"` or strict ASCII release/version identifier).
    Rejects path traversal, slashes, query/fragment/percent injection, whitespace, and control bytes. -/
def validateVersionToken (raw : String) : Except String String :=
  let cs := raw.toList
  match cs with
  | [] => .error "release version must not be empty"
  | c0 :: _ =>
    if cs.length > 128 then
      .error s!"release version exceeds maximum length (128): '{raw}'"
    else if !isAsciiAlphaNum c0 then
      .error s!"release version must start with an ASCII letter or digit: '{raw}'"
    else if !cs.all isAllowedVersionChar then
      .error s!"release version contains disallowed characters: '{raw}'"
    else if hasDoubleDot cs then
      .error s!"release version must not contain '..': '{raw}'"
    else
      .ok raw

inductive ReleaseBaseKind where
  | githubReleases
  | httpMirror
  | localDir
  deriving Repr, Inhabited, BEq, DecidableEq

structure ReleaseBaseSpec where
  kind : ReleaseBaseKind
  normalizedBase : String
  normalizedFromLegacy : Bool := false
  deriving Repr, Inhabited, BEq

def hasSchemeSepBytes : List UInt8 → Bool
  | 58 :: 47 :: 47 :: _ => true
  | _ :: rest => hasSchemeSepBytes rest
  | [] => false

def stripTrailingSlashes (s : String) : String :=
  let trimmed := pureDropRightAsciiByte s 47
  if trimmed.isEmpty && pureStartsWith s "/" then "/" else trimmed

def containsSchemeSep (s : String) : Bool :=
  hasSchemeSepBytes s.toByteArray.data.toList

/-- Normalize a release base URL or local directory path.
    - Canonical GitHub releases base: `.../releases`
    - Legacy GitHub override: `.../releases/download` -> normalized to `.../releases`
    - Generic HTTP(S) mirror: `http(s)://...`
    - Local mirror: `file:///...` or plain directory path
    Rejects unsupported URL schemes, query/fragment injection, control chars, and whitespace. -/
def normalizeReleaseBaseUrl (rawBase : String) : Except String ReleaseBaseSpec :=
  let trimmed := pureTrim rawBase
  if trimmed.isEmpty then
    .error "release base URL must not be empty"
  else if hasControlOrWhitespace trimmed then
    .error s!"release base URL contains whitespace or control characters: '{trimmed}'"
  else if trimmed.toByteArray.data.toList.any (fun b => b == 63 || b == 35) then
    .error s!"release base URL must not contain query or fragment characters: '{trimmed}'"
  else if pureStartsWith trimmed "file://" then
    let localPart := pureDrop trimmed 7
    if localPart.isEmpty then
      .error "file:// release base URL must specify a directory path"
    else
      .ok { kind := .localDir, normalizedBase := stripTrailingSlashes localPart, normalizedFromLegacy := false }
  else if pureStartsWith trimmed "http://" || pureStartsWith trimmed "https://" then
    let schemeLen := if pureStartsWith trimmed "https://" then 8 else 7
    let afterScheme := pureDrop trimmed schemeLen
    let clean := stripTrailingSlashes trimmed
    let cleanLen := pureCharLen clean
    if afterScheme.isEmpty || pureStartsWith afterScheme "/" || cleanLen <= schemeLen then
      .error s!"release base URL is missing host: '{trimmed}'"
    else if (pureSplitChar afterScheme '/').any (· == "..") then
      .error s!"release base URL must not contain '..' path traversal: '{trimmed}'"
    else if pureEndsWith clean "/releases/download" then
      let stripped := pureTake clean (cleanLen - 9)
      .ok { kind := .githubReleases, normalizedBase := stripped, normalizedFromLegacy := true }
    else if pureEndsWith clean "/releases/latest/download" then
      let stripped := pureTake clean (cleanLen - 16)
      .ok { kind := .githubReleases, normalizedBase := stripped, normalizedFromLegacy := true }
    else if pureEndsWith clean "/releases" then
      .ok { kind := .githubReleases, normalizedBase := clean, normalizedFromLegacy := false }
    else
      .ok { kind := .httpMirror, normalizedBase := clean, normalizedFromLegacy := false }
  else if containsSchemeSep trimmed then
    .error s!"unsupported release base URL scheme (only https://, http://, file://, or local dir allowed): '{trimmed}'"
  else
    .ok { kind := .localDir, normalizedBase := stripTrailingSlashes trimmed, normalizedFromLegacy := false }

structure ReleasePlan where
  baseSpec : ReleaseBaseSpec
  requestedVersion : String
  target : String
  checksumsUrls : Array String
  assetHint : String
  deriving Repr, Inhabited, BEq

def versionRawAndTag (ver : String) : String × String :=
  if pureStartsWith ver "v" && pureCharLen ver > 1 then
    (pureDrop ver 1, ver)
  else
    (ver, "v" ++ ver)

def pushUnique (xs : Array String) (x : String) : Array String :=
  if pureContains xs x then xs else xs.push x

/-- Build the deterministic checksums discovery plan for `latest` or an explicit version.
    Never invents a nonexistent unversioned `lakeport-runtime-<target>.tar.gz` filename. -/
def planRuntimeRelease (contract : RuntimeBundleContract)
    (rawBaseOpt rawVerOpt : Option String) (target : String) : Except String ReleasePlan := do
  if !pureContains contract.supportedTargets target then
    throw s!"unsupported runtime bundle target '{target}'"
  let baseRaw := match rawBaseOpt with
    | some b => if (pureTrim b).isEmpty then contract.defaultReleaseBaseUrl else b
    | none => contract.defaultReleaseBaseUrl
  let verRaw := match rawVerOpt with
    | some v => if (pureTrim v).isEmpty then "latest" else pureTrim v
    | none => "latest"
  let baseSpec ← normalizeReleaseBaseUrl baseRaw
  let ver ← validateVersionToken verRaw
  let sumsFile := contract.checksumsFilename
  let assetHint :=
    if ver == "latest" then
      s!"{contract.assetPrefix}<version>-{target}{contract.assetSuffix}"
    else
      let (rawVer, _) := versionRawAndTag ver
      s!"{contract.assetPrefix}{rawVer}-{target}{contract.assetSuffix}"
  let checksumsUrls : Array String :=
    match baseSpec.kind with
    | .githubReleases =>
      if ver == "latest" then
        #[s!"{baseSpec.normalizedBase}/latest/download/{sumsFile}"]
      else
        let (_, tag) := versionRawAndTag ver
        #[s!"{baseSpec.normalizedBase}/download/{tag}/{sumsFile}"]
    | .httpMirror =>
      if ver == "latest" then
        #[s!"{baseSpec.normalizedBase}/latest/{sumsFile}"]
      else
        let (_, tag) := versionRawAndTag ver
        #[s!"{baseSpec.normalizedBase}/{tag}/{sumsFile}"]
    | .localDir =>
      let b := baseSpec.normalizedBase
      if ver == "latest" then
        let c0 : Array String := #[]
        let c1 :=
          if pureEndsWith b "/releases" then
            pushUnique (pushUnique (pushUnique c0 s!"file://{b}/latest/download/{sumsFile}") s!"file://{b}/latest/{sumsFile}") s!"file://{b}/{sumsFile}"
          else if pureEndsWith b "/releases/download" then
            let relBase := pureTake b (pureCharLen b - 9)
            pushUnique (pushUnique (pushUnique c0 s!"file://{relBase}/latest/download/{sumsFile}") s!"file://{b}/latest/{sumsFile}") s!"file://{b}/{sumsFile}"
          else
            pushUnique (pushUnique (pushUnique c0 s!"file://{b}/{sumsFile}") s!"file://{b}/latest/download/{sumsFile}") s!"file://{b}/latest/{sumsFile}"
        c1
      else
        let (rawVer, tag) := versionRawAndTag ver
        let c0 : Array String := #[]
        let c1 :=
          if pureEndsWith b "/releases" then
            let a := pushUnique c0 s!"file://{b}/download/{tag}/{sumsFile}"
            let a := pushUnique a s!"file://{b}/download/{rawVer}/{sumsFile}"
            let a := pushUnique a s!"file://{b}/{tag}/{sumsFile}"
            let a := pushUnique a s!"file://{b}/{rawVer}/{sumsFile}"
            pushUnique a s!"file://{b}/{sumsFile}"
          else
            let a := pushUnique c0 s!"file://{b}/download/{tag}/{sumsFile}"
            let a := pushUnique a s!"file://{b}/{tag}/{sumsFile}"
            let a := pushUnique a s!"file://{b}/{rawVer}/{sumsFile}"
            pushUnique a s!"file://{b}/{sumsFile}"
        c1
  return {
    baseSpec := baseSpec
    requestedVersion := ver
    target := target
    checksumsUrls := checksumsUrls
    assetHint := assetHint
  }

def isSafeBasename (name : String) : Bool :=
  !name.isEmpty &&
  !hasControlOrWhitespace name &&
  !name.toByteArray.data.toList.any (fun b => b == 47 || b == 92 || b == 58) &&
  name != "." && name != ".."

/-- Strictly parse `SHA256SUMS.txt`. Rejects any malformed line, invalid/zero hash,
    path-traversing filename, or duplicate filename entry. -/
def parseSha256SumsStrict (sumsText : String) : Except String (Array (String × String)) := do
  let mut entries : Array (String × String) := #[]
  let mut seen : Array String := #[]
  let mut lineNo : Nat := 0
  for rawLine in pureSplitChar sumsText '\n' do
    lineNo := lineNo + 1
    let noCr := pureDropRightAsciiByte rawLine 13
    let line := pureTrim noCr
    if line.isEmpty || pureStartsWith line "#" then
      continue
    let parts := (pureSplitChar line ' ').foldl (init := ([] : List String)) fun acc seg =>
      acc ++ ((pureSplitChar seg '\t').filter (!·.isEmpty))
    if parts.length != 2 then
      throw s!"malformed SHA256SUMS line {lineNo}: expected '<sha256>  <filename>'"
    let hash := pureToLower parts[0]!
    if !isValidHex64 hash then
      throw s!"invalid or placeholder SHA-256 on line {lineNo}: '{parts[0]!}'"
    let rawName := parts[1]!
    let strippedStar := if pureStartsWith rawName "*" then pureDrop rawName 1 else rawName
    let cleaned := if pureStartsWith strippedStar "./" then pureDrop strippedStar 2 else strippedStar
    if !isSafeBasename cleaned then
      throw s!"unsafe or invalid asset filename on SHA256SUMS line {lineNo}: '{rawName}'"
    if pureContains seen cleaned then
      throw s!"duplicate SHA256SUMS entry for '{cleaned}' on line {lineNo}"
    seen := seen.push cleaned
    entries := entries.push (cleaned, hash)
  if entries.isEmpty then
    throw "SHA256SUMS.txt contains no checksum entries"
  return entries

structure ResolvedChecksumEntry where
  assetName : String
  resolvedVersion : String
  sha256 : String
  deriving Repr, Inhabited, BEq

/-- Resolve the unique versioned runtime bundle asset from strict-parsed `SHA256SUMS.txt`.
    Rejects unversioned names, missing matches, malformed checksums, and ambiguous duplicates. -/
def resolveRuntimeChecksumEntry (contract : RuntimeBundleContract)
    (sumsText : String) (target : String) (requestedVersion : String) :
    Except String ResolvedChecksumEntry := do
  if !pureContains contract.supportedTargets target then
    throw s!"unsupported runtime target '{target}'"
  let reqVer ← validateVersionToken requestedVersion
  let entries ← parseSha256SumsStrict sumsText
  let pfx := contract.assetPrefix
  let sfx := s!"-{target}{contract.assetSuffix}"
  let pfxLen := pureCharLen pfx
  let sfxLen := pureCharLen sfx
  let mut matched : Array ResolvedChecksumEntry := #[]
  for (name, hash) in entries.toList do
    let nameLen := pureCharLen name
    if pureStartsWith name pfx && pureEndsWith name sfx && nameLen > pfxLen + sfxLen then
      let verPart := pureTake (pureDrop name pfxLen) (nameLen - pfxLen - sfxLen)
      match validateVersionToken verPart with
      | .error _ =>
        throw s!"SHA256SUMS.txt contains runtime asset with invalid version token: '{name}'"
      | .ok validVer =>
        if validVer == "latest" then
          throw s!"SHA256SUMS.txt contains disallowed 'latest' versioned runtime asset: '{name}'"
        let matchesReq :=
          if reqVer == "latest" then true
          else
            let (rawReq, tagReq) := versionRawAndTag reqVer
            validVer == rawReq || validVer == tagReq
        if matchesReq then
          matched := matched.push { assetName := name, resolvedVersion := validVer, sha256 := hash }
  if matched.isEmpty then
    throw s!"SHA256SUMS.txt does not list a versioned runtime bundle matching '{pfx}<version>{sfx}' for version '{reqVer}'"
  if matched.size > 1 then
    let names := ", ".intercalate (matched.toList.map (·.assetName))
    throw s!"SHA256SUMS.txt is ambiguous for target '{target}' version '{reqVer}': multiple matches ({names})"
  return matched[0]!

def lookupExactChecksumEntry (sumsText : String) (assetName : String) : Except String String := do
  if !isSafeBasename assetName then
    throw s!"invalid asset basename '{assetName}'"
  let entries ← parseSha256SumsStrict sumsText
  match entries.toList.find? (fun (n, _) => n == assetName) with
  | some (_, hash) => return hash
  | none => throw s!"SHA256SUMS.txt does not list '{assetName}'"

/-! ## Pure Tar Entry & Bundle Layout Validation -/

def isSafeRelPath (p : String) : Bool :=
  let bs := p.toByteArray.data.toList
  if bs.all (· < 128) then
    !bs.isEmpty &&
    !(bs.any fun b => b < 32 || b == 127 || b == 92) &&
    bs.head? != some 47 &&
    !(match bs with | _ :: 58 :: _ => true | _ => false) &&
    (pureSplitByteAux 47 bs []).all fun seg => !seg.isEmpty && seg != "." && seg != ".."
  else
    let cs := p.toList
    !cs.isEmpty &&
    !(cs.any fun c => c.toNat < 32 || c.toNat == 127 || c == '\\') &&
    !pureStartsWith p "/" &&
    !(match cs with | _ :: ':' :: _ => true | _ => false) &&
    (pureSplitChar p '/').all fun seg => !seg.isEmpty && seg != "." && seg != ".."

def isAllowedBundleRelPath (contract : RuntimeBundleContract) (rel : String) (isDir : Bool) : Bool :=
  if !isSafeRelPath rel then false
  else
    let segs := pureSplitChar rel '/'
    match segs with
    | [] => false
    | [single] =>
      if isDir then pureContains contract.allowedTopLevelDirs single
      else pureContains contract.allowedTopLevelFiles single
    | top :: _ =>
      if !isDir && rel == "closure/receipt.json" then false
      else pureContains contract.allowedTopLevelDirs top

def isSafeTarModeChars (modeChars : List Char) : Bool :=
  modeChars.length == 9 &&
  modeChars.all fun c => c == '-' || c == 'r' || c == 'w' || c == 'x'

def isSafeTarModeBytes (modeBytes : List UInt8) : Bool :=
  modeBytes.length == 9 &&
  modeBytes.all fun b => b == 45 || b == 114 || b == 119 || b == 120

def splitOutputLines (s : String) : Array String :=
  let raw := pureSplitChar s '\n'
  match raw.reverse with
  | "" :: rest => rest.reverse.toArray
  | _ => raw.toArray

def normalizeTarMemberPath (rawName : String) (isDir : Bool) : Except String (Option String) := do
  let bs := rawName.toByteArray.data.toList
  if bs.all (· < 128) then
    if bs.isEmpty then
      throw "empty tar member path rejected"
    if bs.any fun b => b < 32 || b == 127 then
      throw s!"tar member with control character rejected: '{rawName}'"
    if bs.contains 92 then
      throw s!"tar member with backslash rejected: '{rawName}'"
    if bs.head? == some 47 then
      throw s!"unsafe absolute tar member rejected: '{rawName}'"
    match bs with
    | _ :: 58 :: _ => throw s!"unsafe drive-prefixed tar member rejected: '{rawName}'"
    | _ => pure ()
    if isDir && (rawName == "." || rawName == "./") then
      return none
    let withoutDot := if pureStartsWith rawName "./" then pureDrop rawName 2 else rawName
    if !isDir && pureEndsWith withoutDot "/" then
      throw s!"regular tar file ends with '/': '{rawName}'"
    let norm := if isDir && pureEndsWith withoutDot "/" then pureTake withoutDot (pureCharLen withoutDot - 1) else withoutDot
    if !isSafeRelPath norm then
      throw s!"unsafe path-traversing or malformed tar member rejected: '{rawName}'"
    return some norm
  else
    let cs := rawName.toList
    if cs.isEmpty then
      throw "empty tar member path rejected"
    if cs.any fun c => c.toNat < 32 || c.toNat == 127 then
      throw s!"tar member with control character rejected: '{rawName}'"
    if cs.contains '\\' then
      throw s!"tar member with backslash rejected: '{rawName}'"
    if pureStartsWith rawName "/" then
      throw s!"unsafe absolute tar member rejected: '{rawName}'"
    match cs with
    | _ :: ':' :: _ => throw s!"unsafe drive-prefixed tar member rejected: '{rawName}'"
    | _ => pure ()
    if isDir && (rawName == "." || rawName == "./") then
      return none
    let withoutDot := if pureStartsWith rawName "./" then pureDrop rawName 2 else rawName
    if !isDir && pureEndsWith withoutDot "/" then
      throw s!"regular tar file ends with '/': '{rawName}'"
    let norm := if isDir && pureEndsWith withoutDot "/" then pureTake withoutDot (withoutDot.toList.length - 1) else withoutDot
    if !isSafeRelPath norm then
      throw s!"unsafe path-traversing or malformed tar member rejected: '{rawName}'"
    return some norm

/-- Validate a single `(tar -tzf line, tar -tvzf line)` pair.
    Permits ONLY regular files (`-`) and directories (`d`) with non-special permission bits,
    safe normalized relative paths, and paths strictly inside the shared contract layout. -/
def validateTarEntryPair (contract : RuntimeBundleContract)
    (rawName rawVerbose : String) : Except String (Bool × Option String) :=
  let vbs := dropRightByte 13 rawVerbose.toByteArray.data.toList
  let cleanName := pureDropRightAsciiByte rawName 13
  match vbs with
  | [] => .error s!"malformed tar verbose entry: '{rawVerbose}'"
  | ftype :: rest =>
    if rest.length < 9 then
      .error s!"malformed tar verbose entry: '{rawVerbose}'"
    else if ftype != 45 && ftype != 100 then
      .error s!"unsafe tar entry type rejected (only regular files and directories allowed): '{cleanName}'"
    else if !isSafeTarModeBytes (rest.take 9) then
      .error s!"unsafe tar permission bits rejected (no setuid/setgid/sticky allowed): '{rawVerbose}'"
    else
      let isDir := ftype == 100
      match normalizeTarMemberPath cleanName isDir with
      | .error e => .error e
      | .ok none => .ok (true, none)
      | .ok (some norm) =>
        if !isAllowedBundleRelPath contract norm isDir then
          .error s!"tar member outside allowed runtime-bundle layout rejected: '{norm}'"
        else
          .ok (isDir, some norm)

def validateTarPairsAux (contract : RuntimeBundleContract) :
    List String → List String → List String → List String →
    Except String (List String × List String)
  | [], [], seenAll, files => .ok (seenAll.reverse, files.reverse)
  | n :: ns, v :: vs, seenAll, files =>
    match validateTarEntryPair contract n v with
    | .error e => .error e
    | .ok (_, none) => validateTarPairsAux contract ns vs seenAll files
    | .ok (isDir, some norm) =>
      validateTarPairsAux contract ns vs (norm :: seenAll) (if !isDir then norm :: files else files)
  | _, _, _, _ => .error "tar listing length mismatch"

/-- Validate full `tar -tzf` + `tar -tvzf` output before extraction.
    Rejects line mismatches (e.g. embedded newlines), unsafe types/modes/paths,
    duplicate members, file/dir collisions, and bundles missing `manifest.json`. -/
def validateTarListingPure (contract : RuntimeBundleContract)
    (namesOut verboseOut : String) : Except String (Array String) := do
  let nameLines := splitOutputLines namesOut
  let verboseLines := splitOutputLines verboseOut
  if nameLines.isEmpty then
    throw "tarball is empty"
  if nameLines.size != verboseLines.size then
    throw s!"tar listing mismatch ({nameLines.size} names vs {verboseLines.size} verbose lines; possible embedded newline)"
  let (seenAll, files) ← validateTarPairsAux contract nameLines.toList verboseLines.toList [] []
  let sortedSeen := pureMergeSort pureStrLt seenAll.toArray
  if let some dup := listHasDupStr sortedSeen.toList then
    throw s!"duplicate tar member rejected: '{dup}'"
  if !files.any (· == "manifest.json") then
    throw "tarball is missing required top-level manifest.json"
  return files.toArray

/-! ## Pure Manifest & Bundle Admission Decision -/

structure ValidatedBundleManifest where
  schema : String
  contractSchema : String
  version : String
  target : String
  files : Array (String × String)
  closureArchiveSha : String
  stdArchiveSha : String
  libleanrtSha : String
  libInitSha : String := ""
  libuvSha : String := ""
  cflagsSha : String := ""
  androidAbis : Array String := #[]
  appleTargets : Array String := #[]
  windowsTargets : Array String := #[]
  deriving Repr, Inhabited, BEq

def lookupPair (xs : Array (String × String)) (k : String) : Option String :=
  (xs.toList.find? (fun (a, _) => a == k)).map (·.2)

/-- Pure runtime-bundle manifest & file-bijection admission gate.
    - Explicitly recognizes & rejects legacy `lakeport.runtime-bundle/1` bundles.
    - Enforces schema v2, contract_schema, target, pinned Lean/EMSDK/Tailwind versions,
      required capabilities, required files, required webrt pins, non-empty prefixes,
      and exact SHA-256 bijection against `diskFiles` (excluding `manifest.json`). -/
def validateBundleManifestPure (contract : RuntimeBundleContract)
    (expectedTarget : String) (manifestJson : Lean.Json)
    (diskFiles : Array (String × String)) : Except String ValidatedBundleManifest := do
  let schema ← match manifestJson.getObjValAs? String "schema" with
    | .ok s => pure s
    | .error _ => throw "manifest.json missing string field 'schema'"
  if pureContains contract.legacySchemas schema then
    throw s!"legacy runtime bundle schema '{schema}' is incompatible with productive managed SDK bootstrap (requires '{contract.bundleSchema}' with closure .oleans, relocation manifest, webrt headers, em-cache, and SDK sources)"
  if !pureContains contract.supportedSchemas schema then
    throw s!"unsupported runtime bundle schema '{schema}' (expected '{contract.bundleSchema}')"
  let contractSchema ← match manifestJson.getObjValAs? String "contract_schema" with
    | .ok s => pure s
    | .error _ => throw "manifest.json missing string field 'contract_schema'"
  if contractSchema != contract.contractSchema then
    throw s!"runtime bundle contract_schema mismatch: got '{contractSchema}', expected '{contract.contractSchema}'"
  let versionRaw ← match manifestJson.getObjValAs? String "version" with
    | .ok s => pure s
    | .error _ => throw "manifest.json missing string field 'version'"
  let version ← validateVersionToken versionRaw
  if version == "latest" then
    throw "manifest.json version must be a concrete release version, not 'latest'"
  let target ← match manifestJson.getObjValAs? String "target" with
    | .ok s => pure s
    | .error _ => throw "manifest.json missing string field 'target'"
  if !pureContains contract.supportedTargets target then
    throw s!"manifest.json target '{target}' is not supported"
  if target != expectedTarget then
    throw s!"runtime bundle target mismatch: bundle is for '{target}', host is '{expectedTarget}'"
  let pinsObj ← match manifestJson.getObjVal? "pins" with
    | .ok j => pure j
    | .error _ => throw "manifest.json missing object field 'pins'"
  let pLean := (pinsObj.getObjValAs? String "lean").toOption.getD ""
  let pLeanTc := (pinsObj.getObjValAs? String "leanToolchain").toOption.getD ""
  let pEmsdk := (pinsObj.getObjValAs? String "emsdk").toOption.getD ""
  let pTailwind := (pinsObj.getObjValAs? String "tailwind").toOption.getD ""
  if pLean != contract.pinLean then
    throw s!"runtime bundle Lean pin mismatch: got '{pLean}', expected '{contract.pinLean}'"
  if pLeanTc != contract.pinLeanToolchain then
    throw s!"runtime bundle leanToolchain pin mismatch: got '{pLeanTc}', expected '{contract.pinLeanToolchain}'"
  if pEmsdk != contract.pinEmsdk then
    throw s!"runtime bundle EMSDK pin mismatch: got '{pEmsdk}', expected '{contract.pinEmsdk}'"
  if pTailwind != contract.pinTailwind then
    throw s!"runtime bundle Tailwind pin mismatch: got '{pTailwind}', expected '{contract.pinTailwind}'"
  let caps : Array String ← match manifestJson.getObjVal? "capabilities" with
    | .ok (.arr elems) =>
      match elems.toList.mapM (·.getStr?) with
      | .ok cs => pure cs.toArray
      | .error _ => throw "manifest.json 'capabilities' must be an array of strings"
    | _ => throw "manifest.json missing string-array field 'capabilities'"
  for reqCap in contract.capabilities.toList do
    if !pureContains caps reqCap then
      throw s!"runtime bundle missing required capability '{reqCap}'"
  let isV3 := schema == "lakeport.runtime-bundle/3"
  let isDarwinTarget := pureStartsWith target "darwin-"
  let isWin32Target := pureStartsWith target "win32-"
  if isV3 then
    for reqCap in contract.v3Capabilities.toList do
      if !pureContains caps reqCap then
        throw s!"runtime bundle v3 missing required capability '{reqCap}'"
    if isDarwinTarget then
      for reqCap in contract.v3DarwinCapabilities.toList do
        if !pureContains caps reqCap then
          throw s!"runtime bundle v3 ({target}) missing required Apple capability '{reqCap}'"
    if isWin32Target then
      for reqCap in contract.v3Win32Capabilities.toList do
        if !pureContains caps reqCap then
          throw s!"runtime bundle v3 ({target}) missing required Windows capability '{reqCap}'"
  let androidAbis : Array String ←
    if isV3 then
      match manifestJson.getObjVal? "android_abis" with
      | .ok (.arr elems) =>
        match elems.toList.mapM (·.getStr?) with
        | .ok abis =>
          if abis.isEmpty then
            throw "runtime bundle v3 manifest.json 'android_abis' must not be empty"
          for abi in abis do
            if !pureContains contract.supportedAndroidAbis abi then
              throw s!"runtime bundle v3 declares unsupported Android ABI '{abi}'"
          pure abis.toArray
        | .error _ => throw "manifest.json 'android_abis' must be an array of strings"
      | _ => throw "runtime bundle v3 manifest.json missing string-array field 'android_abis'"
    else
      pure #[]
  let appleTargets : Array String ←
    if isV3 && isDarwinTarget then
      match manifestJson.getObjVal? "apple_targets" with
      | .ok (.arr elems) =>
        match elems.toList.mapM (·.getStr?) with
        | .ok slices =>
          if slices.isEmpty then
            throw s!"runtime bundle v3 ({target}) manifest.json 'apple_targets' must not be empty"
          for sl in slices do
            if !pureContains contract.supportedAppleTargets sl then
              throw s!"runtime bundle v3 declares unsupported Apple target slice '{sl}'"
          pure slices.toArray
        | .error _ => throw "manifest.json 'apple_targets' must be an array of strings"
      | _ => throw s!"runtime bundle v3 ({target}) manifest.json missing string-array field 'apple_targets'"
    else
      pure #[]
  let windowsTargets : Array String ←
    if isV3 && isWin32Target then
      match manifestJson.getObjVal? "windows_targets" with
      | .ok (.arr elems) =>
        match elems.toList.mapM (·.getStr?) with
        | .ok archs =>
          if archs.isEmpty then
            throw s!"runtime bundle v3 ({target}) manifest.json 'windows_targets' must not be empty"
          for arch in archs do
            if !pureContains contract.supportedWindowsTargets arch then
              throw s!"runtime bundle v3 declares unsupported Windows target '{arch}'"
          pure archs.toArray
        | .error _ => throw "manifest.json 'windows_targets' must be an array of strings"
      | _ => throw s!"runtime bundle v3 ({target}) manifest.json missing string-array field 'windows_targets'"
    else
      pure #[]
  let filesObj ← match manifestJson.getObjVal? "files" with
    | .ok (.obj kvs) => pure (.obj kvs)
    | _ => throw "manifest.json missing object field 'files'"
  let rawPairs := jsonObjToArray filesObj
  if rawPairs.isEmpty then
    throw "manifest.json 'files' map must not be empty"
  let mut manifestArr : Array (String × String) := #[]
  for (rel, val) in rawPairs.toList do
    if rel == "manifest.json" || rel == "closure/receipt.json" then
      throw s!"manifest.json 'files' must not declare reserved entry '{rel}'"
    if !isAllowedBundleRelPath contract rel false then
      throw s!"manifest.json 'files' declares disallowed path '{rel}'"
    let shaRaw ← match val.getStr? with
      | .ok s => pure (pureToLower s)
      | .error _ => throw s!"manifest.json 'files[{rel}]' must be a SHA-256 string"
    if !isValidHex64 shaRaw then
      throw s!"manifest.json 'files[{rel}]' has invalid SHA-256 '{shaRaw}'"
    manifestArr := manifestArr.push (rel, shaRaw)

  let manifestSorted := pureMergeSort (fun a b => pureStrLt a.1 b.1) manifestArr
  if let some dup := pureHasDuplicateSortedKeys manifestSorted then
    throw s!"manifest.json 'files' contains duplicate entry '{dup}'"

  let diskSorted := pureMergeSort (fun a b => pureStrLt a.1 b.1)
    ((diskFiles.toList.map fun (rel, sha) => (rel, pureToLower sha)).toArray)
  if let some dupDisk := pureHasDuplicateSortedKeys diskSorted then
    throw s!"extracted runtime bundle disk inventory contains duplicate path '{dupDisk}'"

  if (pureSortedLookup diskSorted "manifest.json").isNone then
    throw "extracted runtime bundle is missing manifest.json on disk"

  -- Verify every declared file exists on disk with exact SHA-256
  for (rel, wantSha) in manifestSorted.toList do
    match pureSortedLookup diskSorted rel with
    | none => throw s!"runtime bundle missing declared file on disk: '{rel}'"
    | some gotSha =>
      if gotSha != wantSha then
        throw s!"runtime bundle file SHA-256 mismatch for '{rel}': expected {wantSha}, got {gotSha}"

  -- Verify NO undeclared stray file exists on disk
  for (rel, _) in diskSorted.toList do
    if rel != "manifest.json" && (pureSortedLookup manifestSorted rel).isNone then
      throw s!"runtime bundle contains undeclared stray file on disk: '{rel}'"

  -- Verify every contract-required file is present
  for reqFile in contract.requiredFiles.toList do
    if reqFile == "manifest.json" then
      if (pureSortedLookup diskSorted "manifest.json").isNone then
        throw "runtime bundle missing required file 'manifest.json'"
    else if (pureSortedLookup manifestSorted reqFile).isNone then
      throw s!"runtime bundle missing required file '{reqFile}'"

  -- Verify the schema-specific sysroot archive set
  for reqFile in (if isV3 then contract.v3RequiredEmCacheFiles else contract.v2RequiredEmCacheFiles).toList do
    if (pureSortedLookup manifestSorted reqFile).isNone then
      throw s!"runtime bundle missing required file '{reqFile}'"

  -- Verify pinned webrt hashes for v2 bundles (v3 hermetic bundles bind freshly rebuilt webrt hashes in files[])
  if !isV3 then
    for (pinRel, pinSha) in contract.requiredWebrtPins.toList do
      match pureSortedLookup manifestSorted pinRel with
      | none => throw s!"runtime bundle missing pinned webrt file '{pinRel}'"
      | some gotSha =>
        if gotSha != pureToLower pinSha then
          throw s!"runtime bundle webrt pin mismatch for '{pinRel}': expected {pureToLower pinSha}, got {gotSha}"

  -- For v3 bundles, verify Android runtime + framework archives and em-cache record
  if isV3 then
    if (pureSortedLookup manifestSorted "em-cache/lakeport-em-cache.json").isNone then
      throw "runtime bundle v3 missing required file 'em-cache/lakeport-em-cache.json'"
    for abi in androidAbis.toList do
      for rel in #[
        s!"android/{abi}/receipt.json",
        s!"android/{abi}/libInit_android.a",
        s!"android/{abi}/libleanrt_android.a",
        s!"android/{abi}/libuv.a",
        s!"android/{abi}/libStd_android.a",
        s!"android/{abi}/libLakeportFramework_android.a"
      ] do
        if (pureSortedLookup manifestSorted rel).isNone then
          throw s!"runtime bundle v3 missing required Android file '{rel}'"
    if isDarwinTarget then
      for slice in appleTargets.toList do
        let sfx := if pureStartsWith slice "ios-" then "ios" else "macos"
        for rel in #[
          s!"apple/{slice}/receipt.json",
          s!"apple/{slice}/libInit_{sfx}.a",
          s!"apple/{slice}/libleanrt_{sfx}.a",
          s!"apple/{slice}/libuv.a",
          s!"apple/{slice}/libStd_{sfx}.a",
          s!"apple/{slice}/libLakeportFramework_{sfx}.a",
          s!"apple/{slice}/include/lean/lean.h",
          s!"apple/{slice}/include/githash.h"
        ] do
          if (pureSortedLookup manifestSorted rel).isNone then
            throw s!"runtime bundle v3 ({target}) missing required Apple file '{rel}'"
    if isWin32Target then
      for arch in windowsTargets.toList do
        for rel in #[
          s!"windows/{arch}/receipt.json",
          s!"windows/{arch}/libComponentEntry2Closure.a"
        ] do
          if (pureSortedLookup manifestSorted rel).isNone then
            throw s!"runtime bundle v3 ({target}) missing required Windows closure file '{rel}'"

  -- Verify non-empty required directory prefixes
  for reqPfx in contract.requiredNonEmptyPrefixes.toList do
    let hasAny := manifestSorted.toList.any fun (rel, _) => pureStartsWith rel reqPfx
    if !hasAny then
      throw s!"runtime bundle contains no files under required prefix '{reqPfx}'"

  let some closureSha := pureSortedLookup manifestSorted "closure/archives/libComponentEntry2Closure.a"
    | throw "runtime bundle missing closure/archives/libComponentEntry2Closure.a"
  let some stdSha := pureSortedLookup manifestSorted "archives/libStd.a"
    | throw "runtime bundle missing archives/libStd.a"
  let some leanrtSha := pureSortedLookup manifestSorted "webrt/build/leanrt/libleanrt.a"
    | throw "runtime bundle missing webrt/build/leanrt/libleanrt.a"
  let libInitSha := (pureSortedLookup manifestSorted "webrt/build/init/libInit.a").getD ""
  let libuvSha := (pureSortedLookup manifestSorted "webrt/build/libuv/libuv.a").getD ""
  let cflagsSha := (pureSortedLookup manifestSorted "webrt/build/init/cflags.txt").getD ""

  return {
    schema := schema
    contractSchema := contractSchema
    version := version
    target := target
    files := manifestSorted
    closureArchiveSha := closureSha
    stdArchiveSha := stdSha
    libleanrtSha := leanrtSha
    libInitSha := libInitSha
    libuvSha := libuvSha
    cflagsSha := cflagsSha
    androidAbis := androidAbis
    appleTargets := appleTargets
    windowsTargets := windowsTargets
  }

/-! ## Pure Toolchain Config Merging (Preserves Operator Fields & Unrelated SHA-256s) -/

def mergeAssocList {α : Type} (existing : List (String × α)) (updates : List (String × α)) :
    List (String × α) :=
  let updateKeys := updates.map Prod.fst
  let kept := existing.filter fun (k, _) => !updateKeys.contains k
  kept ++ updates

/-- Merge managed runtime & discovered tool fields into an existing `toolchain.json`,
    preserving all unrelated operator top-level keys and unrelated `sha256` entries. -/
def mergeToolchainConfigJson (existing : Lean.Json)
    (managedFields : List (String × Lean.Json))
    (managedShas : List (String × String)) : Lean.Json :=
  let existingTop : List (String × Lean.Json) := (jsonObjToArray existing).toList
  let existingShas : List (String × Lean.Json) :=
    match existing.getObjVal? "sha256" with
    | .ok (.obj _) => (jsonObjToArray (existing.getObjVal? "sha256" |>.toOption.getD (.mkObj []))).toList
    | _ => []
  let shaUpdates : List (String × Lean.Json) :=
    managedShas.map fun (k, v) => (k, .str v)
  let mergedShas := mergeAssocList existingShas shaUpdates
  let topWithoutSha := existingTop.filter fun (k, _) => k != "sha256"
  let managedWithoutSha := managedFields.filter fun (k, _) => k != "sha256"
  let mergedTop := mergeAssocList topWithoutSha managedWithoutSha
  let finalFields :=
    if mergedShas.isEmpty then mergedTop
    else mergedTop ++ [("sha256", Lean.Json.mkObj mergedShas)]
  Lean.Json.mkObj finalFields

/-! ## Pure WebAssembly `ar` Archive Member Validation & Transaction Journal Validation -/

def arMagicBytes : Array UInt8 := #[0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a]
def wasmV1MagicBytes : Array UInt8 := #[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]

def byteArrayHasBytesAux (bs : ByteArray) (off : Nat) (want : Array UInt8) : Nat → Nat → Bool
  | 0, _ => true
  | rem + 1, i =>
    if bs.get! (off + i) != want[i]! then false
    else byteArrayHasBytesAux bs off want rem (i + 1)

def byteArrayHasBytesAt (bs : ByteArray) (off : Nat) (want : Array UInt8) : Bool :=
  if off + want.size > bs.size then false
  else byteArrayHasBytesAux bs off want want.size 0

def byteSliceToAsciiAux (bs : ByteArray) (off : Nat) : Nat → Nat → List Char → Option String
  | 0, _, acc => some (String.ofList acc.reverse)
  | rem + 1, i, acc =>
    let b := bs.get! (off + i)
    if b.toNat >= 128 then none
    else byteSliceToAsciiAux bs off rem (i + 1) (Char.ofNat b.toNat :: acc)

def byteSliceToAscii (bs : ByteArray) (off len : Nat) : Option String :=
  if off + len > bs.size then none
  else byteSliceToAsciiAux bs off len 0 []

def parseAsciiDecNatAux : List Char → Nat → Option Nat
  | [], acc => some acc
  | c :: cs, acc =>
    if c >= '0' && c <= '9' then parseAsciiDecNatAux cs (acc * 10 + (c.toNat - '0'.toNat))
    else none

def parseAsciiDecNatBytesAux : List UInt8 → Nat → Option Nat
  | [], acc => some acc
  | b :: bs, acc =>
    if b >= 48 && b <= 57 then parseAsciiDecNatBytesAux bs (acc * 10 + (b.toNat - 48))
    else none

def parseAsciiDecNat (s : String) : Option Nat :=
  let t := pureTrim s
  match t.toByteArray.data.toList with
  | [] => none
  | bs => parseAsciiDecNatBytesAux bs 0

def classifyNonWasmMemberBytes (bs : ByteArray) (off len : Nat) : String :=
  if len < 8 || off + len > bs.size then
    s!"CORRUPT_TRUNCATED({len}B)"
  else if byteArrayHasBytesAt bs off #[0x7f, 0x45, 0x4c, 0x46] then
    "ELF"
  else if byteArrayHasBytesAt bs off #[0x42, 0x43, 0xc0, 0xde] ||
          byteArrayHasBytesAt bs off #[0xde, 0xc0, 0x17, 0x0b] then
    "LLVM_BITCODE"
  else if byteArrayHasBytesAt bs off #[0xfe, 0xed, 0xfa, 0xce] ||
          byteArrayHasBytesAt bs off #[0xce, 0xfa, 0xed, 0xfe] ||
          byteArrayHasBytesAt bs off #[0xfe, 0xed, 0xfa, 0xcf] ||
          byteArrayHasBytesAt bs off #[0xcf, 0xfa, 0xed, 0xfe] ||
          byteArrayHasBytesAt bs off #[0xca, 0xfe, 0xba, 0xbe] then
    "MACH_O"
  else if byteArrayHasBytesAt bs off #[0x00, 0x61, 0x73, 0x6d] then
    "WASM_BAD_VERSION"
  else if len >= 20 then
    let sig1 : Nat := (bs.get! off).toNat + (bs.get! (off + 1)).toNat * 256
    let sig2 : Nat := (bs.get! (off + 2)).toNat + (bs.get! (off + 3)).toNat * 256
    if sig1 == 0x0000 && sig2 == 0xFFFF then "COFF_ANON_OR_BIGOBJ"
    else if sig1 == 0x014C || sig1 == 0x01C0 || sig1 == 0x01C4 || sig1 == 0x8664 || sig1 == 0xAA64 then "COFF"
    else "UNKNOWN"
  else
    "UNKNOWN"

def isArSpecialMember (name : String) : Bool :=
  name == "/" || name == "/SYM64/" ||
  name == "__.SYMDEF" || name == "__.SYMDEF SORTED" ||
  name == "__.SYMDEF_64" || name == "__.SYMDEF_64 SORTED"

def extractGnuLongNameAux (bs : ByteArray) (lnOff : Nat) : Nat → Nat → List Char → List Char
  | 0, _, acc => acc.reverse
  | rem + 1, i, acc =>
    let b := bs.get! (lnOff + i)
    if b == 0x2f || b == 0x0a || b == 0x00 then acc.reverse
    else extractGnuLongNameAux bs lnOff rem (i + 1) (Char.ofNat b.toNat :: acc)

def extractGnuLongName (bs : ByteArray) (lnOff lnLen relOff : Nat) : Option String :=
  if relOff >= lnLen || lnOff + lnLen > bs.size then none
  else
    let chars := extractGnuLongNameAux bs lnOff (lnLen - relOff) relOff []
    some (pureDropRightWhile (String.ofList chars) (fun c => c == '/' || c == '\r'))

def validateWasmArLoop (bs : ByteArray) :
    Nat → Nat → Nat → Nat → Array String → Except String (Array String)
  | 0, pos, _, _, _ =>
    .error s!"ar archive parsing exceeded step budget at offset {pos}"
  | fuel + 1, pos, lnOff, lnLen, members =>
    if pos == bs.size then
      if members.isEmpty then .error "ar archive contains zero WebAssembly object members"
      else .ok members
    else if pos + 60 > bs.size then
      .error s!"truncated ar member header at offset {pos}"
    else if bs.get! (pos + 58) != 0x60 || bs.get! (pos + 59) != 0x0a then
      .error s!"invalid ar member header trailer at offset {pos}"
    else
      match byteSliceToAscii bs pos 16, byteSliceToAscii bs (pos + 48) 10 with
      | none, _ | _, none =>
        .error s!"non-ASCII ar member header at offset {pos}"
      | some rawName, some rawSize =>
        match parseAsciiDecNat rawSize with
        | none => .error s!"invalid ar member size '{pureTrim rawSize}' at offset {pos}"
        | some sz =>
          let dataStart := pos + 60
          let dataEnd := dataStart + sz
          let pad := sz % 2
          if dataEnd > bs.size then
            .error s!"truncated ar member payload at offset {pos} (need {dataEnd}, have {bs.size})"
          else if dataEnd + pad > bs.size then
            .error s!"missing ar member alignment padding byte at offset {dataEnd}"
          else
            let nextPos := dataEnd + pad
            let stripped := pureTrim rawName
            if isArSpecialMember stripped then
              validateWasmArLoop bs fuel nextPos lnOff lnLen members
            else if stripped == "//" then
              validateWasmArLoop bs fuel nextPos dataStart sz members
            else
              let resolved : Except String (String × Nat × Nat) :=
                if pureStartsWith stripped "/" then
                  match parseAsciiDecNat (pureDrop stripped 1) with
                  | none => .error s!"invalid GNU longname reference '{stripped}'"
                  | some off =>
                    match extractGnuLongName bs lnOff lnLen off with
                    | none => .error s!"out-of-range GNU longname offset {off}"
                    | some nm => .ok (nm, dataStart, sz)
                else if pureStartsWith stripped "#1/" then
                  match parseAsciiDecNat (pureDrop stripped 3) with
                  | none => .error s!"invalid BSD extended member name '{stripped}'"
                  | some nlen =>
                    if nlen > sz then .error s!"BSD extended name length {nlen} exceeds member size {sz}"
                    else
                      let nm := (byteSliceToAscii bs dataStart nlen).getD stripped
                      .ok (pureDropRightAsciiByte nm 0, dataStart + nlen, sz - nlen)
                else
                  .ok (pureDropRightAsciiByte stripped 47, dataStart, sz)
              match resolved with
              | .error e => .error e
              | .ok (memberName, objOff, objLen) =>
                if objLen < 8 || !byteArrayHasBytesAt bs objOff wasmV1MagicBytes then
                  let fmt := classifyNonWasmMemberBytes bs objOff objLen
                  .error s!"ar archive member '{memberName}' is not a WebAssembly v1 object (detected {fmt})"
                else
                  validateWasmArLoop bs fuel nextPos lnOff lnLen (members.push memberName)

/-- Pure full-archive `ar` container + per-member WebAssembly v1 (`\x00asm\x01\x00\x00\x00`) validator.
    Rejects non-ar files, truncated headers/payloads, empty/symbol-table-only archives, and any
    non-Wasm member (ELF, COFF, Mach-O, LLVM bitcode, mixed, or wrong-version Wasm). -/
def validateWasmArArchiveBytes (bs : ByteArray) : Except String (Array String) :=
  if bs.size < 8 || !byteArrayHasBytesAt bs 0 arMagicBytes then
    .error "archive does not start with valid ar magic ('!<arch>\\n')"
  else
    validateWasmArLoop bs (bs.size + 1) 8 0 0 #[]

inductive TxPhase where
  | preparing
  | staged
  | runtimeSwapped
  | repoSwapped
  | committed
  | rolledBack
  deriving Repr, Inhabited, BEq, DecidableEq

def TxPhase.toString : TxPhase → String
  | .preparing => "preparing"
  | .staged => "staged"
  | .runtimeSwapped => "runtime_swapped"
  | .repoSwapped => "repo_swapped"
  | .committed => "committed"
  | .rolledBack => "rolled_back"

def parseTxPhase (s : String) : Except String TxPhase :=
  match s with
  | "preparing" => .ok .preparing
  | "staged" => .ok .staged
  | "runtime_swapped" => .ok .runtimeSwapped
  | "repo_swapped" => .ok .repoSwapped
  | "committed" => .ok .committed
  | "rolled_back" => .ok .rolledBack
  | other => .error s!"unknown transaction journal phase '{other}'"

inductive PrevRuntimeKind where
  | none
  | symlink
  | dir
  deriving Repr, Inhabited, BEq, DecidableEq

def PrevRuntimeKind.toString : PrevRuntimeKind → String
  | .none => "none"
  | .symlink => "symlink"
  | .dir => "dir"

inductive PrevRepoKind where
  | none
  | symlink
  deriving Repr, Inhabited, BEq, DecidableEq

def PrevRepoKind.toString : PrevRepoKind → String
  | .none => "none"
  | .symlink => "symlink"

structure ValidatedTxJournal where
  phase : TxPhase
  newGenName : String
  prevRuntimeKind : PrevRuntimeKind
  prevRuntimeTarget : String
  prevRuntimeBackupName : String
  prevRepoKind : PrevRepoKind
  prevRepoTarget : String
  prevConfigExisted : Bool
  prevConfigBackupName : String
  deriving Repr, Inhabited, BEq

def isSafeGenChildName (s : String) : Bool :=
  isSafeBasename s && !pureStartsWith s "."

def extractConfinedBasename (expectedDirPrefix rawPath : String) : Except String String :=
  let cleanPrefix := stripTrailingSlashes expectedDirPrefix ++ "/"
  if !pureStartsWith rawPath cleanPrefix then
    .error s!"journal path '{rawPath}' escapes expected prefix '{cleanPrefix}'"
  else
    let rest := pureDrop rawPath (pureCharLen cleanPrefix)
    if !isSafeBasename rest then
      .error s!"journal path '{rawPath}' does not name a direct safe child under '{cleanPrefix}'"
    else
      .ok rest

/-- Pure fail-closed validator for `.runtime-tx-journal.json`.
    Confines every generation/backup path strictly to `tcDir` before any recovery or deletion. -/
def validateRuntimeTxJournalPure (tcDirPrefix : String) (j : Lean.Json) :
    Except String ValidatedTxJournal := do
  let schema ← match j.getObjValAs? String "schema" with
    | .ok s => pure s
    | .error _ => throw "transaction journal missing string field 'schema'"
  if schema != "lakeport.runtime-tx-journal/2" && schema != "lakeport.runtime-tx-journal/1" then
    throw s!"unsupported transaction journal schema '{schema}'"
  let phaseStr ← match j.getObjValAs? String "phase" with
    | .ok s => pure s
    | .error _ => throw "transaction journal missing string field 'phase'"
  let phase ← parseTxPhase phaseStr
  let gensPrefix := stripTrailingSlashes tcDirPrefix ++ "/runtime-generations"
  let newGenName ←
    if schema == "lakeport.runtime-tx-journal/2" then
      let nm ← match j.getObjValAs? String "new_generation_name" with
        | .ok s => pure s
        | .error _ => throw "transaction journal missing 'new_generation_name'"
      if !isSafeGenChildName nm then
        throw s!"transaction journal invalid new_generation_name '{nm}'"
      pure nm
    else
      let rawDir ← match j.getObjValAs? String "new_generation_dir" with
        | .ok s => pure s
        | .error _ => throw "transaction journal missing 'new_generation_dir'"
      let nm ← extractConfinedBasename gensPrefix rawDir
      if !isSafeGenChildName nm then
        throw s!"transaction journal invalid generation child name '{nm}'"
      pure nm
  let prevRtStr ← match j.getObjValAs? String "prev_runtime_kind" with
    | .ok s => pure s
    | .error _ => throw "transaction journal missing 'prev_runtime_kind'"
  let prevRuntimeKind ← match prevRtStr with
    | "none" => pure PrevRuntimeKind.none
    | "symlink" => pure PrevRuntimeKind.symlink
    | "dir" => pure PrevRuntimeKind.dir
    | other => throw s!"transaction journal invalid prev_runtime_kind '{other}'"
  let prevRuntimeTarget := (j.getObjValAs? String "prev_runtime_target").toOption.getD ""
  if prevRuntimeKind == .symlink && (prevRuntimeTarget.isEmpty || hasControlOrWhitespace prevRuntimeTarget) then
    throw "transaction journal prev_runtime_kind='symlink' requires valid prev_runtime_target"
  let prevRuntimeBackupName ←
    if prevRuntimeKind == .dir then
      if schema == "lakeport.runtime-tx-journal/2" then
        let nm ← match j.getObjValAs? String "prev_runtime_backup_name" with
          | .ok s => pure s
          | .error _ => throw "transaction journal prev_runtime_kind='dir' missing 'prev_runtime_backup_name'"
        if !isSafeGenChildName nm || !pureStartsWith nm "legacy-prev-" then
          throw s!"transaction journal invalid prev_runtime_backup_name '{nm}'"
        pure nm
      else
        let rawBk ← match j.getObjValAs? String "prev_runtime_backup" with
          | .ok s => pure s
          | .error _ => throw "transaction journal prev_runtime_kind='dir' missing 'prev_runtime_backup'"
        let nm ← extractConfinedBasename gensPrefix rawBk
        if !isSafeGenChildName nm || !pureStartsWith nm "legacy-prev-" then
          throw s!"transaction journal invalid legacy backup name '{nm}'"
        pure nm
    else
      pure ""
  let prevRepoTarget := (j.getObjValAs? String "prev_repo_target").toOption.getD ""
  let prevRepoKind ←
    if schema == "lakeport.runtime-tx-journal/2" then
      let kStr ← match j.getObjValAs? String "prev_repo_kind" with
        | .ok s => pure s
        | .error _ => throw "transaction journal missing 'prev_repo_kind'"
      match kStr with
      | "none" => pure PrevRepoKind.none
      | "symlink" =>
        if prevRepoTarget.isEmpty || hasControlOrWhitespace prevRepoTarget then
          throw "transaction journal prev_repo_kind='symlink' requires valid prev_repo_target"
        pure PrevRepoKind.symlink
      | other => throw s!"transaction journal invalid prev_repo_kind '{other}'"
    else
      if prevRepoTarget.isEmpty then pure PrevRepoKind.none
      else if hasControlOrWhitespace prevRepoTarget then
        throw "transaction journal invalid prev_repo_target"
      else pure PrevRepoKind.symlink
  let (prevConfigExisted, prevConfigBackupName) ←
    if schema == "lakeport.runtime-tx-journal/2" then
      let existed ← match j.getObjValAs? Bool "prev_config_existed" with
        | .ok b => pure b
        | .error _ => throw "transaction journal missing boolean 'prev_config_existed'"
      if existed then
        let nm ← match j.getObjValAs? String "prev_config_backup_name" with
          | .ok s => pure s
          | .error _ => throw "transaction journal prev_config_existed=true missing 'prev_config_backup_name'"
        if !isSafeBasename nm || !pureStartsWith nm ".toolchain.json.backup." then
          throw s!"transaction journal invalid prev_config_backup_name '{nm}'"
        pure (true, nm)
      else
        pure (false, "")
    else
      let rawCfgBk := (j.getObjValAs? String "prev_config_backup").toOption.getD ""
      if rawCfgBk.isEmpty then pure (false, "")
      else
        let nm ← extractConfinedBasename tcDirPrefix rawCfgBk
        if !isSafeBasename nm || !pureStartsWith nm ".toolchain.json.backup." then
          throw s!"transaction journal invalid prev_config_backup '{rawCfgBk}'"
        pure (true, nm)
  return {
    phase := phase
    newGenName := newGenName
    prevRuntimeKind := prevRuntimeKind
    prevRuntimeTarget := prevRuntimeTarget
    prevRuntimeBackupName := prevRuntimeBackupName
    prevRepoKind := prevRepoKind
    prevRepoTarget := prevRepoTarget
    prevConfigExisted := prevConfigExisted
    prevConfigBackupName := prevConfigBackupName
  }

def retiredRollbackJournal (tx : ValidatedTxJournal) : Lean.Json :=
  Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-tx-journal/2"),
    ("phase", .str TxPhase.rolledBack.toString),
    ("new_generation_name", .str tx.newGenName),
    ("prev_runtime_kind", .str tx.prevRuntimeKind.toString),
    ("prev_runtime_target", .str tx.prevRuntimeTarget),
    ("prev_runtime_backup_name", .str tx.prevRuntimeBackupName),
    ("prev_repo_kind", .str tx.prevRepoKind.toString),
    ("prev_repo_target", .str tx.prevRepoTarget),
    ("prev_config_existed", .bool tx.prevConfigExisted),
    ("prev_config_backup_name", .str tx.prevConfigBackupName)
  ]

/-! ## Live Tool Path State & Safe IO Helpers -/

structure DiscoveredToolPaths where
  leanTcDir : Option String := none
  emsdkDir : Option String := none
  tailwindBin : Option String := none
  androidNdkDir : Option String := none
  androidNdkPrebuilt : Option String := none
  androidNdkPins : Array (String × String) := #[]
  androidVerified : Bool := false
  deriving Repr, Inhabited

private def ensureDiskBacked (label : String) (p : System.FilePath) : IO Unit :=
  Toolchain.assertNotDevShm label p

private def uniqueTag : IO String := do
  let ms ← Ffi.nowMs
  return s!"{ms}"

private def tailwindAssetName (platformKey : String) : Option String :=
  match platformKey with
  | "linux-x64" => some "tailwindcss-linux-x64"
  | "linux-arm64" => some "tailwindcss-linux-arm64"
  | "darwin-arm64" => some "tailwindcss-macos-arm64"
  | "darwin-x64" => some "tailwindcss-macos-x64"
  | "win32-x64" => some "tailwindcss-windows-x64.exe"
  | _ => none

private def verifyFileSha256 (path : System.FilePath) (expected : String) : IO (Except String Unit) := do
  let norm := expected.toLower
  if !isValidHex64 norm then
    return .error s!"invalid or placeholder SHA-256 checksum '{expected}'"
  let actual ← Ffi.sha256File path.toString
  if actual.toLower != norm then
    return .error s!"SHA-256 mismatch for {path}: expected {norm}, got {actual}"
  return .ok ()

private def fetchToFile (urlOrPath : String) (dst : System.FilePath) (offline : Bool) :
    IO (Except String String) := do
  if let some par := dst.parent then
    IO.FS.createDirAll par
  if urlOrPath.startsWith "file://" then
    let localPath := System.FilePath.mk (strDrop urlOrPath 7)
    if !(← localPath.pathExists) then
      return .error s!"local file not found: {localPath}"
    let bytes ← IO.FS.readBinFile localPath
    IO.FS.writeBinFile dst bytes
    return .ok urlOrPath
  else if urlOrPath.startsWith "http://" || urlOrPath.startsWith "https://" then
    if offline then
      return .error s!"offline mode enabled; cannot download {urlOrPath}"
    let out ← IO.Process.output {
      cmd := "curl"
      args := #[
        "-fsSL",
        "--proto", "=https,http",
        "--proto-redir", "=https,http",
        "--max-redirs", "5",
        "--retry", "2",
        "--connect-timeout", "15",
        "--max-time", "600",
        "-w", "%{url_effective}",
        "-o", dst.toString,
        urlOrPath
      ]
    }
    if out.exitCode != 0 then
      return .error s!"curl failed ({out.exitCode}): {firstLine out.stderr}"
    let eff := strTrim out.stdout
    return .ok (if eff.isEmpty then urlOrPath else eff)
  else
    let localPath := System.FilePath.mk urlOrPath
    if !(← localPath.pathExists) then
      return .error s!"local artifact not found: {localPath}"
    let bytes ← IO.FS.readBinFile localPath
    IO.FS.writeBinFile dst bytes
    return .ok urlOrPath

private def parentUrlOf (url : String) : String :=
  match url.splitOn "/" with
  | [] => url
  | parts =>
    let init := parts.dropLast
    "/".intercalate init

private def isWindowsPlatform (platformKey : String) : Bool :=
  platformKey.startsWith "win32" || platformKey.startsWith "windows"

private def verifyWasmArArchive (path : System.FilePath) : IO (Except String (Array String)) := do
  if !(← path.pathExists) then
    return .error s!"required archive missing: {path}"
  let bytes ← IO.FS.readBinFile path
  match validateWasmArArchiveBytes bytes with
  | .ok members => return .ok members
  | .error e => return .error s!"{path}: {e}"

/-! ## Non-Blocking POSIX `flock(2)` Lock Guard -/

private structure LockHandle where
  child : Option (IO.Process.Child { stdin := .piped, stdout := .piped, stderr := .piped })
  lockDirs : Array System.FilePath := #[]

private def acquireFlockNonBlocking (lockPaths : Array System.FilePath) (label : String) :
    IO (Except String LockHandle) := do
  let flockBin := System.FilePath.mk "/usr/bin/flock"
  if !(← flockBin.pathExists) then
    let acquiredRef ← IO.mkRef (#[] : Array System.FilePath)
    try
      for lp in lockPaths do
        ensureDiskBacked "coordination lock path" lp
        let ld := Toolchain.lockDirPathFor lp.toString
        Toolchain.acquireMkdirLockDir ld
        acquiredRef.modify (·.push ld)
      return .ok { child := none, lockDirs := ← acquiredRef.get }
    catch e =>
      let acquired ← acquiredRef.get
      for ld in acquired.reverse do
        Toolchain.releaseMkdirLockDir ld
      return .error s!"{label} is busy ({e})"
  for lp in lockPaths do
    ensureDiskBacked "coordination lock path" lp
    if let some par := lp.parent then
      IO.FS.createDirAll par
  let mut args : Array String := #[]
  for i in [0:lockPaths.size] do
    if i == 0 then
      args := args ++ #["-n", lockPaths[i]!.toString]
    else
      args := args ++ #["/usr/bin/flock", "-n", lockPaths[i]!.toString]
  args := args ++ #["/bin/sh", "-c", "printf 'ACQUIRED\\n'; read _lp_unlock"]
  let child ← IO.Process.spawn {
    cmd := flockBin.toString
    args := args
    stdin := .piped
    stdout := .piped
    stderr := .piped
  }
  let line ← child.stdout.getLine
  if strTrim line == "ACQUIRED" then
    return .ok { child := some child }
  else
    let _ ← child.wait
    let lockNames := ", ".intercalate (lockPaths.map (·.toString)).toList
    return .error s!"{label} is busy (non-blocking lock held: {lockNames}); wait for the active operation to finish and retry"

private def releaseFlock (h : LockHandle) : IO Unit := do
  for ld in h.lockDirs.reverse do
    Toolchain.releaseMkdirLockDir ld
  match h.child with
  | none => pure ()
  | some child =>
    try
      child.stdin.putStr "\n"
      child.stdin.flush
    catch _ => pure ()
    try
      let _ ← child.wait
      pure ()
    catch _ => pure ()

private def withFlockNonBlocking (lockPaths : Array System.FilePath) (label : String)
    (action : IO (Except String α)) : IO (Except String α) := do
  match ← acquireFlockNonBlocking lockPaths label with
  | .error e => return .error e
  | .ok h =>
    try
      action
    finally
      releaseFlock h

/-! ## Safe Tarball Extraction & Post-Extraction Audit -/

private def safeExtractAndAuditTarGz (contract : RuntimeBundleContract)
    (tarPath dstDir : System.FilePath) : IO (Except String (Array (String × String))) := do
  let namesOut ← IO.Process.output { cmd := "tar", args := #["-tzf", tarPath.toString] }
  if namesOut.exitCode != 0 then
    return .error s!"cannot list tarball {tarPath}: {firstLine namesOut.stderr}"
  let verboseOut ← IO.Process.output { cmd := "tar", args := #["-tvzf", tarPath.toString] }
  if verboseOut.exitCode != 0 then
    return .error s!"cannot inspect tarball {tarPath}: {firstLine verboseOut.stderr}"
  let expectedFiles ← match validateTarListingPure contract namesOut.stdout verboseOut.stdout with
    | .ok fs => pure fs
    | .error e => return .error e

  IO.FS.createDirAll dstDir
  let tarVer ← IO.Process.output { cmd := "tar", args := #["--version"] }
  let isGnuTar := tarVer.exitCode == 0 && strContains tarVer.stdout.toLower "gnu"
  let extractArgs :=
    if isGnuTar then
      #["--no-same-owner", "--no-same-permissions", "-xzf", tarPath.toString, "-C", dstDir.toString]
    else
      #["-xzf", tarPath.toString, "-C", dstDir.toString]
  let exOut ← IO.Process.output { cmd := "tar", args := extractArgs }
  if exOut.exitCode != 0 then
    return .error s!"tar extraction failed: {firstLine exOut.stderr}"

  -- Post-extraction filesystem audit (symlinks, devices, FIFOs, sockets, hardlinks, setuid/setgid)
  if !System.Platform.isWindows then
    let nonRegOut ← IO.Process.output {
      cmd := "find"
      args := #[dstDir.toString, "!", "-type", "f", "!", "-type", "d"]
    }
    if nonRegOut.exitCode != 0 then
      return .error s!"post-extraction audit failed: {firstLine nonRegOut.stderr}"
    if !(strTrim nonRegOut.stdout).isEmpty then
      return .error s!"post-extraction audit rejected non-regular/symlink entry: {firstLine nonRegOut.stdout}"

    let hardlinkOut ← IO.Process.output {
      cmd := "find"
      args := #[dstDir.toString, "-type", "f", "-links", "+1"]
    }
    if hardlinkOut.exitCode != 0 then
      return .error s!"post-extraction hardlink audit failed: {firstLine hardlinkOut.stderr}"
    if !(strTrim hardlinkOut.stdout).isEmpty then
      return .error s!"post-extraction audit rejected hardlinked file: {firstLine hardlinkOut.stdout}"

    let suidOut ← IO.Process.output {
      cmd := "find"
      args := #[dstDir.toString, "(", "-perm", "-4000", "-o", "-perm", "-2000", ")"]
    }
    if suidOut.exitCode != 0 then
      return .error s!"post-extraction setuid/setgid audit failed: {firstLine suidOut.stderr}"
    if !(strTrim suidOut.stdout).isEmpty then
      return .error s!"post-extraction audit rejected setuid/setgid entry: {firstLine suidOut.stdout}"

  let walked ← Toolchain.walkTree dstDir
  for (rel, sha) in walked do
    if sha.startsWith "symlink:" then
      return .error s!"post-extraction tree walk rejected symlink: {rel}"
    if !expectedFiles.contains rel then
      return .error s!"post-extraction audit found unexpected file not in tar listing: '{rel}'"
  for exp in expectedFiles do
    if !walked.any (fun (rel, _) => rel == exp) then
      return .error s!"post-extraction audit missing expected tar file on disk: '{exp}'"
  return .ok walked

/-! ## Closure Validation & Derived `closure/receipt.json` Materialization -/

/-- Exact object/module correspondence, preserving multiplicity rather than set inclusion. -/
def closureObjectBijectionPure (moduleNames objectNames : List String) : Bool :=
  decide (moduleNames.Nodup ∧ objectNames.Nodup ∧
    objectNames.Perm (moduleNames.map (fun name => name ++ ".o")))

private def extractPackagesSuffix? (recordedSource : String) : Option String :=
  let norm := Toolchain.normSlashes recordedSource
  let parts := norm.splitOn "/packages/"
  if parts.length < 2 then none
  else some ("packages/" ++ parts.getLast!)

private def validateAndMaterializeClosure (contract : RuntimeBundleContract)
    (stagedDir activeRuntimeDir : System.FilePath)
    (bundle : ValidatedBundleManifest) (writeDerivedReceipt : Bool) : IO (Except String Unit) := do
  let mut fileMap : Std.HashMap String String := {}
  for (rel, sha) in bundle.files do
    fileMap := fileMap.insert rel sha.toLower

  -- 1. Check full ar container & per-member WebAssembly v1 headers on every required .a archive
  let mut checkedArchives : Std.HashMap String Bool := {}
  let mut closureMemberSet : Std.HashMap String Bool := {}
  let mut closureObjectMembers : Array String := #[]
  let mut allRequiredArchives : Array String := contract.requiredArchiveFiles
  let emReq := if bundle.schema == "lakeport.runtime-bundle/3" then contract.v3RequiredEmCacheFiles
    else contract.v2RequiredEmCacheFiles
  for reqFile in contract.requiredFiles ++ emReq do
    if reqFile.endsWith ".a" && !allRequiredArchives.contains reqFile then
      allRequiredArchives := allRequiredArchives.push reqFile
  for reqArch in allRequiredArchives do
    if checkedArchives.contains reqArch then
      continue
    match ← verifyWasmArArchive (stagedDir / reqArch) with
    | .error e => return .error e
    | .ok members =>
      checkedArchives := checkedArchives.insert reqArch true
      if reqArch == "closure/archives/libComponentEntry2Closure.a" then
        closureObjectMembers := members
        for m in members do
          closureMemberSet := closureMemberSet.insert m true

  -- 2. Parse & validate closure/relocation-manifest.json
  let relocPath := stagedDir / "closure/relocation-manifest.json"
  let relocJson ← match Lean.Json.parse (← IO.FS.readFile relocPath) with
    | .ok j => pure j
    | .error e => return .error s!"invalid closure/relocation-manifest.json: {e}"
  if (relocJson.getObjValAs? String "schema").toOption != some "lakeport.closure-relocation/1" then
    return .error "closure/relocation-manifest.json has invalid or missing schema (expected 'lakeport.closure-relocation/1')"
  if (relocJson.getObjValAs? String "historical_receipt_rel").toOption != some "closure/historical-receipt.json" then
    return .error "closure/relocation-manifest.json historical_receipt_rel must be 'closure/historical-receipt.json'"
  let some histReceiptSha := (relocJson.getObjValAs? String "historical_receipt_sha256").toOption
    | return .error "closure/relocation-manifest.json missing historical_receipt_sha256"
  if fileMap.get? "closure/historical-receipt.json" != some histReceiptSha.toLower then
    return .error "closure/relocation-manifest.json historical_receipt_sha256 does not match closure/historical-receipt.json"
  let some rawHistPrefix := (relocJson.getObjValAs? String "historical_closure_prefix").toOption
    | return .error "closure/relocation-manifest.json missing historical_closure_prefix"
  let histPrefix := stripTrailingSlashes (Toolchain.normSlashes rawHistPrefix)
  if histPrefix.isEmpty then
    return .error "closure/relocation-manifest.json historical_closure_prefix must not be empty"
  if (relocJson.getObjValAs? String "closure_archive_rel").toOption != some "closure/archives/libComponentEntry2Closure.a" then
    return .error "closure/relocation-manifest.json closure_archive_rel mismatch"
  let some relocArchSha := (relocJson.getObjValAs? String "closure_archive_sha256").toOption
    | return .error "closure/relocation-manifest.json missing closure_archive_sha256"
  if relocArchSha.toLower != bundle.closureArchiveSha then
    return .error "closure/relocation-manifest.json closure_archive_sha256 does not match staged closure archive"
  if (relocJson.getObjValAs? String "lib_dir_rel").toOption != some "closure/lib" then
    return .error "closure/relocation-manifest.json lib_dir_rel must be 'closure/lib'"
  if (relocJson.getObjValAs? String "sdk_root_rel").toOption != some "sdk" then
    return .error "closure/relocation-manifest.json sdk_root_rel must be 'sdk'"

  -- 3. Parse & validate closure/historical-receipt.json (never mutated in place)
  let histPath := stagedDir / "closure/historical-receipt.json"
  let histJson ← match Lean.Json.parse (← IO.FS.readFile histPath) with
    | .ok j => pure j
    | .error e => return .error s!"invalid closure/historical-receipt.json: {e}"
  if (histJson.getObjValAs? String "schema").toOption != some "lakeport.current-runtime-closure/1" then
    return .error "closure/historical-receipt.json has invalid schema (expected 'lakeport.current-runtime-closure/1')"
  let roots := (histJson.getObjValAs? (Array String) "roots").toOption.getD #[]
  for reqRoot in contract.requiredClosureRoots do
    if !roots.contains reqRoot then
      return .error s!"closure/historical-receipt.json missing required root '{reqRoot}'"
  let modulesArr ← match histJson.getObjValAs? (Array Lean.Json) "modules" with
    | .ok ms => if ms.isEmpty then return .error "closure/historical-receipt.json modules array is empty" else pure ms
    | .error _ => return .error "closure/historical-receipt.json missing modules array"

  -- Validate & relocate archives map
  let archivesObj ← match histJson.getObjVal? "archives" with
    | .ok (.obj kvs) => pure (.obj kvs)
    | _ => return .error "closure/historical-receipt.json missing archives object"
  let expectedHistArchKey := histPrefix ++ "/archives/libComponentEntry2Closure.a"
  let activeArchKey := Toolchain.normSlashes (activeRuntimeDir / "closure/archives/libComponentEntry2Closure.a").toString
  let mut foundClosureArch := false
  let mut relocatedArchives : List (String × Lean.Json) := []
  for (k, v) in jsonObjToArray archivesObj do
    let kn := Toolchain.normSlashes k
    if kn == expectedHistArchKey || kn.endsWith "/archives/libComponentEntry2Closure.a" then
      let some recSha := v.getStr?.toOption
        | return .error s!"closure/historical-receipt.json archive '{k}' has non-string sha256"
      if recSha.toLower != bundle.closureArchiveSha then
        return .error s!"closure archive SHA-256 mismatch between historical receipt ({recSha}) and bundle ({bundle.closureArchiveSha})"
      foundClosureArch := true
      relocatedArchives := relocatedArchives ++ [(activeArchKey, .str bundle.closureArchiveSha)]
    else
      relocatedArchives := relocatedArchives ++ [(kn, v)]
  if !foundClosureArch then
    return .error "closure/historical-receipt.json archives does not bind libComponentEntry2Closure.a"

  -- Validate every module row, verify closure/lib bijection and SDK source coherence
  let histLibPfx := histPrefix ++ "/lib/"
  let histNativePfx := histPrefix ++ "/native/obj/plain/"
  let mut modNames : Std.HashMap String Bool := {}
  let mut declaredModuleNames : List String := []
  let mut verifiedClosureLib : Std.HashMap String Bool := {}
  let mut verifiedSdkCount : Nat := 0
  let mut derivedModules : Array Lean.Json := #[]

  for row in modulesArr do
    let some modName := (row.getObjValAs? String "module").toOption
      | return .error "closure/historical-receipt.json module row missing 'module'"
    if modName.isEmpty then
      return .error "closure/historical-receipt.json contains empty module name"
    declaredModuleNames := modName :: declaredModuleNames
    modNames := modNames.insert modName true
    let some recSource := (row.getObjValAs? String "source").toOption
      | return .error s!"closure module '{modName}' missing 'source'"
    let some recSourceSha := (row.getObjValAs? String "source_sha256").toOption
      | return .error s!"closure module '{modName}' missing 'source_sha256'"
    if !isValidHex64 recSourceSha then
      return .error s!"closure module '{modName}' has invalid source_sha256 '{recSourceSha}'"
    match row.getObjValAs? (Array String) "imports" with
    | .ok _ => pure ()
    | .error _ => return .error s!"closure module '{modName}' missing string-array 'imports'"

    -- Verify bundled SDK source coherence for any module belonging to contract.requiredSdkPackages
    if let some pkgRel := extractPackagesSuffix? recSource then
      let segs := pkgRel.splitOn "/"
      if segs.length >= 3 && contract.requiredSdkPackages.contains segs[1]! then
        let sdkFileKey := "sdk/" ++ pkgRel
        match fileMap.get? sdkFileKey with
        | none =>
          return .error s!"runtime bundle missing SDK source '{sdkFileKey}' required by closure module '{modName}'"
        | some actualSdkSha =>
          if actualSdkSha != recSourceSha.toLower then
            return .error s!"SDK source SHA-256 drift for '{sdkFileKey}' (module '{modName}'): bundle has {actualSdkSha}, closure receipt expects {recSourceSha.toLower}"
          verifiedSdkCount := verifiedSdkCount + 1

    -- Verify artifacts under closure/lib/ and relocate only closure/lib keys
    let artsObj ← match row.getObjVal? "artifacts" with
      | .ok (.obj kvs) => pure (.obj kvs)
      | _ => return .error s!"closure module '{modName}' missing 'artifacts' object"
    let expectedOleanRel := modName.replace "." "/" ++ ".olean"
    let mut sawOwnOlean := false
    let mut relocatedArts : List (String × Lean.Json) := []
    for (ak, av) in jsonObjToArray artsObj do
      let akn := Toolchain.normSlashes ak
      if akn.startsWith histLibPfx then
        let relLib := strDrop akn histLibPfx.length
        if !isSafeRelPath relLib then
          return .error s!"closure module '{modName}' has unsafe lib artifact path '{relLib}'"
        let some wantArtSha := av.getStr?.toOption
          | return .error s!"closure module '{modName}' artifact '{ak}' has non-string sha256"
        if !isValidHex64 wantArtSha then
          return .error s!"closure module '{modName}' artifact '{ak}' has invalid sha256 '{wantArtSha}'"
        let bundleLibKey := "closure/lib/" ++ relLib
        match fileMap.get? bundleLibKey with
        | none =>
          return .error s!"runtime bundle missing closure lib artifact '{bundleLibKey}' required by module '{modName}'"
        | some actualArtSha =>
          if actualArtSha != wantArtSha.toLower then
            return .error s!"closure lib artifact SHA-256 mismatch for '{bundleLibKey}': expected {wantArtSha.toLower}, got {actualArtSha}"
        verifiedClosureLib := verifiedClosureLib.insert bundleLibKey true
        if relLib == expectedOleanRel then
          sawOwnOlean := true
        let activeArtKey := Toolchain.normSlashes (activeRuntimeDir / "closure/lib" / relLib).toString
        relocatedArts := relocatedArts ++ [(activeArtKey, .str wantArtSha.toLower)]
      else if akn.startsWith histNativePfx then
        -- Host-native closure objects (Linux desktop). Relocate only when the bundle ships them.
        let relObj := strDrop akn histNativePfx.length
        let bundleObjKey := "closure/native/obj/plain/" ++ relObj
        match fileMap.get? bundleObjKey with
        | none => relocatedArts := relocatedArts ++ [(akn, av)]
        | some actualObjSha =>
          if !isSafeRelPath relObj || (relObj.splitOn "/").length != 1 then
            return .error s!"closure module '{modName}' has unsafe native object path '{relObj}'"
          let some wantObjSha := av.getStr?.toOption
            | return .error s!"closure module '{modName}' artifact '{ak}' has non-string sha256"
          if actualObjSha != wantObjSha.toLower then
            return .error s!"closure native object SHA-256 mismatch for '{bundleObjKey}': expected {wantObjSha.toLower}, got {actualObjSha}"
          verifiedClosureLib := verifiedClosureLib.insert bundleObjKey true
          relocatedArts := relocatedArts ++
            [(Toolchain.normSlashes (activeRuntimeDir / "closure/native/obj/plain" / relObj).toString, .str wantObjSha.toLower)]
      else
        relocatedArts := relocatedArts ++ [(akn, av)]
    if !sawOwnOlean then
      return .error s!"closure module '{modName}' does not bind its own .olean '{expectedOleanRel}' under closure/lib/"

    -- Rebuild row preserving all original fields (including original source & source_sha256)
    let mut rowFields : List (String × Lean.Json) := []
    for (rk, rv) in jsonObjToArray row do
      if rk == "artifacts" then
        rowFields := rowFields ++ [("artifacts", Lean.Json.mkObj relocatedArts)]
      else
        rowFields := rowFields ++ [(rk, rv)]
    derivedModules := derivedModules.push (Lean.Json.mkObj rowFields)

  for r in roots do
    if !modNames.contains r then
      return .error s!"closure/historical-receipt.json root '{r}' is not present in modules"

  for (modName, _) in modNames.toList do
    let objName := modName ++ ".o"
    if !closureMemberSet.contains objName then
      return .error s!"closure/archives/libComponentEntry2Closure.a missing Wasm v1 object member '{objName}' declared in closure receipt"

  if !closureObjectBijectionPure declaredModuleNames closureObjectMembers.toList then
    return .error "closure archive requires exact object/module bijection (no extra objects, duplicate members or duplicate module rows)"

  if verifiedSdkCount == 0 then
    return .error "runtime bundle closure does not bind any bundled SDK package source modules"

  -- Reject any stray file in closure/lib/ not attested by historical-receipt.json
  for (rel, _) in bundle.files do
    if rel.startsWith "closure/lib/" && !verifiedClosureLib.contains rel then
      return .error s!"runtime bundle contains unattested stray file in closure/lib/: '{rel}'"
    if rel.startsWith "closure/native/" && !verifiedClosureLib.contains rel then
      return .error s!"runtime bundle contains unattested stray file in closure/native/: '{rel}'"

  if writeDerivedReceipt then
    let mut topFields : List (String × Lean.Json) := []
    for (tk, tv) in jsonObjToArray histJson do
      if tk == "archives" then
        topFields := topFields ++ [("archives", Lean.Json.mkObj relocatedArchives)]
      else if tk == "modules" then
        topFields := topFields ++ [("modules", .arr derivedModules)]
      else
        topFields := topFields ++ [(tk, tv)]
    let provenance := Lean.Json.mkObj [
      ("schema", .str "lakeport.closure-relocation-provenance/1"),
      ("derived_from", .str "closure/historical-receipt.json"),
      ("historical_receipt_sha256", .str histReceiptSha.toLower),
      ("relocation_manifest", .str "closure/relocation-manifest.json"),
      ("historical_closure_prefix", .str histPrefix),
      ("relocated_closure_dir", .str (activeRuntimeDir / "closure").toString),
      ("bundle_version", .str bundle.version),
      ("bundle_target", .str bundle.target)
    ]
    topFields := topFields ++ [("relocation_provenance", provenance)]
    Toolchain.saveJson (stagedDir / "closure/receipt.json") (Lean.Json.mkObj topFields)

  return .ok ()

/-- Verify the derived relocated `closure/receipt.json` on disk matches the validated bundle & historical receipt. -/
private def verifyDerivedClosureReceipt (runtimeDir : System.FilePath)
    (bundle : ValidatedBundleManifest) : IO (Except String Unit) := do
  let derivedPath := runtimeDir / "closure/receipt.json"
  if !(← derivedPath.pathExists) then
    return .error s!"managed runtime missing relocated closure/receipt.json in {runtimeDir}"
  let derivedJson ← match Lean.Json.parse (← IO.FS.readFile derivedPath) with
    | .ok j => pure j
    | .error e => return .error s!"corrupt relocated closure/receipt.json: {e}"
  if (derivedJson.getObjValAs? String "schema").toOption != some "lakeport.current-runtime-closure/1" then
    return .error "relocated closure/receipt.json has invalid schema"
  let prov ← match derivedJson.getObjVal? "relocation_provenance" with
    | .ok j => pure j
    | .error _ => return .error "relocated closure/receipt.json missing relocation_provenance"
  if (prov.getObjValAs? String "schema").toOption != some "lakeport.closure-relocation-provenance/1" then
    return .error "relocated closure/receipt.json has invalid relocation_provenance schema"
  let histSha ← Ffi.sha256File (runtimeDir / "closure/historical-receipt.json").toString
  if (prov.getObjValAs? String "historical_receipt_sha256").toOption != some histSha.toLower then
    return .error "relocated closure/receipt.json historical_receipt_sha256 mismatch"
  let activeArchKey := Toolchain.normSlashes (runtimeDir / "closure/archives/libComponentEntry2Closure.a").toString
  let archivesObj ← match derivedJson.getObjVal? "archives" with
    | .ok j => pure j
    | .error _ => return .error "relocated closure/receipt.json missing archives"
  if (archivesObj.getObjValAs? String activeArchKey).toOption.map (·.toLower) != some bundle.closureArchiveSha then
    return .error s!"relocated closure/receipt.json does not bind active closure archive '{activeArchKey}' with matching SHA-256"
  let mut fileMap : Std.HashMap String String := {}
  for (rel, sha) in bundle.files do
    fileMap := fileMap.insert rel sha.toLower
  let modulesArr ← match derivedJson.getObjValAs? (Array Lean.Json) "modules" with
    | .ok ms => if ms.isEmpty then return .error "relocated closure/receipt.json modules array is empty" else pure ms
    | .error _ => return .error "relocated closure/receipt.json missing modules array"
  let activeLibPfx := Toolchain.normSlashes (runtimeDir / "closure/lib").toString ++ "/"
  for row in modulesArr do
    let some modName := (row.getObjValAs? String "module").toOption
      | return .error "relocated closure/receipt.json module row missing 'module'"
    let expectedOleanKey := activeLibPfx ++ modName.replace "." "/" ++ ".olean"
    let arts ← match row.getObjVal? "artifacts" with
      | .ok j => pure j
      | .error _ => return .error s!"relocated closure/receipt.json module '{modName}' missing artifacts"
    let some wantOleanSha := (arts.getObjValAs? String expectedOleanKey).toOption
      | return .error s!"relocated closure/receipt.json module '{modName}' missing relocated .olean key '{expectedOleanKey}'"
    let bundleKey := "closure/lib/" ++ modName.replace "." "/" ++ ".olean"
    if fileMap.get? bundleKey != some wantOleanSha.toLower then
      return .error s!"relocated closure/receipt.json SHA-256 drift for '{bundleKey}'"
  return .ok ()

/-- Verify an already-installed managed runtime prefix end-to-end before treating it as `.cached`. -/
private def validateInstalledRuntimeBundle (contract : RuntimeBundleContract)
    (tcDir runtimeDir : System.FilePath) (expectedTarget : String) : IO (Except String ValidatedBundleManifest) := do
  let journalPath := tcDir / ".runtime-tx-journal.json"
  if (← journalPath.pathExists) || (← Ffi.isSymlink journalPath.toString) then
    return .error s!"interrupted transaction journal exists ({journalPath}); run `lakeport setup --web` to recover"
  let manifestPath := runtimeDir / "manifest.json"
  if !(← manifestPath.pathExists) then
    return .error s!"managed runtime missing manifest.json in {runtimeDir}"
  let repoPath := tcDir / "repo"
  if !(← Ffi.isSymlink repoPath.toString) then
    return .error s!"managed runtime missing repo symlink {repoPath}"
  let repoReal? ← try some <$> IO.FS.realPath repoPath catch _ => pure none
  let sdkReal? ← try some <$> IO.FS.realPath (runtimeDir / "sdk") catch _ => pure none
  if repoReal?.isNone || repoReal? != sdkReal? then
    return .error s!"managed repo symlink {repoPath} does not resolve to {runtimeDir / "sdk"}"
  let cfgPath := tcDir / "toolchain.json"
  if !(← cfgPath.pathExists) then
    return .error s!"managed toolchain config missing: {cfgPath}"
  let cfgJson : Lean.Json ← match Lean.Json.parse (← IO.FS.readFile cfgPath) with
    | .ok (Lean.Json.obj kvs) => pure (Lean.Json.obj kvs)
    | .ok _ => return .error s!"managed toolchain config {cfgPath} must be a JSON object"
    | .error e => return .error s!"invalid managed toolchain config {cfgPath}: {e}"
  let manifestJson ← match Lean.Json.parse (← IO.FS.readFile manifestPath) with
    | .ok j => pure j
    | .error e => return .error s!"invalid manifest.json in {runtimeDir}: {e}"
  let walkedAll ← Toolchain.walkTree runtimeDir
  for (rel, sha) in walkedAll do
    if sha.startsWith "symlink:" then
      return .error s!"managed runtime contains disallowed symlink '{rel}'"
  -- Exclude the derived closure/receipt.json when checking manifest bijection
  let walkedForManifest := walkedAll.filter fun (rel, _) => rel != "closure/receipt.json"
  let validated ← match validateBundleManifestPure contract expectedTarget manifestJson walkedForManifest with
    | .ok v => pure v
    | .error e => return .error e
  match ← validateAndMaterializeClosure contract runtimeDir runtimeDir validated false with
  | .error e => return .error e
  | .ok () => pure ()
  match ← verifyDerivedClosureReceipt runtimeDir validated with
  | .error e => return .error e
  | .ok () => pure ()
  -- Verify managed toolchain.json binds this active runtime and its SHA-256 pins coherently
  let expectStr (k : String) (want : String) : Except String Unit :=
    if (cfgJson.getObjValAs? String k).toOption == some want then .ok ()
    else .error s!"managed toolchain.json field '{k}' does not match active runtime '{want}'"
  for check in #[
    expectStr "closureReleaseDir" (runtimeDir / "closure").toString,
    expectStr "closureArchive" (runtimeDir / "closure/archives/libComponentEntry2Closure.a").toString,
    expectStr "stdArchive" (runtimeDir / "archives/libStd.a").toString,
    expectStr "webrtDir" (runtimeDir / "webrt").toString,
    expectStr "oleanBaseSource" (runtimeDir / "closure/lib").toString,
    expectStr "emCacheSource" (runtimeDir / "em-cache").toString
  ] do
    if let .error e := check then return .error e
  let shaObj : Lean.Json ← match cfgJson.getObjVal? "sha256" with
    | .ok (Lean.Json.obj kvs) => pure (Lean.Json.obj kvs)
    | _ => return .error s!"managed toolchain.json missing 'sha256' object"
  for (p, wantSha) in #[
    ((runtimeDir / "closure/archives/libComponentEntry2Closure.a").toString, validated.closureArchiveSha),
    ((runtimeDir / "archives/libStd.a").toString, validated.stdArchiveSha),
    ((runtimeDir / "webrt/build/leanrt/libleanrt.a").toString, validated.libleanrtSha)
  ] do
    if (shaObj.getObjValAs? String p).toOption.map (·.toLower) != some wantSha then
      return .error s!"managed toolchain.json sha256 entry mismatch for '{p}'"
  return .ok validated

/-! ## Transactional Activation, Rollback & Crash Recovery -/

private def atomicReplaceSymlink (target : String) (linkPath : System.FilePath) (tag : String) : IO Unit := do
  if let some par := linkPath.parent then
    IO.FS.createDirAll par
  if System.Platform.isWindows then
    -- Non-elevated Windows supports NTFS directory junctions (`mklink /J`), requiring an absolute target path.
    let targetFp := System.FilePath.mk target
    let absTarget :=
      if targetFp.isAbsolute then targetFp
      else match linkPath.parent with
        | some par => par / targetFp
        | none => targetFp
    let resolvedTarget ← try IO.FS.realPath absTarget catch _ => pure absTarget
    let winLink := linkPath.toString.replace "/" "\\"
    let winTarget := resolvedTarget.toString.replace "/" "\\"
    if (← Ffi.isSymlink linkPath.toString) || (← linkPath.pathExists) then
      -- On Windows, RemoveDirectoryW (`IO.FS.removeDir`) unlinks an NTFS junction atomically without recursing.
      try IO.FS.removeDir linkPath catch _ => Toolchain.removeDirRecursiveSafe linkPath
    let mkOut ← IO.Process.output {
      cmd := "powershell.exe"
      args := #["-NoProfile", "-NonInteractive", "-Command",
                "New-Item -ItemType Junction -Path $env:LP_JLINK -Target $env:LP_JTARGET | Out-Null"]
      env := #[("LP_JLINK", some winLink), ("LP_JTARGET", some winTarget)]
    }
    if mkOut.exitCode != 0 then
      throw <| IO.userError s!"NTFS junction {winLink} -> {winTarget} failed: {firstLine (mkOut.stderr ++ mkOut.stdout)}"
  else
    let tmpLink := System.FilePath.mk s!"{linkPath}.next.{tag}"
    Toolchain.removeDirRecursiveSafe tmpLink
    let lnOut ← IO.Process.output { cmd := "ln", args := #["-s", target, tmpLink.toString] }
    if lnOut.exitCode != 0 then
      throw <| IO.userError s!"ln -s {target} {tmpLink} failed: {firstLine lnOut.stderr}"
    IO.FS.rename tmpLink linkPath

private def atomicWriteJsonUnique (dst : System.FilePath) (j : Lean.Json) (tag : String) : IO Unit := do
  if let some par := dst.parent then
    IO.FS.createDirAll par
  let tmp := System.FilePath.mk s!"{dst}.tmp.{tag}"
  IO.FS.writeFile tmp (j.pretty 2 ++ "\n")
  IO.FS.rename tmp dst

private def removeSymlinkChecked (p : System.FilePath) : IO Unit := do
  if ← Ffi.isSymlink p.toString then
    Toolchain.removeDirRecursiveSafe p

private def removeFileIfExistsChecked (p : System.FilePath) : IO Unit := do
  if (← p.pathExists) || (← Ffi.isSymlink p.toString) then
    if ← p.isDir then
      throw <| IO.userError s!"refusing to remove directory as regular file: {p}"
    IO.FS.removeFile p

private def runtimePointsToGen (runtimePath newGenPath : System.FilePath) (genName : String) : IO Bool := do
  let expectedRel := s!"runtime-generations/{genName}"
  if ← Ffi.isSymlink runtimePath.toString then
    let target ← Ffi.readLink runtimePath.toString
    if target == expectedRel || target == newGenPath.toString then
      return true
  let activeReal? ← try some <$> IO.FS.realPath runtimePath catch _ => pure none
  let newReal? ← try some <$> IO.FS.realPath newGenPath catch _ => pure none
  if activeReal?.isSome && activeReal? == newReal? then
    return true
  return false

/-- Symmetrically restore prior `runtime`, `repo`, and `toolchain.json` state recorded in a
    validated transaction journal, clean up the uncommitted generation only when runtime no longer
    resolves into it, and remove `.runtime-tx-journal.json` ONLY if every restoration succeeds. -/
private def rollbackTransactionState (tcDir : System.FilePath) (tx : ValidatedTxJournal)
    (tag : String) : IO (Except String Unit) := do
  let journalPath := tcDir / ".runtime-tx-journal.json"
  let gensDir := tcDir / "runtime-generations"
  let runtimePath := tcDir / "runtime"
  let repoPath := tcDir / "repo"
  let cfgPath := tcDir / "toolchain.json"
  let newGenPath := gensDir / tx.newGenName
  try
    -- Confined child names do not confine deletion through a symlinked parent.
    if ← Ffi.isSymlink gensDir.toString then
      throw <| IO.userError s!"refusing symlink runtime-generations directory {gensDir}"
    if tx.phase == .committed || tx.phase == .rolledBack then
      if tx.prevConfigExisted && !tx.prevConfigBackupName.isEmpty then
        let bkCfg := tcDir / tx.prevConfigBackupName
        if ← Ffi.isSymlink bkCfg.toString then
          throw <| IO.userError s!"refusing symlink config backup {bkCfg}"
        removeFileIfExistsChecked bkCfg
      removeFileIfExistsChecked journalPath
      return .ok ()

    -- 1. Restore previous runtime state symmetrically (symlink / legacy dir / absent)
    match tx.prevRuntimeKind with
    | .symlink =>
      atomicReplaceSymlink tx.prevRuntimeTarget runtimePath s!"rb-{tag}"
    | .dir =>
      let bkPath := gensDir / tx.prevRuntimeBackupName
      if ← Ffi.isSymlink bkPath.toString then
        throw <| IO.userError s!"refusing symlink legacy runtime backup {bkPath}"
      if ← bkPath.pathExists then
        removeSymlinkChecked runtimePath
        if (← runtimePath.pathExists) || (← Ffi.isSymlink runtimePath.toString) then
          throw <| IO.userError s!"cannot restore legacy runtime directory; {runtimePath} still exists"
        IO.FS.rename bkPath runtimePath
      else if tx.phase == .runtimeSwapped || tx.phase == .repoSwapped then
        if (← Ffi.isSymlink runtimePath.toString) || !(← runtimePath.pathExists) then
          throw <| IO.userError s!"cannot restore legacy runtime directory; backup {bkPath} is missing"
    | .none =>
      removeSymlinkChecked runtimePath

    -- 2. Restore previous repo state symmetrically (symlink / absent regardless of prevRuntimeKind)
    match tx.prevRepoKind with
    | .symlink =>
      atomicReplaceSymlink tx.prevRepoTarget repoPath s!"rb-{tag}"
    | .none =>
      removeSymlinkChecked repoPath

    -- 3. Restore previous toolchain.json symmetrically (backed-up file / previously absent)
    if tx.prevConfigExisted then
      let bkCfg := tcDir / tx.prevConfigBackupName
      if ← Ffi.isSymlink bkCfg.toString then
        throw <| IO.userError s!"refusing symlink config backup {bkCfg}"
      if ← bkCfg.pathExists then
        let bytes ← IO.FS.readBinFile bkCfg
        let tmpCfg := System.FilePath.mk s!"{cfgPath}.recover.{tag}"
        IO.FS.writeBinFile tmpCfg bytes
        IO.FS.rename tmpCfg cfgPath
        -- Keep the backup until durable rollback retirement. Cleanup may fail below;
        -- a repeated recovery must still be able to restore these exact bytes.
      else if tx.phase == .repoSwapped then
        throw <| IO.userError s!"cannot restore previous toolchain.json; backup {bkCfg} is missing"
    else
      if tx.phase == .repoSwapped then
        removeFileIfExistsChecked cfgPath

    -- 4. Clean up uncommitted new generation ONLY if it is a confined non-symlink dir AND runtime does not point to it
    if ← Ffi.isSymlink newGenPath.toString then
      throw <| IO.userError s!"refusing to delete symlink generation path {newGenPath}"
    if ← newGenPath.pathExists then
      if ← runtimePointsToGen runtimePath newGenPath tx.newGenName then
        throw <| IO.userError s!"refusing to delete generation {newGenPath} while {runtimePath} still references it"
      Toolchain.removeDirRecursiveSafe newGenPath
      if ← newGenPath.pathExists then
        throw <| IO.userError s!"failed to remove uncommitted generation {newGenPath}"

    -- 5. Mark restoration complete BEFORE discarding the saved config. A crash or
    -- cleanup failure after this atomic journal update retries cleanup only; it must
    -- never re-enter restoration with a backup which has already been removed.
    atomicWriteJsonUnique journalPath (retiredRollbackJournal tx) s!"rb-done-{tag}"
    if tx.prevConfigExisted then
      removeFileIfExistsChecked (tcDir / tx.prevConfigBackupName)
    removeFileIfExistsChecked journalPath
    return .ok ()
  catch e =>
    return .error s!"{e}"

/-- Recover any interrupted runtime activation transaction recorded in `.runtime-tx-journal.json`.
    When a journal exists, acquires the canonical compile-lock pair (`pure-compile.lock` ->
    `lean-build.lock`) non-blockingly BEFORE reading or mutating any active runtime/repo/config state.
    Preserves the journal and fails closed on parse/schema/path/restoration errors. -/
private def recoverInterruptedTransaction (tcDir : System.FilePath) : IO (Except String Unit) := do
  let journalPath := tcDir / ".runtime-tx-journal.json"
  if !(← journalPath.pathExists) && !(← Ffi.isSymlink journalPath.toString) then
    return .ok ()
  let compileLocks : Array System.FilePath := Toolchain.locks.map System.FilePath.mk
  withFlockNonBlocking compileLocks "compile coordination lock (crash recovery)" do
    if !(← journalPath.pathExists) && !(← Ffi.isSymlink journalPath.toString) then
      return .ok ()
    if ← Ffi.isSymlink journalPath.toString then
      return .error s!"refusing symlink transaction journal {journalPath}; manual inspection required"
    let raw ← IO.FS.readFile journalPath
    let j ← match Lean.Json.parse raw with
      | .ok parsed => pure parsed
      | .error e =>
        return .error s!"malformed transaction journal {journalPath} preserved (refusing deletion): {e}"
    let tx ← match validateRuntimeTxJournalPure tcDir.toString j with
      | .ok v => pure v
      | .error e =>
        return .error s!"invalid transaction journal {journalPath} preserved (refusing deletion): {e}"
    let tag ← uniqueTag
    match ← rollbackTransactionState tcDir tx tag with
    | .ok () => return .ok ()
    | .error e =>
      return .error s!"interrupted transaction recovery failed (journal preserved at {journalPath}): {e}"

private def readExistingConfigJson (cfgPath : System.FilePath) : IO Lean.Json := do
  if !(← cfgPath.pathExists) then
    return Lean.Json.mkObj []
  let raw ← IO.FS.readFile cfgPath
  match Lean.Json.parse raw with
  | .ok (.obj kvs) => return (.obj kvs)
  | .ok _ => throw <| IO.userError s!"existing {cfgPath} must be a JSON object"
  | .error e => throw <| IO.userError s!"cannot parse existing {cfgPath}: {e}"

private def buildManagedConfigJson (existing : Lean.Json) (runtimeDir : System.FilePath)
    (bundle : ValidatedBundleManifest) (tools : DiscoveredToolPaths) : IO Lean.Json := do
  let mut managedFields : List (String × Lean.Json) := []

  -- Prefer live-discovered tool paths from this run; fall back to verified live paths only
  match tools.leanTcDir with
  | some p =>
    if ← (System.FilePath.mk p / "bin" / Toolchain.exeName "lean").pathExists then
      managedFields := managedFields ++ [("leanTcDir", .str p)]
  | none =>
    if ← Toolchain.leanBin.pathExists then
      managedFields := managedFields ++ [("leanTcDir", .str Toolchain.leanTcDir.toString)]

  match tools.emsdkDir with
  | some p =>
    if ← (System.FilePath.mk p / "upstream/emscripten" / Toolchain.batName "emcc").pathExists then
      managedFields := managedFields ++ [("emsdkDir", .str p)]
  | none =>
    if let some edir ← findEmsdkDir then
      managedFields := managedFields ++ [("emsdkDir", .str edir.toString)]

  match tools.tailwindBin with
  | some p =>
    if ← (System.FilePath.mk p).pathExists then
      managedFields := managedFields ++ [("tailwindBin", .str p)]
  | none =>
    if let some tw ← findTailwindBin then
      managedFields := managedFields ++ [("tailwindBin", .str tw.toString)]

  let closureReleasePath := runtimeDir / "closure"
  let closureArchivePath := runtimeDir / "closure/archives/libComponentEntry2Closure.a"
  let stdArchivePath := runtimeDir / "archives/libStd.a"
  let webrtPath := runtimeDir / "webrt"
  let oleanBasePath := runtimeDir / "closure/lib"
  let emCachePath := runtimeDir / "em-cache"
  let leanrtPath := webrtPath / "build/leanrt/libleanrt.a"
  let libInitPath := webrtPath / "build/init/libInit.a"
  let libuvPath := webrtPath / "build/libuv/libuv.a"
  let cflagsPath := webrtPath / "build/init/cflags.txt"
  let androidRuntimePath := runtimeDir / "android"

  managedFields := managedFields ++ [
    ("closureReleaseDir", .str closureReleasePath.toString),
    ("closureArchive", .str closureArchivePath.toString),
    ("stdArchive", .str stdArchivePath.toString),
    ("webrtDir", .str webrtPath.toString),
    ("oleanBaseSource", .str oleanBasePath.toString),
    ("emCacheSource", .str emCachePath.toString),
    ("runtimeBundleSchema", .str bundle.schema),
    ("runtimeBundleContractSchema", .str bundle.contractSchema),
    ("runtimeBundleVersion", .str bundle.version),
    ("runtimeBundleTarget", .str bundle.target)
  ]

  let mut managedShas : List (String × String) := [
    (closureArchivePath.toString, bundle.closureArchiveSha),
    (stdArchivePath.toString, bundle.stdArchiveSha),
    (leanrtPath.toString, bundle.libleanrtSha)
  ]
  if !bundle.libInitSha.isEmpty then
    managedShas := managedShas ++ [(libInitPath.toString, bundle.libInitSha)]
  if !bundle.libuvSha.isEmpty then
    managedShas := managedShas ++ [(libuvPath.toString, bundle.libuvSha)]
  if !bundle.cflagsSha.isEmpty then
    managedShas := managedShas ++ [(cflagsPath.toString, bundle.cflagsSha)]

  if tools.androidVerified || bundle.schema == "lakeport.runtime-bundle/3" then
    managedFields := managedFields ++ [
      ("androidRuntimeDir", .str androidRuntimePath.toString),
      ("androidClosureDir", .str androidRuntimePath.toString)
    ]
  if !bundle.appleTargets.isEmpty then
    managedFields := managedFields ++ [
      ("appleRuntimeDir", .str (runtimeDir / "apple").toString)
    ]
  if !bundle.windowsTargets.isEmpty then
    managedFields := managedFields ++ [
      ("windowsClosureDir", .str (runtimeDir / "windows/x64").toString)
    ]
  if let some ndkDir := tools.androidNdkDir then
    managedFields := managedFields ++ [("androidNdkDir", .str ndkDir)]
  if let some ndkPrebuilt := tools.androidNdkPrebuilt then
    managedFields := managedFields ++ [("androidNdkPrebuilt", .str ndkPrebuilt)]
  if !tools.androidNdkPins.isEmpty then
    managedShas := managedShas ++ tools.androidNdkPins.toList

  return mergeToolchainConfigJson existing managedFields managedShas

/-- Atomically activate a fully verified staged bundle into `runtime-generations/<gen>`
    and swap `toolchains/runtime`, `toolchains/repo`, and `toolchains/toolchain.json`
    under the non-blocking host compile locks (`pure-compile.lock` -> `lean-build.lock`). -/
private def activateStagedRuntimeTransaction
    (tcDir stagedDir : System.FilePath)
    (bundle : ValidatedBundleManifest)
    (tools : DiscoveredToolPaths) : IO (Except String System.FilePath) := do
  let compileLocks : Array System.FilePath := Toolchain.locks.map System.FilePath.mk
  withFlockNonBlocking compileLocks "compile coordination lock" do
    let gensDir := tcDir / "runtime-generations"
    let runtimePath := tcDir / "runtime"
    let repoPath := tcDir / "repo"
    let cfgPath := tcDir / "toolchain.json"
    let journalPath := tcDir / ".runtime-tx-journal.json"
    ensureDiskBacked "LAKEPORT_HOME/toolchains/runtime-generations" gensDir
    ensureDiskBacked "LAKEPORT_HOME/toolchains/runtime" runtimePath
    ensureDiskBacked "LAKEPORT_HOME/toolchains/repo" repoPath
    ensureDiskBacked "LAKEPORT_HOME/toolchains/toolchain.json" cfgPath
    if ← Ffi.isSymlink gensDir.toString then
      return .error s!"refusing symlink runtime-generations directory {gensDir}"
    IO.FS.createDirAll gensDir

    let baseTag ← uniqueTag
    let mut tag := baseTag
    let mut genName := s!"{bundle.version}-{bundle.target}-{tag}"
    for attempt in [1:32] do
      if !(← (gensDir / genName).pathExists) then
        break
      tag := s!"{baseTag}-{attempt}"
      genName := s!"{bundle.version}-{bundle.target}-{tag}"
    if ← (gensDir / genName).pathExists then
      return .error s!"cannot allocate unique runtime generation directory under {gensDir}"
    let genRelTarget := s!"runtime-generations/{genName}"
    let newGenDir := gensDir / genName

    let existingCfg ← readExistingConfigJson cfgPath
    let mergedCfg ← buildManagedConfigJson existingCfg runtimePath bundle tools

    -- Snapshot previous runtime/repo/config state for symmetric rollback
    let prevIsSymlink ← Ffi.isSymlink runtimePath.toString
    let prevExists ← runtimePath.pathExists
    let prevRuntimeKind : PrevRuntimeKind :=
      if prevIsSymlink then .symlink
      else if prevExists then .dir
      else .none
    let prevRuntimeTarget ← if prevIsSymlink then Ffi.readLink runtimePath.toString else pure ""
    let prevRuntimeBackupName :=
      if prevRuntimeKind == .dir then s!"legacy-prev-{tag}" else ""

    let prevRepoIsSymlink ← Ffi.isSymlink repoPath.toString
    let prevRepoKind : PrevRepoKind := if prevRepoIsSymlink then .symlink else .none
    let prevRepoTarget ← if prevRepoIsSymlink then Ffi.readLink repoPath.toString else pure ""

    let prevConfigExisted ← cfgPath.pathExists
    let prevConfigBackupName :=
      if prevConfigExisted then s!".toolchain.json.backup.{tag}" else ""
    if prevConfigExisted then
      let bytes ← IO.FS.readBinFile cfgPath
      IO.FS.writeBinFile (tcDir / prevConfigBackupName) bytes

    let mut curPhase : TxPhase := .preparing
    let mkTx (phase : TxPhase) : ValidatedTxJournal := {
      phase := phase
      newGenName := genName
      prevRuntimeKind := prevRuntimeKind
      prevRuntimeTarget := prevRuntimeTarget
      prevRuntimeBackupName := prevRuntimeBackupName
      prevRepoKind := prevRepoKind
      prevRepoTarget := prevRepoTarget
      prevConfigExisted := prevConfigExisted
      prevConfigBackupName := prevConfigBackupName
    }
    let writeJournal (phase : TxPhase) : IO Unit := do
      let j := Lean.Json.mkObj [
        ("schema", .str "lakeport.runtime-tx-journal/2"),
        ("phase", .str phase.toString),
        ("new_generation_name", .str genName),
        ("new_generation_dir", .str newGenDir.toString),
        ("prev_runtime_kind", .str prevRuntimeKind.toString),
        ("prev_runtime_target", .str prevRuntimeTarget),
        ("prev_runtime_backup_name", .str prevRuntimeBackupName),
        ("prev_repo_kind", .str prevRepoKind.toString),
        ("prev_repo_target", .str prevRepoTarget),
        ("prev_config_existed", .bool prevConfigExisted),
        ("prev_config_backup_name", .str prevConfigBackupName)
      ]
      atomicWriteJsonUnique journalPath j tag

    writeJournal .preparing

    try
      -- 1. Move verified staged directory into immutable generation directory
      IO.FS.rename stagedDir newGenDir
      curPhase := .staged
      writeJournal .staged

      -- 2. Swap toolchains/runtime (preserving legacy directory by atomic rename, never deleting active!)
      if prevRuntimeKind == .dir then
        IO.FS.rename runtimePath (gensDir / prevRuntimeBackupName)
      atomicReplaceSymlink genRelTarget runtimePath tag
      curPhase := .runtimeSwapped
      writeJournal .runtimeSwapped

      -- 3. Ensure toolchains/repo -> runtime/sdk (relative symlink swaps atomically with runtime!)
      if (← repoPath.pathExists) && !(← Ffi.isSymlink repoPath.toString) then
        throw <| IO.userError s!"refusing to overwrite non-symlink directory {repoPath}"
      atomicReplaceSymlink "runtime/sdk" repoPath tag
      curPhase := .repoSwapped
      writeJournal .repoSwapped

      -- 4. Atomically write merged toolchains/toolchain.json
      atomicWriteJsonUnique cfgPath mergedCfg tag
      curPhase := .committed
      writeJournal .committed

      -- 5. Remove config backup BEFORE transaction journal so crash between them finishes cleanly under committed recovery
      if prevConfigExisted then
        removeFileIfExistsChecked (tcDir / prevConfigBackupName)
      removeFileIfExistsChecked journalPath

      return .ok cfgPath
    catch e =>
      -- Symmetric rollback inside the held compile locks; preserve journal on rollback failure!
      match ← rollbackTransactionState tcDir (mkTx curPhase) tag with
      | .ok () =>
        return .error s!"transactional runtime activation failed and was rolled back: {e}"
      | .error rbErr =>
        return .error s!"transactional runtime activation failed ({e}) AND rollback failed ({rbErr}); journal preserved at {journalPath}"

/-! ## Content-Addressed Lock Input Fetch, Archive Extraction & Bundled Runtime Discovery -/

private def fetchPinnedLockArtifact (url expectedSha : String) (dst : System.FilePath)
    (offline : Bool) : IO (Except String (System.FilePath × Bool)) := do
  let normSha := expectedSha.toLower
  if !isValidHex64 normSha then
    return .error s!"refusing invalid or unmeasured SHA-256 '{expectedSha}' for {url}"
  let cacheDir := Toolchain.releaseInputsCacheDir / "sha256"
  let cacheFile := cacheDir / normSha
  ensureDiskBacked "release-inputs cache" cacheDir
  if ← cacheFile.pathExists then
    match ← verifyFileSha256 cacheFile normSha with
    | .ok () => return .ok (cacheFile, true)
    | .error e =>
      if offline then
        return .error s!"cached pinned artifact failed SHA-256 verification ({e})"
  if offline then
    if url.startsWith "http://" || url.startsWith "https://" then
      return .error s!"offline mode: pinned artifact not cached at {cacheFile} (url: {url}, sha256: {normSha})"
  match ← fetchToFile url dst offline with
  | .error e => return .error e
  | .ok _ =>
    match ← verifyFileSha256 dst normSha with
    | .error e => return .error e
    | .ok () =>
      try
        IO.FS.createDirAll cacheDir
        let tag ← uniqueTag
        let tmpCache := cacheDir / s!".{normSha}.tmp.{tag}"
        let bytes ← IO.FS.readBinFile dst
        IO.FS.writeBinFile tmpCache bytes
        IO.FS.rename tmpCache cacheFile
      catch _ => pure ()
      return .ok (dst, false)

private def extractPinnedArchive (archivePath dstDir : System.FilePath) (urlHint : String)
    (strip : Nat := 1) : IO (Except String Unit) := do
  IO.FS.createDirAll dstDir
  let low := urlHint.toLower
  let stripArgs : Array String := if strip > 0 then #[s!"--strip-components={strip}"] else #[]
  if low.endsWith ".zip" then
    let out ←
      if System.Platform.isWindows then
        -- Windows 10/11 ships bsdtar in System32, which extracts .zip archives natively without unzip.
        IO.Process.output { cmd := "tar", args := #["-xf", archivePath.toString, "-C", dstDir.toString] }
      else
        IO.Process.output { cmd := "unzip", args := #["-q", archivePath.toString, "-d", dstDir.toString] }
    if out.exitCode != 0 then
      return .error s!"zip extraction failed ({out.exitCode}): {firstLine (out.stderr ++ out.stdout)}"
    if strip == 1 then
      let entries ← dstDir.readDir
      match entries.toList with
      | [onlyEntry] =>
        if ← onlyEntry.path.isDir then
          let inner := onlyEntry.path
          for child in (← inner.readDir) do
            IO.FS.rename child.path (dstDir / child.fileName)
          IO.FS.removeDir inner
      | _ => pure ()
    return .ok ()
  else if low.endsWith ".tar.zst" || low.endsWith ".tzst" then
    let out ← IO.Process.output {
      cmd := "tar"
      args := #["--zstd", "-xf", archivePath.toString, "-C", dstDir.toString] ++ stripArgs
    }
    if out.exitCode == 0 then
      return .ok ()
    let mut zstdCandidates : Array System.FilePath := #[]
    if let some binDir := (← IO.appPath).parent then
      zstdCandidates := zstdCandidates.push (binDir / "zstd")
    if let some realBin ← (try some <$> IO.FS.realPath (← IO.appPath) catch _ => pure none) then
      if let some realDir := realBin.parent then
        let c := realDir / "zstd"
        if !zstdCandidates.contains c then zstdCandidates := zstdCandidates.push c
    if let some pZstd ← findInPath "zstd" then
      if !zstdCandidates.contains pZstd then zstdCandidates := zstdCandidates.push pZstd
    for extra in #[
      System.FilePath.mk "/opt/homebrew/bin/zstd",
      System.FilePath.mk "/usr/local/bin/zstd",
      Toolchain.cacheHome / "lakeport/host-prereqs/bin/zstd"
    ] do
      if !zstdCandidates.contains extra then zstdCandidates := zstdCandidates.push extra
    let mut zstdBin := "zstd"
    for cand in zstdCandidates do
      if ← cand.pathExists then
        zstdBin := cand.toString
        break
    let stripFlag := if strip > 0 then s!" --strip-components={strip}" else ""
    let pipeOut ← IO.Process.output {
      cmd := "/bin/sh"
      args := #["-c", s!"\"$3\" -d -c \"$1\" | tar -xf - -C \"$2\"{stripFlag}", "_", archivePath.toString, dstDir.toString, zstdBin]
    }
    if pipeOut.exitCode != 0 then
      return .error s!"tar/zstd extraction failed: {firstLine out.stderr}; {firstLine pipeOut.stderr}"
    return .ok ()
  else if low.endsWith ".tbz2" || low.endsWith ".tar.bz2" then
    let out ← IO.Process.output {
      cmd := "tar"
      args := #["-xjf", archivePath.toString, "-C", dstDir.toString] ++ stripArgs
    }
    if out.exitCode != 0 then
      return .error s!"tar -xjf extraction failed: {firstLine out.stderr}"
    return .ok ()
  else if low.endsWith ".tar.xz" || low.endsWith ".txz" then
    let out ← IO.Process.output {
      cmd := "tar"
      args := #["-xJf", archivePath.toString, "-C", dstDir.toString] ++ stripArgs
    }
    if out.exitCode != 0 then
      return .error s!"tar -xJf extraction failed: {firstLine out.stderr}"
    return .ok ()
  else
    let out ← IO.Process.output {
      cmd := "tar"
      args := #["-xzf", archivePath.toString, "-C", dstDir.toString] ++ stripArgs
    }
    if out.exitCode != 0 then
      return .error s!"tar -xzf extraction failed: {firstLine out.stderr}"
    return .ok ()

private def renderEmscriptenConfig (emsdkDst : System.FilePath) (nodeFallback : String) : String :=
  let emsdkNorm := Toolchain.normSlashes emsdkDst.toString
  let nodeNorm := Toolchain.normSlashes nodeFallback
  "import os, shutil\n" ++
  s!"emsdk_path = os.path.dirname(os.path.abspath(os.getenv('EM_CONFIG', '{emsdkNorm}/.emscripten'))).replace('\\\\', '/')\n" ++
  "LLVM_ROOT = emsdk_path + '/upstream/bin'\n" ++
  "BINARYEN_ROOT = emsdk_path + '/upstream'\n" ++
  "EMSCRIPTEN_ROOT = emsdk_path + '/upstream/emscripten'\n" ++
  s!"NODE_JS = shutil.which('node') or '{nodeNorm}'\n"

/-- Discover a pre-packaged runtime bundle in a local share directory (`<dir>/SHA256SUMS.txt` +
    versioned `lakeport-runtime-<ver>-<target>.tar.gz`). -/
def discoverBundledRuntimeInDir (runtimeShareDir : System.FilePath)
    (contract : RuntimeBundleContract) (target : String) (requestedVersion : String := "latest") :
    IO (Except String (Option (System.FilePath × ResolvedChecksumEntry))) := do
  let sumsPath := runtimeShareDir / contract.checksumsFilename
  if !(← sumsPath.pathExists) then
    return .ok none
  let sumsText ← IO.FS.readFile sumsPath
  match resolveRuntimeChecksumEntry contract sumsText target requestedVersion with
  | .error e => return .error s!"bundled runtime checksum error in {sumsPath}: {e}"
  | .ok resolved =>
    let tarPath := runtimeShareDir / resolved.assetName
    if !(← tarPath.pathExists) then
      return .error s!"bundled runtime listed in {sumsPath} is missing on disk: {tarPath}"
    return .ok (some (tarPath, resolved))

/-- Discover a bundled runtime next to the CLI binary (`<dirname(appPath)>/../share/lakeport/runtime/`). -/
def discoverBundledRuntimeForApp (appPath : System.FilePath)
    (contract : RuntimeBundleContract) (target : String) (requestedVersion : String := "latest") :
    IO (Except String (Option (System.FilePath × ResolvedChecksumEntry))) := do
  let mut dirs : Array System.FilePath := #[]
  let addFor (binP : System.FilePath) (acc : Array System.FilePath) : Array System.FilePath :=
    match binP.parent with
    | some binDir =>
      match binDir.parent with
      | some pfxDir =>
        let d := pfxDir / "share/lakeport/runtime"
        if acc.contains d then acc else acc.push d
      | none => acc
    | none => acc
  dirs := addFor appPath dirs
  if let some realBin ← (try some <$> IO.FS.realPath appPath catch _ => pure none) then
    dirs := addFor realBin dirs
  for d in dirs do
    match ← discoverBundledRuntimeInDir d contract target requestedVersion with
    | .ok (some found) => return .ok (some found)
    | .ok none => continue
    | .error e => return .error e
  return .ok none

/-- Verify an installed Android NDK against `release-inputs.lock.json` (`source.properties` and every
    per-host tool hash). Returns verified `(toolFullPath, sha256)` pins on match, or fails naming the
    exact mismatched/missing file. No trust-on-first-use. -/
def verifyAndroidNdkAgainstLock (ndkDir : System.FilePath) (expectedSrcPropsSha : String)
    (prebuilt : String) (expectedTools : Array (String × String)) :
    IO (Except String (Array (String × String))) := do
  let propsPath := ndkDir / "source.properties"
  if !(← propsPath.pathExists) then
    return .error s!"Android NDK missing source.properties: {propsPath}"
  let normProps ← match Toolchain.requireLockHash "inputs.android-ndk.source_properties_sha256" expectedSrcPropsSha with
    | .ok s => pure s
    | .error e => return .error e
  let actualProps ← Ffi.sha256File propsPath.toString
  if actualProps.toLower != normProps then
    return .error s!"Android NDK pin mismatch for {propsPath}: expected {normProps}, got {actualProps.toLower}"
  let binDir := ndkDir / "toolchains/llvm/prebuilt" / prebuilt / "bin"
  if expectedTools.isEmpty then
    return .error s!"Android NDK lock defines no tool pins for prebuilt '{prebuilt}'"
  let isWinPrebuilt := prebuilt.startsWith "windows"
  let mut pins : Array (String × String) := #[]
  for (toolName, rawSha) in expectedTools do
    let wantSha ← match Toolchain.requireLockHash s!"inputs.android-ndk.tools.{toolName}" rawSha with
      | .ok s => pure s
      | .error e => return .error e
    let diskToolName :=
      if !isWinPrebuilt then toolName
      else if toolName.endsWith "-clang" || toolName.endsWith "-clang++" then toolName ++ ".cmd"
      else if toolName.endsWith ".exe" || toolName.endsWith ".cmd" then toolName
      else toolName ++ ".exe"
    let toolPath := binDir / diskToolName
    if !(← toolPath.pathExists) then
      return .error s!"Android NDK missing pinned tool: {toolPath}"
    let actualSha ← Ffi.sha256File toolPath.toString
    if actualSha.toLower != wantSha then
      return .error s!"Android NDK tool SHA-256 mismatch for {toolPath}: expected {wantSha}, got {actualSha.toLower}"
    pins := pins.push (toolPath.toString, wantSha)
  return .ok pins

private def findSdkManagerBin (sdkDir : System.FilePath) : IO (Option System.FilePath) := do
  let smName := Toolchain.batName "sdkmanager"
  for cand in #[
    sdkDir / "cmdline-tools/latest/bin" / smName,
    sdkDir / "cmdline-tools/bin" / smName,
    sdkDir / "tools/bin" / smName
  ] do
    if ← cand.pathExists then
      return some cand
  findInPath "sdkmanager"

private def commitManagedToolchainOverlay (tcDir : System.FilePath) (tools : DiscoveredToolPaths) :
    IO (Except String System.FilePath) := do
  ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
  IO.FS.createDirAll tcDir
  let prefixLock := tcDir / ".setup-runtime.lock"
  let compileLocks : Array System.FilePath := Toolchain.locks.map System.FilePath.mk
  withFlockNonBlocking #[prefixLock] "managed runtime setup lock" do
    withFlockNonBlocking compileLocks "compile coordination lock" do
      let cfgPath := tcDir / "toolchain.json"
      let runtimeDir := tcDir / "runtime"
      let existing ← readExistingConfigJson cfgPath
      let mut managedFields : List (String × Lean.Json) := []
      if let some p := tools.leanTcDir then
        if (← (System.FilePath.mk p / "bin/lean").pathExists) || (← (System.FilePath.mk p / "bin/lean.exe").pathExists) then
          managedFields := managedFields ++ [("leanTcDir", .str p)]
      if let some p := tools.emsdkDir then
        if (← (System.FilePath.mk p / "upstream/emscripten/emcc").pathExists) || (← (System.FilePath.mk p / "upstream/emscripten/emcc.bat").pathExists) then
          managedFields := managedFields ++ [("emsdkDir", .str p)]
      if let some p := tools.tailwindBin then
        if ← (System.FilePath.mk p).pathExists then
          managedFields := managedFields ++ [("tailwindBin", .str p)]
      if tools.androidVerified then
        managedFields := managedFields ++ [
          ("androidRuntimeDir", .str (runtimeDir / "android").toString),
          ("androidClosureDir", .str (runtimeDir / "android").toString)
        ]
      if let some ndkDir := tools.androidNdkDir then
        managedFields := managedFields ++ [("androidNdkDir", .str ndkDir)]
      if let some ndkPrebuilt := tools.androidNdkPrebuilt then
        managedFields := managedFields ++ [("androidNdkPrebuilt", .str ndkPrebuilt)]
      let merged := mergeToolchainConfigJson existing managedFields tools.androidNdkPins.toList
      let tag ← uniqueTag
      atomicWriteJsonUnique cfgPath merged tag
      return .ok cfgPath

/-! ## Component Bootstrap Steps -/

private def setupLean (opts : SetupOptions) (platformKey : String) : IO (SetupStepResult × Option String) := do
  let tcDir := Toolchain.toolchainsDir
  let managedDst := tcDir / s!"lean-{pinnedLeanVersion}"
  let leanExe := if isWindowsPlatform platformKey then "lean.exe" else "lean"
  let managedLeanBin := managedDst / "bin" / leanExe
  let hasManagedLean ← managedLeanBin.pathExists
  let activeLeanBin := if hasManagedLean then managedLeanBin else Toolchain.leanBin
  let activeLeanRoot := if hasManagedLean then managedDst else Toolchain.leanTcDir
  let existingVer ← if ← activeLeanBin.pathExists then runProbe activeLeanBin.toString #["--version"] else pure none
  let alreadyPinned := match existingVer with
    | some v => strContains v pinnedLeanVersion
    | none => false
  if alreadyPinned && !opts.force then
    return ({
      id := "setup.lean"
      target := "core"
      name := s!"Lean {pinnedLeanVersion} toolchain"
      outcome := .cached
      detail := s!"Pinned Lean {pinnedLeanVersion} active ({existingVer.getD ""})"
      path := some activeLeanRoot.toString
    }, some activeLeanRoot.toString)

  let (_, lock) ← match ← Toolchain.loadReleaseInputsLock with
    | .ok r => pure r
    | .error e =>
      return ({
        id := "setup.lean"
        target := "core"
        name := s!"Lean {pinnedLeanVersion} toolchain"
        outcome := .failed
        detail := e
        path := some managedDst.toString
      }, none)

  let leanEntry ← match lock.resolveLeanHost platformKey with
    | .ok entry => pure entry
    | .error e =>
      return ({
        id := "setup.lean"
        target := "core"
        name := s!"Lean {pinnedLeanVersion} toolchain"
        outcome := .failed
        detail := e
        path := some managedDst.toString
      }, none)

  let ver := lock.leanToolchain.version
  let dst := tcDir / s!"lean-{ver}"
  let pinFile := tcDir / "lean-toolchain"
  let installCmd := s!"curl -fsSL \"{leanEntry.url}\" && verify sha256={leanEntry.sha256} && extract -> \"{dst}\""
  if opts.checkOnly || opts.dryRun then
    return ({
      id := "setup.lean"
      target := "core"
      name := s!"Lean {ver} toolchain"
      outcome := .wouldInstall
      detail := s!"Would fetch pinned Lean {ver} tarball from {leanEntry.url} (sha256: {leanEntry.sha256}) into {dst} (no elan)"
      path := some dst.toString
      command := some installCmd
    }, none)

  try
    ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
    IO.FS.createDirAll tcDir
    let tag ← uniqueTag
    let stageRoot := tcDir / s!".staging-lean-{ver}-{tag}"
    let archiveDst := stageRoot / "lean-archive"
    let extractDst := stageRoot / "extracted"
    IO.FS.createDirAll stageRoot
    try
      let (verifiedArchive, _) ← match ← fetchPinnedLockArtifact leanEntry.url leanEntry.sha256 archiveDst opts.offline with
        | .ok r => pure r
        | .error e =>
          return ({
            id := "setup.lean"
            target := "core"
            name := s!"Lean {ver} toolchain"
            outcome := if opts.offline then .needsArtifact else .failed
            detail := e
            path := some dst.toString
            command := some installCmd
          }, none)
      match ← extractPinnedArchive verifiedArchive extractDst leanEntry.url leanEntry.strip with
      | .error e =>
        return ({
          id := "setup.lean"
          target := "core"
          name := s!"Lean {ver} toolchain"
          outcome := .failed
          detail := s!"failed to extract Lean {ver} tarball: {e}"
          path := some dst.toString
          command := some installCmd
        }, none)
      | .ok () => pure ()
      let extractedBin := extractDst / "bin" / leanExe
      if !(← extractedBin.pathExists) then
        return ({
          id := "setup.lean"
          target := "core"
          name := s!"Lean {ver} toolchain"
          outcome := .failed
          detail := s!"extracted Lean tarball missing {extractedBin}"
          path := some dst.toString
        }, none)
      let verProbe := (← runProbe extractedBin.toString #["--version"]).getD ""
      if !strContains verProbe ver then
        return ({
          id := "setup.lean"
          target := "core"
          name := s!"Lean {ver} toolchain"
          outcome := .failed
          detail := s!"extracted Lean binary version mismatch: expected {ver}, got '{verProbe}'"
          path := some dst.toString
        }, none)
      let oldBackup := tcDir / s!".lean-prev-{tag}"
      let hadOld ← dst.pathExists
      if hadOld then
        IO.FS.rename dst oldBackup
      try
        IO.FS.rename extractDst dst
        IO.FS.writeFile pinFile s!"leanprover/lean4:v{ver}\n"
        if hadOld then
          Toolchain.removeDirRecursiveSafe oldBackup
      catch e =>
        if hadOld && (← oldBackup.pathExists) && !(← dst.pathExists) then
          try IO.FS.rename oldBackup dst catch _ => pure ()
        throw e
      return ({
        id := "setup.lean"
        target := "core"
        name := s!"Lean {ver} toolchain"
        outcome := .installed
        detail := s!"Installed pinned Lean {ver} from lock (sha256: {leanEntry.sha256}, no elan)"
        path := some dst.toString
      }, some dst.toString)
    finally
      if ← stageRoot.pathExists then
        Toolchain.removeDirRecursiveSafe stageRoot
  catch e =>
    return ({
      id := "setup.lean"
      target := "core"
      name := s!"Lean {ver} toolchain"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }, none)

private def setupEmsdk (opts : SetupOptions) (platformKey : String) : IO (SetupStepResult × Option String) := do
  let tcDir := Toolchain.toolchainsDir
  let emccRel := if isWindowsPlatform platformKey then "upstream/emscripten/emcc.bat" else "upstream/emscripten/emcc"
  if let some existing ← findEmsdkDir then
    let emcc := existing / emccRel
    let ver := (← runProbe emcc.toString #["--version"]).getD ""
    if strContains ver pinnedEmsdkVersion && (← (existing / ".emscripten").pathExists) && !opts.force then
      return ({
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
        outcome := .cached
        detail := s!"Pinned emcc {pinnedEmsdkVersion} active ({ver})"
        path := some existing.toString
      }, some existing.toString)

  let (_, lock) ← match ← Toolchain.loadReleaseInputsLock with
    | .ok r => pure r
    | .error e =>
      return ({
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({pinnedEmsdkVersion})"
        outcome := .failed
        detail := e
        path := some (tcDir / s!"emsdk-{pinnedEmsdkVersion}").toString
      }, none)

  let emEntry ← match lock.resolveEmsdkHost platformKey with
    | .ok entry => pure entry
    | .error e =>
      return ({
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({lock.emsdk.version})"
        outcome := .failed
        detail := e
        path := some (tcDir / s!"emsdk-{lock.emsdk.version}").toString
      }, none)

  let ver := lock.emsdk.version
  let dst := tcDir / s!"emsdk-{ver}"
  let installCmd := s!"curl -fsSL \"{emEntry.url}\" && verify sha256={emEntry.sha256} && extract -> \"{dst}/upstream\" && write \"{dst}/.emscripten\""
  if opts.checkOnly || opts.dryRun then
    return ({
      id := "setup.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({ver})"
      outcome := .wouldInstall
      detail := s!"Would fetch pinned emsdk {ver} wasm-binaries from {emEntry.url} (sha256: {emEntry.sha256}) into {dst} with generated .emscripten (no git clone)"
      path := some dst.toString
      command := some installCmd
    }, none)

  try
    ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
    IO.FS.createDirAll tcDir
    let tag ← uniqueTag
    let stageRoot := tcDir / s!".staging-emsdk-{ver}-{tag}"
    let archiveDst := stageRoot / "wasm-binaries"
    let rawExtract := stageRoot / "raw"
    let stagedEmsdk := stageRoot / "emsdk"
    IO.FS.createDirAll stagedEmsdk
    try
      let (verifiedArchive, _) ← match ← fetchPinnedLockArtifact emEntry.url emEntry.sha256 archiveDst opts.offline with
        | .ok r => pure r
        | .error e =>
          return ({
            id := "setup.emsdk"
            target := "web"
            name := s!"Emscripten SDK ({ver})"
            outcome := if opts.offline then .needsArtifact else .failed
            detail := e
            path := some dst.toString
            command := some installCmd
          }, none)
      match ← extractPinnedArchive verifiedArchive rawExtract emEntry.url 0 with
      | .error e =>
        return ({
          id := "setup.emsdk"
          target := "web"
          name := s!"Emscripten SDK ({ver})"
          outcome := .failed
          detail := s!"failed to extract emsdk wasm-binaries: {e}"
          path := some dst.toString
          command := some installCmd
        }, none)
      | .ok () => pure ()

      -- Normalize extracted archive layout into `<stagedEmsdk>/upstream/{bin,emscripten}`
      let upstreamDst := stagedEmsdk / "upstream"
      if (← (rawExtract / "install/emscripten").pathExists) then
        IO.FS.rename (rawExtract / "install") upstreamDst
      else if (← (rawExtract / "upstream/emscripten").pathExists) then
        IO.FS.rename (rawExtract / "upstream") upstreamDst
      else if (← (rawExtract / "emscripten").pathExists) then
        IO.FS.rename rawExtract upstreamDst
      else
        return ({
          id := "setup.emsdk"
          target := "web"
          name := s!"Emscripten SDK ({ver})"
          outcome := .failed
          detail := s!"extracted wasm-binaries archive has unexpected layout under {rawExtract} (missing emscripten/)"
          path := some dst.toString
        }, none)

      let emccBin := stagedEmsdk / emccRel
      if !(← emccBin.pathExists) then
        return ({
          id := "setup.emsdk"
          target := "web"
          name := s!"Emscripten SDK ({ver})"
          outcome := .failed
          detail := s!"extracted emsdk missing {emccBin}"
          path := some dst.toString
        }, none)

      if let some wantClangSha := emEntry.clangSha256 then
        let clangExe := if isWindowsPlatform platformKey then "clang.exe" else "clang"
        let clangPath := upstreamDst / "bin" / clangExe
        if !(← clangPath.pathExists) then
          return ({
            id := "setup.emsdk"
            target := "web"
            name := s!"Emscripten SDK ({ver})"
            outcome := .failed
            detail := s!"extracted emsdk missing pinned clang binary: {clangPath}"
            path := some dst.toString
          }, none)
        match ← verifyFileSha256 clangPath wantClangSha with
        | .error e =>
          return ({
            id := "setup.emsdk"
            target := "web"
            name := s!"Emscripten SDK ({ver})"
            outcome := .failed
            detail := s!"emsdk clang_sha256 mismatch: {e}"
            path := some dst.toString
          }, none)
        | .ok () => pure ()

      let some nodePath ← Doctor.findNode
        | return ({
            id := "setup.emsdk"
            target := "web"
            name := s!"Emscripten SDK ({ver})"
            outcome := .failed
            detail := "Node.js 18+ is required by Emscripten but was not found on PATH or in standard locations; install it and re-run lakeport setup"
            path := some dst.toString
          }, none)
      let nodeFallback := nodePath.toString
      IO.FS.writeFile (stagedEmsdk / ".emscripten") (renderEmscriptenConfig dst nodeFallback)

      let oldBackup := tcDir / s!".emsdk-prev-{tag}"
      let hadOld ← dst.pathExists
      if hadOld then
        IO.FS.rename dst oldBackup
      try
        IO.FS.rename stagedEmsdk dst
        if hadOld then
          Toolchain.removeDirRecursiveSafe oldBackup
      catch e =>
        if hadOld && (← oldBackup.pathExists) && !(← dst.pathExists) then
          try IO.FS.rename oldBackup dst catch _ => pure ()
        throw e
      return ({
        id := "setup.emsdk"
        target := "web"
        name := s!"Emscripten SDK ({ver})"
        outcome := .installed
        detail := s!"Installed pinned emsdk {ver} wasm-binaries (sha256: {emEntry.sha256}) with generated .emscripten (no git clone)"
        path := some dst.toString
      }, some dst.toString)
    finally
      if ← stageRoot.pathExists then
        Toolchain.removeDirRecursiveSafe stageRoot
  catch e =>
    return ({
      id := "setup.emsdk"
      target := "web"
      name := s!"Emscripten SDK ({ver})"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }, none)

private def setupTailwind (opts : SetupOptions) (platformKey : String) : IO (SetupStepResult × Option String) := do
  let tcDir := Toolchain.toolchainsDir
  let dstDir := tcDir / s!"tailwind-{pinnedTailwindVersion}"
  let exeName := if isWindowsPlatform platformKey then "tailwindcss.exe" else "tailwindcss"
  let dstBin := dstDir / exeName
  if !opts.force then
    if let some existing ← findTailwindBin then
      let ver := (← runProbe existing.toString #["--help"]).getD "installed"
      if strContains ver pinnedTailwindVersion || strContains existing.toString pinnedTailwindVersion then
        return ({
          id := "setup.tailwind"
          target := "web"
          name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
          outcome := .cached
          detail := s!"Tailwind CSS v{pinnedTailwindVersion} CLI already cached"
          path := some existing.toString
        }, some existing.toString)

  let envUrlOpt := ((← IO.getEnv "LAKEPORT_TAILWIND_URL").map strTrim).filter (!·.isEmpty)
  let envShaOpt := ((← IO.getEnv "LAKEPORT_TAILWIND_SHA256").map strTrim).filter (!·.isEmpty)

  let (ver, url, expectedSha) ←
    match envUrlOpt, envShaOpt with
    | some u, some s =>
      match Toolchain.requireLockHash "LAKEPORT_TAILWIND_SHA256" s with
      | .ok validSha => pure (pinnedTailwindVersion, u, validSha)
      | .error e =>
        return ({
          id := "setup.tailwind"
          target := "web"
          name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
          outcome := .failed
          detail := e
          path := some dstBin.toString
        }, none)
    | _, _ =>
      let (_, lock) ← match ← Toolchain.loadReleaseInputsLock with
        | .ok r => pure r
        | .error e =>
          return ({
            id := "setup.tailwind"
            target := "web"
            name := s!"Tailwind CSS CLI (v{pinnedTailwindVersion})"
            outcome := .failed
            detail := e
            path := some dstBin.toString
          }, none)
      match lock.resolveTailwindHost platformKey with
      | .error e =>
        return ({
          id := "setup.tailwind"
          target := "web"
          name := s!"Tailwind CSS CLI (v{lock.tailwind.version})"
          outcome := .failed
          detail := e
          path := some dstBin.toString
        }, none)
      | .ok entry =>
        let effUrl := envUrlOpt.getD entry.url
        let effSha ← match envShaOpt with
          | some s =>
            match Toolchain.requireLockHash "LAKEPORT_TAILWIND_SHA256" s with
            | .ok vs => pure vs
            | .error e =>
              return ({
                id := "setup.tailwind"
                target := "web"
                name := s!"Tailwind CSS CLI (v{lock.tailwind.version})"
                outcome := .failed
                detail := e
                path := some dstBin.toString
              }, none)
          | none => pure entry.sha256
        pure (lock.tailwind.version, effUrl, effSha)

  let finalDir := tcDir / s!"tailwind-{ver}"
  let finalBin := finalDir / exeName
  let installCmd :=
    if isWindowsPlatform platformKey then
      s!"curl -fsSL \"{url}\" -o \"{finalBin}\" && verify sha256={expectedSha}"
    else
      s!"curl -fsSL \"{url}\" -o \"{finalBin}\" && verify sha256={expectedSha} && chmod +x \"{finalBin}\""
  if opts.checkOnly || opts.dryRun then
    return ({
      id := "setup.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{ver})"
      outcome := .wouldInstall
      detail := s!"Would fetch pinned Tailwind CSS v{ver} from {url} (sha256: {expectedSha}) -> {finalBin}"
      path := some finalBin.toString
      command := some installCmd
    }, none)
  try
    ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
    IO.FS.createDirAll finalDir
    let tag ← uniqueTag
    let tmpBin := finalDir / s!".{exeName}.staging.{tag}"
    try
      let (verifiedFile, fromCache) ← match ← fetchPinnedLockArtifact url expectedSha tmpBin opts.offline with
        | .error e =>
          return ({
            id := "setup.tailwind"
            target := "web"
            name := s!"Tailwind CSS CLI (v{ver})"
            outcome := if opts.offline then .needsArtifact else .failed
            detail := e
            command := some installCmd
          }, none)
        | .ok r => pure r
      if fromCache then
        let bytes ← IO.FS.readBinFile verifiedFile
        IO.FS.writeBinFile tmpBin bytes
      if !isWindowsPlatform platformKey then
        let _ ← IO.Process.output { cmd := "chmod", args := #["+x", tmpBin.toString] }
        pure ()
      IO.FS.rename tmpBin finalBin
      let sha ← Ffi.sha256File finalBin.toString
      return ({
        id := "setup.tailwind"
        target := "web"
        name := s!"Tailwind CSS CLI (v{ver})"
        outcome := .installed
        detail := s!"Installed Tailwind CSS v{ver} CLI from lock (sha256: {sha})"
        path := some finalBin.toString
      }, some finalBin.toString)
    finally
      if ← tmpBin.pathExists then
        Toolchain.removeDirRecursiveSafe tmpBin
  catch e =>
    return ({
      id := "setup.tailwind"
      target := "web"
      name := s!"Tailwind CSS CLI (v{ver})"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }, none)

/-! ## Managed JDK 17 Bootstrap & Android SDK/NDK Setup -/

private def setupJdk (opts : SetupOptions) (platformKey : String) :
    IO (SetupStepResult × Option System.FilePath) := do
  if !opts.force then
    if let some existing ← Toolchain.discoverJdkHome then
      let javacBin := existing / (if isWindowsPlatform platformKey then "bin/javac.exe" else "bin/javac")
      let ver := (← runProbe javacBin.toString #["-version"]).getD "detected"
      return ({
        id := "setup.android.jdk"
        target := "android"
        name := "JDK (17+)"
        outcome := .cached
        detail := s!"JDK active ({ver})"
        path := some existing.toString
      }, some existing)

  let tcDir := Toolchain.toolchainsDir
  let dst := tcDir / "jdk-17"
  let (_, lock) ← match ← Toolchain.loadReleaseInputsLock with
    | .ok r => pure r
    | .error e =>
      return ({
        id := "setup.android.jdk"
        target := "android"
        name := "JDK (17+)"
        outcome := .failed
        detail := e
        path := some dst.toString
      }, none)

  let (jdkVer, jdkEntry) ← match lock.resolveJdkHost platformKey with
    | .ok r => pure r
    | .error e =>
      return ({
        id := "setup.android.jdk"
        target := "android"
        name := "JDK (17+)"
        outcome := .failed
        detail := e
        path := some dst.toString
      }, none)

  let installCmd := s!"curl -fsSL \"{jdkEntry.url}\" && verify sha256={jdkEntry.sha256} && extract -> \"{dst}\""
  if opts.checkOnly || opts.dryRun then
    return ({
      id := "setup.android.jdk"
      target := "android"
      name := s!"JDK ({jdkVer})"
      outcome := .wouldInstall
      detail := s!"Would fetch pinned Temurin JDK {jdkVer} from {jdkEntry.url} (sha256: {jdkEntry.sha256}) into {dst}"
      path := some dst.toString
      command := some installCmd
    }, none)

  try
    ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
    IO.FS.createDirAll tcDir
    let tag ← uniqueTag
    let stageRoot := tcDir / s!".staging-jdk-{tag}"
    let archiveDst := stageRoot / "jdk-archive"
    let extractDst := stageRoot / "extracted"
    IO.FS.createDirAll stageRoot
    try
      let (verifiedArchive, _) ← match ← fetchPinnedLockArtifact jdkEntry.url jdkEntry.sha256 archiveDst opts.offline with
        | .ok r => pure r
        | .error e =>
          return ({
            id := "setup.android.jdk"
            target := "android"
            name := s!"JDK ({jdkVer})"
            outcome := if opts.offline then .needsArtifact else .failed
            detail := e
            path := some dst.toString
            command := some installCmd
          }, none)
      match ← extractPinnedArchive verifiedArchive extractDst jdkEntry.url jdkEntry.strip with
      | .error e =>
        return ({
          id := "setup.android.jdk"
          target := "android"
          name := s!"JDK ({jdkVer})"
          outcome := .failed
          detail := s!"failed to extract JDK {jdkVer} archive: {e}"
          path := some dst.toString
          command := some installCmd
        }, none)
      | .ok () => pure ()
      let some extractedHome ← Toolchain.normalizeJdkHomeCandidate extractDst
        | return ({
            id := "setup.android.jdk"
            target := "android"
            name := s!"JDK ({jdkVer})"
            outcome := .failed
            detail := s!"extracted JDK archive missing bin/javac under {extractDst}"
            path := some dst.toString
          }, none)
      let oldBackup := tcDir / s!".jdk-prev-{tag}"
      let hadOld ← dst.pathExists
      if hadOld then
        IO.FS.rename dst oldBackup
      try
        IO.FS.rename extractDst dst
        if hadOld then
          Toolchain.removeDirRecursiveSafe oldBackup
      catch e =>
        if hadOld && (← oldBackup.pathExists) && !(← dst.pathExists) then
          try IO.FS.rename oldBackup dst catch _ => pure ()
        throw e
      let finalHome := (← Toolchain.normalizeJdkHomeCandidate dst).getD extractedHome
      return ({
        id := "setup.android.jdk"
        target := "android"
        name := s!"JDK ({jdkVer})"
        outcome := .installed
        detail := s!"Installed pinned Temurin JDK {jdkVer} from lock (sha256: {jdkEntry.sha256})"
        path := some finalHome.toString
      }, some finalHome)
    finally
      if ← stageRoot.pathExists then
        Toolchain.removeDirRecursiveSafe stageRoot
  catch e =>
    return ({
      id := "setup.android.jdk"
      target := "android"
      name := s!"JDK ({jdkVer})"
      outcome := .failed
      detail := s!"{e}"
      command := some installCmd
    }, none)

private def setupAndroid (opts : SetupOptions) (platformKey : String) :
    IO (Array SetupStepResult × Option (String × String × Array (String × String))) := do
  let mut steps : Array SetupStepResult := #[]
  let (jdkStep, jdkHomeOpt) ← setupJdk opts platformKey
  steps := steps.push jdkStep

  let sdkOpt ← Toolchain.discoverAndroidSdk
  let some sdkDir := sdkOpt | do
    steps := steps.push {
      id := "setup.android.sdk"
      target := "android"
      name := "Android SDK"
      outcome := .osActionRequired
      detail := "Android SDK not found in ANDROID_HOME, ANDROID_SDK_ROOT, ~/Android/Sdk, ~/Library/Android/sdk, or %LOCALAPPDATA%/Android/Sdk"
      command := some s!"Install Android command-line tools and run: sdkmanager \"ndk;{pinnedAndroidNdk}\" \"build-tools;{pinnedAndroidBuildTools}\" \"platforms;android-{pinnedAndroidTargetSdk}\""
    }
    return (steps, none)

  steps := steps.push {
    id := "setup.android.sdk"
    target := "android"
    name := "Android SDK"
    outcome := .cached
    detail := "detected"
    path := some sdkDir.toString
  }

  let (_, lock) ← match ← Toolchain.loadReleaseInputsLock with
    | .ok r => pure r
    | .error e =>
      steps := steps.push {
        id := "setup.android.ndk"
        target := "android"
        name := s!"Android NDK ({pinnedAndroidNdk})"
        outcome := .failed
        detail := e
      }
      return (steps, none)

  let (ndkVer, srcPropsSha, ndkHost) ← match lock.resolveAndroidNdkHost platformKey with
    | .ok r => pure r
    | .error e =>
      steps := steps.push {
        id := "setup.android.ndk"
        target := "android"
        name := s!"Android NDK ({lock.androidNdk.version})"
        outcome := .failed
        detail := e
      }
      return (steps, none)

  let btVer := lock.androidSdkPackages.buildTools
  let platVer := lock.androidSdkPackages.platform
  let ndkDir := sdkDir / "ndk" / ndkVer
  let btDir := sdkDir / "build-tools" / btVer
  let platDir := sdkDir / "platforms" / platVer

  let mut missingPkgs : Array String := #[]
  if !(← (ndkDir / "source.properties").pathExists) then
    missingPkgs := missingPkgs.push s!"ndk;{ndkVer}"
  let aaptName := if isWindowsPlatform platformKey then "aapt2.exe" else "aapt2"
  if !(← (btDir / aaptName).pathExists) then
    missingPkgs := missingPkgs.push s!"build-tools;{btVer}"
  if !(← (platDir / "android.jar").pathExists) then
    missingPkgs := missingPkgs.push s!"platforms;{platVer}"

  if !missingPkgs.isEmpty then
    match ← findSdkManagerBin sdkDir with
    | none =>
      let pkgArgs := " ".intercalate (missingPkgs.toList.map fun p => s!"\"{p}\"")
      steps := steps.push {
        id := "setup.android.packages"
        target := "android"
        name := "Android SDK packages"
        outcome := .osActionRequired
        detail := s!"Missing Android SDK packages ({", ".intercalate missingPkgs.toList}) and sdkmanager was not found"
        path := some sdkDir.toString
        command := some s!"sdkmanager {pkgArgs}"
      }
      return (steps, none)
    | some sdkMgr =>
      let pkgArgs := " ".intercalate (missingPkgs.toList.map fun p => s!"\"{p}\"")
      let planCmd := s!"\"{sdkMgr}\" --sdk_root=\"{sdkDir}\" {pkgArgs}"
      if opts.checkOnly || opts.dryRun then
        steps := steps.push {
          id := "setup.android.packages"
          target := "android"
          name := "Android SDK packages"
          outcome := .wouldInstall
          detail := s!"Would install Android SDK packages ({", ".intercalate missingPkgs.toList}) via sdkmanager"
          path := some sdkDir.toString
          command := some planCmd
        }
        return (steps, none)
      if opts.offline then
        steps := steps.push {
          id := "setup.android.packages"
          target := "android"
          name := "Android SDK packages"
          outcome := .needsArtifact
          detail := s!"Offline mode: missing Android SDK packages ({", ".intercalate missingPkgs.toList})"
          path := some sdkDir.toString
          command := some planCmd
        }
        return (steps, none)
      if !opts.jsonOut then
        IO.println s!"  [PLAN]      Installing Android SDK packages: {planCmd}"
      let mut sdkEnv : Array (String × Option String) := #[
        ("ANDROID_HOME", some sdkDir.toString),
        ("ANDROID_SDK_ROOT", some sdkDir.toString)
      ]
      if let some jh := jdkHomeOpt then
        let curPath := (← IO.getEnv "PATH").getD "/usr/local/bin:/usr/bin:/bin"
        let sep := if isWindowsPlatform platformKey then ";" else ":"
        sdkEnv := sdkEnv ++ #[
          ("JAVA_HOME", some jh.toString),
          ("PATH", some ((jh / "bin").toString ++ sep ++ curPath))
        ]
      let (sdkCmd, sdkArgs) := Toolchain.spawnSpec sdkMgr.toString (#[s!"--sdk_root={sdkDir}"] ++ missingPkgs)
      let out ← IO.Process.output {
        cmd := sdkCmd
        args := sdkArgs
        env := sdkEnv
      }
      if out.exitCode != 0 then
        steps := steps.push {
          id := "setup.android.packages"
          target := "android"
          name := "Android SDK packages"
          outcome := .failed
          detail := s!"sdkmanager exited {out.exitCode}: {firstLine (if !(strTrim out.stderr).isEmpty then out.stderr else out.stdout)}"
          path := some sdkDir.toString
          command := some planCmd
        }
        return (steps, none)
      steps := steps.push {
        id := "setup.android.packages"
        target := "android"
        name := "Android SDK packages"
        outcome := .installed
        detail := s!"Installed {", ".intercalate missingPkgs.toList} via sdkmanager"
        path := some sdkDir.toString
      }

  -- Verify NDK source.properties and every per-host tool hash against the lock (no TOFU)
  match ← verifyAndroidNdkAgainstLock ndkDir srcPropsSha ndkHost.prebuilt ndkHost.tools with
  | .error e =>
    steps := steps.push {
      id := "setup.android.ndk"
      target := "android"
      name := s!"Android NDK ({ndkVer})"
      outcome := .failed
      detail := e
      path := some ndkDir.toString
    }
    return (steps, none)
  | .ok verifiedPins =>
    let btOk ← (btDir / aaptName).pathExists
    let platOk ← (platDir / "android.jar").pathExists
    steps := steps.push {
      id := "setup.android.ndk"
      target := "android"
      name := s!"Android NDK ({ndkVer})"
      outcome := if opts.checkOnly || opts.dryRun then .cached else .cached
      detail := s!"Verified source.properties + {verifiedPins.size} pinned {ndkHost.prebuilt} NDK tools from lock"
      path := some ndkDir.toString
    }
    steps := steps.push {
      id := "setup.android.build_tools"
      target := "android"
      name := s!"Android Build-Tools ({btVer})"
      outcome := if btOk then .cached else .osActionRequired
      detail := if btOk then btVer else s!"missing build-tools/{btVer}"
      path := if btOk then some btDir.toString else none
    }
    steps := steps.push {
      id := "setup.android.platform"
      target := "android"
      name := s!"Android Platform ({platVer})"
      outcome := if platOk then .cached else .osActionRequired
      detail := if platOk then platVer else s!"missing platforms/{platVer}"
      path := if platOk then some platDir.toString else none
    }
    return (steps, some (ndkDir.toString, ndkHost.prebuilt, verifiedPins))

/-! ## Prebuilt Runtime Bootstrap Step -/

private def resolveSiblingChecksumForLocalTarball (tarballSrc : String) : IO (Except String String) := do
  let localPath :=
    if tarballSrc.startsWith "file://" then System.FilePath.mk (strDrop tarballSrc 7)
    else System.FilePath.mk tarballSrc
  let some baseName := localPath.fileName
    | return .error s!"cannot determine filename for LAKEPORT_RUNTIME_TARBALL '{tarballSrc}'"
  let parentDir := localPath.parent.getD (System.FilePath.mk ".")
  let siblingSums := parentDir / "SHA256SUMS.txt"
  if !(← siblingSums.pathExists) then
    return .error s!"missing checksum for LAKEPORT_RUNTIME_TARBALL '{tarballSrc}': set LAKEPORT_RUNTIME_SHA256 or place sibling SHA256SUMS.txt in {parentDir}"
  let sumsText ← IO.FS.readFile siblingSums
  return lookupExactChecksumEntry sumsText baseName

private def setupPrebuiltRuntime (opts : SetupOptions) (platformKey : String)
    (tools : DiscoveredToolPaths) : IO SetupStepResult := do
  let tcDir := Toolchain.toolchainsDir
  let runtimeDir := tcDir / "runtime"
  let localFallbackCmd :=
    "scripts/release/package-cli.sh --with-runtime-tarball --out-dir ~/.cache/lakeport/tasks/release && LAKEPORT_RUNTIME_TARBALL=<tarball> LAKEPORT_RUNTIME_SHA256=<sha256> lakeport setup --web"

  try
    ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
  catch e =>
    return {
      id := "setup.runtime"
      target := "web"
      name := "Prebuilt Lakeport runtime cache"
      outcome := .failed
      detail := s!"{e}"
      path := some runtimeDir.toString
    }

  let contract ← match loadEmbeddedContract with
    | .ok c => pure c
    | .error e =>
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .failed
        detail := s!"internal runtime-bundle contract error: {e}"
        path := some runtimeDir.toString
      }

  let tarballEnv := ((← IO.getEnv "LAKEPORT_RUNTIME_TARBALL").map strTrim).filter (!·.isEmpty)
  let baseUrlEnv := (← IO.getEnv "LAKEPORT_RELEASE_BASE_URL")
  let hasExplicitBaseUrl := (baseUrlEnv.map strTrim |>.filter (!·.isEmpty)).isSome
  let versionEnv := (← IO.getEnv "LAKEPORT_RELEASE_VERSION")
  let reqVer := (versionEnv.map strTrim |>.filter (!·.isEmpty)).getD "latest"

  -- 1. Cache validity check (NEVER trust bare manifest.json or unverified dev-checkout fallback!)
  let mut existingInvalidNote : Option String := none
  if tarballEnv.isNone && !opts.force then
    if (← runtimeDir.pathExists) || (← Ffi.isSymlink runtimeDir.toString) then
      match ← validateInstalledRuntimeBundle contract tcDir runtimeDir platformKey with
      | .ok v =>
        return {
          id := "setup.runtime"
          target := "web"
          name := "Prebuilt Lakeport runtime cache"
          outcome := .cached
          detail := s!"Verified prebuilt runtime bundle ({v.schema} v{v.version} for {v.target}) cached in {runtimeDir}"
          path := some runtimeDir.toString
        }
      | .error e =>
        existingInvalidNote := some s!"existing runtime in {runtimeDir} failed validation ({e})"
    else
      -- Only honor an explicit operator overlay (never silent ambient developer checkout fallback),
      -- and require full receipt, olean, webrt header, em-cache sysroot, SDK repo, and Wasm archive integrity.
      let hasExplicitCfg := ((← IO.getEnv "LAKEPORT_TOOLCHAIN_CONFIG").map strTrim).filter (!·.isEmpty) |>.isSome
      let hasExplicitEnv :=
        (((← IO.getEnv "LAKEPORT_CLOSURE_ARCHIVE").map strTrim).filter (!·.isEmpty) |>.isSome) &&
        (((← IO.getEnv "LAKEPORT_WEBRT_DIR").map strTrim).filter (!·.isEmpty) |>.isSome)
      if hasExplicitCfg || hasExplicitEnv then
        let ok ← try
          Toolchain.validateResource Toolchain.closureArchive
          Toolchain.validateResource Toolchain.stdArchive
          let _ ← Toolchain.checkPins Toolchain.webrtPins "web runtime"
          if !(← (Toolchain.closureReleaseDir / "receipt.json").pathExists) then
            throw <| IO.userError "missing closure receipt.json"
          if !(← (Toolchain.webrtDir / "build/include/lean/lean.h").pathExists) then
            throw <| IO.userError "missing webrt lean.h header"
          if !(← Toolchain.hasDiscoveredRepo) then
            throw <| IO.userError "missing SDK repository sources"
          let oleanReal ← IO.FS.realPath Toolchain.oleanBaseSource
          let libReal ← IO.FS.realPath (Toolchain.closureReleaseDir / "lib")
          if oleanReal != libReal then
            throw <| IO.userError "oleanBaseSource does not match closureReleaseDir/lib"
          -- Operator overlays carry either the v3 (-fwasm-exceptions) or the legacy v2 sysroot set.
          let v3Except := Toolchain.emCacheSource / "sysroot/lib/wasm32-emscripten/libc++-except.a"
          let emCacheSet : Array System.FilePath :=
            (if (← v3Except.pathExists) then contract.v3RequiredEmCacheFiles else contract.v2RequiredEmCacheFiles)
              |>.filter (·.endsWith ".a")
              |>.map fun rel => Toolchain.emCacheSource / (strDrop rel "em-cache/".length)
          for arch in #[
            Toolchain.closureArchive,
            Toolchain.stdArchive,
            Toolchain.webrtDir / "build/init/libInit.a",
            Toolchain.webrtDir / "build/leanrt/libleanrt.a",
            Toolchain.webrtDir / "build/libuv/libuv.a",
            Toolchain.emCacheSource / "sysroot/lib/wasm32-emscripten/libc.a"
          ] ++ emCacheSet do
            match ← verifyWasmArArchive arch with
            | .ok _ => pure ()
            | .error e => throw <| IO.userError e
          pure true
        catch _ => pure false
        if ok then
          return {
            id := "setup.runtime"
            target := "web"
            name := "Prebuilt Lakeport runtime cache"
            outcome := .cached
            detail := "Verified explicit overlay Wasm runtime, closure receipt, headers, em-cache, and SDK sources"
            path := some Toolchain.closureArchive.toString
          }

  -- 1b. Discover bundled runtime next to the CLI binary (`<appPath>/../share/lakeport/runtime/`) BEFORE network
  let bundledOpt : Option (System.FilePath × ResolvedChecksumEntry) ←
    if tarballEnv.isNone && !hasExplicitBaseUrl then
      let appP ← IO.appPath
      match ← discoverBundledRuntimeForApp appP contract platformKey reqVer with
      | .ok found => pure found
      | .error e =>
        return {
          id := "setup.runtime"
          target := "web"
          name := "Prebuilt Lakeport runtime cache"
          outcome := .failed
          detail := e
          path := some runtimeDir.toString
        }
    else
      pure none

  -- 2. Resolve release plan (validate URL/version inputs BEFORE any disk or network action)
  let releasePlanOpt : Option ReleasePlan ← match tarballEnv, bundledOpt with
    | some _, _ | _, some _ => pure none
    | none, none =>
      match planRuntimeRelease contract baseUrlEnv versionEnv platformKey with
      | .ok plan => pure (some plan)
      | .error e =>
        return {
          id := "setup.runtime"
          target := "web"
          name := "Prebuilt Lakeport runtime cache"
          outcome := .failed
          detail := s!"invalid release configuration: {e}"
          path := some runtimeDir.toString
        }

  -- 3. Dry-run / Check mode (ZERO disk mutation, ZERO lock acquisition, ZERO network fetch)
  if opts.checkOnly || opts.dryRun then
    let prefixNote := match existingInvalidNote with
      | some n => s!"{n}; "
      | none => ""
    match tarballEnv, bundledOpt, releasePlanOpt with
    | some explicit, _, _ =>
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .wouldInstall
        detail := s!"{prefixNote}Would verify SHA-256 + runtime-bundle contract and install runtime bundle from {explicit} -> {runtimeDir}"
        path := some runtimeDir.toString
        command := some s!"LAKEPORT_RUNTIME_TARBALL=\"{explicit}\" lakeport setup --web"
      }
    | none, some (bundledTar, resolved), _ =>
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .wouldInstall
        detail := s!"{prefixNote}Would verify SHA-256 ({resolved.sha256}) + runtime-bundle contract and install bundled runtime {bundledTar} -> {runtimeDir}"
        path := some runtimeDir.toString
        command := some "lakeport setup --web"
      }
    | none, none, some plan =>
      let primarySums := plan.checksumsUrls[0]!
      let legacyNote := if plan.baseSpec.normalizedFromLegacy then " (normalized legacy release base URL)" else ""
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .wouldInstall
        detail := s!"{prefixNote}Would resolve versioned runtime bundle ({plan.assetHint}) from {primarySums}{legacyNote}, verify SHA-256 + runtime-bundle contract, and activate in {runtimeDir}"
        path := some runtimeDir.toString
        command := some s!"LAKEPORT_RELEASE_BASE_URL=\"{plan.baseSpec.normalizedBase}\" LAKEPORT_RELEASE_VERSION=\"{plan.requestedVersion}\" lakeport setup --web"
      }
    | none, none, none =>
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .failed
        detail := "internal error: missing release plan"
        path := some runtimeDir.toString
      }

  -- 4. Offline guard for HTTP(S) sources (bundled local runtime works offline with zero env vars!)
  match tarballEnv, bundledOpt, releasePlanOpt with
  | some explicit, _, _ =>
    if opts.offline && (explicit.startsWith "http://" || explicit.startsWith "https://") then
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .needsArtifact
        detail := s!"Offline mode: cannot download {explicit}; supply a local bundle via LAKEPORT_RUNTIME_TARBALL=/path/to/bundle.tar.gz"
        path := some runtimeDir.toString
        command := some localFallbackCmd
      }
  | none, some _, _ => pure ()
  | none, none, some plan =>
    if opts.offline && plan.baseSpec.kind != .localDir then
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .needsArtifact
        detail := s!"Offline mode: cannot fetch {plan.checksumsUrls[0]!}; supply a local bundle next to the CLI binary or via LAKEPORT_RUNTIME_TARBALL"
        path := some runtimeDir.toString
        command := some localFallbackCmd
      }
  | none, none, none => pure ()

  -- 5. Apply path: enforce disk-backed storage, acquire non-blocking prefix lock, recover any crash journal,
  --    fetch & validate in unique staging directory, and atomically activate.
  try
    ensureDiskBacked "LAKEPORT_HOME/toolchains" tcDir
    IO.FS.createDirAll tcDir
    let prefixLock := tcDir / ".setup-runtime.lock"
    let res ← withFlockNonBlocking #[prefixLock] "managed runtime setup lock" do
      match ← recoverInterruptedTransaction tcDir with
      | .error e => return .error e
      | .ok () => pure ()

      let tag ← uniqueTag
      let stageRoot := tcDir / s!".staging-runtime-{tag}"
      let stagedTar := stageRoot / "bundle.tar.gz"
      let stagedSums := stageRoot / "SHA256SUMS.txt"
      let stagedDir := stageRoot / "extracted"
      IO.FS.createDirAll stageRoot

      try
        -- Step A: Resolve exact tarball source, assetName, and mandatory expected SHA-256
        let (tarballSrc, assetName, expectedSha, expectedVersionOpt) ←
          match tarballEnv, bundledOpt, releasePlanOpt with
          | some explicit, _, _ =>
            if hasControlOrWhitespace explicit || explicit.toList.any (fun c => c == '?' || c == '#') then
              return .error s!"invalid LAKEPORT_RUNTIME_TARBALL '{explicit}'"
            if containsSchemeSep explicit &&
               !(explicit.startsWith "http://" || explicit.startsWith "https://" || explicit.startsWith "file://") then
              return .error s!"unsupported LAKEPORT_RUNTIME_TARBALL scheme '{explicit}'"
            let bn := (System.FilePath.mk explicit).fileName.getD "lakeport-runtime.tar.gz"
            let shaOpt := ((← IO.getEnv "LAKEPORT_RUNTIME_SHA256").map strTrim).filter (!·.isEmpty)
            let expectedSha ← match shaOpt with
              | some s =>
                if !isValidHex64 s then
                  return .error s!"invalid or placeholder LAKEPORT_RUNTIME_SHA256 '{s}'"
                pure s.toLower
              | none =>
                if explicit.startsWith "http://" || explicit.startsWith "https://" then
                  return .error s!"missing LAKEPORT_RUNTIME_SHA256 for explicit HTTP(S) LAKEPORT_RUNTIME_TARBALL '{explicit}'"
                match ← resolveSiblingChecksumForLocalTarball explicit with
                | .ok h => pure h
                | .error e => return .error e
            pure (explicit, bn, expectedSha, none)

          | none, some (bundledTar, resolved), _ =>
            pure (bundledTar.toString, resolved.assetName, resolved.sha256, some resolved.resolvedVersion)

          | none, none, some plan =>
            let mut fetchedSums : Option (String × String × String) := none
            let mut lastErr : String := "no checksums URL candidates"
            for candUrl in plan.checksumsUrls do
              match ← fetchToFile candUrl stagedSums opts.offline with
              | .ok effUrl =>
                let txt ← IO.FS.readFile stagedSums
                fetchedSums := some (candUrl, effUrl, txt)
                break
              | .error e =>
                lastErr := e
            let some (sumsUrl, _effUrl, sumsText) := fetchedSums
              | return .error s!"release checksums unavailable ({lastErr}); place runtime bundle in <prefix>/share/lakeport/runtime or set LAKEPORT_RUNTIME_TARBALL + LAKEPORT_RUNTIME_SHA256"
            let resolved ← match resolveRuntimeChecksumEntry contract sumsText platformKey plan.requestedVersion with
              | .ok r => pure r
              | .error e => return .error s!"checksum resolution failed for {sumsUrl}: {e}"
            let envShaOpt := ((← IO.getEnv "LAKEPORT_RUNTIME_SHA256").map strTrim).filter (!·.isEmpty)
            if let some envSha := envShaOpt then
              if !isValidHex64 envSha then
                return .error s!"invalid LAKEPORT_RUNTIME_SHA256 '{envSha}'"
              if envSha.toLower != resolved.sha256 then
                return .error s!"LAKEPORT_RUNTIME_SHA256 ({envSha.toLower}) conflicts with {sumsUrl} ({resolved.sha256})"
            let sumsDirUrl := parentUrlOf sumsUrl
            let tarUrl := s!"{sumsDirUrl}/{resolved.assetName}"
            pure (tarUrl, resolved.assetName, resolved.sha256, some resolved.resolvedVersion)

          | none, none, none =>
            return .error "internal error: missing runtime source"

        -- Step B: Fetch tarball into unique staging directory & verify outer SHA-256
        match ← fetchToFile tarballSrc stagedTar opts.offline with
        | .error e => return .error s!"failed to fetch {tarballSrc}: {e}"
        | .ok _ => pure ()
        match ← verifyFileSha256 stagedTar expectedSha with
        | .error e => return .error e
        | .ok () => pure ()

        -- Step C: Strict pre-extraction tar validation + extraction + post-extraction audit
        let diskFiles ← match ← safeExtractAndAuditTarGz contract stagedTar stagedDir with
          | .ok fs => pure fs
          | .error e => return .error e

        -- Step D: Pure manifest & full file-SHA bijection admission
        let manifestJson ← match Lean.Json.parse (← IO.FS.readFile (stagedDir / "manifest.json")) with
          | .ok j => pure j
          | .error e => return .error s!"invalid manifest.json in runtime bundle: {e}"
        let validated ← match validateBundleManifestPure contract platformKey manifestJson diskFiles with
          | .ok v => pure v
          | .error e => return .error e

        -- Cross-check manifest version against resolved release version if came from SHA256SUMS
        if let some expVer := expectedVersionOpt then
          let (rawExp, tagExp) := versionRawAndTag expVer
          let (rawMan, _) := versionRawAndTag validated.version
          if validated.version != expVer && validated.version != rawExp && validated.version != tagExp && rawMan != rawExp then
            return .error s!"runtime bundle manifest version '{validated.version}' does not match release asset version '{expVer}'"

        -- Step E: Validate ar magic, closure historical receipt, SDK coherence & materialize derived closure/receipt.json
        match ← validateAndMaterializeClosure contract stagedDir runtimeDir validated true with
        | .error e => return .error e
        | .ok () => pure ()

        -- Step F: Transactional activation under compile locks
        match ← activateStagedRuntimeTransaction tcDir stagedDir validated tools with
        | .error e => return .error e
        | .ok cfgPath =>
          return .ok (assetName, validated, cfgPath)
      finally
        if ← stageRoot.pathExists then
          Toolchain.removeDirRecursiveSafe stageRoot

    match res with
    | .ok (assetName, validated, cfgPath) =>
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .installed
        detail := s!"Verified and activated {validated.schema} ({assetName}, v{validated.version}, {validated.files.size} files) and updated {cfgPath}"
        path := some runtimeDir.toString
      }
    | .error e =>
      return {
        id := "setup.runtime"
        target := "web"
        name := "Prebuilt Lakeport runtime cache"
        outcome := .failed
        detail := e
        path := some runtimeDir.toString
        command := some localFallbackCmd
      }
  catch e =>
    return {
      id := "setup.runtime"
      target := "web"
      name := "Prebuilt Lakeport runtime cache"
      outcome := .failed
      detail := s!"{e}"
      path := some runtimeDir.toString
      command := some localFallbackCmd
    }

private def setupOsTarget (target : String) (report : DoctorReport) : Array SetupStepResult :=
  let checks := report.checks.filter (·.target == target)
  checks.map fun c =>
    match c.status with
    | .ok =>
      { id := s!"setup.{c.id}", target := target, name := c.name, outcome := .cached, detail := c.found, path := c.path }
    | _ =>
      { id := s!"setup.{c.id}", target := target, name := c.name, outcome := .osActionRequired, detail := s!"{c.found} (expected: {c.expected})", path := c.path, command := c.remediation }

/-! ## Execution & Reporting -/

def runSetup (opts : SetupOptions) : IO UInt32 := do
  if opts.showHelp then
    IO.println usageText
    return 0
  let platformKey ← detectPlatformKey
  let mut steps : Array SetupStepResult := #[]
  let mut tools : DiscoveredToolPaths := {}

  -- Core Lean 4.35.0 is required for every target
  let (leanStep, leanPathOpt) ← setupLean opts platformKey
  steps := steps.push leanStep
  tools := { tools with leanTcDir := leanPathOpt }

  -- Verify Android SDK/NDK against the lock before runtime activation so NDK pins
  -- land inside the atomic toolchain.json activation transaction.
  let mut androidSteps : Array SetupStepResult := #[]
  if opts.targets.contains "android" then
    let (aSteps, androidInfo?) ← setupAndroid opts platformKey
    androidSteps := aSteps
    if let some (ndkDir, ndkPrebuilt, ndkPins) := androidInfo? then
      tools := {
        tools with
        androidNdkDir := some ndkDir
        androidNdkPrebuilt := some ndkPrebuilt
        androidNdkPins := ndkPins
        androidVerified := true
      }

  let mut runtimeActivated := false
  if opts.targets.contains "web" then
    let (emsdkStep, emsdkPathOpt) ← setupEmsdk opts platformKey
    steps := steps.push emsdkStep
    tools := { tools with emsdkDir := emsdkPathOpt }

    let (twStep, twPathOpt) ← setupTailwind opts platformKey
    steps := steps.push twStep
    tools := { tools with tailwindBin := twPathOpt }

    let rtStep ← setupPrebuiltRuntime opts platformKey tools
    if rtStep.outcome == .installed then
      runtimeActivated := true
    steps := steps.push rtStep

  steps := steps ++ androidSteps

  -- If runtime was already cached or `--web` was not selected, atomically persist
  -- verified Android NDK pins & newly discovered tool paths into `toolchains/toolchain.json`.
  if !opts.checkOnly && !opts.dryRun && !runtimeActivated &&
      (tools.androidVerified || leanStep.outcome == .installed) then
    match ← commitManagedToolchainOverlay Toolchain.toolchainsDir tools with
    | .ok cfgPath =>
      if tools.androidVerified then
        steps := steps.push {
          id := "setup.android.pins"
          target := "android"
          name := "Android NDK toolchain pins"
          outcome := .installed
          detail := s!"Wrote {tools.androidNdkPins.size} verified NDK tool sha256 pins + androidNdkDir/androidRuntimeDir/androidClosureDir into {cfgPath}"
          path := some cfgPath.toString
        }
    | .error e =>
      steps := steps.push {
        id := "setup.android.pins"
        target := "android"
        name := "Android NDK toolchain pins"
        outcome := .failed
        detail := s!"failed to update managed toolchain.json: {e}"
      }

  let osTargets := opts.targets.filter (fun t => t == "ios" || t == "desktop")
  if !osTargets.isEmpty then
    let docRep ← Doctor.runChecks osTargets
    for t in osTargets do
      steps := steps ++ setupOsTarget t docRep

  let installedCnt := (steps.filter (·.outcome == .installed)).size
  let cachedCnt := (steps.filter (·.outcome == .cached)).size
  let planCnt := (steps.filter (·.outcome == .wouldInstall)).size
  let osCnt := (steps.filter (·.outcome == .osActionRequired)).size
  let artCnt := (steps.filter (·.outcome == .needsArtifact)).size
  let failCnt := (steps.filter (·.outcome == .failed)).size

  let modeStr := if opts.checkOnly then "check" else if opts.dryRun then "dry-run" else "apply"
  let allReady := failCnt == 0 && planCnt == 0 && artCnt == 0 && osCnt == 0

  if opts.jsonOut then
    let j := Lean.Json.mkObj [
      ("schema", .str "lakeport.setup/1"),
      ("mode", .str modeStr),
      ("platform", .str platformKey),
      ("toolchainsDir", .str Toolchain.toolchainsDir.toString),
      ("targets", .arr (opts.targets.map .str)),
      ("ready", .bool allReady),
      ("summary", Lean.Json.mkObj [
        ("installed", .num installedCnt),
        ("cached", .num cachedCnt),
        ("planned", .num planCnt),
        ("osActionRequired", .num osCnt),
        ("needsArtifact", .num artCnt),
        ("failed", .num failCnt)
      ]),
      ("steps", .arr (steps.map SetupStepResult.toJson))
    ]
    IO.println (j.pretty 2)
  else
    let tgtStr := ", ".intercalate opts.targets.toList
    IO.println s!"Lakeport Setup ({modeStr} | {platformKey} | targets: {tgtStr})"
    IO.println s!"  Cache dir: {Toolchain.toolchainsDir}"
    IO.println ""
    for s in steps do
      let pNote := match s.path with | some p => s!" ({p})" | none => ""
      IO.println s!"  {s.outcome.badge} {s.name}: {s.detail}{pNote}"
      if let some cmd := s.command then
        if s.outcome != .cached && s.outcome != .installed then
          IO.println s!"              run: {cmd}"
    IO.println ""
    IO.println s!"Summary: {installedCnt} installed, {cachedCnt} cached, {planCnt} planned, {osCnt} OS-native action(s), {artCnt} artifact(s) needed, {failCnt} failed"

  if failCnt > 0 then
    return 1
  if opts.checkOnly && !allReady then
    return 1
  return 0

def run (args : List String) : IO UInt32 := do
  match parseArgs args with
  | .ok opts => runSetup opts
  | .error e =>
    IO.eprintln s!"lakeport setup: {e}"
    IO.eprintln usageText
    return 2

end LakeportCli.Setup
