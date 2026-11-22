import Init.System.IO
import Lean.Data.Json

/-!
# `VerifyPackages` — Pure Lean 4.35 Native Package Verification Runner

Standalone native replacement for legacy `.py` check scripts across all configured core & SDK
Lakeport Lean packages. Zero Python dependency.
-/

namespace VerifyPackages

@[extern "lv_sha256_bytes"]
opaque sha256Bytes (b : @& ByteArray) : String

@[extern "lv_sha256_file"]
opaque sha256FileRaw (path : @& String) : IO String

@[extern "lv_getpid"]
opaque getPid : IO UInt32

@[extern "lv_monotonic_ms"]
opaque monotonicMs : IO UInt64

@[extern "lv_lstat_kind"]
opaque lstatKind (path : @& String) : IO UInt8

@[extern "lv_list_dir"]
opaque listDir (path : @& String) : IO (Array String)

@[extern "lv_rmdir_recursive"]
opaque rmdirRecursive (path : @& String) : IO Unit

def configured (key : String) (fallback : String := "") : IO String := do
  return (← IO.getEnv key).getD fallback

def resolveLockPaths : IO (String × String) := do
  let cacheHome ← match (← IO.getEnv "XDG_CACHE_HOME") with
    | some x => if x.isEmpty then pure ((← IO.getEnv "HOME").getD "." ++ "/.cache") else pure x
    | none => pure ((← IO.getEnv "HOME").getD "." ++ "/.cache")
  if cacheHome.startsWith "/dev/shm" then
    throw <| IO.userError s!"refusing /dev/shm lock directory: {cacheHome}"
  let lockDir := s!"{cacheHome}/lakeport/locks"
  IO.FS.createDirAll lockDir
  return (s!"{lockDir}/pure-compile.lock", s!"{lockDir}/lean-build.lock")

def discoverToolchain : IO String := do
  let explicit ← configured "LAKEPORT_LEAN_TOOLCHAIN"
  if !explicit.isEmpty then return explicit
  let alt ← configured "LAKEPORT_LEAN_TC"
  if !alt.isEmpty then return alt
  let out ← IO.Process.output { cmd := "lean", args := #["--print-prefix"] }
  if out.exitCode != 0 then
    throw <| IO.userError "select Lean with LAKEPORT_LEAN_TOOLCHAIN, LAKEPORT_LEAN_TC, or PATH"
  return out.stdout.trimAscii.toString

def flockBin : String := "flock"

def toolchainPins : Array (String × String) := #[
  ("bin/lean", "bf8d54e4714cc4b03d3f6bb34c83b7202b87e49c8bfcbff6895c085bb90ceb38"),
  ("lib/lean/libleanshared.so", "efef27df56f2197139afe12f1a2b63913a05f1aba81ce88824c44100431ed8c4"),
  ("lib/lean/libleanshared_1.so", "691bf49d9e542a15808fad9d1f8c5df45860166f77efa57961b5335e65a3a0ed"),
  ("lib/lean/libleanshared_2.so", "141cbfdb3bc2016cd68e0bebc2e5494818213b462ed985afa6d975d4872fb8ec"),
  ("lib/lean/libInit_shared.so", "7831b707e868cee76c353d26649fbd8981b2f4d7e0329af55bbf4fa9e0c69350")
]

def allowedAxioms : List String := ["propext", "Classical.choice", "Quot.sound"]

def sha256File (path : String) : IO (Nat × String) := do
  let raw ← sha256FileRaw path
  match raw.splitOn ":" with
  | [szStr, hex] =>
    match szStr.toNat? with
    | some sz =>
      if hex.length == 64 then
        return (sz, hex)
      else
        throw <| IO.userError s!"malformed SHA-256 digest length for {path}: {raw}"
    | none =>
      throw <| IO.userError s!"malformed byte size in lv_sha256_file output for {path}: {raw}"
  | _ =>
    throw <| IO.userError s!"malformed lv_sha256_file output for {path}: {raw}"

def verifySha256SelfTest : IO Unit := do
  let emptyHex := sha256Bytes ByteArray.empty
  let expectedEmpty := "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  if emptyHex != expectedEmpty then
    throw <| IO.userError s!"FIPS 180-4 SHA-256 self-test failed on empty input: got {emptyHex}"
  let abcHex := sha256Bytes "abc".toUTF8
  let expectedAbc := "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  if abcHex != expectedAbc then
    throw <| IO.userError s!"FIPS 180-4 SHA-256 self-test failed on 'abc': got {abcHex}"

def verifyToolchainPins (toolchainRoot : String) (phase : String) : IO Unit := do
  for (relPath, expectedSha) in toolchainPins do
    let fullPath := s!"{toolchainRoot}/{relPath}"
    let (_, actualSha) ← sha256File fullPath
    if actualSha != expectedSha then
      throw <| IO.userError
        s!"toolchain SHA-256 pin mismatch ({phase}) on {fullPath}: expected {expectedSha}, got {actualSha}"

/-- Validate actual source/artifact bytes, including every transitive import in the receipt.
The receipt is a build record, not an authority that can replace source kernel checks. -/
def verifyClosure (repoRoot libDir : String) : IO Unit := do
  let receipt ← configured "LAKEPORT_VERIFY_CLOSURE_RECEIPT"
  if receipt.isEmpty || libDir.isEmpty then
    throw <| IO.userError "Entry2 dependencies require LAKEPORT_VERIFY_CLOSURE_RECEIPT and LAKEPORT_VERIFY_CLOSURE_LIB"
  let read {α : Type} (v : Except String α) : IO α := match v with
    | .ok x => pure x
    | .error e => throw <| IO.userError s!"invalid closure receipt: {e}"
  let j ← read (Lean.Json.parse (← IO.FS.readFile receipt))
  let field (j : Lean.Json) (k : String) := read (j.getObjVal? k)
  let string (j : Lean.Json) := read j.getStr?
  let array (j : Lean.Json) := read j.getArr?
  let check (path expected : String) : IO Unit := do
    let (_, got) ← sha256File path
    if got != expected then throw <| IO.userError s!"closure SHA256 mismatch: {path}"
  if (← string (← field j "schema")) != "lakeport.current-runtime-closure/1" then
    throw <| IO.userError "unsupported closure schema"
  if !(← array (← field j "lean_imports")).isEmpty then
    throw <| IO.userError "runtime closure contains Lean imports"
  let rows ← array (← field j "modules")
  let mut names : Array String := #[]
  for row in rows do names := names.push (← string (← field row "module"))
  if !names.contains "LakeportWeb.Entry2.Root" then
    throw <| IO.userError "closure missing LakeportWeb.Entry2.Root"
  for row in rows do
    let name ← string (← field row "module")
    let source ← string (← field row "source")
    let suffix := (name.replace "." "/") ++ ".lean"
    if !(source.startsWith (repoRoot ++ "/packages/")) || !source.endsWith suffix then
      throw <| IO.userError s!"closure source outside selected repository: {source}"
    check source (← string (← field row "source_sha256"))
    let artifacts ← read (← field row "artifacts").getObj?
    let olean := libDir ++ "/" ++ name.replace "." "/" ++ ".olean"
    let _ ← read ((Lean.Json.mkObj artifacts.toList).getObjVal? olean)
    for (path, digest) in artifacts.toList do check path (← string digest)
    for imp in (← array (← field row "imports")) do
      let n ← string imp
      if n != "Init" && n != "Std" && !n.startsWith "Init." && !n.startsWith "Std." && !names.contains n then
        throw <| IO.userError s!"closure missing import {n} of {name}"
  for key in #["archives", "upstream_olean_sha256", "tools_sha256"] do
    let obj ← read (← field j key).getObj?
    for (path, digest) in obj.toList do check path (← string digest)

/-! ## Comment- & String-Aware Lean Source Escape Scanner -/

private def isIdentStart (c : Char) : Bool :=
  c.isAlpha || c == '_'

private def isIdentCont (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '\'' || c == '?' || c == '!'

/-- Tokenizes identifier words outside `--` line comments, nested `/- ... -/` block comments,
    and `"..."` string literals. Fails closed on unterminated block comments or string literals. -/
partial def scanSourceIdentifiers (source : String) : Except String (Array String) :=
  let chars := source.toList.toArray
  let n := chars.size
  let rec loop (i : Nat) (acc : Array String) : Except String (Array String) := do
    if i >= n then
      return acc
    else
      let c := chars[i]!
      -- Line comment `--`
      if c == '-' && i + 1 < n && chars[i + 1]! == '-' then
        let rec skipLine (j : Nat) : Nat :=
          if j >= n then j
          else if chars[j]! == '\n' then j + 1
          else skipLine (j + 1)
        loop (skipLine (i + 2)) acc
      -- Nested block comment `/- ... -/`
      else if c == '/' && i + 1 < n && chars[i + 1]! == '-' then
        let rec skipBlock (j : Nat) (depth : Nat) : Except String Nat :=
          if depth == 0 then
            .ok j
          else if j >= n then
            .error "unterminated block comment `/-` in Lean source"
          else if chars[j]! == '/' && j + 1 < n && chars[j + 1]! == '-' then
            skipBlock (j + 2) (depth + 1)
          else if chars[j]! == '-' && j + 1 < n && chars[j + 1]! == '/' then
            skipBlock (j + 2) (depth - 1)
          else
            skipBlock (j + 1) depth
        let nextIdx ← skipBlock (i + 2) 1
        loop nextIdx acc
      -- String literal `"..."`
      else if c == '"' then
        let rec skipString (j : Nat) : Except String Nat :=
          if j >= n then
            .error "unterminated string literal in Lean source"
          else if chars[j]! == '\\' then
            if j + 1 >= n then
              .error "unterminated escape in string literal in Lean source"
            else
              skipString (j + 2)
          else if chars[j]! == '"' then
            .ok (j + 1)
          else
            skipString (j + 1)
        let nextIdx ← skipString (i + 1)
        loop nextIdx acc
      -- Char literal `'x'` or `'\x'` so `'\"'` does not start a string
      else if c == '\'' && i + 2 < n && chars[i + 1]! == '\\' && i + 3 < n && chars[i + 3]! == '\'' then
        loop (i + 4) acc
      else if c == '\'' && i + 2 < n && chars[i + 1]! != '\'' && chars[i + 2]! == '\'' then
        loop (i + 3) acc
      -- Identifier
      else if isIdentStart c then
        let rec takeIdent (j : Nat) (buf : List Char) : Nat × String :=
          if j < n && isIdentCont chars[j]! then
            takeIdent (j + 1) (chars[j]! :: buf)
          else
            (j, String.ofList buf.reverse)
        let (nextIdx, word) := takeIdent (i + 1) [c]
        loop nextIdx (acc.push word)
      else
        loop (i + 1) acc
  loop 0 #[]

def checkSourceEscapes (isPureSemantic : Bool) (filePath : String) (source : String) : Except String Unit := do
  let words ← (scanSourceIdentifiers source).mapError (fun e => s!"{filePath}: {e}")
  let baseForbidden := ["sorry", "axiom"]
  let pureForbidden := ["sorry", "axiom", "unsafe", "partial", "implemented_by", "native_decide", "extern"]
  let forbidden := if isPureSemantic then pureForbidden else baseForbidden
  for w in words do
    if forbidden.contains w then
      throw s!"forbidden escape token `{w}` found in {filePath}"

/-! ## Strict `#print axioms` Output Parser & Self-Test Canaries -/

private def hasDuplicates (xs : List String) : Bool :=
  match xs with
  | [] => false
  | x :: rest => rest.contains x || hasDuplicates rest

private def isCanonicalAxiomIdent (s : String) : Bool :=
  !s.isEmpty && s.toList.all (fun c => c.isAlphanum || c == '_' || c == '.')

private def trimLeadingSpaces (s : String) : String :=
  String.ofList (s.toList.dropWhile (· == ' '))

/-- Folds `Std.Format.pretty` indented continuation lines when a `#print axioms` bracket list
    exceeds 120 columns (`'LongName' depends on axioms: [propext,\n Classical.choice]`),
    failing closed on any unclosed bracket, non-indented continuation, or stray line. -/
private partial def foldWrappedAxiomLines (rawLines : List String) : Except String (Array String) :=
  let rec go (remaining : List String) (inBracket : Option String) (acc : Array String) :
      Except String (Array String) :=
    match remaining, inBracket with
    | [], none => .ok acc
    | [], some partialLine =>
      .error s!"truncated or unclosed `#print axioms` bracket list: `{partialLine}`"
    | line :: rest, none =>
      if line.startsWith "'" then
        if line.contains '[' && !line.endsWith "]" then
          if line.endsWith "," then
            go rest (some line) acc
          else
            .error s!"truncated `#print axioms` bracket line: `{line}`"
        else
          go rest none (acc.push line)
      else
        .error s!"unexpected `#print axioms` output line (does not start with `'`): `{line}`"
    | line :: rest, some partialLine =>
      if !line.startsWith " " then
        .error s!"expected indented continuation line after `{partialLine}`, got `{line}`"
      else
        let cont := trimLeadingSpaces line
        if cont.isEmpty then
          .error s!"blank continuation line after `{partialLine}`"
        else
          let merged := partialLine ++ " " ++ cont
          if merged.endsWith "]" then
            go rest none (acc.push merged)
          else if merged.endsWith "," then
            go rest (some merged) acc
          else
            .error s!"malformed continuation line in `#print axioms` output: `{line}`"
  go rawLines none #[]

/-- Strictly parses `#print axioms` stdout lines in 1-to-1 order against `expectedSubjects`. -/
def parseAxiomOutput (expectedSubjects : Array String) (rawOutput : String) :
    Except String (Array (String × List String)) := do
  if expectedSubjects.isEmpty then
    if rawOutput.isEmpty then
      return #[]
    else
      throw "expected empty `#print axioms` output when subject list is empty"
  if !rawOutput.endsWith "\n" then
    throw "truncated `#print axioms` output (missing trailing newline)"
  let trimmed := (rawOutput.dropEnd 1).toString
  if trimmed.isEmpty then
    throw "empty `#print axioms` output"
  let lines ← foldWrappedAxiomLines (trimmed.splitOn "\n")
  if lines.size != expectedSubjects.size then
    throw s!"`#print axioms` line count mismatch: expected {expectedSubjects.size}, got {lines.size}"
  let mut results : Array (String × List String) := #[]
  for idx in [:expectedSubjects.size] do
    let subject := expectedSubjects[idx]!
    let line := lines[idx]!
    let expectedPrefix := "'" ++ subject ++ "' "
    if !line.startsWith expectedPrefix then
      throw s!"unexpected or out-of-order `#print axioms` line at index {idx}: got `{line}`, expected prefix `{expectedPrefix}`"
    let tail := (line.drop expectedPrefix.length).toString
    if tail == "does not depend on any axioms" then
      results := results.push (subject, [])
    else if tail.startsWith "depends on axioms: [" && tail.endsWith "]" then
      let inner := ((tail.drop ("depends on axioms: [".length)).dropEnd 1).toString
      if inner.isEmpty then
        throw s!"empty axiom bracket list for `{subject}`: `{line}`"
      if inner.contains '[' || inner.contains ']' then
        throw s!"malformed nested brackets in axiom line for `{subject}`: `{line}`"
      let items := inner.splitOn ", "
      if hasDuplicates items then
        throw s!"duplicate axiom entry in `#print axioms` line for `{subject}`: `{line}`"
      for ax in items do
        if !isCanonicalAxiomIdent ax then
          throw s!"malformed axiom identifier `{ax}` for `{subject}`"
        if !allowedAxioms.contains ax then
          throw s!"disallowed axiom `{ax}` in `{subject}` (allowed: propext, Classical.choice, Quot.sound)"
      results := results.push (subject, items)
    else
      throw s!"malformed or truncated `#print axioms` line for `{subject}`: `{line}`"
  return results

private def expectReject {α : Type} (label : String) (res : Except String α) : IO Unit := do
  match res with
  | .error _ => pure ()
  | .ok _ => throw <| IO.userError s!"self-test canary FAILED (accepted bad input): {label}"

private def expectAccept {α : Type} (label : String) (res : Except String α) : IO Unit := do
  match res with
  | .ok _ => pure ()
  | .error e => throw <| IO.userError s!"self-test canary FAILED (rejected valid input `{label}`): {e}"

def runSelfTestCanaries : IO Unit := do
  verifySha256SelfTest

  -- `#print axioms` parser positive canaries (single-line and 120-col wrapped)
  let subjects := #["Pkg.thmA", "Pkg.thmB"]
  let goodOut :=
    "'Pkg.thmA' does not depend on any axioms\n" ++
    "'Pkg.thmB' depends on axioms: [propext, Classical.choice, Quot.sound]\n"
  expectAccept "valid `#print axioms` output" (parseAxiomOutput subjects goodOut)
  let wrappedOut :=
    "'Pkg.thmA' depends on axioms: [propext,\n" ++
    " Classical.choice, Quot.sound]\n" ++
    "'Pkg.thmB' does not depend on any axioms\n"
  expectAccept "valid wrapped `#print axioms` output" (parseAxiomOutput subjects wrappedOut)

  -- `#print axioms` parser negative canaries
  expectReject "reject sorryAx"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [sorryAx]\n")
  expectReject "reject sorryAx on wrapped line"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [propext,\n sorryAx]\n")
  expectReject "reject Lean.ofReduceBool"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [propext, Lean.ofReduceBool]\n")
  expectReject "reject Lean.trustCompiler"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [Lean.trustCompiler]\n")
  expectReject "reject custom axiom"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [MyPkg.customAxiom]\n")
  expectReject "reject truncated line (no newline)"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' does not depend on any axioms")
  expectReject "reject truncated bracket"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [propext\n")
  expectReject "reject truncated bracket after comma"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [propext,\n")
  expectReject "reject missing subject line"
    (parseAxiomOutput subjects "'Pkg.thmA' does not depend on any axioms\n")
  expectReject "reject unexpected extra line"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' does not depend on any axioms\nEXTRA\n")
  expectReject "reject wrong subject name"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.other' does not depend on any axioms\n")
  expectReject "reject duplicate axiom"
    (parseAxiomOutput #["Pkg.thmA"] "'Pkg.thmA' depends on axioms: [propext, propext]\n")

  -- Source escape scanner positive & negative canaries
  let benign :=
    "-- sorry axiom unsafe native_decide\n" ++
    "/- outer /- nested sorry axiom -/ partial extern -/\n" ++
    "def msg : String := \"sorry \\\"axiom\\\" unsafe native_decide\"\n" ++
    "theorem ok : 1 + 1 = 2 := rfl\n"
  expectAccept "comments and string literals with escape words"
    (checkSourceEscapes true "Canary.lean" benign)
  expectAccept "context unsafe/partial allowed when non-pure CLI boundary"
    (checkSourceEscapes false "ContextBoundary.lean" "unsafe def f : Nat := 0\npartial def g : Nat := 1\n")
  expectReject "reject sorry in pure package"
    (checkSourceEscapes true "Bad1.lean" "theorem t : True := by sorry\n")
  expectReject "reject sorry even in CLI boundary package"
    (checkSourceEscapes false "Bad2.lean" "theorem t : True := by sorry\n")
  expectReject "reject axiom declaration"
    (checkSourceEscapes true "Bad3.lean" "axiom badAx : False\n")
  expectReject "reject unsafe in pure package"
    (checkSourceEscapes true "Bad4.lean" "unsafe def u : Nat := 0\n")
  expectReject "reject native_decide in pure package"
    (checkSourceEscapes true "Bad5.lean" "theorem t : True := by native_decide\n")
  expectReject "reject unterminated block comment hiding sorry"
    (checkSourceEscapes true "Bad6.lean" "/- unclosed sorry\n")

/-! ## Core & SDK Package Specifications -/

structure PackageSpec where
  name : String
  shortName : String
  deps : Array String
  isPureSemantic : Bool
  needsProdWebLib : Bool
  srcRootRel : String
  scanDirsRel : Array String
  modules : Array (String × String)
  auditImports : Array String
  theorems : Array String
  extraBoundaryChecks : Array String := #[]

private def modEntry (modDot : String) : String × String :=
  let slash := String.intercalate "/" (modDot.splitOn ".")
  (slash ++ ".lean", slash ++ ".olean")

def allPackageSpecs : Array PackageSpec := #[
  -- 1. lakeport-core
  { name := "lakeport-core"
    shortName := "core"
    deps := #[]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-core"
    scanDirsRel := #["packages/lakeport-core/Lakeport", "packages/lakeport-core/Lakeport.lean"]
    modules := #[
      modEntry "Lakeport.Core.Presentation",
      modEntry "Lakeport.Core.A11y",
      modEntry "Lakeport.Core.Element",
      modEntry "Lakeport.Core.View",
      modEntry "Lakeport.Core.Syntax",
      modEntry "Lakeport.Core.Transition",
      modEntry "Lakeport.Core.Component",
      modEntry "Lakeport"
    ]
    auditImports := #["Lakeport"]
    theorems := #[
      "ViewApi.keyed_unique",
      "ViewApi.map_keys",
      "ViewApi.checked_tree_exact",
      "Lakeport.admit_epoch_exact",
      "Lakeport.admit_ticket_exact",
      "Lakeport.commit_rejected_atomic",
      "Lakeport.publish_accepted_valid",
      "Lakeport.decode_rejection_atomic"
    ] },

  -- 2. lakeport-codec
  { name := "lakeport-codec"
    shortName := "codec"
    deps := #[]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-codec"
    scanDirsRel := #["packages/lakeport-codec/LakeportCodec", "packages/lakeport-codec/LakeportCodec.lean"]
    modules := #[
      modEntry "LakeportCodec.Basic",
      modEntry "LakeportCodec.Checked",
      modEntry "LakeportCodec"
    ]
    auditImports := #["LakeportCodec"]
    theorems := #[
      "Lakeport.Codec.natLE_roundtrip",
      "Lakeport.Codec.natLE_canonical",
      "Lakeport.Codec.natLE_shortest",
      "Lakeport.Codec.natLE_injective",
      "Lakeport.Codec.appendU32_ok_iff",
      "Lakeport.Codec.readU32Checked_ok_iff",
      "Lakeport.Codec.checked_roundtrip",
      "Lakeport.Codec.checked_roundtrip_of_lt"
    ] },

  -- 3. lakeport-signals
  { name := "lakeport-signals"
    shortName := "signals"
    deps := #[]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-signals"
    scanDirsRel := #["packages/lakeport-signals/LakeportSignals", "packages/lakeport-signals/LakeportSignals.lean"]
    modules := #[
      modEntry "LakeportSignals.Data",
      modEntry "LakeportSignals.Handles",
      modEntry "LakeportSignals.Witness",
      modEntry "LakeportSignals.Durability",
      modEntry "LakeportSignals.Read",
      modEntry "LakeportSignals.Examples",
      modEntry "LakeportSignals.Activation",
      modEntry "LakeportSignals.Graph",
      modEntry "LakeportSignals.Semantics",
      modEntry "LakeportSignals.Metatheory",
      modEntry "LakeportSignals.Fuel",
      modEntry "LakeportSignals.GraphExamples",
      modEntry "LakeportSignals"
    ]
    auditImports := #["LakeportSignals"]
    theorems := #[
      "Lakeport.Signals.resolve_ok_iff",
      "Lakeport.Signals.durableCheck_sound",
      "Lakeport.Signals.fixed_oracle_determinism",
      "Lakeport.Signals.activate_sound",
      "Lakeport.Signals.activate_complete",
      "Lakeport.Signals.val_total",
      "Lakeport.Signals.body_functional",
      "Lakeport.Signals.coherentSnapshot_iff",
      "Lakeport.Signals.evalFuel_sound",
      "Lakeport.Signals.evalFuel_complete"
    ] },

  -- 4. lakeport-memo
  { name := "lakeport-memo"
    shortName := "memo"
    deps := #["lakeport-signals"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-memo"
    scanDirsRel := #["packages/lakeport-memo/LakeportMemo", "packages/lakeport-memo/LakeportMemo.lean"]
    modules := #[
      modEntry "LakeportMemo.Certificate",
      modEntry "LakeportMemo.Evaluator",
      modEntry "LakeportMemo.Composition",
      modEntry "LakeportMemo.Footprint",
      modEntry "LakeportMemo.Refinement",
      modEntry "LakeportMemo.Targets",
      modEntry "LakeportMemo",
      modEntry "LakeportMemo.Rebase",
      modEntry "LakeportMemo.RebaseData",
      modEntry "LakeportMemo.RebaseFrame",
      modEntry "LakeportMemo.RebaseCache",
      modEntry "LakeportMemo.BoundedWeight",
      modEntry "LakeportMemo.BoundedData",
      modEntry "LakeportMemo.BoundedPolicy",
      modEntry "LakeportMemo.BoundedEvaluator",
      modEntry "LakeportMemo.BoundedRefinement",
      modEntry "LakeportMemo.BoundedInvariant",
      modEntry "LakeportMemo.BoundedTargetData",
      modEntry "LakeportMemo.BoundedTargets"
    ]
    auditImports := #["LakeportMemo", "LakeportMemo.BoundedTargets", "LakeportMemo.RebaseCache"]
    theorems := #[
      "Lakeport.Memo.certified_sound",
      "Lakeport.Memo.value_correct",
      "Lakeport.Memo.value_sound",
      "Lakeport.Memo.removal_same_result",
      "Lakeport.Memo.targets_correct",
      "Lakeport.Memo.Bounded.clamp_within",
      "Lakeport.Memo.Bounded.bvalue_correct",
      "Lakeport.Memo.Bounded.btargets_correct",
      "Lakeport.Memo.Bounded.rebase_bvalue_exact",
      "Lakeport.Memo.Bounded.rebase_btargets_exact"
    ] },

  -- 5. lakeport-context
  { name := "lakeport-context"
    shortName := "context"
    deps := #[]
    isPureSemantic := false
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-context"
    scanDirsRel := #["packages/lakeport-context/Lakeport"]
    modules := #[
      modEntry "Lakeport.Context.Canon",
      modEntry "Lakeport.Context.Codec",
      modEntry "Lakeport.Context.Record",
      modEntry "Lakeport.Context.Graph",
      modEntry "Lakeport.Context.Bundle",
      modEntry "Lakeport.Context.Import",
      modEntry "Lakeport.Context.Export"
    ]
    auditImports := #["Lakeport.Context.Graph"]
    theorems := #[]
    extraBoundaryChecks := #["Lakeport.Context.Graph.Dimension.label"] },

  -- 6. lakeport-data-codec
  { name := "lakeport-data-codec"
    shortName := "data-codec"
    deps := #["lakeport-codec", "lakeport-signals"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-data-codec"
    scanDirsRel := #["packages/lakeport-data-codec/LakeportDataCodec"]
    modules := #[
      modEntry "LakeportDataCodec.Prim",
      modEntry "LakeportDataCodec.Signatures",
      modEntry "LakeportDataCodec.Length",
      modEntry "LakeportDataCodec.Code",
      modEntry "LakeportDataCodec.Handle",
      modEntry "LakeportDataCodec.Term",
      modEntry "LakeportDataCodec.Payload"
    ]
    auditImports := #["LakeportDataCodec.Payload"]
    theorems := #[
      "Lakeport.DataCodec.utf8_roundtrip",
      "Lakeport.DataCodec.utf8_strict",
      "Lakeport.DataCodec.checked_u32_prefix_roundtrip",
      "Lakeport.DataCodec.term_roundtrip",
      "Lakeport.DataCodec.term_converse",
      "Lakeport.DataCodec.payload_roundtrip",
      "Lakeport.DataCodec.payload_converse",
      "Lakeport.DataCodec.encoded_payload_roundtrip"
    ] },

  -- 7. lakeport-host
  { name := "lakeport-host"
    shortName := "host"
    deps := #["lakeport-core"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-host"
    scanDirsRel := #["packages/lakeport-host/LakeportHost", "packages/lakeport-host/LakeportHost.lean"]
    modules := #[
      modEntry "LakeportHost.Reference",
      modEntry "LakeportHost.Protocol",
      modEntry "LakeportHost",
      modEntry "LakeportHost.Renderer.Forest",
      modEntry "LakeportHost.Renderer.Target",
      modEntry "LakeportHost.Renderer.Routing",
      modEntry "LakeportHost.Renderer.Text",
      modEntry "LakeportHost.Renderer.Operations",
      modEntry "LakeportHost.Renderer.Observations",
      modEntry "LakeportHost.Renderer.Diff.Forest",
      modEntry "LakeportHost.Renderer.Diff.RemoveCreate",
      modEntry "LakeportHost.Renderer.Diff.Setters",
      modEntry "LakeportHost.Renderer.Diff.Placement",
      modEntry "LakeportHost.Renderer.Diff",
      modEntry "LakeportHost.Renderer.Reconcile",
      modEntry "LakeportHost.Renderer.Bridge",
      modEntry "LakeportHost.Renderer.Compatibility",
      modEntry "LakeportHost.Renderer.Admission",
      modEntry "LakeportHost.Renderer.PhysicalPolicy",
      modEntry "LakeportHost.Renderer.CompleteDiff",
      modEntry "LakeportHost.Renderer.Presentation",
      modEntry "LakeportHost.Renderer.TextInvariant",
      modEntry "LakeportHost.Renderer.Correctness",
      modEntry "LakeportHost.Renderer.Machine",
      modEntry "LakeportHost.Element.Target"
    ]
    auditImports := #["LakeportHost", "LakeportHost.Renderer.Correctness"]
    theorems := #[
      "Lakeport.Host.checkedOp_valid",
      "Lakeport.Host.prepareBatch_valid",
      "Lakeport.Host.batch_error_atomic",
      "Lakeport.Host.batch_success_valid",
      "Lakeport.Host.Protocol.oversize_exact_old",
      "Lakeport.Host.Protocol.composing_no_value_write",
      "Lakeport.Host.Protocol.watermark_nondecreasing",
      "Lakeport.Host.Renderer.reconcile_compatible",
      "Lakeport.Host.Renderer.prepareViewChecked_exact_host",
      "Lakeport.Host.Renderer.prepareViewChecked_success_of_reconcile"
    ] },

  -- 8. lakeport-app
  { name := "lakeport-app"
    shortName := "app"
    deps := #["lakeport-core", "lakeport-signals"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-app"
    scanDirsRel := #["packages/lakeport-app/Lakeport"]
    modules := #[
      modEntry "Lakeport.App.Identity",
      modEntry "Lakeport.App.Declaration",
      modEntry "Lakeport.App.Schema",
      modEntry "Lakeport.App.Project",
      modEntry "Lakeport.App.TxnM",
      modEntry "Lakeport.App.Reaction",
      modEntry "Lakeport.App.ViewPlan",
      modEntry "Lakeport.App.SettleTypes",
      modEntry "Lakeport.App.Settle",
      modEntry "Lakeport.App.Aggregate",
      modEntry "Lakeport.App.Driver",
      modEntry "Lakeport.App.Gates",
      modEntry "Lakeport.App"
    ]
    auditImports := #["Lakeport.App"]
    theorems := #[
      "Lakeport.App.localOrdinal_sound",
      "Lakeport.App.allocate_fresh",
      "Lakeport.App.retire_denies",
      "Lakeport.App.readiness_external_iff",
      "Lakeport.App.terminal_external_absorbing",
      "Lakeport.App.queued_proposal_progress",
      "Lakeport.App.drain_finished",
      "Lakeport.App.one_publication_phase",
      "Lakeport.App.host_reject_no_publication",
      "Lakeport.App.subKey_checkpoint_rejected"
    ] },

  -- 9. lakeport-app-memo
  { name := "lakeport-app-memo"
    shortName := "app-memo"
    deps := #["lakeport-app", "lakeport-memo"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-app-memo"
    scanDirsRel := #["packages/lakeport-app-memo/LakeportAppMemo", "packages/lakeport-app-memo/LakeportAppMemo.lean"]
    modules := #[
      modEntry "LakeportAppMemo.Cache",
      modEntry "LakeportAppMemo.Unfold",
      modEntry "LakeportAppMemo.Txn",
      modEntry "LakeportAppMemo.View",
      modEntry "LakeportAppMemo.Target",
      modEntry "LakeportAppMemo.Observers",
      modEntry "LakeportAppMemo.Settle",
      modEntry "LakeportAppMemo.Lower",
      modEntry "LakeportAppMemo.State",
      modEntry "LakeportAppMemo.External",
      modEntry "LakeportAppMemo.Queued",
      modEntry "LakeportAppMemo.Initialize",
      modEntry "LakeportAppMemo.Named",
      modEntry "LakeportAppMemo.Laws",
      modEntry "LakeportAppMemo"
    ]
    auditImports := #["LakeportAppMemo"]
    theorems := #[
      "Lakeport.AppMemo.orun_exact",
      "Lakeport.AppMemo.osettle_exact",
      "Lakeport.AppMemo.oapplyHost_exact",
      "Lakeport.AppMemo.ostepExternal_exact",
      "Lakeport.AppMemo.orunQueued_exact",
      "Lakeport.AppMemo.oinitializeApp_exact",
      "Lakeport.AppMemo.optimized_commit_once",
      "Lakeport.AppMemo.optimized_host_reject_no_publication"
    ] },

  -- 10. lakeport-producer
  { name := "lakeport-producer"
    shortName := "producer"
    deps := #["lakeport-core", "lakeport-app"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-producer"
    scanDirsRel := #["packages/lakeport-producer/Lakeport"]
    modules := #[
      modEntry "Lakeport.Producer.Neutral",
      modEntry "Lakeport.Producer",
      modEntry "Lakeport.Producer.AppAdapter"
    ]
    auditImports := #["Lakeport.Producer.AppAdapter"]
    theorems := #[
      "Lakeport.Producer.installed_correspondence",
      "Lakeport.Producer.command_sound",
      "Lakeport.Producer.command_roundtrip",
      "Lakeport.Producer.command_canonical",
      "Lakeport.Producer.AppAdapter.accepted_installed_report",
      "Lakeport.Producer.AppAdapter.refused_conservation",
      "Lakeport.Producer.AppAdapter.not_delivered_conservation"
    ] },

  -- 11. lakeport-command-bytes
  { name := "lakeport-command-bytes"
    shortName := "command-bytes"
    deps := #["lakeport-producer", "lakeport-data-codec"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-command-bytes"
    scanDirsRel := #["packages/lakeport-command-bytes/Lakeport"]
    modules := #[
      modEntry "Lakeport.Producer.CommandBytes.Mount",
      modEntry "Lakeport.Producer.CommandBytes.Command",
      modEntry "Lakeport.Producer.CommandBytes.Batch",
      modEntry "Lakeport.Producer.CommandBytes.Descriptor",
      modEntry "Lakeport.Producer.CommandBytes"
    ]
    auditImports := #["Lakeport.Producer.CommandBytes"]
    theorems := #[
      "Lakeport.Producer.CommandBytes.mount_sound",
      "Lakeport.Producer.CommandBytes.command_sound",
      "Lakeport.Producer.CommandBytes.encode_decode",
      "Lakeport.Producer.CommandBytes.decode_encode",
      "Lakeport.Producer.CommandBytes.items_sound",
      "Lakeport.Producer.CommandBytes.items_complete",
      "Lakeport.Producer.CommandBytes.batch_order",
      "Lakeport.Producer.CommandBytes.descriptor_injective"
    ] },

  -- 12. lakeport-session
  { name := "lakeport-session"
    shortName := "session"
    deps := #[]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-session"
    scanDirsRel := #["packages/lakeport-session/LakeportSession", "packages/lakeport-session/LakeportSession.lean"]
    modules := #[
      modEntry "LakeportSession.Ids",
      modEntry "LakeportSession.Broker",
      modEntry "LakeportSession.Proofs",
      modEntry "LakeportSession.Fixtures",
      modEntry "LakeportSession.Witnesses",
      modEntry "LakeportSession",
      modEntry "LakeportSession.Supervisor.Types",
      modEntry "LakeportSession.Supervisor.Targets",
      modEntry "LakeportSession.Supervisor.Kernel",
      modEntry "LakeportSession.Supervisor.TargetPolicy",
      modEntry "LakeportSession.Supervisor.DriverTypes",
      modEntry "LakeportSession.Supervisor.DriverQueries",
      modEntry "LakeportSession.Supervisor.DriverProfile",
      modEntry "LakeportSession.Supervisor.DriverCore",
      modEntry "LakeportSession.Supervisor.DriverState",
      modEntry "LakeportSession.Supervisor.DriverCalls",
      modEntry "LakeportSession.Supervisor.DriverReceive",
      modEntry "LakeportSession.Supervisor.DriverAdvance"
    ]
    auditImports := #["LakeportSession", "LakeportSession.Supervisor.TargetPolicy"]
    theorems := #[
      "LakeportSession.origin_full_match",
      "LakeportSession.rejection_exact_old",
      "LakeportSession.unique_origins_trace",
      "LakeportSession.immutable_payload_trace",
      "LakeportSession.emitted_go_ids_nodup",
      "LakeportSession.already_handed_never_go",
      "LakeportSession.Supervisor.TargetPolicy.step_targets_allowed",
      "LakeportSession.Supervisor.TargetPolicy.step_no_barred_target",
      "LakeportSession.Supervisor.TargetPolicy.all_traces_safe",
      "LakeportSession.Supervisor.TargetPolicy.bootstrap_trace_safe"
    ] },

  -- 13. lakeport-style
  { name := "lakeport-style"
    shortName := "style"
    deps := #[
      "lakeport-core",
      "lakeport-codec",
      "lakeport-signals",
      "lakeport-data-codec",
      "lakeport-host",
      "lakeport-memo",
      "lakeport-app",
      "lakeport-app-memo",
      "lakeport-producer",
      "lakeport-command-bytes"
    ]
    isPureSemantic := true
    needsProdWebLib := true
    srcRootRel := "packages/lakeport-style"
    scanDirsRel := #["packages/lakeport-style/LakeportStyle", "packages/lakeport-style/LakeportStyle.lean"]
    modules := #[
      modEntry "LakeportStyle.StyledView.Attrs",
      modEntry "LakeportStyle.StyledView.VirtualWindow",
      modEntry "LakeportStyle.StyledView.KeyDedup",
      modEntry "LakeportStyle.StyledView.Elements",
      modEntry "LakeportStyle.StyledView",
      modEntry "LakeportStyle.KeyIndex",
      modEntry "LakeportStyle.Memo",
      modEntry "LakeportStyle.Reactive",
      modEntry "LakeportStyle.StyleLaws",
      modEntry "LakeportStyle.App",
      modEntry "LakeportStyle.AppLaws",
      modEntry "LakeportStyle"
    ]
    auditImports := #["LakeportStyle", "LakeportStyle.AppLaws", "LakeportStyle.KeyIndex"]
    theorems := #[
      "LakeportStyle.svg_eq",
      "LakeportStyle.VirtualWindow.virtualSlice_bounds",
      "LakeportStyle.VirtualWindow.virtualSlice_conservation",
      "LakeportStyle.VirtualWindow.virtualSlice_spec",
      "LakeportStyle.VirtualWindow.virtualSlice_covers",
      "LakeportStyle.dedupKeys_nodup",
      "LakeportStyle.eraseView_valid",
      "LakeportStyle.KeyIndex.find_build",
      "LakeportStyle.KeyIndex.buildFast_eq_build",
      "LakeportStyle.KeyIndex.find_eq_lookup",
      "LakeportStyle.StyledApp.step_preflight",
      "LakeportStyle.StyledApp.step_next_of_not_installed",
      "LakeportStyle.StyledApp.step_refused_sizes",
      "LakeportStyle.StyledApp.step_undecoded_sizes",
      "LakeportStyle.StyledApp.step_terminal_sizes",
      "LakeportStyle.StyledApp.step_installed_fit",
      "LakeportStyle.StyledApp.step_nonpreflight",
      "LakeportStyle.StyledApp.render_tree"
    ] },

  -- 14. lakeport-router
  { name := "lakeport-router"
    shortName := "router"
    deps := #["lakeport-style"]
    isPureSemantic := true
    needsProdWebLib := true
    srcRootRel := "packages/lakeport-router/src"
    scanDirsRel := #["packages/lakeport-router/src/LakeportRouter"]
    modules := #[
      modEntry "LakeportRouter.Url",
      modEntry "LakeportRouter.State",
      modEntry "LakeportRouter.Protocol",
      modEntry "LakeportRouter.RouterLaws"
    ]
    auditImports := #["LakeportRouter.Url", "LakeportRouter.State", "LakeportRouter.Protocol", "LakeportRouter.RouterLaws"]
    theorems := #[
      "LakeportRouter.charDigit?_digitChar",
      "LakeportRouter.parseDigitsAcc_natToDigitsPos",
      "LakeportRouter.decodeNatSeg_encodeNatSeg",
      "LakeportRouter.RouterState.stepBack_decreases",
      "LakeportRouter.RouterState.canGoBack_eq_isSome",
      "LakeportRouter.RouterState.activeRoute_navigateRoute"
    ] },

  -- 15. lakeport-effects
  { name := "lakeport-effects"
    shortName := "effects"
    deps := #["lakeport-style", "lakeport-data-codec", "lakeport-signals"]
    isPureSemantic := true
    needsProdWebLib := true
    srcRootRel := "packages/lakeport-effects/src"
    scanDirsRel := #["packages/lakeport-effects/src/LakeportEffects", "packages/lakeport-effects/src/LakeportEffects.lean"]
    modules := #[
      modEntry "LakeportEffects.Types",
      modEntry "LakeportEffects.Codec",
      modEntry "LakeportEffects.Laws",
      modEntry "LakeportEffects.Outbox",
      modEntry "LakeportEffects.Plugin",
      modEntry "LakeportEffects"
    ]
    auditImports := #["LakeportEffects"]
    theorems := #[
      "LakeportEffects.EffectReq.ofTerm_toTerm",
      "LakeportEffects.EffectReq.toTerm_ofTerm",
      "LakeportEffects.EffectReq.decode_encode_roundtrip",
      "LakeportEffects.EffectResp.ofTuple_toTuple",
      "LakeportEffects.EffectResp.toTuple_ofTuple",
      "LakeportEffects.EffectResp.decode_encode_roundtrip",
      "LakeportEffects.EffectIdGen.next_gt",
      "LakeportEffects.EffectIdGen.allocN_pairwise_ne"
    ] },

  -- 16. lakeport-view
  { name := "lakeport-view"
    shortName := "view"
    deps := #["lakeport-core"]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-view"
    scanDirsRel := #["packages/lakeport-view/Lakeport"]
    modules := #[
      modEntry "Lakeport.View.Controls",
      modEntry "Lakeport.View.Syntax"
    ]
    auditImports := #["Lakeport.View.Controls", "Lakeport.View.Syntax"]
    theorems := #[
      "Lakeport.View.Controls.text_exact",
      "Lakeport.View.Controls.button_exact",
      "Lakeport.View.Controls.input_exact",
      "Lakeport.View.Controls.group_exact"
    ] },

  -- 17. lakeport-json (uses @[implemented_by] USize fast paths paired with kernel-reducible Nat specs)
  { name := "lakeport-json"
    shortName := "json"
    deps := #[]
    isPureSemantic := false
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-json/src"
    scanDirsRel := #["packages/lakeport-json/src/LakeportJson", "packages/lakeport-json/src/LakeportJson.lean"]
    modules := #[
      modEntry "LakeportJson.Types",
      modEntry "LakeportJson.Swar",
      modEntry "LakeportJson.Monoid",
      modEntry "LakeportJson.Serializer",
      modEntry "LakeportJson.Parser",
      modEntry "LakeportJson.Tape",
      modEntry "LakeportJson.Stream",
      modEntry "LakeportJson.Codec",
      modEntry "LakeportJson.Laws",
      modEntry "LakeportJson"
    ]
    auditImports := #["LakeportJson"]
    theorems := #[
      "LakeportJson.LexTrans.comp_assoc",
      "LakeportJson.lexSummarizeList_append",
      "LakeportJson.lexSummarizeChunks_eq_flatten",
      "LakeportJson.StackSummary.combine_assoc",
      "LakeportJson.stackSummarizeChunks_eq_flatten",
      "LakeportJson.decodeOptionPayload_encodeOptionPayload"
    ] },

  -- 18. lakeport-xml
  { name := "lakeport-xml"
    shortName := "xml"
    deps := #[]
    isPureSemantic := true
    needsProdWebLib := false
    srcRootRel := "packages/lakeport-xml/src"
    scanDirsRel := #["packages/lakeport-xml/src/LakeportXml", "packages/lakeport-xml/src/LakeportXml.lean"]
    modules := #[
      modEntry "LakeportXml.Types",
      modEntry "LakeportXml.Swar",
      modEntry "LakeportXml.Monoid",
      modEntry "LakeportXml.Serializer",
      modEntry "LakeportXml.Parser",
      modEntry "LakeportXml.Tape",
      modEntry "LakeportXml.Stream",
      modEntry "LakeportXml.Codec",
      modEntry "LakeportXml.Laws",
      modEntry "LakeportXml"
    ]
    auditImports := #["LakeportXml"]
    theorems := #[
      "LakeportXml.XmlLexTrans.comp_assoc",
      "LakeportXml.xmlLexSummarizeList_append",
      "LakeportXml.xmlLexSummarizeChunks_eq_flatten",
      "LakeportXml.TagStackSummary.combine_assoc",
      "LakeportXml.tagStackSummarizeList_append"
    ] },

  -- 19. lakeport-virtual
  { name := "lakeport-virtual"
    shortName := "virtual"
    deps := #["lakeport-style", "lakeport-router", "lakeport-effects"]
    isPureSemantic := true
    needsProdWebLib := true
    srcRootRel := "packages/lakeport-virtual/src"
    scanDirsRel := #["packages/lakeport-virtual/src/LakeportVirtual", "packages/lakeport-virtual/src/LakeportVirtual.lean"]
    modules := #[
      modEntry "LakeportVirtual.Fenwick",
      modEntry "LakeportVirtual.VirtualList",
      modEntry "LakeportVirtual.Motion",
      modEntry "LakeportVirtual.Navigation",
      modEntry "LakeportVirtual.Chrome",
      modEntry "LakeportVirtual"
    ]
    auditImports := #["LakeportVirtual"]
    theorems := #[
      "LakeportVirtual.FenwickTree.specPrefixSum_zero",
      "LakeportVirtual.FenwickTree.specPrefixSum_le_total",
      "LakeportVirtual.FenwickTree.specPrefixSum_mono",
      "LakeportVirtual.FenwickTree.lowbit_pos_of_pos",
      "LakeportVirtual.VirtualRange.computeFixedRange_bounds"
    ] },

  -- 20. lakeport-primitives
  { name := "lakeport-primitives"
    shortName := "primitives"
    deps := #["lakeport-style"]
    isPureSemantic := true
    needsProdWebLib := true
    srcRootRel := "packages/lakeport-primitives/src"
    scanDirsRel := #["packages/lakeport-primitives/src/LakeportPrimitives", "packages/lakeport-primitives/src/LakeportPrimitives.lean"]
    modules := #[
      modEntry "LakeportPrimitives.Compat",
      modEntry "LakeportPrimitives.Core",
      modEntry "LakeportPrimitives.Dialog",
      modEntry "LakeportPrimitives.Overlay",
      modEntry "LakeportPrimitives.Menu",
      modEntry "LakeportPrimitives.Select",
      modEntry "LakeportPrimitives.Disclosure",
      modEntry "LakeportPrimitives.Controls",
      modEntry "LakeportPrimitives.Slider",
      modEntry "LakeportPrimitives.Display",
      modEntry "LakeportPrimitives.Toast",
      modEntry "LakeportPrimitives.Sheet",
      modEntry "LakeportPrimitives.Command",
      modEntry "LakeportPrimitives.Laws",
      modEntry "LakeportPrimitives"
    ]
    auditImports := #["LakeportPrimitives"]
    theorems := #[
      "LakeportPrimitives.controllable_current_controlled",
      "LakeportPrimitives.controllable_current_uncontrolled",
      "LakeportPrimitives.presence_unmounted_close_idempotent",
      "LakeportPrimitives.presence_non_animated_open_mounted"
    ] },

  -- 21. lakeport-shadcn
  { name := "lakeport-shadcn"
    shortName := "shadcn"
    deps := #["lakeport-style", "lakeport-primitives"]
    isPureSemantic := true
    needsProdWebLib := true
    srcRootRel := "packages/lakeport-shadcn/src"
    scanDirsRel := #["packages/lakeport-shadcn/src/LakeportShadcn", "packages/lakeport-shadcn/src/LakeportShadcn.lean"]
    modules := #[
      modEntry "LakeportShadcn.Cn",
      modEntry "LakeportShadcn.Button",
      modEntry "LakeportShadcn.Card",
      modEntry "LakeportShadcn.Forms",
      modEntry "LakeportShadcn.Navigation",
      modEntry "LakeportShadcn.Overlays",
      modEntry "LakeportShadcn.DataDisplay",
      modEntry "LakeportShadcn.Registry",
      modEntry "LakeportShadcn"
    ]
    auditImports := #["LakeportShadcn"]
    theorems := #[] }
]

/-! ## Directory Walk for `.lean` Source Escape Scan -/

partial def collectLeanFiles (path : String) : IO (Array String) := do
  let kind ← lstatKind path
  if kind == 1 then
    if path.endsWith ".lean" then
      return #[path]
    else
      return #[]
  else if kind == 2 then
    let names ← listDir path
    let sortedNames := names.qsort (· < ·)
    let mut acc : Array String := #[]
    for name in sortedNames do
      let child := s!"{path}/{name}"
      let sub ← collectLeanFiles child
      acc := acc ++ sub
    return acc
  else
    return #[]

def scanPackageSources (repoRoot : String) (pkg : PackageSpec) : IO Nat := do
  let mut scannedCount : Nat := 0
  for rel in pkg.scanDirsRel do
    let full := s!"{repoRoot}/{rel}"
    let kind ← lstatKind full
    if kind == 0 then
      throw <| IO.userError s!"missing expected library path for {pkg.name}: {full}"
    let files ← collectLeanFiles full
    for f in files do
      let content ← IO.FS.readFile f
      match checkSourceEscapes pkg.isPureSemantic f content with
      | .ok () => scannedCount := scannedCount + 1
      | .error err => throw <| IO.userError err
  return scannedCount

/-! ## Locked Isolated `lean` Compiler Invocation -/

private def parentDir (path : String) : String :=
  match (System.FilePath.mk path).parent with
  | some p => p.toString
  | none => "."

def runLeanLocked (toolchainRoot : String) (leanPath : String) (tmpDir : String) (cwd : String) (leanArgs : Array String) :
    IO String := do
  let batchLocksHeld := (← IO.getEnv "LAKEPORT_VERIFY_LOCKS_HELD") == some "1"
  let leanBin := s!"{toolchainRoot}/bin/lean"
  let hasFlock ← (System.FilePath.mk "/usr/bin/flock").pathExists
  let (cmd, fullArgs) ←
    if batchLocksHeld || !hasFlock then
      pure (leanBin, #["-j1"] ++ leanArgs)
    else
      let (lockPure, lockBuild) ← resolveLockPaths
      pure (flockBin, #[lockPure, flockBin, lockBuild, leanBin, "-j1"] ++ leanArgs)
  let out ← IO.Process.output {
    cmd := cmd
    args := fullArgs
    cwd := some cwd
    inheritEnv := false
    env := #[
      ("LEAN_PATH", some leanPath),
      ("TMPDIR", some tmpDir),
      ("TEMP", some tmpDir),
      ("TMP", some tmpDir),
      ("PATH", some "/usr/bin:/bin")
    ]
  }
  if out.exitCode != 0 then
    throw <| IO.userError
      s!"lean -j1 failed (exit {out.exitCode}) on args {leanArgs.toList}:\nstdout:\n{out.stdout}\nstderr:\n{out.stderr}"
  return out.stdout

/-! ## Topological Closure Selection -/

def findSpec? (query : String) : Option PackageSpec :=
  allPackageSpecs.find? (fun p => p.name == query || p.shortName == query)

partial def resolveClosure (targetName : String) : Except String (Array PackageSpec) := do
  let some targetSpec := findSpec? targetName
    | let valid := String.intercalate ", " (allPackageSpecs.toList.map (·.name))
      throw s!"unknown package `{targetName}` (valid packages: {valid})"
  let rec visit (pkgName : String) (visited : List String) : List String :=
    if visited.contains pkgName then
      visited
    else
      match findSpec? pkgName with
      | none => visited
      | some spec =>
        let visited' := spec.deps.foldl (fun acc d => visit d acc) visited
        if visited'.contains spec.name then visited' else visited' ++ [spec.name]
  let neededNames := visit targetSpec.name []
  -- Preserve canonical topological order from `allPackageSpecs`
  return allPackageSpecs.filter (fun p => neededNames.contains p.name)

/-! ## CLI Parsing & Main Verification Flow -/

structure CliConfig where
  repoRoot : String := ""
  packageFilter : Option String := none
  keepOlean : Bool := false
  showHelp : Bool := false
  selfTest : Bool := false

partial def parseArgs (args : List String) (cfg : CliConfig := {}) : Except String CliConfig :=
  match args with
  | [] => .ok cfg
  | "--help" :: _ | "-h" :: _ => .ok { cfg with showHelp := true }
  | "--self-test" :: rest => parseArgs rest { cfg with selfTest := true }
  | "--keep-olean" :: rest => parseArgs rest { cfg with keepOlean := true }
  | "--package" :: pkg :: rest => parseArgs rest { cfg with packageFilter := some pkg }
  | "--package" :: [] => .error "missing argument after `--package`"
  | "--repo-root" :: root :: rest => parseArgs rest { cfg with repoRoot := root }
  | "--repo-root" :: [] => .error "missing argument after `--repo-root`"
  | flag :: _ =>
    if flag.startsWith "--package=" then
      parseArgs args.tail! { cfg with packageFilter := some (flag.drop "--package=".length).toString }
    else
      .error s!"unrecognized CLI argument: `{flag}`"

def usageText : String :=
  "Usage: verify-packages [--package <name>] [--keep-olean] [--repo-root <dir>]\n" ++
  "  (no args)          Verify all configured core & SDK Lakeport Lean packages + kernel `#print axioms`\n" ++
  "  --package <name>   Verify a single named package (and its transitive dependencies)\n" ++
  "  --keep-olean       Retain isolated scratch `.olean` directory under configured cache\n" ++
  "  --self-test        Read-only SHA/scanner/axiom-parser canaries\n"

def formatMs (ms : UInt64) : String :=
  let secs := ms / 1000
  let rem := ms % 1000
  let remPad :=
    if rem < 10 then s!"00{rem}"
    else if rem < 100 then s!"0{rem}"
    else s!"{rem}"
  s!"{secs}.{remPad}s"

def runVerification (cfg : CliConfig) : IO Unit := do
  let repoRoot ← if cfg.repoRoot.isEmpty then configured "LAKEPORT_REPO_ROOT" (← IO.currentDir).toString else pure cfg.repoRoot
  let cfg := { cfg with repoRoot := repoRoot }
  let toolchainRoot ← discoverToolchain
  let scratchBaseDir ← configured "LAKEPORT_LEAN_VERIFY_SCRATCH_BASE" s!"{(← configured "HOME" ".")}/.cache/lakeport/tasks/lean-verify"
  let prodWebLibDir ← configured "LAKEPORT_VERIFY_CLOSURE_LIB"
  let t0 ← monotonicMs
  IO.println "[verify-packages] Running SHA-256, source-lexer, and `#print axioms` parser self-test canaries..."
  runSelfTestCanaries

  IO.println "[verify-packages] Verifying 5 pinned Lean 4.35 toolchain SHA-256 digests (pre-compile)..."
  verifyToolchainPins toolchainRoot "pre-compile"

  let selectedSpecs ← match cfg.packageFilter with
    | none => pure allPackageSpecs
    | some pkgName =>
      match resolveClosure pkgName with
      | .ok specs => pure specs
      | .error msg => throw <| IO.userError msg

  if selectedSpecs.any (·.needsProdWebLib) then
    verifyClosure cfg.repoRoot prodWebLibDir
    let prodKind ← lstatKind prodWebLibDir
    if prodKind != 2 then
      throw <| IO.userError s!"missing read-only LakeportWeb `.olean` directory: {prodWebLibDir}"

  let pid ← getPid
  let runDir := s!"{scratchBaseDir}/verify-run-{pid}"
  let scratchLib := s!"{runDir}/lib"
  let scratchTmp := s!"{runDir}/tmp"
  rmdirRecursive runDir
  IO.FS.createDirAll scratchLib
  IO.FS.createDirAll scratchTmp

  let cleanup : IO Unit := do
    if !cfg.keepOlean then
      rmdirRecursive runDir

  try
    let mut totalScannedFiles : Nat := 0
    let mut totalCompiledModules : Nat := 0
    let mut pkgSummaries : Array String := #[]

    for pkg in selectedSpecs do
      let pkgT0 ← monotonicMs
      let scanned ← scanPackageSources cfg.repoRoot pkg
      totalScannedFiles := totalScannedFiles + scanned

      let pkgRoot := s!"{cfg.repoRoot}/{pkg.srcRootRel}"
      let leanPath :=
        if pkg.needsProdWebLib then s!"{scratchLib}:{prodWebLibDir}"
        else scratchLib

      for (relSrc, relOlean) in pkg.modules do
        let srcFile := s!"{pkgRoot}/{relSrc}"
        let outOlean := s!"{scratchLib}/{relOlean}"
        IO.FS.createDirAll (parentDir outOlean)
        let _ ← runLeanLocked toolchainRoot leanPath scratchTmp cfg.repoRoot
          #[s!"--root={pkgRoot}", "-o", outOlean, srcFile]
        totalCompiledModules := totalCompiledModules + 1

      let pkgElapsed := (← monotonicMs) - pkgT0
      let summaryLine :=
        s!"  [PASS] {pkg.name}: {pkg.modules.size} modules compiled, {scanned} source files escape-scanned, {pkg.theorems.size} headline theorems queued ({formatMs pkgElapsed})"
      IO.println summaryLine
      (← IO.getStdout).flush
      pkgSummaries := pkgSummaries.push summaryLine

    -- Generate and execute synthetic `AxiomAudit.lean` across all compiled packages
    let mut allImports : Array String := #[]
    let mut theoremSubjects : Array String := #[]
    let mut boundarySubjects : Array String := #[]
    for pkg in selectedSpecs do
      for imp in pkg.auditImports do
        if !allImports.contains imp then
          allImports := allImports.push imp
      for thm in pkg.theorems do
        theoremSubjects := theoremSubjects.push thm
      for b in pkg.extraBoundaryChecks do
        boundarySubjects := boundarySubjects.push b

    let allAuditSubjects := theoremSubjects ++ boundarySubjects
    if !allAuditSubjects.isEmpty then
      let auditLeanPath :=
        if selectedSpecs.any (·.needsProdWebLib) then s!"{scratchLib}:{prodWebLibDir}"
        else scratchLib
      let mut auditLines : Array String := #[]
      for imp in allImports do
        auditLines := auditLines.push s!"import {imp}"
      for subj in allAuditSubjects do
        auditLines := auditLines.push s!"#print axioms {subj}"
      let auditContent := String.intercalate "\n" auditLines.toList ++ "\n"
      let auditSrc := s!"{runDir}/AxiomAudit.lean"
      let auditOlean := s!"{scratchLib}/AxiomAudit.olean"
      IO.FS.writeFile auditSrc auditContent

      IO.println s!"[verify-packages] Running kernel `#print axioms` audit ({theoremSubjects.size} kernel theorems + {boundarySubjects.size} boundary decls)..."
      (← IO.getStdout).flush
      let rawAuditOut ← runLeanLocked toolchainRoot auditLeanPath scratchTmp runDir
        #[s!"--root={runDir}", "-o", auditOlean, auditSrc]
      match parseAxiomOutput allAuditSubjects rawAuditOut with
      | .ok _ => pure ()
      | .error err => throw <| IO.userError s!"kernel `#print axioms` audit failed: {err}"

    if selectedSpecs.any (·.needsProdWebLib) then verifyClosure cfg.repoRoot prodWebLibDir
    IO.println "[verify-packages] Verifying 5 pinned Lean 4.35 toolchain SHA-256 digests (post-compile)..."
    (← IO.getStdout).flush
    verifyToolchainPins toolchainRoot "post-compile"

    cleanup

    let totalElapsed := (← monotonicMs) - t0
    IO.println "======================================================================"
    IO.println s!"PASS verify-packages ({selectedSpecs.size} packages, {totalCompiledModules} modules compiled, {totalScannedFiles} library files scanned, {theoremSubjects.size} kernel theorems audited in {formatMs totalElapsed})"
    if cfg.keepOlean then
      IO.println s!"Retained scratch `.olean` directory: {runDir}"
    IO.println "======================================================================"
    (← IO.getStdout).flush
  catch e =>
    cleanup
    throw e

end VerifyPackages

def main (args : List String) : IO UInt32 := do
  match VerifyPackages.parseArgs args with
  | .error msg =>
    IO.eprintln s!"[verify-packages] CLI error: {msg}"
    IO.eprintln VerifyPackages.usageText
    return 2
  | .ok cfg =>
    if cfg.showHelp then
      IO.println VerifyPackages.usageText
      return 0
    if cfg.selfTest then
      VerifyPackages.runSelfTestCanaries
      IO.println "[verify-packages] self-tests passed"
      return 0
    if (← IO.getEnv "LAKEPORT_VERIFY_LOCKS_HELD") != some "1" then
      let (lockPure, lockLean) ← VerifyPackages.resolveLockPaths
      let selfExe ← IO.appPath
      let child ← IO.Process.spawn {
        cmd := VerifyPackages.flockBin
        args := #[
          lockPure,
          VerifyPackages.flockBin,
          lockLean,
          selfExe.toString
        ] ++ args.toArray
        env := #[("LAKEPORT_VERIFY_LOCKS_HELD", some "1")]
      }
      return (← child.wait)
    try
      VerifyPackages.runVerification cfg
      return 0
    catch e =>
      IO.eprintln s!"[verify-packages] FAIL: {e}"
      return 1
