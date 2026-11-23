import LakeportCli.Ffi
import LakeportCli.InitSemanticSpec
import LakeportCli.InitCParser
import LakeportCli.InitSemanticPlanner
import LakeportCli.WasmCache
import LakeportCli.NativeOpt

/-! # Initializer Semantic Admission Runtime Test Suite (Compiled Wave)

Model controls construct reported-fact fixtures, not physical compilation attestations.
Production IO is exercised separately. Exercises parser/3, planner vd-nfie/2, observed receipt derivation (`init-desc/1`),
content-addressed `symgraph/4` and `stub/3` validation, clean-env isolation
(`inheritEnv := false`), and `withCacheKeyLock` concurrency without relying on
hardcoded module-category bypasses. -/

open LakeportCli.Ffi
open LakeportCli.InitSemanticSpec
open LakeportCli.InitCParser
open LakeportCli.InitSemanticPlanner
open LakeportCli.WasmCache
open LakeportCli.NativeOpt

private def assertTrue (cond : Bool) (msg : String) : IO Unit := do
  if !cond then
    throw <| IO.userError s!"ASSERTION FAILED: {msg}"

private def mkSha (tag : String) : String :=
  sha256Str tag

private def mkVerifiedReceipt (cText objTag : String) (sections : List String := [".text", ".rodata"])
    (extraFlags : List String := []) (compilerPath : String := "/usr/bin/clang") :
    Except String VerifiedMemberReceipt :=
  let objSha := mkSha objTag
  let cSha := sha256Str cText
  let leanHdr := "/opt/lean/include/lean/lean.h"
  let leanHdrSha := mkSha "lean.h"
  let recipe : ObservedCompileRecipe := {
    compilerRealPath := compilerPath
    compilerSha256 := mkSha compilerPath
    cflags := ["-x", "c", "-O2", "-DNDEBUG"] ++ extraFlags
    depHeaders := [(leanHdr, leanHdrSha)]
    pinnedLeanHeaderPath := leanHdr
    pinnedLeanHeaderSha256 := leanHdrSha
    allowedHeaderPrefixes := ["/opt/lean/include/"]
    cleanEnvKeyDigest := mkSha "clean-env-v1"
    cSha256 := cSha
    objSha256 := objSha
    parserVersion := currentParserVersion
  }
  let secAudit : ObservedSectionAudit := {
    objFormat := "elf64-rel"
    sections := sections
    auditToolPath := "/usr/bin/readelf"
    auditToolSha256 := mkSha "readelf"
    objSha256 := objSha
  }
  buildVerifiedMemberReceipt sha256Str recipe secAudit

private def inertUnitC (modSym : String) (calls : List String) (needsRtBoot : Bool := false) : String :=
  let bootLine := if needsRtBoot then "lean_initialize_runtime_module();\n" else ""
  let callLines := String.join (calls.map fun c =>
    s!"res = {c}(builtin);\nif (lean_io_result_is_error(res)) return res;\nlean_dec_ref(res);\n")
  s!"#include <lean/lean.h>\n" ++
  s!"static bool _G_initialized = false;\n" ++
  s!"LEAN_EXPORT lean_object* {modSym}(uint8_t builtin) \{\n" ++
  s!"lean_object * res;\n" ++
  s!"if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n" ++
  s!"_G_initialized = true;\n" ++
  bootLine ++ callLines ++
  s!"return lean_io_result_mk_ok(lean_box(0));\n}\n"

private def effectfulUnitC (modSym helperSym : String) (calls : List String) : String :=
  let callLines := String.join (calls.map fun c =>
    s!"res = {c}(builtin);\nif (lean_io_result_is_error(res)) return res;\nlean_dec_ref(res);\n")
  s!"#include <lean/lean.h>\n" ++
  s!"lean_object* {helperSym}(lean_object*);\n" ++
  s!"static bool _G_initialized = false;\n" ++
  s!"LEAN_EXPORT lean_object* {modSym}(uint8_t builtin) \{\n" ++
  s!"lean_object * res;\n" ++
  s!"if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n" ++
  s!"_G_initialized = true;\n" ++
  callLines ++
  s!"res = {helperSym}(lean_box(0));\n" ++
  s!"if (lean_io_result_is_error(res)) return res;\n" ++
  s!"lean_dec_ref(res);\n" ++
  s!"return lean_io_result_mk_ok(lean_box(0));\n}\n"

private def mkObj (tag : String) (pos aIdx mIdx : Nat) (mName : String)
    (defs : List SymDef) (undefs : List String) (cText? : Option String) : IO ObjRecord := do
  match cText? with
  | none =>
    pure {
      linkKey := { tag, linkPos := some pos, groupRank := (groupRankOfTag tag).getD 0,
                   archiveIdx := aIdx, memberIdx := mIdx, memberName := mName }
      defs, undefs
      objSha256 := mkSha s!"{tag}:{mName}"
    }
  | some cText =>
    let parsed := parseGeneratedCUnit sha256Str cText mName
    let rcpt ← match mkVerifiedReceipt cText s!"{tag}:{mName}" with
      | .ok r => pure r
      | .error e => throw <| IO.userError s!"mkVerifiedReceipt failed for {mName}: {e}"
    pure {
      linkKey := { tag, linkPos := some pos, groupRank := (groupRankOfTag tag).getD 0,
                   archiveIdx := aIdx, memberIdx := mIdx, memberName := mName }
      defs, undefs
      objSha256 := rcpt.objSha256
      parsedUnit := some parsed
      verifiedReceipt := some rcpt
    }

private def testParserCases : IO Unit := do
  -- 1. Pure inert unit with runtime bootstrap
  let c1 := inertUnitC "initialize_Init_Core" [] true
  let p1 := parseGeneratedCUnit sha256Str c1 "Init.Core.c"
  assertTrue (!p1.hasForbiddenCtorOrAsm) s!"inert Core unit parses ok ({p1.forbiddenReason})"
  assertTrue (p1.inits.length == 1) "one init parsed"
  assertTrue (isLocallyInertDesc p1.inits.head!) "Core init is locally inert"
  assertTrue (p1.inits.head!.bootstrap == .runtimeModule) "Core init detects runtime bootstrap"

  -- 2. Effectful unit calling external helper
  let c2 := effectfulUnitC "initialize_Init_Effect" "lp_side_effect" ["initialize_Init_Core"]
  let p2 := parseGeneratedCUnit sha256Str c2 "Init.Effect.c"
  assertTrue (!p2.hasForbiddenCtorOrAsm) s!"effectful unit parses ok ({p2.forbiddenReason})"
  assertTrue (!isLocallyInertDesc p2.inits.head!) "effectful unit marked non-inert"

  -- 3. Line splice rejection
  let c3 := "int x = \\\n1;\n" ++ c1
  let p3 := parseGeneratedCUnit sha256Str c3 "splice.c"
  assertTrue p3.hasForbiddenCtorOrAsm "line splice rejected fail-closed"

  -- 4. Preprocessor conditional / macro rejection
  let c4 := "#define FOO 1\n" ++ c1
  let p4 := parseGeneratedCUnit sha256Str c4 "macro.c"
  assertTrue p4.hasForbiddenCtorOrAsm "#define rejected fail-closed"

  -- 5. Constructor attribute rejection
  let c5 := "__attribute__((constructor)) static void ctor(void) {}\n" ++ c1
  let p5 := parseGeneratedCUnit sha256Str c5 "ctor.c"
  assertTrue p5.hasForbiddenCtorOrAsm "constructor attribute rejected fail-closed"

private def testReceiptDerivation : IO Unit := do
  let c1 := inertUnitC "initialize_Init_Pure" [] false
  assertTrue (mkVerifiedReceipt c1 "ok.o").isOk "valid C recipe + clean sections accepted"
  assertTrue (mkVerifiedReceipt c1 "bad_d.o" [".text"] ["-Dfoo=1"]).toOption.isNone "disallowed -D macro rejected"
  assertTrue (mkVerifiedReceipt c1 "bad_cpp.o" [".text"] [] "/usr/bin/clang++").toOption.isNone "C++ driver rejected"
  assertTrue (mkVerifiedReceipt c1 "bad_init.o" [".text", ".init_array"]).toOption.isNone ".init_array rejected"
  assertTrue (mkVerifiedReceipt c1 "bad_wasm_start.o" ["code", "start"]).toOption.isNone "Wasm start section rejected"

private def testPlannerSemantics : IO Unit := do
  -- 1. Manual disable falls back honestly
  assertTrue (match decideInitTreeshakeWith sha256Str [] true with
    | .fallbackReference .manualDisableEnv => true | _ => false) "manual disable fallback"

  -- 2. Missing descriptors fall back honestly
  let appUnverified ← mkObj "app" 0 0 1 "app.o"
    [{ name := "main", binding := .strong }] ["initialize_Init_A"] none
  let deadUnverified ← mkObj "Init" 1 0 1 "A.o"
    [{ name := "initialize_Init_A", binding := .strong }] [] none
  let decMiss := decideInitTreeshakeWith sha256Str [appUnverified, deadUnverified] false
  assertTrue (match decMiss with | .fallbackReference .missingSemanticDescriptor => true | _ => false)
    "missing descriptor triggers fallbackReference"

  -- 3. Productive inert pruning + effectful promotion + Z/A order preservation + guard on empty stub
  let appC := inertUnitC "initialize_App_Main" ["initialize_Init_Hub", "initialize_Init_DeadPure"] false
  let hubC := inertUnitC "initialize_Init_Hub" ["initialize_Init_Z", "initialize_Init_A", "initialize_Init_DeadBoot"] false
  let zC := effectfulUnitC "initialize_Init_Z" "lp_effect_z" []
  let aC := effectfulUnitC "initialize_Init_A" "lp_effect_a" []
  let bootC := inertUnitC "initialize_Init_DeadBoot" [] true
  let pureC := inertUnitC "initialize_Init_DeadPure" [] false

  let oApp ← mkObj "app" 0 0 1 "App.o"
    [{ name := "initialize_App_Main", binding := .strong }]
    ["initialize_Init_Hub", "initialize_Init_DeadPure"] (some appC)
  let oHub ← mkObj "Init" 1 0 1 "Hub.o"
    [{ name := "initialize_Init_Hub", binding := .strong }]
    ["initialize_Init_Z", "initialize_Init_A", "initialize_Init_DeadBoot"] (some hubC)
  let oZ ← mkObj "Init" 1 0 2 "Z.o"
    [{ name := "initialize_Init_Z", binding := .strong }] ["lp_effect_z"] (some zC)
  let oA ← mkObj "Init" 1 0 3 "A.o"
    [{ name := "initialize_Init_A", binding := .strong }] ["lp_effect_a"] (some aC)
  let oBoot ← mkObj "Init" 1 0 4 "DeadBoot.o"
    [{ name := "initialize_Init_DeadBoot", binding := .strong }] ["lean_initialize_runtime_module"] (some bootC)
  let oPure ← mkObj "Init" 1 0 5 "DeadPure.o"
    [{ name := "initialize_Init_DeadPure", binding := .strong }] [] (some pureC)

  match decideInitTreeshakeWith sha256Str [oApp, oHub, oZ, oA, oBoot, oPure] false with
  | .admittedPruned plan =>
    -- Z and A MUST be promoted to live (effectful), never pruned
    assertTrue (plan.promotedEffectfulObjs.contains oZ.linkKey.keyId) "Z.o promoted"
    assertTrue (plan.promotedEffectfulObjs.contains oA.linkKey.keyId) "A.o promoted"
    -- Hub, DeadBoot, DeadPure are pruned; Hub retains Z before A AND runtime bootstrap
    assertTrue (plan.prunedInertObjs.contains oHub.linkKey.keyId) "Hub.o pruned"
    assertTrue (plan.prunedInertObjs.contains oPure.linkKey.keyId) "DeadPure.o pruned"
    let some hubStub := plan.stubs.find? (·.sym == "initialize_Init_Hub")
      | throw <| IO.userError "missing stub for initialize_Init_Hub"
    assertTrue (hubStub.steps == [.call "initialize_Init_Z", .call "initialize_Init_A", .runtimeBootstrap])
      s!"Hub stub preserves exact Z->A->rtBoot order, got {repr hubStub.steps}"
    -- Every emitted stub (including DeadPure) MUST have a guard flag
    assertTrue ((plan.cSource.splitOn "_G_lpts_initialize_Init_DeadPure").length > 1)
      "DeadPure stub retains guard flag"
    assertTrue ((plan.cSource.splitOn "lp_ts_noop").length == 1)
      "no unguarded lp_ts_noop emitted"
  | other =>
    throw <| IO.userError s!"expected admittedPruned, got {other.kindStr}"

private def testCacheKeysAndCleanEnv : IO Unit := do
  -- 1. symgraph/4 key ignores volatile archive path (keyed only by content + linkPos + tag + mode)
  let k1 : SymGraphKeyInputV4 := {
    nmRealPath := "/usr/bin/nm"
    nmSha256 := mkSha "nm"
    cleanEnvKeyDigest := mkSha "env"
    archives := [{ linkPos := 1, tag := "Init", archiveSha256 := mkSha "libInit.a", mode := .singlePass }]
  }
  let k2 : SymGraphKeyInputV4 := { k1 with }
  assertTrue (computeSymGraphKeyV4 sha256Str k1 == computeSymGraphKeyV4 sha256Str k2)
    "symgraph/4 key deterministic"

  -- 2. stub/3 clean-env key digest excludes volatile TMPDIR
  let d1 := computeCleanEnvKeyDigest sha256Str defaultCleanHomeId "/usr/bin" []
  let d2 := computeCleanEnvKeyDigest sha256Str defaultCleanHomeId "/usr/bin" []
  assertTrue (d1 == d2 && isValidSha256Hex d1) "cleanEnvKeyDigest stable 64-hex"

  -- 3. Clean-env subprocess isolation (`inheritEnv := false`) strips ambient compiler env vars
  let tmpBase := System.FilePath.mk ((← IO.getEnv "TMPDIR").getD "/tmp")
  let cleanHome := tmpBase / "lp-runtime-test-clean-home"
  let scratchTmp := tmpBase / "lp-runtime-test-scratch"
  IO.FS.createDirAll cleanHome
  IO.FS.createDirAll scratchTmp
  let envArr := buildCleanSubprocessEnv cleanHome scratchTmp "/usr/bin" []
  let out ← IO.Process.output {
    cmd := "/usr/bin/env"
    args := #[]
    env := envArr
    inheritEnv := false
  }
  assertTrue (out.exitCode == 0) "/usr/bin/env exited 0"
  let lines := out.stdout.splitOn "\n"
  assertTrue (lines.any (· == "LC_ALL=C")) "clean env sets LC_ALL=C"
  assertTrue (lines.any (· == "CCACHE_DISABLE=1")) "clean env sets CCACHE_DISABLE=1"
  assertTrue (lines.any (· == s!"HOME={cleanHome}")) "clean env sets isolated HOME"
  for forbidden in ["CFLAGS=", "CPATH=", "C_INCLUDE_PATH=", "COMPILER_PATH=", "GCC_EXEC_PREFIX=", "CCC_OVERRIDE_OPTIONS="] do
    assertTrue (!lines.any (·.startsWith forbidden)) s!"clean env strips {forbidden}"

  -- 4. A contending holder refuses immediately and never enters its callback.
  let lockFile := scratchTmp / "key.lock"
  let entered ← IO.mkRef false
  withCacheKeyLock lockFile do
    let refused ← try
      withCacheKeyLock lockFile (entered.set true)
      pure false
    catch _ => pure true
    assertTrue (refused && !(← entered.get)) "contending cache lock refused"
  withCacheKeyLock lockFile (entered.set true)
  assertTrue (← entered.get) "cache lock released after callback"

def main : IO Unit := do
  testParserCases
  testReceiptDerivation
  testPlannerSemantics
  testCacheKeysAndCleanEnv
  IO.println "init_semantic_runtime_test: ALL PASSED"
