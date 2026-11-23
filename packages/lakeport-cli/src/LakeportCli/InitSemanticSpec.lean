/-!
# LakeportCli.InitSemanticSpec

Pure total specification, observed compile/section receipt derivation, clean-environment
cache-key identity, operational multi-root trace semantics, and mechanized simulation
proofs for Verified Descriptor-Driven Non-Flattening Inert Elimination (VD-NFIE).

Trust boundaries stated explicitly:
- All definitions and theorems in this module are pure total Lean 4.35 with standard
  axioms only (zero `sorry`, zero custom `axiom`, zero `native_decide`, zero `unsafe`,
  zero `partial`, zero `extern` / `implemented_by` / `csimp`).
- The trace-equivalence theorems prove preservation of the modeled operational semantics
  under an explicit finite-allocation / no-OOM assumption and an explicit C-to-model
  bridge assumption (`PlanMatchesProgram`) for positively verified pure `InitDesc`s.
- They do NOT formally verify ISO C, LLVM/Clang/Emscripten/GCC compilation, static
  linkers (`ld`/`lld`/`wasm-ld`/`ld64`), or the Lean 4.35 C runtime.
- Receipt derivation checks reported data. It does not observe a compiler or establish
  that the parsed C produced an archive object. That producer/provenance gate is open.
-/

namespace LakeportCli.InitSemanticSpec

def currentParserVersion : String := "lean435-init-c-parser/3"
def currentPlannerVersion : String := "vd-nfie/2"
def symGraphSchemaV4 : String := "lakeport-symgraph/4"
def symGraphKeySchemaV4 : String := "lakeport-symgraph-key/4"
def symGraphReceiptSchemaV4 : String := "lakeport-symgraph-receipt/4"
def initDescSchemaV1 : String := "lakeport-init-desc/1"
def stubReceiptSchemaV3 : String := "lakeport-init-stub/3"
def stubKeySchemaV3 : String := "lakeport-init-stub-key/3"
def defaultCleanHomeId : String := "verified-empty-home/1"
def defaultStubPrefixMapDst : String := "/lakeport-stub"

/-! ## Core Initializer & Link Model Types -/

inductive InitPhase where
  | all      -- initialize_*
  | runtime  -- runtime_initialize_*
  | «meta»   -- meta_initialize_*
  | builtin  -- builtin_initialize_*
  deriving DecidableEq, Repr, BEq, Inhabited

def initPhaseOfSymbol (sym : String) : Option InitPhase :=
  if sym.startsWith "runtime_initialize_" && sym.length > "runtime_initialize_".length then
    some .runtime
  else if sym.startsWith "meta_initialize_" && sym.length > "meta_initialize_".length then
    some .«meta»
  else if sym.startsWith "builtin_initialize_" && sym.length > "builtin_initialize_".length then
    some .builtin
  else if sym.startsWith "initialize_" && sym.length > "initialize_".length then
    some .all
  else
    none

def isModInitSym (sym : String) : Bool :=
  (initPhaseOfSymbol sym).isSome

inductive BootstrapKind where
  | none
  | runtimeModule  -- lean_initialize_runtime_module()
  | fullLean       -- lean_initialize()
  deriving DecidableEq, Repr, BEq, Inhabited

inductive LocalEffect where
  | pureNoLocal
  | pureLocalConsts (localGlobals : List String)
  | effectfulOrUnknown (reason : String)
  deriving DecidableEq, Repr, BEq, Inhabited

/-- Verified descriptor parsed from exact generated C bytes (never a hand-authored inert flag). -/
structure InitDesc where
  sym            : String
  phase          : InitPhase
  guardVar       : Option String
  bootstrap      : BootstrapKind
  calls          : List String
  localEffect    : LocalEffect
  selfTailReturn : Bool
  sourceSha256   : String
  deriving DecidableEq, Repr, BEq, Inhabited

/-- Result of parsing a single generated C translation unit with `lean435-init-c-parser/3`. -/
structure ParsedCUnit where
  unitName              : String
  sourceSha256          : String
  hasForbiddenCtorOrAsm : Bool
  forbiddenReason       : String
  inits                 : List InitDesc
  definedLocalGlobals   : List String
  parserVersion         : String := currentParserVersion
  deriving DecidableEq, Repr, BEq, Inhabited

inductive SymBinding where
  | strong  -- T/D/B/R/S/G/A
  | weak    -- W/V
  | common  -- C (tentative common definition)
  deriving DecidableEq, Repr, BEq, Inhabited

def SymBinding.toTag : SymBinding → String
  | .strong => "S"
  | .weak => "W"
  | .common => "C"

def SymBinding.ofTag? : String → Option SymBinding
  | "S" => some .strong
  | "W" => some .weak
  | "C" => some .common
  | _ => none

inductive ArchiveLinkMode where
  | singlePass
  | startEndGroup
  | wholeArchive
  | forceLoad
  | ltoBitcode
  deriving DecidableEq, Repr, BEq, Inhabited

def ArchiveLinkMode.toTag : ArchiveLinkMode → String
  | .singlePass => "single_pass"
  | .startEndGroup => "start_end_group"
  | .wholeArchive => "whole_archive"
  | .forceLoad => "force_load"
  | .ltoBitcode => "lto_bitcode"

def ArchiveLinkMode.ofTag? : String → Option ArchiveLinkMode
  | "single_pass" => some .singlePass
  | "start_end_group" => some .startEndGroup
  | "whole_archive" => some .wholeArchive
  | "force_load" => some .forceLoad
  | "lto_bitcode" => some .ltoBitcode
  | _ => none

def groupRankOfTag : String → Option Nat
  | "app" => some 0
  | "closure" => some 1
  | "fw" => some 2
  | "Std" => some 3
  | "Init" => some 4
  | "leanrt" => some 5
  | _ => none

/-- Explicit command-line link order key.
    When `linkPos` is provided, it takes precedence over fallback `groupRank`
    (`app=0, closure=1, fw=2, Std=3, Init=4, leanrt=5`). -/
structure ObjLinkKey where
  tag        : String
  linkPos    : Option Nat := none
  groupRank  : Nat
  archiveIdx : Nat
  memberIdx  : Nat
  memberName : String
  deriving DecidableEq, Repr, BEq, Inhabited

def ObjLinkKey.keyId (k : ObjLinkKey) : String :=
  s!"{k.tag}@{k.archiveIdx}#{k.memberIdx}:{k.memberName}"

def ObjLinkKey.lt (a b : ObjLinkKey) : Bool :=
  match a.linkPos, b.linkPos with
  | some pa, some pb =>
    if pa != pb then pa < pb
    else if a.archiveIdx != b.archiveIdx then a.archiveIdx < b.archiveIdx
    else if a.memberIdx != b.memberIdx then a.memberIdx < b.memberIdx
    else a.memberName < b.memberName
  | some _, none => true
  | none, some _ => false
  | none, none =>
    if a.groupRank != b.groupRank then a.groupRank < b.groupRank
    else if a.archiveIdx != b.archiveIdx then a.archiveIdx < b.archiveIdx
    else if a.memberIdx != b.memberIdx then a.memberIdx < b.memberIdx
    else a.memberName < b.memberName

structure SymDef where
  name    : String
  binding : SymBinding
  deriving DecidableEq, Repr, BEq, Inhabited

/-! ## Pure Total Derivation of Observed Compile Recipe & Section Audit

External JSON MUST NEVER supply trusted `c_mode_verified` or `section_audit_verified`
booleans. Instead, trusted IO adapters collect raw observed compiler flags, depfile header
paths/hashes, and object section names/formats, and the pure total functions below derive
`VerifiedMemberReceipt` from those raw observations. The IO producer is an explicit
trust boundary: validating external JSON with the same shape does not establish an
actual compile, section inspection, or C-to-object correspondence. -/

def isHexLowerChar (c : Char) : Bool :=
  ('0' ≤ c && c ≤ '9') || ('a' ≤ c && c ≤ 'f')

def isValidSha256Hex (s : String) : Bool :=
  s.length == 64 && s.toList.all isHexLowerChar

def isCIdentStartChar (c : Char) : Bool :=
  ('A' ≤ c && c ≤ 'Z') || ('a' ≤ c && c ≤ 'z') || c == '_'

def isCIdentContChar (c : Char) : Bool :=
  isCIdentStartChar c || ('0' ≤ c && c ≤ '9')

def isValidCIdent (s : String) : Bool :=
  match s.toList with
  | [] => false
  | c :: cs => isCIdentStartChar c && cs.all isCIdentContChar

/-- Raw observed compilation facts for one generated `.c -> .o` artifact. -/
structure ObservedCompileRecipe where
  compilerRealPath       : String
  compilerSha256         : String
  cflags                 : List String
  depHeaders             : List (String × String)  -- (canonicalHeaderPath, sha256)
  pinnedLeanHeaderPath   : String
  pinnedLeanHeaderSha256 : String
  allowedHeaderPrefixes  : List String
  cleanEnvKeyDigest      : String
  cSha256                : String
  objSha256              : String
  parserVersion          : String
  deriving DecidableEq, Repr, BEq, Inhabited

/-- Raw observed section inspection for one object file (ELF / Mach-O / Wasm). -/
structure ObservedSectionAudit where
  objFormat       : String       -- "elf64-rel" | "wasm32-obj" | "macho-obj"
  sections        : List String  -- exact section names observed in the object
  auditToolPath   : String
  auditToolSha256 : String
  objSha256       : String
  deriving DecidableEq, Repr, BEq, Inhabited

/-- Strictly allowlisted benign preprocessor defines permitted in verified C compiles. -/
def allowedBenignDefineFlags : List String :=
  ["-DNDEBUG", "-DLEAN_EMSCRIPTEN"]

def hasExplicitCModeFlag : List String → Bool
  | [] => false
  | "-x" :: "c" :: _ => true
  | "-xc" :: _ => true
  | _ :: rest => hasExplicitCModeFlag rest

def isDisallowedCompilerFlag : List String → Option String
  | [] => none
  | f :: rest =>
    if f == "-x" then
      match rest with
      | "c" :: rest2 => isDisallowedCompilerFlag rest2
      | other :: _ => some s!"disallowed_language_mode:-x {other}"
      | [] => some "dangling_-x_flag"
    else if f.startsWith "-x" && f != "-xc" then
      some s!"disallowed_language_mode:{f}"
    else if f == "-D" || f == "-U" || f == "-include" || f == "-imacros" ||
            f == "-isystem" || f == "-specs" || f == "-Xclang" || f == "--config" ||
            f == "-fplugin" then
      some s!"disallowed_injection_flag:{f}"
    else if (f.startsWith "-D" && !allowedBenignDefineFlags.contains f) ||
            f.startsWith "-U" || f.startsWith "-include" || f.startsWith "-imacros" ||
            f.startsWith "-fplugin=" || f.startsWith "-specs=" || f.startsWith "--config=" ||
            f.startsWith "@" then
      some s!"disallowed_injection_flag:{f}"
    else if f == "-flto" || f.startsWith "-flto=" then
      some s!"disallowed_lto_flag:{f}"
    else
      isDisallowedCompilerFlag rest

def isCppDriverName (path : String) : Bool :=
  let base := (path.splitOn "/").reverse.headD path
  base.endsWith "++" || base.endsWith "cpp"

def pathWithinAllowedPrefixes (prefixes : List String) (path : String) : Bool :=
  if prefixes.isEmpty then true
  else prefixes.any (fun pfx => !pfx.isEmpty && path.startsWith pfx)

/-- Derive C-mode and pinned header/flag integrity strictly from observed compile facts. -/
def deriveCModeVerified (r : ObservedCompileRecipe) : Except String Unit :=
  if r.parserVersion != currentParserVersion then
    .error s!"compile_recipe_parser_version_mismatch:{r.parserVersion}"
  else if r.compilerRealPath.isEmpty || isCppDriverName r.compilerRealPath then
    .error s!"compile_recipe_cpp_or_empty_driver:{r.compilerRealPath}"
  else if !isValidSha256Hex r.compilerSha256 then
    .error "compile_recipe_invalid_compiler_sha256"
  else if !isValidSha256Hex r.cSha256 then
    .error "compile_recipe_invalid_c_sha256"
  else if !isValidSha256Hex r.objSha256 then
    .error "compile_recipe_invalid_obj_sha256"
  else if !isValidSha256Hex r.cleanEnvKeyDigest then
    .error "compile_recipe_invalid_clean_env_digest"
  else if r.pinnedLeanHeaderPath.isEmpty || !isValidSha256Hex r.pinnedLeanHeaderSha256 then
    .error "compile_recipe_invalid_pinned_lean_header"
  else if !hasExplicitCModeFlag r.cflags then
    .error "compile_recipe_missing_explicit_x_c"
  else
    match isDisallowedCompilerFlag r.cflags with
    | some bad => .error bad
    | none =>
      if r.depHeaders.isEmpty then
        .error "compile_recipe_empty_dep_headers"
      else if !(r.depHeaders.all fun (hp, hh) =>
          !hp.isEmpty && isValidSha256Hex hh && pathWithinAllowedPrefixes r.allowedHeaderPrefixes hp) then
        .error "compile_recipe_unadmitted_or_invalid_dep_header"
      else if !(r.depHeaders.contains (r.pinnedLeanHeaderPath, r.pinnedLeanHeaderSha256)) then
        .error "compile_recipe_missing_pinned_lean_header_in_depfile"
      else
        .ok ()

def isForbiddenInitSectionName (sec : String) : Bool :=
  sec == ".init_array" || sec.startsWith ".init_array." ||
  sec == ".preinit_array" || sec.startsWith ".preinit_array." ||
  sec == ".ctors" || sec.startsWith ".ctors." ||
  sec == ".fini_array" || sec.startsWith ".fini_array." ||
  sec == ".dtors" || sec.startsWith ".dtors." ||
  sec == "__mod_init_func" || sec == "__DATA,__mod_init_func" ||
  sec == "__DATA_CONST,__mod_init_func" || sec == "__mod_term_func" ||
  sec == "start" || sec == "wasm.start"

def isSupportedAuditObjFormat (fmt : String) : Bool :=
  fmt == "elf64-rel" || fmt == "elf32-rel" || fmt == "wasm32-obj" || fmt == "macho-obj"

/-- Derive section-audit integrity strictly from raw observed object sections and tool hashes. -/
def deriveSectionAuditVerified (a : ObservedSectionAudit) : Except String Unit :=
  if !isSupportedAuditObjFormat a.objFormat then
    .error s!"section_audit_unsupported_format:{a.objFormat}"
  else if a.auditToolPath.isEmpty || !isValidSha256Hex a.auditToolSha256 then
    .error "section_audit_invalid_tool_identity"
  else if !isValidSha256Hex a.objSha256 then
    .error "section_audit_invalid_obj_sha256"
  else if a.sections.isEmpty then
    .error "section_audit_empty_sections"
  else
    match a.sections.find? isForbiddenInitSectionName with
    | some badSec => .error s!"section_audit_forbidden_init_section:{badSec}"
    | none => .ok ()

/-- Digest fields and consistency facts for trusted receipt inputs. Constructing this
record alone does not attest compilation or C-to-object correspondence. -/
structure VerifiedMemberReceipt where
  objSha256            : String
  cSha256              : String
  parserVersion        : String
  compileRecipeSha256  : String
  leanHeaderSha256     : String
  sectionAuditSha256   : String
  cleanEnvKeyDigest    : String
  hasInitArray         : Bool
  cModeVerified        : Bool
  sectionAuditVerified : Bool
  deriving DecidableEq, Repr, BEq, Inhabited

def encodeCompileRecipeDigestInput (r : ObservedCompileRecipe) : String :=
  let hdrs := r.depHeaders.map (fun (p, h) => p ++ "=" ++ h)
  "lakeport-compile-recipe/1\n" ++
    r.compilerRealPath ++ "\n" ++ r.compilerSha256 ++ "\n" ++
    ("\x1f".intercalate r.cflags) ++ "\n" ++
    r.pinnedLeanHeaderPath ++ "\n" ++ r.pinnedLeanHeaderSha256 ++ "\n" ++
    r.cleanEnvKeyDigest ++ "\n" ++ r.cSha256 ++ "\n" ++ r.objSha256 ++ "\n" ++
    r.parserVersion ++ "\n" ++ ("\n".intercalate hdrs)

def encodeSectionAuditDigestInput (a : ObservedSectionAudit) : String :=
  "lakeport-section-audit/1\n" ++
    a.objFormat ++ "\n" ++ a.auditToolPath ++ "\n" ++ a.auditToolSha256 ++ "\n" ++
    a.objSha256 ++ "\n" ++ ("\n".intercalate a.sections)

/-- Validate reported recipe/section facts and derive their digest fields. This pure
function cannot observe compilation, filesystem headers, or object inspection. The IO
producer must independently establish those facts and their C-to-object correspondence.
It does not accept raw external verification booleans in place of the reported inputs. -/
def buildVerifiedMemberReceipt (hashFn : String → String)
    (recipe : ObservedCompileRecipe) (audit : ObservedSectionAudit) :
    Except String VerifiedMemberReceipt := do
  deriveCModeVerified recipe
  deriveSectionAuditVerified audit
  if recipe.objSha256 != audit.objSha256 then
    throw "receipt_recipe_audit_obj_sha_mismatch"
  let recipeSha := hashFn (encodeCompileRecipeDigestInput recipe)
  let auditSha := hashFn (encodeSectionAuditDigestInput audit)
  if !isValidSha256Hex recipeSha || !isValidSha256Hex auditSha then
    throw "receipt_hash_fn_invalid_digest"
  return {
    objSha256 := recipe.objSha256
    cSha256 := recipe.cSha256
    parserVersion := recipe.parserVersion
    compileRecipeSha256 := recipeSha
    leanHeaderSha256 := recipe.pinnedLeanHeaderSha256
    sectionAuditSha256 := auditSha
    cleanEnvKeyDigest := recipe.cleanEnvKeyDigest
    hasInitArray := false
    cModeVerified := true
    sectionAuditVerified := true
  }

/-- Unified content-addressed cache key identity (composition with clean-env isolation).
    Separates stable verified-empty `cleanHomeId` from per-invocation scratch `TMPDIR`
    and keys archives by content `(linkPos, tag, archiveSha256, mode)` rather than
    volatile temp archive paths. -/
structure CleanEnvCacheIdentity where
  symgraphSchemaVersion : String := symGraphSchemaV4
  descSchemaVersion     : String := initDescSchemaV1
  stubSchemaVersion     : String := stubReceiptSchemaV3
  cleanHomeId           : String := defaultCleanHomeId
  compilerDriverId      : String
  leanHeaderSha256      : String
  deriving DecidableEq, Repr, BEq, Inhabited

/-- Complete object-member record consumed by the shared VD-NFIE planner. -/
structure ObjRecord where
  linkKey         : ObjLinkKey
  defs            : List SymDef
  undefs          : List String
  weakUndefs      : List String := []
  hasInitArray    : Bool := false
  objSha256       : String := ""
  parsedUnit      : Option ParsedCUnit := none
  verifiedReceipt : Option VerifiedMemberReceipt := none
  wholeArchive    : Bool := false
  ltoBitcode      : Bool := false
  deriving DecidableEq, Repr, BEq, Inhabited

inductive InitStep where
  | call (sym : String)
  | runtimeBootstrap
  | fullLeanBootstrap
  deriving DecidableEq, Repr, BEq, Inhabited

def descToSteps (d : InitDesc) : List InitStep :=
  let bootSteps : List InitStep :=
    match d.bootstrap with
    | .none => []
    | .runtimeModule => [.runtimeBootstrap]
    | .fullLean => [.fullLeanBootstrap]
  bootSteps ++ d.calls.map InitStep.call

structure StubEntry where
  sym     : String
  guarded : Bool
  steps   : List InitStep  -- exact ordered direct calls + exact-position runtimeBootstrap
  isNoop  : Bool
  deriving DecidableEq, Repr, BEq, Inhabited

inductive FallbackReason where
  | manualDisableEnv
  | missingSemanticDescriptor
  | missingOrUnverifiedCompileReceipt (detail : String)
  | descriptorNmMismatch (detail : String)
  | ambiguousDuplicateInitProvider (sym : String)
  | ambiguousNonInitProvider (sym : String) (providers : List String)
  | unsupportedLtoBitcodeBridge (member : String)
  | noPrunableInertInit (detail : String)
  | unsupportedTargetBridge (target : String)
  deriving DecidableEq, Repr, BEq, Inhabited

def FallbackReason.code : FallbackReason → String
  | .manualDisableEnv => "manual_disable_env"
  | .missingSemanticDescriptor => "missing_semantic_descriptor"
  | .missingOrUnverifiedCompileReceipt _ => "missing_or_unverified_compile_receipt"
  | .descriptorNmMismatch _ => "descriptor_nm_mismatch"
  | .ambiguousDuplicateInitProvider _ => "ambiguous_duplicate_init_provider"
  | .ambiguousNonInitProvider _ _ => "ambiguous_non_init_provider"
  | .unsupportedLtoBitcodeBridge _ => "unsupported_lto_bitcode_bridge"
  | .noPrunableInertInit _ => "no_prunable_inert_init"
  | .unsupportedTargetBridge _ => "unsupported_target_bridge"

def FallbackReason.detail : FallbackReason → String
  | .manualDisableEnv => "LAKEPORT_NO_INIT_TREESHAKE=1 selected compiled Lean reference"
  | .missingSemanticDescriptor => "no verified C/IR initializer descriptors available; selected compiled Lean reference"
  | .missingOrUnverifiedCompileReceipt d => d
  | .descriptorNmMismatch d => d
  | .ambiguousDuplicateInitProvider s => s!"initializer '{s}' defined by multiple archive members"
  | .ambiguousNonInitProvider s ps => s!"symbol '{s}' has multiple archive providers: " ++ (", ".intercalate ps)
  | .unsupportedLtoBitcodeBridge m => s!"LTO bitcode member lacks verified bridge: {m}"
  | .noPrunableInertInit d => d
  | .unsupportedTargetBridge t => s!"target lacks shared CLI-verified initializer bridge: {t}"

inductive RejectReason where
  | duplicateObjectKey (key : String)
  | invalidObjectTag (tag : String)
  | invalidInitCIdent (sym : String)
  | malformedSymGraph (detail : String)
  deriving DecidableEq, Repr, BEq, Inhabited

def RejectReason.code : RejectReason → String
  | .duplicateObjectKey _ => "duplicate_object_key"
  | .invalidObjectTag _ => "invalid_object_tag"
  | .invalidInitCIdent _ => "invalid_init_c_ident"
  | .malformedSymGraph _ => "malformed_symgraph"

def RejectReason.detail : RejectReason → String
  | .duplicateObjectKey k => s!"duplicate object key '{k}'"
  | .invalidObjectTag t => s!"unknown object tag '{t}'"
  | .invalidInitCIdent s => s!"invalid initializer C identifier '{s}'"
  | .malformedSymGraph d => d

structure AdmittedPrunedPlan where
  plannerVersion        : String
  parserVersion         : String
  descManifestSha256    : String
  liveObjs              : List String
  promotedEffectfulObjs : List String
  prunedInertObjs       : List String
  transitivelyInert     : List String
  inertNeedsRtBoot      : List String
  stubs                 : List StubEntry
  cSource               : String
  deriving DecidableEq, Repr, BEq, Inhabited

/-- Production admission result: missing/unverifiable evidence or multi-provider archive
    ambiguity selects `fallbackReference`, never silently emits unverified stubs. -/
inductive InitTreeshakeDecision where
  | admittedPruned (plan : AdmittedPrunedPlan)
  | fallbackReference (reason : FallbackReason)
  | rejected (reason : RejectReason)
  deriving DecidableEq, Repr, BEq, Inhabited

def InitTreeshakeDecision.kindStr : InitTreeshakeDecision → String
  | .admittedPruned _ => "admitted_pruned"
  | .fallbackReference _ => "fallback_reference"
  | .rejected _ => "rejected"

/-! ## Pure Operational Multi-Root Trace Semantics -/

inductive TraceEvent where
  | runtimeBootstrap
  | fullLeanBootstrap
  | effect (label : String)
  | unknownExternal (sym : String)
  | diverge (sym : String)
  deriving DecidableEq, Repr, BEq, Inhabited

structure SemanticInitNode where
  sym         : String
  guarded     : Bool
  steps       : List InitStep
  localEvents : List String
  errorCode   : Option Nat
  deriving DecidableEq, Repr, BEq, Inhabited

structure ExecState where
  visited      : List String
  bootstrapped : Bool
  traceRev     : List TraceEvent
  deriving DecidableEq, Repr, BEq, Inhabited

def ExecState.empty : ExecState :=
  { visited := [], bootstrapped := false, traceRev := [] }

abbrev InitProgram := String → Option SemanticInitNode

def noDiverge (traceRev : List TraceEvent) : Prop :=
  ∀ sym, TraceEvent.diverge sym ∉ traceRev

def evalSteps (evalOne : String → ExecState → ExecState × Option Nat)
    : List InitStep → ExecState → ExecState × Option Nat
  | [], st => (st, none)
  | .runtimeBootstrap :: rest, st =>
    let st1 :=
      if st.bootstrapped then st
      else { st with bootstrapped := true, traceRev := .runtimeBootstrap :: st.traceRev }
    evalSteps evalOne rest st1
  | .fullLeanBootstrap :: rest, st =>
    evalSteps evalOne rest { st with traceRev := .fullLeanBootstrap :: st.traceRev }
  | .call c :: rest, st =>
    let (st1, err?) := evalOne c st
    match err? with
    | some e => (st1, some e)
    | none => evalSteps evalOne rest st1

def evalInitFuel (prog : InitProgram) : Nat → String → ExecState → ExecState × Option Nat
  | 0, sym, st => ({ st with traceRev := .diverge sym :: st.traceRev }, some 0)
  | fuel + 1, sym, st =>
    match prog sym with
    | none => ({ st with traceRev := .unknownExternal sym :: st.traceRev }, none)
    | some node =>
      if node.guarded && st.visited.contains sym then
        (st, none)
      else
        let st1 := if node.guarded then { st with visited := sym :: st.visited } else st
        let (st2, err?) := evalSteps (evalInitFuel prog fuel) node.steps st1
        match err? with
        | some e => (st2, some e)
        | none =>
          let st3 := node.localEvents.foldl
            (fun s ev => { s with traceRev := .effect ev :: s.traceRev }) st2
          (st3, node.errorCode)

def evalInitSeqFuel (prog : InitProgram) (fuel : Nat)
    : List String → ExecState → ExecState × List (Option Nat)
  | [], st => (st, [])
  | r :: rest, st =>
    let (st1, err?) := evalInitFuel prog fuel r st
    let (st2, errs) := evalInitSeqFuel prog fuel rest st1
    (st2, err? :: errs)

def applyStubsToProgram (refProg : InitProgram) (stubs : List StubEntry) : InitProgram :=
  fun sym =>
    match stubs.find? (fun s => s.sym == sym) with
    | none => refProg sym
    | some st =>
      some { sym := st.sym, guarded := st.guarded, steps := st.steps, localEvents := [], errorCode := none }

def applyDecision (refProg : InitProgram) : InitTreeshakeDecision → InitProgram
  | .admittedPruned plan => applyStubsToProgram refProg plan.stubs
  | .fallbackReference _ => refProg
  | .rejected _ => refProg

theorem applyDecision_fallback_exact (refProg : InitProgram) (r : FallbackReason) :
    applyDecision refProg (.fallbackReference r) = refProg := rfl

theorem applyDecision_rejected_exact (refProg : InitProgram) (r : RejectReason) :
    applyDecision refProg (.rejected r) = refProg := rfl

/-! ## Actual Executed Non-Flattening Step Filter -/

/-- Exact step filter executed by `InitSemanticPlanner` to construct every non-flattening
    stub body. Elides transitively-inert direct calls while inserting an idempotent
    `.runtimeBootstrap` step at the EXACT first inline call boundary (including terminal
    boundary after the last retained call) where `hasBoot = false` and either the node
    itself or an elided inert callee requires runtime bootstrap. -/
def filterStubSteps (inertSet inertNeedsRt : List String)
    (hasBoot : Bool) : List InitStep → List InitStep
  | [] => []
  | .runtimeBootstrap :: rest =>
    if hasBoot then
      filterStubSteps inertSet inertNeedsRt true rest
    else
      .runtimeBootstrap :: filterStubSteps inertSet inertNeedsRt true rest
  | .fullLeanBootstrap :: rest =>
    .fullLeanBootstrap :: filterStubSteps inertSet inertNeedsRt hasBoot rest
  | .call c :: rest =>
    if inertSet.contains c then
      if inertNeedsRt.contains c && !hasBoot then
        .runtimeBootstrap :: filterStubSteps inertSet inertNeedsRt true rest
      else
        filterStubSteps inertSet inertNeedsRt hasBoot rest
    else
      .call c :: filterStubSteps inertSet inertNeedsRt hasBoot rest

/-! ## Simulation Invariant, Active-Frame Closure & Mechanized Trace-Equivalence Proofs -/

def SemanticallyLocallyInert (node : SemanticInitNode) : Prop :=
  node.guarded = true ∧
  InitStep.fullLeanBootstrap ∉ node.steps ∧
  node.localEvents = [] ∧
  node.errorCode = none

/-- Symmetric simulation relation from v3 draft. -/
def SimState (inertSet inertNeedsRt : List String) (stRef stPruned : ExecState) : Prop :=
  stPruned.traceRev = stRef.traceRev ∧
  stPruned.bootstrapped = stRef.bootstrapped ∧
  (∀ s, s ∉ inertSet → stPruned.visited.contains s = stRef.visited.contains s) ∧
  (∀ s, s ∈ inertNeedsRt → stRef.visited.contains s = true → stRef.bootstrapped = true) ∧
  (∀ s, s ∈ inertNeedsRt → stPruned.visited.contains s = true → stPruned.bootstrapped = true)

/-- Active-call-frame-adequate closure invariant on the reference state:
    Whenever `st.bootstrapped = false`, every already-visited inert node that is NOT
    currently active on the call stack `active` has already completed all of its steps,
    so it cannot contain `.runtimeBootstrap` and all of its callees are already visited. -/
def BootClosed (refProg : InitProgram) (inertSet active : List String) (st : ExecState) : Prop :=
  st.bootstrapped = false →
    ∀ u, u ∈ inertSet → st.visited.contains u = true → u ∉ active →
      ∃ n, refProg u = some n ∧
        InitStep.runtimeBootstrap ∉ n.steps ∧
        (∀ c, InitStep.call c ∈ n.steps → st.visited.contains c = true)

/-- Strengthened top-level simulation relation pairing `SimState` with `BootClosed []`. -/
def SimStateStrong (refProg : InitProgram) (inertSet inertNeedsRt : List String)
    (stRef stPruned : ExecState) : Prop :=
  SimState inertSet inertNeedsRt stRef stPruned ∧
  BootClosed refProg inertSet [] stRef

theorem simState_empty (inertSet inertNeedsRt : List String) :
    SimState inertSet inertNeedsRt ExecState.empty ExecState.empty := by
  refine ⟨rfl, rfl, ?_, ?_, ?_⟩
  · intro _ _; rfl
  · intro _ _ h; cases h
  · intro _ _ h; cases h

theorem bootClosed_empty (refProg : InitProgram) (inertSet active : List String) :
    BootClosed refProg inertSet active ExecState.empty := by
  intro _ _ _ h; cases h

theorem simStateStrong_empty (refProg : InitProgram) (inertSet inertNeedsRt : List String) :
    SimStateStrong refProg inertSet inertNeedsRt ExecState.empty ExecState.empty :=
  ⟨simState_empty inertSet inertNeedsRt, bootClosed_empty refProg inertSet []⟩

/-- Inductive reachability of `.runtimeBootstrap` inside the closed inert subgraph. -/
inductive InertBootReachable (refProg : InitProgram) (inertSet : List String) : String → Prop where
  | direct {s : String} {n : SemanticInitNode}
      (hin : s ∈ inertSet)
      (hnode : refProg s = some n)
      (hboot : InitStep.runtimeBootstrap ∈ n.steps) :
      InertBootReachable refProg inertSet s
  | step {s c : String} {n : SemanticInitNode}
      (hin : s ∈ inertSet)
      (hnode : refProg s = some n)
      (hcall : InitStep.call c ∈ n.steps)
      (hnext : InertBootReachable refProg inertSet c) :
      InertBootReachable refProg inertSet s

/-- A call target is admissible under selective stubbing when it is either non-inert
    (live/external) or explicitly covered by a verified stub in `plan.stubs`.
    Every call made by live objects or generated stubs in VD-NFIE satisfies this
    predicate (live objects seed `stub_work` with all referenced dead inits, and
    `filterStubSteps` elides all calls into `plan.transitivelyInert`).
    Note: calling an *unstubbed* transitively-inert internal node directly as a top-level
    root with bounded fuel `k` can diverge in `prunedProg` when `refProg` cached it
    via an earlier stubbed caller (concrete 5-node counterexample: `A -> C -> C1 -> C2`,
    `A -> B -> B1 -> C`, `A` stubbed, `B` unstubbed, `k = 4`, `roots = [A, B]`). -/
def AdmissibleCallTarget (plan : AdmittedPrunedPlan) (sym : String) : Prop :=
  sym ∈ plan.transitivelyInert → (plan.stubs.find? (fun s => s.sym == sym)).isSome = true

/-- Structural soundness contract relating an admitted VD-NFIE plan to `refProg`.
    Every clause here is established by the planner's `verifyComputedPlan` certificate
    together with the honest C-to-model bridge (`ProgramMatchesVerifiedObjs`) for
    positively verified pure `InitDesc`s — NEVER assuming `PrunePreservesObservableTraceSpec`. -/
structure PlanMatchesProgram (refProg : InitProgram) (plan : AdmittedPrunedPlan) : Prop where
  inertClosed :
    ∀ s, s ∈ plan.transitivelyInert →
      ∃ n, refProg s = some n ∧
        SemanticallyLocallyInert n ∧
        (∀ c, InitStep.call c ∈ n.steps → c ∈ plan.transitivelyInert)
  inertNeedsRtSubset :
    ∀ s, s ∈ plan.inertNeedsRtBoot → s ∈ plan.transitivelyInert
  inertNeedsRtReachable :
    ∀ s, s ∈ plan.inertNeedsRtBoot → InertBootReachable refProg plan.transitivelyInert s
  inertNoRtClosed :
    ∀ s n, s ∈ plan.transitivelyInert → s ∉ plan.inertNeedsRtBoot →
      refProg s = some n →
      InitStep.runtimeBootstrap ∉ n.steps ∧
      (∀ c, InitStep.call c ∈ n.steps → c ∉ plan.inertNeedsRtBoot)
  stubsSound :
    ∀ sym st, plan.stubs.find? (fun s => s.sym == sym) = some st →
      st.sym = sym ∧
      st.guarded = true ∧
      ∃ n, refProg sym = some n ∧
        SemanticallyLocallyInert n ∧
        st.steps = filterStubSteps plan.transitivelyInert plan.inertNeedsRtBoot false n.steps
  unstubbedCallsAdmissible :
    ∀ sym n c,
      plan.stubs.find? (fun s => s.sym == sym) = none →
      sym ∉ plan.transitivelyInert →
      refProg sym = some n →
      InitStep.call c ∈ n.steps →
      AdmissibleCallTarget plan c

/-- Top-level multi-root trace-equivalence obligation from `ExecState.empty` (v3 signature). -/
def PrunePreservesObservableTraceSpec
    (refProg : InitProgram) (plan : AdmittedPrunedPlan) : Prop :=
  ∀ (k : Nat) (roots : List String),
    let refOut := evalInitSeqFuel refProg k roots ExecState.empty
    noDiverge refOut.1.traceRev →
    let prunedOut := evalInitSeqFuel (applyDecision refProg (.admittedPruned plan)) k roots ExecState.empty
    prunedOut.1.traceRev = refOut.1.traceRev ∧
    prunedOut.1.bootstrapped = refOut.1.bootstrapped ∧
    prunedOut.2 = refOut.2

/-- Top-level multi-root trace-equivalence obligation for admissible roots (all live or
    stubbed entry points callable from the linked binary). -/
def PrunePreservesAdmissibleObservableTraceSpec
    (refProg : InitProgram) (plan : AdmittedPrunedPlan) : Prop :=
  ∀ (k : Nat) (roots : List String),
    (∀ r, r ∈ roots → AdmissibleCallTarget plan r) →
    let refOut := evalInitSeqFuel refProg k roots ExecState.empty
    noDiverge refOut.1.traceRev →
    let prunedOut := evalInitSeqFuel (applyDecision refProg (.admittedPruned plan)) k roots ExecState.empty
    prunedOut.1.traceRev = refOut.1.traceRev ∧
    prunedOut.1.bootstrapped = refOut.1.bootstrapped ∧
    prunedOut.2 = refOut.2

/-- Inductive step obligation over `SimStateStrong` for admissible call targets. -/
def PrunePreservesSimInvariantStrong
    (refProg : InitProgram) (plan : AdmittedPrunedPlan) : Prop :=
  ∀ (k : Nat) (root : String) (stRef stPruned : ExecState),
    AdmissibleCallTarget plan root →
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned →
    let refOut := evalInitFuel refProg k root stRef
    noDiverge refOut.1.traceRev →
    let prunedOut := evalInitFuel (applyDecision refProg (.admittedPruned plan)) k root stPruned
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot refOut.1 prunedOut.1 ∧
    prunedOut.2 = refOut.2

/-! ### Elementary Helper Lemmas -/

private theorem mem_of_contains_true {xs : List String} {s : String}
    (h : xs.contains s = true) : s ∈ xs :=
  List.contains_iff_mem.mp h

private theorem contains_true_of_mem {xs : List String} {s : String}
    (h : s ∈ xs) : xs.contains s = true :=
  List.contains_iff_mem.mpr h

private theorem contains_false_of_not_mem {xs : List String} {s : String}
    (h : s ∉ xs) : xs.contains s = false := by
  cases hc : xs.contains s with
  | false => rfl
  | true => exact absurd (mem_of_contains_true hc) h

private theorem contains_cons_self (a : String) (xs : List String) :
    (a :: xs).contains a = true :=
  contains_true_of_mem (List.Mem.head _)

private theorem contains_cons_of_ne {a b : String} (xs : List String) (hne : b ≠ a) :
    (a :: xs).contains b = xs.contains b := by
  rw [List.contains_cons]
  have hb : (b == a) = false := by
    cases h : (b == a) with
    | false => rfl
    | true => exact absurd (beq_iff_eq.mp h) hne
  rw [hb]
  rfl

private theorem contains_cons_of_contains {a b : String} {xs : List String}
    (h : xs.contains b = true) : (a :: xs).contains b = true :=
  contains_true_of_mem (List.Mem.tail a (mem_of_contains_true h))

private theorem foldl_localEvents_trace_mono (evs : List String) (st : ExecState) (e : TraceEvent)
    (he : e ∈ st.traceRev) :
    e ∈ (evs.foldl (fun s ev => { s with traceRev := .effect ev :: s.traceRev }) st).traceRev := by
  induction evs generalizing st with
  | nil => exact he
  | cons ev rest ih =>
    exact ih { st with traceRev := .effect ev :: st.traceRev } (List.Mem.tail _ he)

private theorem foldl_localEvents_visited (evs : List String) (st : ExecState) :
    (evs.foldl (fun s ev => { s with traceRev := .effect ev :: s.traceRev }) st).visited = st.visited := by
  induction evs generalizing st with
  | nil => rfl
  | cons ev rest ih => exact ih { st with traceRev := .effect ev :: st.traceRev }

private theorem foldl_localEvents_bootstrapped (evs : List String) (st : ExecState) :
    (evs.foldl (fun s ev => { s with traceRev := .effect ev :: s.traceRev }) st).bootstrapped = st.bootstrapped := by
  induction evs generalizing st with
  | nil => rfl
  | cons ev rest ih => exact ih { st with traceRev := .effect ev :: st.traceRev }

private theorem foldl_localEvents_trace_eq (evs : List String) (st1 st2 : ExecState)
    (ht : st1.traceRev = st2.traceRev) :
    (evs.foldl (fun s ev => { s with traceRev := .effect ev :: s.traceRev }) st1).traceRev =
    (evs.foldl (fun s ev => { s with traceRev := .effect ev :: s.traceRev }) st2).traceRev := by
  induction evs generalizing st1 st2 with
  | nil => exact ht
  | cons ev rest ih =>
    exact ih { st1 with traceRev := .effect ev :: st1.traceRev }
             { st2 with traceRev := .effect ev :: st2.traceRev }
             (congrArg (TraceEvent.effect ev :: ·) ht)

/-! ### Trace, Visited & Bootstrap Monotonicity -/

private theorem evalSteps_trace_mono {evalOne : String → ExecState → ExecState × Option Nat}
    (hOne : ∀ sym st e, e ∈ st.traceRev → e ∈ (evalOne sym st).1.traceRev)
    (steps : List InitStep) (st : ExecState) (e : TraceEvent) (he : e ∈ st.traceRev) :
    e ∈ (evalSteps evalOne steps st).1.traceRev := by
  induction steps generalizing st with
  | nil => exact he
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap =>
      simp only [evalSteps]
      cases hboot : st.bootstrapped with
      | true => exact ih st he
      | false => exact ih { st with bootstrapped := true, traceRev := .runtimeBootstrap :: st.traceRev } (List.Mem.tail _ he)
    | fullLeanBootstrap =>
      simp only [evalSteps]
      exact ih { st with traceRev := .fullLeanBootstrap :: st.traceRev } (List.Mem.tail _ he)
    | call c =>
      simp only [evalSteps]
      have he1 : e ∈ (evalOne c st).1.traceRev := hOne c st e he
      cases herr : (evalOne c st).2 with
      | some err => exact he1
      | none => exact ih (evalOne c st).1 he1

theorem evalInitFuel_trace_mono (prog : InitProgram) (k : Nat) (sym : String)
    (st : ExecState) (e : TraceEvent) (he : e ∈ st.traceRev) :
    e ∈ (evalInitFuel prog k sym st).1.traceRev := by
  induction k generalizing sym st e with
  | zero => exact List.Mem.tail _ he
  | succ k ih =>
    simp only [evalInitFuel]
    cases hprog : prog sym with
    | none => exact List.Mem.tail _ he
    | some node =>
      dsimp only
      cases hguard : (node.guarded && st.visited.contains sym) with
      | true => simpa only [hguard, Bool.true_eq, ↓reduceIte] using he
      | false =>
        simp only [Bool.false_eq_true, ↓reduceIte]
        let st1 := if node.guarded then { st with visited := sym :: st.visited } else st
        have he1 : e ∈ st1.traceRev := by
          dsimp [st1]; cases node.guarded <;> exact he
        have he2 : e ∈ (evalSteps (evalInitFuel prog k) node.steps st1).1.traceRev :=
          evalSteps_trace_mono (fun s s0 ev hv => ih s s0 ev hv) node.steps st1 e he1
        cases herr : (evalSteps (evalInitFuel prog k) node.steps st1).2 with
        | some err => exact he2
        | none => exact foldl_localEvents_trace_mono node.localEvents _ e he2

theorem evalInitSeqFuel_trace_mono (prog : InitProgram) (k : Nat) (roots : List String)
    (st : ExecState) (e : TraceEvent) (he : e ∈ st.traceRev) :
    e ∈ (evalInitSeqFuel prog k roots st).1.traceRev := by
  induction roots generalizing st with
  | nil => exact he
  | cons r rest ih =>
    simp only [evalInitSeqFuel]
    exact ih (evalInitFuel prog k r st).1 (evalInitFuel_trace_mono prog k r st e he)

private theorem noDiverge_of_mono {tr1 tr2 : List TraceEvent}
    (hmono : ∀ e, e ∈ tr1 → e ∈ tr2) (hnd : noDiverge tr2) : noDiverge tr1 :=
  fun sym hmem => hnd sym (hmono (.diverge sym) hmem)

private theorem evalSteps_boot_mono {evalOne : String → ExecState → ExecState × Option Nat}
    (hOne : ∀ sym st, st.bootstrapped = true → (evalOne sym st).1.bootstrapped = true)
    (steps : List InitStep) (st : ExecState) (hb : st.bootstrapped = true) :
    (evalSteps evalOne steps st).1.bootstrapped = true := by
  induction steps generalizing st with
  | nil => exact hb
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap =>
      simp only [evalSteps, hb]
      exact ih st hb
    | fullLeanBootstrap =>
      simp only [evalSteps]
      exact ih { st with traceRev := .fullLeanBootstrap :: st.traceRev } hb
    | call c =>
      simp only [evalSteps]
      have hb1 := hOne c st hb
      cases herr : (evalOne c st).2 with
      | some _ => exact hb1
      | none => exact ih (evalOne c st).1 hb1

private theorem evalInitFuel_boot_mono (prog : InitProgram) (k : Nat) (sym : String)
    (st : ExecState) (hb : st.bootstrapped = true) :
    (evalInitFuel prog k sym st).1.bootstrapped = true := by
  induction k generalizing sym st with
  | zero => exact hb
  | succ k ih =>
    simp only [evalInitFuel]
    cases hprog : prog sym with
    | none => exact hb
    | some node =>
      dsimp only
      cases hguard : (node.guarded && st.visited.contains sym) with
      | true => simpa only [hguard, Bool.true_eq, ↓reduceIte] using hb
      | false =>
        simp only [Bool.false_eq_true, ↓reduceIte]
        let st1 := if node.guarded then { st with visited := sym :: st.visited } else st
        have hb1 : st1.bootstrapped = true := by dsimp [st1]; cases node.guarded <;> exact hb
        have hb2 : (evalSteps (evalInitFuel prog k) node.steps st1).1.bootstrapped = true :=
          evalSteps_boot_mono (fun s s0 h0 => ih s s0 h0) node.steps st1 hb1
        cases herr : (evalSteps (evalInitFuel prog k) node.steps st1).2 with
        | some _ => exact hb2
        | none =>
          rw [foldl_localEvents_bootstrapped]
          exact hb2

private theorem evalSteps_visited_mono {evalOne : String → ExecState → ExecState × Option Nat}
    (hOne : ∀ sym st x, st.visited.contains x = true → (evalOne sym st).1.visited.contains x = true)
    (steps : List InitStep) (st : ExecState) (x : String) (hx : st.visited.contains x = true) :
    (evalSteps evalOne steps st).1.visited.contains x = true := by
  induction steps generalizing st with
  | nil => exact hx
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap =>
      simp only [evalSteps]
      cases hboot : st.bootstrapped with
      | true => exact ih st hx
      | false => exact ih { st with bootstrapped := true, traceRev := .runtimeBootstrap :: st.traceRev } hx
    | fullLeanBootstrap =>
      simp only [evalSteps]
      exact ih { st with traceRev := .fullLeanBootstrap :: st.traceRev } hx
    | call c =>
      simp only [evalSteps]
      have hx1 := hOne c st x hx
      cases herr : (evalOne c st).2 with
      | some _ => exact hx1
      | none => exact ih (evalOne c st).1 hx1

private theorem evalInitFuel_visited_mono (prog : InitProgram) (k : Nat) (sym : String)
    (st : ExecState) (x : String) (hx : st.visited.contains x = true) :
    (evalInitFuel prog k sym st).1.visited.contains x = true := by
  induction k generalizing sym st x with
  | zero => exact hx
  | succ k ih =>
    simp only [evalInitFuel]
    cases hprog : prog sym with
    | none => exact hx
    | some node =>
      dsimp only
      cases hguard : (node.guarded && st.visited.contains sym) with
      | true => simpa only [hguard, Bool.true_eq, ↓reduceIte] using hx
      | false =>
        simp only [Bool.false_eq_true, ↓reduceIte]
        let st1 := if node.guarded then { st with visited := sym :: st.visited } else st
        have hx1 : st1.visited.contains x = true := by
          dsimp [st1]
          cases node.guarded with
          | false => exact hx
          | true => exact contains_cons_of_contains hx
        have hx2 := evalSteps_visited_mono (fun s s0 y hy => ih s s0 y hy) node.steps st1 x hx1
        cases herr : (evalSteps (evalInitFuel prog k) node.steps st1).2 with
        | some _ => exact hx2
        | none =>
          rw [foldl_localEvents_visited]
          exact hx2

/-! ### Lemma A & Active-Frame BootClosed Preservation for Closed Inert Subgraph -/

private structure InertPurePost (inertSet : List String) (stIn stOut : ExecState) (err? : Option Nat) : Prop where
  noErr : err? = none
  nonInertVisitedEq : ∀ x, x ∉ inertSet → stOut.visited.contains x = stIn.visited.contains x
  traceEffect :
    (stOut.bootstrapped = stIn.bootstrapped ∧ stOut.traceRev = stIn.traceRev) ∨
    (stIn.bootstrapped = false ∧ stOut.bootstrapped = true ∧ stOut.traceRev = .runtimeBootstrap :: stIn.traceRev)

private theorem inertPurePost_trans {inertSet : List String} {s0 s1 s2 : ExecState}
    (h01 : InertPurePost inertSet s0 s1 none)
    (h12 : InertPurePost inertSet s1 s2 none) :
    InertPurePost inertSet s0 s2 none := by
  refine ⟨rfl, ?_, ?_⟩
  · intro x hx
    rw [h12.nonInertVisitedEq x hx, h01.nonInertVisitedEq x hx]
  · rcases h01.traceEffect with ⟨hb1, ht1⟩ | ⟨hb0, hb1, ht1⟩
    · rcases h12.traceEffect with ⟨hb2, ht2⟩ | ⟨hb1f, hb2, ht2⟩
      · exact Or.inl ⟨hb2.trans hb1, ht2.trans ht1⟩
      · exact Or.inr ⟨hb1.symm.trans hb1f, hb2, ht2.trans (congrArg (TraceEvent.runtimeBootstrap :: ·) ht1)⟩
    · rcases h12.traceEffect with ⟨hb2, ht2⟩ | ⟨hb1f, _, _⟩
      · exact Or.inr ⟨hb0, hb2.trans hb1, ht2.trans ht1⟩
      · rw [hb1] at hb1f; cases hb1f

private theorem evalInitFuel_inert_core (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan) :
    ∀ (k : Nat) (s : String) (st : ExecState) (active : List String),
      s ∈ plan.transitivelyInert →
      noDiverge (evalInitFuel refProg k s st).1.traceRev →
      InertPurePost plan.transitivelyInert st (evalInitFuel refProg k s st).1 (evalInitFuel refProg k s st).2 ∧
      (evalInitFuel refProg k s st).1.visited.contains s = true ∧
      (BootClosed refProg plan.transitivelyInert active st →
        BootClosed refProg plan.transitivelyInert active (evalInitFuel refProg k s st).1) := by
  intro k
  induction k with
  | zero =>
    intro s st _ _ hnd
    exfalso
    exact hnd s (List.Mem.head _)
  | succ k ih =>
    intro s st active hsInert hnd
    rcases hPlan.inertClosed s hsInert with ⟨node, hNode, hLocInert, hCallsInert⟩
    rcases hLocInert with ⟨hGuarded, hNoFull, hNoLocal, hNoErr⟩
    simp only [evalInitFuel, hNode, hGuarded, Bool.true_and] at hnd ⊢
    cases hvis : st.visited.contains s with
    | true =>
      simp only [ite_true]
      exact ⟨⟨rfl, fun _ _ => rfl, Or.inl ⟨rfl, rfl⟩⟩, hvis, fun hbc => hbc⟩
    | false =>
      simp only [hvis, Bool.false_eq_true, ite_false, ite_true] at hnd ⊢
      let st1 : ExecState := { st with visited := s :: st.visited }
      have hStepsCore :
          ∀ (ss : List InitStep) (stCur : ExecState),
            (∀ stp, stp ∈ ss → stp ≠ .fullLeanBootstrap ∧ (∀ c, stp = .call c → c ∈ plan.transitivelyInert)) →
            noDiverge (evalSteps (evalInitFuel refProg k) ss stCur).1.traceRev →
            InertPurePost plan.transitivelyInert stCur (evalSteps (evalInitFuel refProg k) ss stCur).1
              (evalSteps (evalInitFuel refProg k) ss stCur).2 ∧
            (BootClosed refProg plan.transitivelyInert (s :: active) stCur →
              BootClosed refProg plan.transitivelyInert (s :: active) (evalSteps (evalInitFuel refProg k) ss stCur).1) ∧
            ((evalSteps (evalInitFuel refProg k) ss stCur).1.bootstrapped = false →
              InitStep.runtimeBootstrap ∉ ss ∧
              ∀ c, InitStep.call c ∈ ss → (evalSteps (evalInitFuel refProg k) ss stCur).1.visited.contains c = true) := by
        intro ss
        induction ss with
        | nil =>
          intro stCur _ _
          exact ⟨⟨rfl, fun _ _ => rfl, Or.inl ⟨rfl, rfl⟩⟩, fun hbc => hbc,
                 fun _ => ⟨(fun h => by cases h), (fun _ h => by cases h)⟩⟩
        | cons step rest ihs =>
          intro stCur hss hndSteps
          have hStep := hss step (List.Mem.head _)
          have hRest : ∀ stp, stp ∈ rest → stp ≠ .fullLeanBootstrap ∧ (∀ c, stp = .call c → c ∈ plan.transitivelyInert) :=
            fun stp hm => hss stp (List.Mem.tail _ hm)
          cases step with
          | fullLeanBootstrap =>
            exact absurd rfl hStep.1
          | runtimeBootstrap =>
            simp only [evalSteps] at hndSteps ⊢
            let stNext : ExecState :=
              if stCur.bootstrapped then stCur
              else { stCur with bootstrapped := true, traceRev := .runtimeBootstrap :: stCur.traceRev }
            have hSub := ihs stNext hRest hndSteps
            have hStepPost : InertPurePost plan.transitivelyInert stCur stNext none := by
              dsimp [stNext]
              cases hb : stCur.bootstrapped with
              | true => exact ⟨rfl, fun _ _ => rfl, Or.inl ⟨rfl, rfl⟩⟩
              | false => exact ⟨rfl, fun _ _ => rfl, Or.inr ⟨hb, rfl, rfl⟩⟩
            have hBootNext : stNext.bootstrapped = true := by
              dsimp [stNext]; cases hb : stCur.bootstrapped <;> simp [hb]
            have hBootOut : (evalSteps (evalInitFuel refProg k) rest stNext).1.bootstrapped = true :=
              evalSteps_boot_mono (fun sym s0 hb0 => evalInitFuel_boot_mono refProg k sym s0 hb0) rest stNext hBootNext
            refine ⟨?_, ?_, ?_⟩
            · rw [hSub.1.noErr]
              have hMerged := inertPurePost_trans hStepPost (by rw [← hSub.1.noErr]; exact hSub.1)
              simpa only [hSub.1.noErr] using hMerged
            · intro _
              exact hSub.2.1 (fun hf => by rw [hBootNext] at hf; cases hf)
            · intro hf
              rw [hBootOut] at hf; cases hf
          | call c =>
            simp only [evalSteps] at hndSteps ⊢
            have hcInert : c ∈ plan.transitivelyInert := hStep.2 c rfl
            have hndC : noDiverge (evalInitFuel refProg k c stCur).1.traceRev := by
              cases hce : (evalInitFuel refProg k c stCur).2 with
              | some _ => simpa [hce] using hndSteps
              | none =>
                rw [hce] at hndSteps
                exact noDiverge_of_mono
                  (evalSteps_trace_mono (fun sym s0 ev hv => evalInitFuel_trace_mono refProg k sym s0 ev hv) rest _)
                  hndSteps
            have hC := ih c stCur (s :: active) hcInert hndC
            have hErrNone : (evalInitFuel refProg k c stCur).2 = none := hC.1.noErr
            rw [hErrNone] at hndSteps ⊢
            let stMid := (evalInitFuel refProg k c stCur).1
            have hSub := ihs stMid hRest hndSteps
            refine ⟨?_, ?_, ?_⟩
            · have hMerged := inertPurePost_trans (by rw [← hErrNone]; exact hC.1) (by rw [← hSub.1.noErr]; exact hSub.1)
              rw [show (evalSteps (evalInitFuel refProg k) rest (evalInitFuel refProg k c stCur).1).2 = none from hSub.1.noErr]
              exact hMerged
            · intro hbc
              exact hSub.2.1 (hC.2.2 hbc)
            · intro hOutFalse
              have hRestPost := hSub.2.2 hOutFalse
              refine ⟨?_, ?_⟩
              · intro hmem
                cases hmem with
                | tail _ hm => exact hRestPost.1 hm
              · intro c' hmem
                cases hmem with
                | head =>
                  exact evalSteps_visited_mono (fun sym s0 y hy => evalInitFuel_visited_mono refProg k sym s0 y hy)
                    rest stMid c hC.2.1
                | tail _ hm => exact hRestPost.2 c' hm
      have hNodeStepsOk : ∀ stp, stp ∈ node.steps → stp ≠ .fullLeanBootstrap ∧ (∀ c, stp = .call c → c ∈ plan.transitivelyInert) := by
        intro stp hm
        refine ⟨fun heq => hNoFull (heq ▸ hm), ?_⟩
        intro c heq
        exact hCallsInert c (heq ▸ hm)
      have hndSteps : noDiverge (evalSteps (evalInitFuel refProg k) node.steps st1).1.traceRev := by
        cases herr : (evalSteps (evalInitFuel refProg k) node.steps st1).2 with
        | some _ => simpa [st1, herr] using hnd
        | none =>
          simpa [st1, herr, hNoLocal] using hnd
      have hRes := hStepsCore node.steps st1 hNodeStepsOk hndSteps
      have hErr2 : (evalSteps (evalInitFuel refProg k) node.steps st1).2 = none := hRes.1.noErr
      simp only [show (evalSteps (evalInitFuel refProg k) node.steps { st with visited := s :: st.visited }).2 = none from hErr2, hNoLocal, List.foldl_nil, hNoErr] at hnd ⊢
      let st2 := (evalSteps (evalInitFuel refProg k) node.steps st1).1
      refine ⟨?_, ?_, ?_⟩
      · refine ⟨rfl, ?_, hRes.1.traceEffect⟩
        intro x hx
        have hne : x ≠ s := fun heq => hx (heq ▸ hsInert)
        rw [hRes.1.nonInertVisitedEq x hx]
        exact contains_cons_of_ne st.visited hne
      · exact evalSteps_visited_mono (fun sym s0 y hy => evalInitFuel_visited_mono refProg k sym s0 y hy)
          node.steps st1 s (contains_cons_self s st.visited)
      · intro hbc
        have hbc1 : BootClosed refProg plan.transitivelyInert (s :: active) st1 := by
          intro hb1 u huInert huVis huNotAct
          have hne : u ≠ s := fun heq => huNotAct (heq ▸ List.Mem.head _)
          have huNotA : u ∉ active := fun hm => huNotAct (List.Mem.tail _ hm)
          have huVis0 : st.visited.contains u = true := by
            exact (contains_cons_of_ne st.visited hne).symm.trans huVis
          rcases hbc hb1 u huInert huVis0 huNotA with ⟨nu, hnu, hnuBoot, hnuCalls⟩
          exact ⟨nu, hnu, hnuBoot, fun c hc => contains_cons_of_contains (hnuCalls c hc)⟩
        have hbc2 := hRes.2.1 hbc1
        intro hb2 u huInert huVis huNotAct
        by_cases hus : u = s
        · subst hus
          have hPost := hRes.2.2 hb2
          exact ⟨node, hNode, hPost.1, hPost.2⟩
        · have huNotSAct : u ∉ s :: active := by
            intro hm
            cases hm with
            | head => exact hus rfl
            | tail _ hm' => exact huNotAct hm'
          exact hbc2 hb2 u huInert huVis huNotSAct

/-! ### Consequence of `BootClosed []`: Every Visited `inertNeedsRt` Node Has Bootstrapped -/

theorem bootClosed_empty_implies_bootstrapped (refProg : InitProgram) (inertSet : List String)
    (st : ExecState) (hbc : BootClosed refProg inertSet [] st)
    (s : String) (hReach : InertBootReachable refProg inertSet s)
    (hVis : st.visited.contains s = true) :
    st.bootstrapped = true := by
  induction hReach generalizing st with
  | direct hin hnode hboot =>
    cases hb : st.bootstrapped with
    | true => rfl
    | false =>
      rcases hbc hb _ hin hVis (fun h => by cases h) with ⟨n', hn', hNoBoot, _⟩
      rw [hnode] at hn'
      injection hn' with heq
      subst heq
      exact absurd hboot hNoBoot
  | step hin hnode hcall _ ih =>
    cases hb : st.bootstrapped with
    | true => rfl
    | false =>
      rcases hbc hb _ hin hVis (fun h => by cases h) with ⟨n', hn', _, hCallsVis⟩
      rw [hnode] at hn'
      injection hn' with heq
      subst heq
      exact hb ▸ ih st hbc (hCallsVis _ hcall)

private theorem evalInitFuel_inert_needsRt (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan)
    (k : Nat) (s : String) (st : ExecState)
    (hNeeds : s ∈ plan.inertNeedsRtBoot)
    (hbc : BootClosed refProg plan.transitivelyInert [] st)
    (hnd : noDiverge (evalInitFuel refProg k s st).1.traceRev) :
    let out := evalInitFuel refProg k s st
    out.2 = none ∧
    out.1.bootstrapped = true ∧
    out.1.traceRev = (if st.bootstrapped then st.traceRev else .runtimeBootstrap :: st.traceRev) ∧
    (∀ x, x ∉ plan.transitivelyInert → out.1.visited.contains x = st.visited.contains x) ∧
    BootClosed refProg plan.transitivelyInert [] out.1 := by
  have hsInert := hPlan.inertNeedsRtSubset s hNeeds
  have hCore := evalInitFuel_inert_core refProg plan hPlan k s st [] hsInert hnd
  have hbcOut := hCore.2.2 hbc
  have hBootOut : (evalInitFuel refProg k s st).1.bootstrapped = true :=
    bootClosed_empty_implies_bootstrapped refProg plan.transitivelyInert
      (evalInitFuel refProg k s st).1 hbcOut s (hPlan.inertNeedsRtReachable s hNeeds) hCore.2.1
  refine ⟨hCore.1.noErr, hBootOut, ?_, hCore.1.nonInertVisitedEq, hbcOut⟩
  rcases hCore.1.traceEffect with ⟨hbEq, htEq⟩ | ⟨hbFalse, _, htEq⟩
  · have hbTrue : st.bootstrapped = true := hbEq.symm.trans hBootOut
    simp [hbTrue, htEq]
  · simp [hbFalse, htEq]

private theorem evalInitFuel_inert_noRt (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan) :
    ∀ (k : Nat) (s : String) (st : ExecState),
      s ∈ plan.transitivelyInert →
      s ∉ plan.inertNeedsRtBoot →
      noDiverge (evalInitFuel refProg k s st).1.traceRev →
      let out := evalInitFuel refProg k s st
      out.2 = none ∧
      out.1.bootstrapped = st.bootstrapped ∧
      out.1.traceRev = st.traceRev ∧
      (∀ x, x ∉ plan.transitivelyInert → out.1.visited.contains x = st.visited.contains x) := by
  intro k
  induction k with
  | zero =>
    intro s st _ _ hnd
    exfalso; exact hnd s (List.Mem.head _)
  | succ k ih =>
    intro s st hsInert hsNoRt hnd
    rcases hPlan.inertClosed s hsInert with ⟨node, hNode, hLocInert, hCallsInert⟩
    rcases hLocInert with ⟨hGuarded, hNoFull, hNoLocal, hNoErr⟩
    rcases hPlan.inertNoRtClosed s node hsInert hsNoRt hNode with ⟨hNoBoot, hCallsNoRt⟩
    simp only [evalInitFuel, hNode, hGuarded, Bool.true_and] at hnd ⊢
    cases hvis : st.visited.contains s with
    | true =>
      simp only [ite_true]
      exact ⟨trivial, trivial, trivial, fun _ _ => trivial⟩
    | false =>
      simp only [hvis, Bool.false_eq_true, ite_false, ite_true] at hnd ⊢
      let st1 : ExecState := { st with visited := s :: st.visited }
      have hStepsNoRt :
          ∀ (ss : List InitStep) (stCur : ExecState),
            (∀ stp, stp ∈ ss → stp ≠ .fullLeanBootstrap ∧ stp ≠ .runtimeBootstrap ∧
              (∀ c, stp = .call c → c ∈ plan.transitivelyInert ∧ c ∉ plan.inertNeedsRtBoot)) →
            noDiverge (evalSteps (evalInitFuel refProg k) ss stCur).1.traceRev →
            let out := evalSteps (evalInitFuel refProg k) ss stCur
            out.2 = none ∧
            out.1.bootstrapped = stCur.bootstrapped ∧
            out.1.traceRev = stCur.traceRev ∧
            (∀ x, x ∉ plan.transitivelyInert → out.1.visited.contains x = stCur.visited.contains x) := by
        intro ss
        induction ss with
        | nil =>
          intro stCur _ _
          exact ⟨rfl, rfl, rfl, fun _ _ => rfl⟩
        | cons step rest ihs =>
          intro stCur hss hndS
          have hStep := hss step (List.Mem.head _)
          have hRest : ∀ stp, stp ∈ rest → stp ≠ .fullLeanBootstrap ∧ stp ≠ .runtimeBootstrap ∧
              (∀ c, stp = .call c → c ∈ plan.transitivelyInert ∧ c ∉ plan.inertNeedsRtBoot) :=
            fun stp hm => hss stp (List.Mem.tail _ hm)
          cases step with
          | fullLeanBootstrap => exact absurd rfl hStep.1
          | runtimeBootstrap => exact absurd rfl hStep.2.1
          | call c =>
            simp only [evalSteps] at hndS ⊢
            have hc := hStep.2.2 c rfl
            have hndC : noDiverge (evalInitFuel refProg k c stCur).1.traceRev := by
              cases hce : (evalInitFuel refProg k c stCur).2 with
              | some _ => simpa [hce] using hndS
              | none =>
                rw [hce] at hndS
                exact noDiverge_of_mono
                  (evalSteps_trace_mono (fun sym s0 ev hv => evalInitFuel_trace_mono refProg k sym s0 ev hv) rest _)
                  hndS
            have hC := ih c stCur hc.1 hc.2 hndC
            rw [hC.1] at hndS ⊢
            have hR := ihs (evalInitFuel refProg k c stCur).1 hRest hndS
            exact ⟨hR.1, hR.2.1.trans hC.2.1, hR.2.2.1.trans hC.2.2.1,
                   fun x hx => (hR.2.2.2 x hx).trans (hC.2.2.2 x hx)⟩
      have hNodeOk : ∀ stp, stp ∈ node.steps → stp ≠ .fullLeanBootstrap ∧ stp ≠ .runtimeBootstrap ∧
          (∀ c, stp = .call c → c ∈ plan.transitivelyInert ∧ c ∉ plan.inertNeedsRtBoot) := by
        intro stp hm
        refine ⟨fun heq => hNoFull (heq ▸ hm), fun heq => hNoBoot (heq ▸ hm), ?_⟩
        intro c heq
        exact ⟨hCallsInert c (heq ▸ hm), hCallsNoRt c (heq ▸ hm)⟩
      have hndS : noDiverge (evalSteps (evalInitFuel refProg k) node.steps st1).1.traceRev := by
        cases herr : (evalSteps (evalInitFuel refProg k) node.steps st1).2 with
        | some _ => simpa [st1, herr] using hnd
        | none => simpa [st1, herr, hNoLocal] using hnd
      have hS := hStepsNoRt node.steps st1 hNodeOk hndS
      simp only [show (evalSteps (evalInitFuel refProg k) node.steps { st with visited := s :: st.visited }).2 = none from hS.1, hNoLocal, List.foldl_nil, hNoErr]
      refine ⟨trivial, hS.2.1, hS.2.2.1, ?_⟩
      intro x hx
      have hne : x ≠ s := fun heq => hx (heq ▸ hsInert)
      rw [hS.2.2.2 x hx]
      exact contains_cons_of_ne st.visited hne

/-! ### Simulation of `filterStubSteps` & Full Fuel Induction -/

private theorem simStateStrong_of_bootClosed {refProg : InitProgram} {plan : AdmittedPrunedPlan}
    (hPlan : PlanMatchesProgram refProg plan) {stRef stPruned : ExecState}
    (htr : stPruned.traceRev = stRef.traceRev)
    (hbt : stPruned.bootstrapped = stRef.bootstrapped)
    (hvis : ∀ s, s ∉ plan.transitivelyInert → stPruned.visited.contains s = stRef.visited.contains s)
    (hpr : ∀ s, s ∈ plan.inertNeedsRtBoot → stPruned.visited.contains s = true → stPruned.bootstrapped = true)
    (hbc : BootClosed refProg plan.transitivelyInert [] stRef) :
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned := by
  refine ⟨⟨htr, hbt, hvis, ?_, hpr⟩, hbc⟩
  intro s hs hvs
  exact bootClosed_empty_implies_bootstrapped refProg plan.transitivelyInert stRef hbc s
    (hPlan.inertNeedsRtReachable s hs) hvs

private theorem simStateStrong_step_rtBoot {refProg : InitProgram} {plan : AdmittedPrunedPlan}
    (hPlan : PlanMatchesProgram refProg plan) {stRef stPruned : ExecState}
    (hSim : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned) :
    let stR1 := if stRef.bootstrapped then stRef else { stRef with bootstrapped := true, traceRev := .runtimeBootstrap :: stRef.traceRev }
    let stP1 := if stPruned.bootstrapped then stPruned else { stPruned with bootstrapped := true, traceRev := .runtimeBootstrap :: stPruned.traceRev }
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stR1 stP1 := by
  rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
  cases hb : stRef.bootstrapped with
  | true =>
    have hbp : stPruned.bootstrapped = true := hbt.trans hb
    simpa [hb, hbp] using simStateStrong_of_bootClosed hPlan htr hbt hvis hpr hbc
  | false =>
    have hbp : stPruned.bootstrapped = false := hbt.trans hb
    simp only [hbp]
    exact simStateStrong_of_bootClosed hPlan
      (congrArg (TraceEvent.runtimeBootstrap :: ·) htr) rfl hvis (fun _ _ _ => rfl)
      (fun hf => by cases hf)

private theorem simStateStrong_add_nonInert {refProg : InitProgram} {plan : AdmittedPrunedPlan}
    (hPlan : PlanMatchesProgram refProg plan)
    {root : String} (hRootNotInert : root ∉ plan.transitivelyInert)
    {stRef stPruned : ExecState}
    (hSim : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned) :
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
      { stRef with visited := root :: stRef.visited }
      { stPruned with visited := root :: stPruned.visited } := by
  rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
  refine simStateStrong_of_bootClosed hPlan htr hbt ?_ ?_ ?_
  · intro x hx
    by_cases hxr : x = root
    · subst hxr
      rw [contains_cons_self, contains_cons_self]
    · rw [contains_cons_of_ne _ hxr, contains_cons_of_ne _ hxr]
      exact hvis x hx
  · intro s hs hv
    have hne : s ≠ root := fun he => hRootNotInert (he ▸ hPlan.inertNeedsRtSubset s hs)
    rw [contains_cons_of_ne _ hne] at hv
    exact hpr s hs hv
  · intro hbf u hu hv _
    have hne : u ≠ root := fun he => hRootNotInert (he ▸ hu)
    rw [contains_cons_of_ne _ hne] at hv
    rcases hbc hbf u hu hv (fun h => by cases h) with ⟨nu, hnu, hnoB, hcalls⟩
    exact ⟨nu, hnu, hnoB, fun c hc => contains_cons_of_contains (hcalls c hc)⟩

private theorem not_inertBootReachable_of_not_mem {refProg : InitProgram} {plan : AdmittedPrunedPlan}
    (hPlan : PlanMatchesProgram refProg plan) {s : String}
    (hReach : InertBootReachable refProg plan.transitivelyInert s) :
    s ∈ plan.inertNeedsRtBoot := by
  induction hReach with
  | @direct u node hin hnode hboot =>
    by_cases hm : u ∈ plan.inertNeedsRtBoot
    · exact hm
    · exact absurd hboot (hPlan.inertNoRtClosed _ _ hin hm hnode).1
  | @step u node c hin hnode hcall reach ih =>
    by_cases hm : u ∈ plan.inertNeedsRtBoot
    · exact hm
    · exact absurd ih ((hPlan.inertNoRtClosed _ _ hin hm hnode).2 _ hcall)

private theorem filterStubSteps_inert_noRt_eq_nil (inertSet inertNeedsRt : List String)
    (hasBoot : Bool) (steps : List InitStep)
    (hNoRt : InitStep.runtimeBootstrap ∉ steps)
    (hNoFull : InitStep.fullLeanBootstrap ∉ steps)
    (hCalls : ∀ c, InitStep.call c ∈ steps → c ∈ inertSet ∧ c ∉ inertNeedsRt) :
    filterStubSteps inertSet inertNeedsRt hasBoot steps = [] := by
  induction steps generalizing hasBoot with
  | nil => rfl
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap => exact absurd (List.Mem.head _) hNoRt
    | fullLeanBootstrap => exact absurd (List.Mem.head _) hNoFull
    | call c =>
      have ⟨hcIn, hcNoRt⟩ := hCalls c (List.Mem.head _)
      simp only [filterStubSteps, contains_true_of_mem hcIn, contains_false_of_not_mem hcNoRt,
                 Bool.false_and, ite_true]
      exact ih hasBoot
        (fun hm => hNoRt (List.Mem.tail _ hm))
        (fun hm => hNoFull (List.Mem.tail _ hm))
        (fun x hx => hCalls x (List.Mem.tail _ hx))

private theorem filterStubSteps_inert_allRt (inertSet inertNeedsRt : List String)
    (hasBoot : Bool) (steps : List InitStep)
    (hNoFull : InitStep.fullLeanBootstrap ∉ steps)
    (hCalls : ∀ c, InitStep.call c ∈ steps → c ∈ inertSet) :
    ∀ s, s ∈ filterStubSteps inertSet inertNeedsRt hasBoot steps → s = InitStep.runtimeBootstrap := by
  induction steps generalizing hasBoot with
  | nil => intro s hs; cases hs
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap =>
      intro s hs
      simp only [filterStubSteps] at hs
      cases hasBoot with
      | true =>
        exact ih true (fun hm => hNoFull (List.Mem.tail _ hm))
          (fun x hx => hCalls x (List.Mem.tail _ hx)) s hs
      | false =>
        cases hs with
        | head => rfl
        | tail _ hs' =>
          exact ih true (fun hm => hNoFull (List.Mem.tail _ hm))
            (fun x hx => hCalls x (List.Mem.tail _ hx)) s hs'
    | fullLeanBootstrap => exact absurd (List.Mem.head _) hNoFull
    | call c =>
      intro s hs
      have hcIn := hCalls c (List.Mem.head _)
      simp only [filterStubSteps, contains_true_of_mem hcIn, ite_true] at hs
      by_cases hcond : (inertNeedsRt.contains c && !hasBoot) = true
      · simp only [hcond, ite_true] at hs
        cases hs with
        | head => rfl
        | tail _ hs' =>
          exact ih true (fun hm => hNoFull (List.Mem.tail _ hm))
            (fun x hx => hCalls x (List.Mem.tail _ hx)) s hs'
      · have hcf : (inertNeedsRt.contains c && !hasBoot) = false := by
          cases h : (inertNeedsRt.contains c && !hasBoot) with
          | false => rfl
          | true => exact absurd h hcond
        simp only [hcf] at hs
        exact ih hasBoot (fun hm => hNoFull (List.Mem.tail _ hm))
          (fun x hx => hCalls x (List.Mem.tail _ hx)) s hs

private theorem filterStubSteps_inert_needsRt_cons (inertSet inertNeedsRt : List String)
    (steps : List InitStep)
    (hNoFull : InitStep.fullLeanBootstrap ∉ steps)
    (hCalls : ∀ c, InitStep.call c ∈ steps → c ∈ inertSet)
    (hHas : InitStep.runtimeBootstrap ∈ steps ∨ ∃ c, InitStep.call c ∈ steps ∧ c ∈ inertNeedsRt) :
    ∃ tail, filterStubSteps inertSet inertNeedsRt false steps = InitStep.runtimeBootstrap :: tail := by
  induction steps with
  | nil =>
    rcases hHas with h | ⟨_, h, _⟩ <;> cases h
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap =>
      exact ⟨filterStubSteps inertSet inertNeedsRt true rest, rfl⟩
    | fullLeanBootstrap =>
      exact absurd (List.Mem.head _) hNoFull
    | call c =>
      have hcIn := hCalls c (List.Mem.head _)
      simp only [filterStubSteps, contains_true_of_mem hcIn, Bool.not_false, Bool.and_true, ite_true]
      cases hcRt : inertNeedsRt.contains c with
      | true =>
        exact ⟨filterStubSteps inertSet inertNeedsRt true rest, rfl⟩
      | false =>
        have hRestHas : InitStep.runtimeBootstrap ∈ rest ∨ ∃ x, InitStep.call x ∈ rest ∧ x ∈ inertNeedsRt := by
          rcases hHas with hRt | ⟨x, hx, hxRt⟩
          · cases hRt with
            | tail _ hRt' => exact Or.inl hRt'
          · cases hx with
            | head =>
              have := contains_true_of_mem hxRt
              rw [hcRt] at this; cases this
            | tail _ hx' => exact Or.inr ⟨x, hx', hxRt⟩
        exact ih (fun hm => hNoFull (List.Mem.tail _ hm))
          (fun x hx => hCalls x (List.Mem.tail _ hx)) hRestHas

private theorem evalSteps_only_rtBoot_when_bootTrue
    (evalOne : String → ExecState → ExecState × Option Nat)
    (steps : List InitStep) (st : ExecState)
    (hOnly : ∀ s, s ∈ steps → s = InitStep.runtimeBootstrap)
    (hb : st.bootstrapped = true) :
    evalSteps evalOne steps st = (st, none) := by
  induction steps with
  | nil => rfl
  | cons step rest ih =>
    have hs : step = InitStep.runtimeBootstrap := hOnly step (List.Mem.head _)
    subst hs
    simp only [evalSteps, hb, ite_true]
    exact ih (fun s hs => hOnly s (List.Mem.tail _ hs))

private theorem evalSteps_rtBoot_cons_only
    (evalOne : String → ExecState → ExecState × Option Nat)
    (tail : List InitStep) (st : ExecState)
    (hOnly : ∀ s, s ∈ tail → s = InitStep.runtimeBootstrap) :
    evalSteps evalOne (InitStep.runtimeBootstrap :: tail) st =
      (if st.bootstrapped then st
       else { st with bootstrapped := true, traceRev := .runtimeBootstrap :: st.traceRev }, none) := by
  simp only [evalSteps]
  cases hb : st.bootstrapped with
  | true =>
    simp only [ite_true]
    exact evalSteps_only_rtBoot_when_bootTrue evalOne tail st hOnly hb
  | false =>
    exact evalSteps_only_rtBoot_when_bootTrue evalOne tail
      { st with bootstrapped := true, traceRev := .runtimeBootstrap :: st.traceRev } hOnly rfl

private theorem evalSteps_same_steps_sim {refProg : InitProgram} {plan : AdmittedPrunedPlan}
    (hPlan : PlanMatchesProgram refProg plan)
    {evalR evalP : String → ExecState → ExecState × Option Nat}
    (hRMono : ∀ sym st e, e ∈ st.traceRev → e ∈ (evalR sym st).1.traceRev)
    (hCallSim : ∀ sym stR stP,
      AdmissibleCallTarget plan sym →
      SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stR stP →
      noDiverge (evalR sym stR).1.traceRev →
      SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot (evalR sym stR).1 (evalP sym stP).1 ∧
      (evalP sym stP).2 = (evalR sym stR).2)
    (steps : List InitStep)
    (hStepsAdm : ∀ c, InitStep.call c ∈ steps → AdmissibleCallTarget plan c)
    (stRef stPruned : ExecState)
    (hSim : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned)
    (hnd : noDiverge (evalSteps evalR steps stRef).1.traceRev) :
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
      (evalSteps evalR steps stRef).1 (evalSteps evalP steps stPruned).1 ∧
    (evalSteps evalP steps stPruned).2 = (evalSteps evalR steps stRef).2 := by
  induction steps generalizing stRef stPruned with
  | nil => exact ⟨hSim, rfl⟩
  | cons step rest ih =>
    have hRestAdm : ∀ c, InitStep.call c ∈ rest → AdmissibleCallTarget plan c :=
      fun c hc => hStepsAdm c (List.Mem.tail _ hc)
    cases step with
    | runtimeBootstrap =>
      simp only [evalSteps] at hnd ⊢
      exact ih hRestAdm _ _ (simStateStrong_step_rtBoot hPlan hSim) hnd
    | fullLeanBootstrap =>
      simp only [evalSteps] at hnd ⊢
      rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
      have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
          { stRef with traceRev := .fullLeanBootstrap :: stRef.traceRev }
          { stPruned with traceRev := .fullLeanBootstrap :: stPruned.traceRev } :=
        simStateStrong_of_bootClosed hPlan (congrArg (TraceEvent.fullLeanBootstrap :: ·) htr) hbt hvis hpr hbc
      exact ih hRestAdm _ _ hSim1 hnd
    | call c =>
      simp only [evalSteps] at hnd ⊢
      have hndC : noDiverge (evalR c stRef).1.traceRev := by
        cases hce : (evalR c stRef).2 with
        | some _ => simpa [hce] using hnd
        | none =>
          rw [hce] at hnd
          exact noDiverge_of_mono (evalSteps_trace_mono hRMono rest _) hnd
      have hC := hCallSim c stRef stPruned (hStepsAdm c (List.Mem.head _)) hSim hndC
      rw [hC.2]
      cases hce : (evalR c stRef).2 with
      | some e =>
        exact ⟨hC.1, rfl⟩
      | none =>
        rw [hce] at hnd
        exact ih hRestAdm _ _ hC.1 hnd

private theorem filterStubSteps_simulates {refProg : InitProgram} {plan : AdmittedPrunedPlan}
    (hPlan : PlanMatchesProgram refProg plan) (k : Nat)
    (hCallSim : ∀ sym stR stP,
      AdmissibleCallTarget plan sym →
      SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stR stP →
      noDiverge (evalInitFuel refProg k sym stR).1.traceRev →
      SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
        (evalInitFuel refProg k sym stR).1
        (evalInitFuel (applyDecision refProg (.admittedPruned plan)) k sym stP).1 ∧
      (evalInitFuel (applyDecision refProg (.admittedPruned plan)) k sym stP).2 =
        (evalInitFuel refProg k sym stR).2)
    (steps : List InitStep) (hasBoot : Bool) (stRef stPruned : ExecState)
    (hHasBoot : hasBoot = true → stRef.bootstrapped = true)
    (hSim : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned)
    (hnd : noDiverge (evalSteps (evalInitFuel refProg k) steps stRef).1.traceRev) :
    let prunedProg := applyDecision refProg (.admittedPruned plan)
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
      (evalSteps (evalInitFuel refProg k) steps stRef).1
      (evalSteps (evalInitFuel prunedProg k) (filterStubSteps plan.transitivelyInert plan.inertNeedsRtBoot hasBoot steps) stPruned).1 ∧
    (evalSteps (evalInitFuel prunedProg k) (filterStubSteps plan.transitivelyInert plan.inertNeedsRtBoot hasBoot steps) stPruned).2 =
      (evalSteps (evalInitFuel refProg k) steps stRef).2 := by
  induction steps generalizing hasBoot stRef stPruned with
  | nil => exact ⟨hSim, rfl⟩
  | cons step rest ih =>
    cases step with
    | runtimeBootstrap =>
      simp only [evalSteps, filterStubSteps] at hnd ⊢
      cases hhb : hasBoot with
      | true =>
        have hbR : stRef.bootstrapped = true := hHasBoot hhb
        simp only [hbR, ite_true] at hnd ⊢
        exact ih true stRef stPruned (fun _ => hbR) hSim hnd
      | false =>
        have hSim1 := simStateStrong_step_rtBoot hPlan hSim
        have hb1 : (if stRef.bootstrapped then stRef else { stRef with bootstrapped := true, traceRev := .runtimeBootstrap :: stRef.traceRev }).bootstrapped = true := by
          cases hb : stRef.bootstrapped <;> simp [hb]
        exact ih true _ _ (fun _ => hb1) hSim1 hnd
    | fullLeanBootstrap =>
      simp only [evalSteps, filterStubSteps] at hnd ⊢
      rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
      have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
          { stRef with traceRev := .fullLeanBootstrap :: stRef.traceRev }
          { stPruned with traceRev := .fullLeanBootstrap :: stPruned.traceRev } :=
        simStateStrong_of_bootClosed hPlan (congrArg (TraceEvent.fullLeanBootstrap :: ·) htr) hbt hvis hpr hbc
      exact ih hasBoot _ _ hHasBoot hSim1 hnd
    | call c =>
      simp only [evalSteps, filterStubSteps] at hnd ⊢
      have hndC : noDiverge (evalInitFuel refProg k c stRef).1.traceRev := by
        cases hce : (evalInitFuel refProg k c stRef).2 with
        | some _ => simpa [hce] using hnd
        | none =>
          rw [hce] at hnd
          exact noDiverge_of_mono
            (evalSteps_trace_mono (fun sym s0 ev hv => evalInitFuel_trace_mono refProg k sym s0 ev hv) rest _)
            hnd
      cases hcIn : plan.transitivelyInert.contains c with
      | true =>
        have hcInert : c ∈ plan.transitivelyInert := mem_of_contains_true hcIn
        cases hcRt : plan.inertNeedsRtBoot.contains c with
        | true =>
          have hcNeeds : c ∈ plan.inertNeedsRtBoot := mem_of_contains_true hcRt
          have hInert := evalInitFuel_inert_needsRt refProg plan hPlan k c stRef hcNeeds hSim.2 hndC
          rw [hInert.1] at hnd ⊢
          rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
          cases hhb : hasBoot with
          | true =>
            have hbR : stRef.bootstrapped = true := hHasBoot hhb
            have hbp : stPruned.bootstrapped = true := hbt.trans hbR
            simp only [Bool.not_true, Bool.and_false]
            have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
                (evalInitFuel refProg k c stRef).1 stPruned :=
              simStateStrong_of_bootClosed hPlan
                (by rw [hInert.2.2.1, hbR]; simpa using htr)
                (hbp.trans hInert.2.1.symm)
                (fun x hx => (hvis x hx).trans (hInert.2.2.2.1 x hx).symm)
                hpr hInert.2.2.2.2
            exact ih true _ stPruned (fun _ => hInert.2.1) hSim1 hnd
          | false =>
            simp only [Bool.not_false, Bool.and_true, ite_true, evalSteps]
            let stP1 := if stPruned.bootstrapped then stPruned
                        else { stPruned with bootstrapped := true, traceRev := .runtimeBootstrap :: stPruned.traceRev }
            have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
                (evalInitFuel refProg k c stRef).1 stP1 := by
              dsimp [stP1]
              cases hb : stRef.bootstrapped with
              | true =>
                have hbp : stPruned.bootstrapped = true := hbt.trans hb
                simp only [hbp, ite_true]
                exact simStateStrong_of_bootClosed hPlan
                  (by rw [hInert.2.2.1, hb]; simpa using htr)
                  (hbp.trans hInert.2.1.symm)
                  (fun x hx => (hvis x hx).trans (hInert.2.2.2.1 x hx).symm)
                  hpr hInert.2.2.2.2
              | false =>
                have hbp : stPruned.bootstrapped = false := hbt.trans hb
                simp only [hbp]
                exact simStateStrong_of_bootClosed hPlan
                  (by rw [hInert.2.2.1, hb]; simpa using congrArg (TraceEvent.runtimeBootstrap :: ·) htr)
                  (rfl.trans hInert.2.1.symm)
                  (fun x hx => (hvis x hx).trans (hInert.2.2.2.1 x hx).symm)
                  (fun _ _ _ => rfl) hInert.2.2.2.2
            exact ih true _ stP1 (fun _ => hInert.2.1) hSim1 hnd
        | false =>
          simp only [Bool.false_and]
          have hcNoRt : c ∉ plan.inertNeedsRtBoot := fun hm => by
            have := contains_true_of_mem hm; rw [hcRt] at this; cases this
          have hCore := evalInitFuel_inert_core refProg plan hPlan k c stRef [] hcInert hndC
          have hNoRt := evalInitFuel_inert_noRt refProg plan hPlan k c stRef hcInert hcNoRt hndC
          rw [hNoRt.1] at hnd ⊢
          rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
          have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
              (evalInitFuel refProg k c stRef).1 stPruned :=
            simStateStrong_of_bootClosed hPlan
              (htr.trans hNoRt.2.2.1.symm)
              (hbt.trans hNoRt.2.1.symm)
              (fun x hx => (hvis x hx).trans (hNoRt.2.2.2 x hx).symm)
              hpr (hCore.2.2 hbc)
          exact ih hasBoot _ stPruned (fun hh => hNoRt.2.1.trans (hHasBoot hh)) hSim1 hnd
      | false =>
        have hcAdm : AdmissibleCallTarget plan c := fun hm => by
          have := contains_true_of_mem hm; rw [hcIn] at this; cases this
        have hC := hCallSim c stRef stPruned hcAdm hSim hndC
        simp only [Bool.false_eq_true, ite_false, evalSteps]
        rw [hC.2]
        cases hce : (evalInitFuel refProg k c stRef).2 with
        | some e =>
          simp only
          exact ⟨hC.1, trivial⟩
        | none =>
          rw [hce] at hnd
          exact ih hasBoot _ _ (fun hh => evalInitFuel_boot_mono refProg k c stRef (hHasBoot hh)) hC.1 hnd

/-- Main inductive simulation theorem proved by strong induction on fuel `k`
    using standard Lean axioms only (zero `sorry`). -/
theorem prunePreservesSimInvariantStrong
    (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan) :
    PrunePreservesSimInvariantStrong refProg plan := by
  intro k
  induction k with
  | zero =>
    intro root _ _ _ _
    dsimp only
    intro hnd
    exfalso; exact hnd root (List.Mem.head _)
  | succ k ih =>
    intro root stRef stPruned hAdm hSim
    dsimp only
    intro hnd
    let prunedProg := applyDecision refProg (.admittedPruned plan)
    change SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
        (evalInitFuel refProg (k + 1) root stRef).1
        (evalInitFuel prunedProg (k + 1) root stPruned).1 ∧
      (evalInitFuel prunedProg (k + 1) root stPruned).2 =
        (evalInitFuel refProg (k + 1) root stRef).2
    cases hFind : plan.stubs.find? (fun s => s.sym == root) with
    | none =>
      have hRootNotInert : root ∉ plan.transitivelyInert := fun hm => by
        have his := hAdm hm
        rw [hFind] at his
        cases his
      have hSame : prunedProg root = refProg root := by
        dsimp [prunedProg, applyDecision, applyStubsToProgram]
        rw [hFind]
      simp only [evalInitFuel, hSame] at hnd ⊢
      cases hProg : refProg root with
      | none =>
        simp only [hProg] at hnd ⊢
        rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
        exact ⟨simStateStrong_of_bootClosed hPlan (congrArg (TraceEvent.unknownExternal root :: ·) htr)
                 hbt hvis hpr hbc, trivial⟩
      | some node =>
        simp only [hProg] at hnd ⊢
        have hVisEq : stPruned.visited.contains root = stRef.visited.contains root :=
          hSim.1.2.2.1 root hRootNotInert
        rw [hVisEq]
        cases hSkip : (node.guarded && stRef.visited.contains root) with
        | true =>
          simp only [ite_true]
          exact ⟨hSim, trivial⟩
        | false =>
          simp only [hSkip, Bool.false_eq_true, ite_false] at hnd
          simp only [Bool.false_eq_true, ite_false]
          let stR1 := if node.guarded then { stRef with visited := root :: stRef.visited } else stRef
          let stP1 := if node.guarded then { stPruned with visited := root :: stPruned.visited } else stPruned
          have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stR1 stP1 := by
            dsimp [stR1, stP1]
            cases node.guarded with
            | false => exact hSim
            | true => exact simStateStrong_add_nonInert hPlan hRootNotInert hSim
          have hStepsAdm : ∀ c, InitStep.call c ∈ node.steps → AdmissibleCallTarget plan c :=
            fun c hc => hPlan.unstubbedCallsAdmissible root node c hFind hRootNotInert hProg hc
          have hndS : noDiverge (evalSteps (evalInitFuel refProg k) node.steps stR1).1.traceRev := by
            cases he : (evalSteps (evalInitFuel refProg k) node.steps stR1).2 with
            | some _ => simpa [stR1, he] using hnd
            | none =>
              rw [he] at hnd
              exact noDiverge_of_mono (foldl_localEvents_trace_mono node.localEvents _) hnd
          have hS := evalSteps_same_steps_sim hPlan
            (fun sym s0 ev hv => evalInitFuel_trace_mono refProg k sym s0 ev hv)
            ih node.steps hStepsAdm stR1 stP1 hSim1 hndS
          rw [hS.2]
          cases he : (evalSteps (evalInitFuel refProg k) node.steps stR1).2 with
          | some e =>
            exact ⟨hS.1, rfl⟩
          | none =>
            rcases hS.1 with ⟨⟨htr2, hbt2, hvis2, _, hpr2⟩, hbc2⟩
            refine ⟨simStateStrong_of_bootClosed hPlan
              (foldl_localEvents_trace_eq node.localEvents _ _ htr2)
              (by rw [foldl_localEvents_bootstrapped, foldl_localEvents_bootstrapped]; exact hbt2)
              (fun x hx => by rw [foldl_localEvents_visited, foldl_localEvents_visited]; exact hvis2 x hx)
              (fun s hs hv => by
                rw [foldl_localEvents_visited] at hv
                rw [foldl_localEvents_bootstrapped]
                exact hpr2 s hs hv)
              (fun hbf u hu hv hna => by
                rw [foldl_localEvents_bootstrapped] at hbf
                rw [foldl_localEvents_visited] at hv
                rcases hbc2 hbf u hu hv hna with ⟨nu, hnu, hnoB, hcalls⟩
                exact ⟨nu, hnu, hnoB, fun c hc => by rw [foldl_localEvents_visited]; exact hcalls c hc⟩),
              rfl⟩
    | some st =>
      have ⟨hStSym, hStGuard, n, hnRef, ⟨hNGuard, hNNoFull, hNLoc, hNErr⟩, hStSteps⟩ :=
        hPlan.stubsSound root st hFind
      have hPrunedAt : prunedProg root = some { sym := st.sym, guarded := st.guarded, steps := st.steps, localEvents := [], errorCode := none } := by
        dsimp [prunedProg, applyDecision, applyStubsToProgram]
        rw [hFind]
      by_cases hRootInert : root ∈ plan.transitivelyInert
      · -- Stubbed transitively-inert root: handle `inertNeedsRtBoot` and pure-no-rt uniformly across all (hvR, hvP)
        by_cases hRootRt : root ∈ plan.inertNeedsRtBoot
        · have hR := evalInitFuel_inert_needsRt refProg plan hPlan (k + 1) root stRef hRootRt hSim.2 hnd
          have hCallsInert : ∀ c, InitStep.call c ∈ n.steps → c ∈ plan.transitivelyInert := by
            rcases hPlan.inertClosed root hRootInert with ⟨n0, hn0, _, hC⟩
            rw [hnRef] at hn0; injection hn0 with heq; subst heq; exact hC
          have hHasBootStep : InitStep.runtimeBootstrap ∈ n.steps ∨ ∃ c, InitStep.call c ∈ n.steps ∧ c ∈ plan.inertNeedsRtBoot := by
            have hReach := hPlan.inertNeedsRtReachable root hRootRt
            cases hReach with
            | direct _ hn0 hboot =>
              rw [hnRef] at hn0; injection hn0 with heq; subst heq
              exact Or.inl hboot
            | step _ hn0 hcall hnext =>
              rw [hnRef] at hn0; injection hn0 with heq; subst heq
              exact Or.inr ⟨_, hcall, not_inertBootReachable_of_not_mem hPlan hnext⟩
          have ⟨tail, hTailEq⟩ := filterStubSteps_inert_needsRt_cons
            plan.transitivelyInert plan.inertNeedsRtBoot n.steps hNNoFull hCallsInert hHasBootStep
          have hAllRt : ∀ s, s ∈ tail → s = InitStep.runtimeBootstrap := fun s hs =>
            filterStubSteps_inert_allRt plan.transitivelyInert plan.inertNeedsRtBoot false n.steps
              hNNoFull hCallsInert s (hTailEq ▸ List.Mem.tail _ hs)
          rw [hR.1]
          conv =>
            lhs; arg 5; rw [evalInitFuel, hPrunedAt]
          conv =>
            rhs; lhs; rw [evalInitFuel, hPrunedAt]
          simp only [hStGuard, Bool.true_and]
          cases hvP : stPruned.visited.contains root with
          | true =>
            simp only [ite_true]
            have hbp : stPruned.bootstrapped = true := hSim.1.2.2.2.2 root hRootRt hvP
            have hbr : stRef.bootstrapped = true := hSim.1.2.1.symm.trans hbp
            rcases hSim with ⟨⟨htr, _, hvis, _, hpr⟩, _⟩
            exact ⟨simStateStrong_of_bootClosed hPlan
              (by rw [hR.2.2.1, hbr]; simpa using htr)
              (hbp.trans hR.2.1.symm)
              (fun x hx => (hvis x hx).trans (hR.2.2.2.1 x hx).symm)
              hpr hR.2.2.2.2, trivial⟩
          | false =>
            simp only [Bool.false_eq_true, ite_false, ite_true]
            have hEvalP : evalSteps (evalInitFuel prunedProg k) st.steps
                { stPruned with visited := root :: stPruned.visited } =
                (if stPruned.bootstrapped then { stPruned with visited := root :: stPruned.visited }
                 else { visited := root :: stPruned.visited, bootstrapped := true, traceRev := .runtimeBootstrap :: stPruned.traceRev }, none) := by
              rw [hStSteps, hTailEq]
              exact evalSteps_rtBoot_cons_only (evalInitFuel prunedProg k) tail
                { stPruned with visited := root :: stPruned.visited } hAllRt
            rw [hEvalP]
            simp only [List.foldl_nil]
            rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, _⟩
            cases hbr : stRef.bootstrapped with
            | true =>
              have hbp : stPruned.bootstrapped = true := hbt.trans hbr
              simp only [hbp, ite_true]
              exact ⟨simStateStrong_of_bootClosed hPlan
                (by rw [hR.2.2.1, hbr]; simpa using htr)
                hR.2.1.symm
                (fun x hx => by
                  have hne : x ≠ root := fun he => hx (he ▸ hRootInert)
                  rw [contains_cons_of_ne _ hne]
                  exact (hvis x hx).trans (hR.2.2.2.1 x hx).symm)
                (fun _ _ _ => rfl) hR.2.2.2.2, trivial⟩
            | false =>
              have hbp : stPruned.bootstrapped = false := hbt.trans hbr
              simp only [hbp, Bool.false_eq_true, ite_false]
              exact ⟨simStateStrong_of_bootClosed hPlan
                (by rw [hR.2.2.1, hbr]; simpa using congrArg (TraceEvent.runtimeBootstrap :: ·) htr)
                (rfl.trans hR.2.1.symm)
                (fun x hx => by
                  have hne : x ≠ root := fun he => hx (he ▸ hRootInert)
                  rw [contains_cons_of_ne _ hne]
                  exact (hvis x hx).trans (hR.2.2.2.1 x hx).symm)
                (fun _ _ _ => rfl) hR.2.2.2.2, trivial⟩
        · -- Stubbed transitively-inert root that does NOT need runtime bootstrap: `st.steps = []`
          have hCore := evalInitFuel_inert_core refProg plan hPlan (k + 1) root stRef [] hRootInert hnd
          have hNoRt := evalInitFuel_inert_noRt refProg plan hPlan (k + 1) root stRef hRootInert hRootRt hnd
          have hCallsInert : ∀ c, InitStep.call c ∈ n.steps → c ∈ plan.transitivelyInert := by
            rcases hPlan.inertClosed root hRootInert with ⟨n0, hn0, _, hC⟩
            rw [hnRef] at hn0; injection hn0 with heq; subst heq; exact hC
          have ⟨hNNoRt, hNCallsNoRt⟩ := hPlan.inertNoRtClosed root n hRootInert hRootRt hnRef
          have hNil : st.steps = [] :=
            hStSteps.trans (filterStubSteps_inert_noRt_eq_nil plan.transitivelyInert plan.inertNeedsRtBoot false n.steps
              hNNoRt hNNoFull (fun c hc => ⟨hCallsInert c hc, hNCallsNoRt c hc⟩))
          rw [hNoRt.1]
          have hEvalP : evalInitFuel prunedProg (k + 1) root stPruned =
              (if stPruned.visited.contains root then (stPruned, none) else
                ({ stPruned with visited := root :: stPruned.visited }, none)) := by
            simp only [evalInitFuel, hPrunedAt, hStGuard, Bool.true_and, hNil, evalSteps, List.foldl_nil]
            rfl
          rw [hEvalP]
          rcases hSim with ⟨⟨htr, hbt, hvis, _, hpr⟩, hbc⟩
          cases hvP : stPruned.visited.contains root with
          | true =>
            simp only [ite_true]
            exact ⟨simStateStrong_of_bootClosed hPlan
              (htr.trans hNoRt.2.2.1.symm)
              (hbt.trans hNoRt.2.1.symm)
              (fun x hx => (hvis x hx).trans (hNoRt.2.2.2 x hx).symm)
              hpr (hCore.2.2 hbc), trivial⟩
          | false =>
            simp only [Bool.false_eq_true, ite_false]
            exact ⟨simStateStrong_of_bootClosed hPlan
              (htr.trans hNoRt.2.2.1.symm)
              (hbt.trans hNoRt.2.1.symm)
              (fun x hx => by
                have hne : x ≠ root := fun he => hx (he ▸ hRootInert)
                rw [contains_cons_of_ne _ hne]
                exact (hvis x hx).trans (hNoRt.2.2.2 x hx).symm)
              (fun s hs hv => by
                have hne : s ≠ root := fun he => hRootRt (he ▸ hs)
                rw [contains_cons_of_ne _ hne] at hv
                exact hpr s hs hv)
              (hCore.2.2 hbc), trivial⟩
      · -- Stubbed non-inert root (e.g. locally-inert dead module retaining live non-inert calls)
        simp only [evalInitFuel, hnRef, hPrunedAt, hNGuard, hStGuard, Bool.true_and] at hnd ⊢
        have hVisEq : stPruned.visited.contains root = stRef.visited.contains root :=
          hSim.1.2.2.1 root hRootInert
        rw [hVisEq]
        cases hvR : stRef.visited.contains root with
        | true =>
          simp only [ite_true]
          exact ⟨hSim, trivial⟩
        | false =>
          simp only [hvR, Bool.false_eq_true, ite_false, ite_true, hNLoc, List.foldl_nil] at hnd ⊢
          let stR1 := { stRef with visited := root :: stRef.visited }
          let stP1 := { stPruned with visited := root :: stPruned.visited }
          have hSim1 : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stR1 stP1 :=
            simStateStrong_add_nonInert hPlan hRootInert hSim
          have hndS : noDiverge (evalSteps (evalInitFuel refProg k) n.steps stR1).1.traceRev := by
            cases he : (evalSteps (evalInitFuel refProg k) n.steps stR1).2 with
            | some _ => simpa [stR1, he] using hnd
            | none => simpa [stR1, he, hNLoc] using hnd
          have hF := filterStubSteps_simulates hPlan k ih n.steps false stR1 stP1
            (fun h => by cases h) hSim1 hndS
          rw [hStSteps, hF.2]
          cases he : (evalSteps (evalInitFuel refProg k) n.steps stR1).2 with
          | some e =>
            exact ⟨hF.1, rfl⟩
          | none =>
            simp only [hNErr]
            exact ⟨hF.1, trivial⟩

private theorem evalInitSeqFuel_trace_mono_aux (prog : InitProgram) (k : Nat)
    (roots : List String) (st : ExecState) (e : TraceEvent) (he : e ∈ st.traceRev) :
    e ∈ (evalInitSeqFuel prog k roots st).1.traceRev := by
  induction roots generalizing st with
  | nil => exact he
  | cons r rest ih =>
    exact ih (evalInitFuel prog k r st).1 (evalInitFuel_trace_mono prog k r st e he)

theorem prunePreservesAdmissibleSeq
    (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan)
    (k : Nat) (roots : List String)
    (hRoots : ∀ r, r ∈ roots → AdmissibleCallTarget plan r)
    (stRef stPruned : ExecState)
    (hSim : SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot stRef stPruned)
    (hnd : noDiverge (evalInitSeqFuel refProg k roots stRef).1.traceRev) :
    let prunedProg := applyDecision refProg (.admittedPruned plan)
    SimStateStrong refProg plan.transitivelyInert plan.inertNeedsRtBoot
      (evalInitSeqFuel refProg k roots stRef).1
      (evalInitSeqFuel prunedProg k roots stPruned).1 ∧
    (evalInitSeqFuel prunedProg k roots stPruned).2 =
      (evalInitSeqFuel refProg k roots stRef).2 := by
  induction roots generalizing stRef stPruned with
  | nil => exact ⟨hSim, rfl⟩
  | cons r rest ih =>
    simp only [evalInitSeqFuel] at hnd ⊢
    have hndR : noDiverge (evalInitFuel refProg k r stRef).1.traceRev :=
      noDiverge_of_mono (evalInitSeqFuel_trace_mono refProg k rest _) hnd
    have hStep := prunePreservesSimInvariantStrong refProg plan hPlan k r stRef stPruned
      (hRoots r (List.Mem.head _)) hSim hndR
    have hRest := ih (fun x hx => hRoots x (List.Mem.tail _ hx)) _ _ hStep.1 hnd
    exact ⟨hRest.1, by rw [hStep.2, hRest.2]⟩

/-- Multi-root trace equivalence from `ExecState.empty` for all admissible roots
    (every live or stubbed entry point callable in the linked binary). -/
theorem prunePreservesAdmissibleObservableTrace
    (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan) :
    PrunePreservesAdmissibleObservableTraceSpec refProg plan := by
  intro k roots hRoots
  dsimp only
  intro hnd
  have hSeq := prunePreservesAdmissibleSeq refProg plan hPlan k roots hRoots
    ExecState.empty ExecState.empty (simStateStrong_empty refProg _ _) hnd
  exact ⟨hSeq.1.1.1, hSeq.1.1.2.1, hSeq.2⟩

/-- Exact v3 `PrunePreservesObservableTraceSpec` corollary when all transitively-inert
    symbols are covered by `plan.stubs`. -/
theorem prunePreservesObservableTrace_of_allInertStubbed
    (refProg : InitProgram) (plan : AdmittedPrunedPlan)
    (hPlan : PlanMatchesProgram refProg plan)
    (hAllStubbed : ∀ s, s ∈ plan.transitivelyInert → (plan.stubs.find? (fun st => st.sym == s)).isSome = true) :
    PrunePreservesObservableTraceSpec refProg plan := by
  intro k roots
  dsimp only
  intro hnd
  exact prunePreservesAdmissibleObservableTrace refProg plan hPlan k roots
    (fun r _ hr => hAllStubbed r hr) hnd

/-! ## Soundness Theorems for Observed Compile-Recipe & Section-Audit Derivation -/

theorem isDisallowedCompilerFlag_rejects_macro_D (flag : String) (rest : List String)
    (hStart : flag.startsWith "-D" = true)
    (hNotAllowed : allowedBenignDefineFlags.contains flag = false)
    (hNotX : flag != "-x") (hNotXPrefix : !(flag.startsWith "-x" && flag != "-xc")) :
    (isDisallowedCompilerFlag (flag :: rest)).isSome = true := by
  have hx : (flag == "-x") = false := by
    cases h : (flag == "-x") with
    | false => rfl
    | true => simp only [bne, h, Bool.not_true, Bool.false_eq_true] at hNotX
  have hxp : (flag.startsWith "-x" && flag != "-xc") = false := by
    cases h : (flag.startsWith "-x" && flag != "-xc") with
    | false => rfl
    | true => simp only [h, Bool.not_true, Bool.false_eq_true] at hNotXPrefix
  unfold isDisallowedCompilerFlag
  rw [hx, hxp]
  by_cases hExact :
      (flag == "-D" || flag == "-U" || flag == "-include" || flag == "-imacros" ||
       flag == "-isystem" || flag == "-specs" || flag == "-Xclang" || flag == "--config" ||
       flag == "-fplugin") = true
  · simp [hExact]
  · have hb : (flag.startsWith "-D" && !allowedBenignDefineFlags.contains flag) = true := by rw [hStart, hNotAllowed]; rfl
    simp only [hb, Bool.true_or, Bool.false_eq_true, ite_false, ite_true, Option.isSome_some, ite_self]

theorem deriveCModeVerified_rejects_cpp_driver (r : ObservedCompileRecipe)
    (hCpp : isCppDriverName r.compilerRealPath = true) :
    ∃ err, deriveCModeVerified r = .error err := by
  unfold deriveCModeVerified
  by_cases hp : r.parserVersion != currentParserVersion
  · exact ⟨_, by simp only [hp, ite_true]; rfl⟩
  · exact ⟨_, by simp only [hp, hCpp, Bool.or_true, ite_true]; rfl⟩

theorem deriveSectionAuditVerified_rejects_init_array (a : ObservedSectionAudit)
    (sec : String) (hMem : sec ∈ a.sections) (hForb : isForbiddenInitSectionName sec = true) :
    ∃ err, deriveSectionAuditVerified a = .error err := by
  unfold deriveSectionAuditVerified
  by_cases hf : !isSupportedAuditObjFormat a.objFormat
  · exact ⟨_, by simp only [hf, ite_true]; rfl⟩
  · by_cases ht : a.auditToolPath.isEmpty || !isValidSha256Hex a.auditToolSha256
    · exact ⟨_, by simp only [hf, ht, ite_true]; rfl⟩
    · by_cases ho : !isValidSha256Hex a.objSha256
      · exact ⟨_, by simp only [hf, ht, ho, ite_true]; rfl⟩
      · by_cases he : a.sections.isEmpty
        · exact ⟨_, by simp only [hf, ht, ho, he, ite_true]; rfl⟩
        · cases hFind : a.sections.find? isForbiddenInitSectionName with
          | some bad =>
            exact ⟨_, by simp only [hf, ht, ho, he]; rfl⟩
          | none =>
            have hNone := List.find?_eq_none.mp hFind sec hMem
            exact absurd hForb hNone

theorem buildVerifiedMemberReceipt_sound (hashFn : String → String)
    (recipe : ObservedCompileRecipe) (audit : ObservedSectionAudit)
    (rcpt : VerifiedMemberReceipt)
    (hOk : buildVerifiedMemberReceipt hashFn recipe audit = .ok rcpt) :
    deriveCModeVerified recipe = .ok () ∧
    deriveSectionAuditVerified audit = .ok () ∧
    recipe.objSha256 = audit.objSha256 ∧
    rcpt.objSha256 = recipe.objSha256 ∧
    rcpt.cSha256 = recipe.cSha256 ∧
    rcpt.hasInitArray = false ∧
    rcpt.cModeVerified = true ∧
    rcpt.sectionAuditVerified = true := by
  unfold buildVerifiedMemberReceipt at hOk
  cases hC : deriveCModeVerified recipe with
  | error e => simp [hC, bind, Except.bind] at hOk
  | ok uC =>
    cases uC
    cases hA : deriveSectionAuditVerified audit with
    | error e => simp [hC, hA, bind, Except.bind] at hOk
    | ok uA =>
      cases uA
      simp only [hC, hA, bind, Except.bind] at hOk
      by_cases hObjNe : recipe.objSha256 != audit.objSha256
      · simp [hObjNe, throw, throwThe, MonadExceptOf.throw] at hOk
      · simp only [hObjNe] at hOk
        have hObjEq : recipe.objSha256 = audit.objSha256 := by
          cases hEq : (recipe.objSha256 == audit.objSha256) with
          | true => exact beq_iff_eq.mp hEq
          | false => simp [bne, hEq] at hObjNe
        by_cases hBadHash : !isValidSha256Hex (hashFn (encodeCompileRecipeDigestInput recipe)) ||
                            !isValidSha256Hex (hashFn (encodeSectionAuditDigestInput audit))
        · simp [hBadHash, throw, throwThe, MonadExceptOf.throw] at hOk
        · simp only [hBadHash, pure, Except.pure] at hOk
          injection hOk with hEqRcpt
          subst hEqRcpt
          exact ⟨rfl, rfl, hObjEq, rfl, rfl, rfl, rfl, rfl⟩

end LakeportCli.InitSemanticSpec
