import Lean
import LakeportCli.InitSemanticSpec
import LakeportCli.InitCParser
import LakeportCli.InitSemanticPlanner

open Lean Elab Command in
run_elab do
  let subjects : List String := ["LakeportCli.InitSemanticSpec.applyDecision_fallback_exact", "LakeportCli.InitSemanticSpec.applyDecision_rejected_exact", "LakeportCli.InitSemanticSpec.simState_empty", "LakeportCli.InitSemanticSpec.bootClosed_empty", "LakeportCli.InitSemanticSpec.simStateStrong_empty", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.mem_of_contains_true", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.contains_true_of_mem", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.contains_false_of_not_mem", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.contains_cons_self", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.contains_cons_of_ne", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.contains_cons_of_contains", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.foldl_localEvents_trace_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.foldl_localEvents_visited", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.foldl_localEvents_bootstrapped", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.foldl_localEvents_trace_eq", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalSteps_trace_mono", "LakeportCli.InitSemanticSpec.evalInitFuel_trace_mono", "LakeportCli.InitSemanticSpec.evalInitSeqFuel_trace_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.noDiverge_of_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalSteps_boot_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalInitFuel_boot_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalSteps_visited_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalInitFuel_visited_mono", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.inertPurePost_trans", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalInitFuel_inert_core", "LakeportCli.InitSemanticSpec.bootClosed_empty_implies_bootstrapped", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalInitFuel_inert_needsRt", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalInitFuel_inert_noRt", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.simStateStrong_of_bootClosed", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.simStateStrong_step_rtBoot", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.simStateStrong_add_nonInert", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.not_inertBootReachable_of_not_mem", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.filterStubSteps_inert_noRt_eq_nil", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.filterStubSteps_inert_allRt", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.filterStubSteps_inert_needsRt_cons", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalSteps_only_rtBoot_when_bootTrue", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalSteps_rtBoot_cons_only", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalSteps_same_steps_sim", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.filterStubSteps_simulates", "LakeportCli.InitSemanticSpec.prunePreservesSimInvariantStrong", "_private.LakeportCli.InitSemanticSpec.0.LakeportCli.InitSemanticSpec.evalInitSeqFuel_trace_mono_aux", "LakeportCli.InitSemanticSpec.prunePreservesAdmissibleSeq", "LakeportCli.InitSemanticSpec.prunePreservesAdmissibleObservableTrace", "LakeportCli.InitSemanticSpec.prunePreservesObservableTrace_of_allInertStubbed", "LakeportCli.InitSemanticSpec.isDisallowedCompilerFlag_rejects_macro_D", "LakeportCli.InitSemanticSpec.deriveCModeVerified_rejects_cpp_driver", "LakeportCli.InitSemanticSpec.deriveSectionAuditVerified_rejects_init_array", "LakeportCli.InitSemanticSpec.buildVerifiedMemberReceipt_sound", "LakeportCli.InitCParser.parseGeneratedCUnit_rejects_lineSplice", "LakeportCli.InitCParser.parseGeneratedCUnit_stamps_parserVersion", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.findSome?_eq_some_iff", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.findVerifiedLocalInertDesc_sound", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.descToSteps_call_iff", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.descToSteps_no_fullLean", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.descToSteps_no_rtBoot", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.descToSteps_has_rtBoot", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.locallyInertDesc_implies_semanticallyLocallyInert", "_private.LakeportCli.InitSemanticPlanner.0.LakeportCli.InitSemanticPlanner.rtWitness_implies_reachable", "LakeportCli.InitSemanticPlanner.verifyComputedPlan_sound", "LakeportCli.InitSemanticPlanner.decideInitTreeshakeWith_sound", "LakeportCli.InitSemanticPlanner.decideInitTreeshakeWith_manualDisable_fallback", "LakeportCli.InitSemanticPlanner.decideInitTreeshakeWith_empty_fallback", "LakeportCli.InitSemanticPlanner.emitNonFlatteningCStubs_rejects_unguarded"]
  for subject in subjects do
    let name := subject.splitOn "." |>.foldl (fun n p =>
      match p.toNat? with
      | some i => Lean.Name.num n i
      | none => Lean.Name.str n p) Lean.Name.anonymous
    match (← getEnv).find? name with
    | some (.thmInfo _) => pure ()
    | _ => throwError "missing theorem subject: {subject}"
    let axs ← Lean.collectAxioms name
    let allowed := ["propext", "Classical.choice", "Quot.sound"]
    unless axs.all (fun a => allowed.contains a.toString) do
      throwError "forbidden axiom for {subject}: {axs}"
    logInfo m!"AXIOM_AUDIT|{subject}|{String.intercalate "," (axs.toList.map Name.toString)}"

open LakeportCli.InitSemanticSpec

theorem spec_unknown_control : (evalInitFuel (fun _ => none) 1 "missing" ExecState.empty).1.traceRev =
    [.unknownExternal "missing"] := by decide
theorem spec_zero_fuel_control : (evalInitFuel (fun _ => none) 0 "missing" ExecState.empty).1.traceRev =
    [.diverge "missing"] := by decide
theorem spec_bootstrap_idempotent_control :
    (evalSteps (fun _ s => (s, none)) [.runtimeBootstrap, .runtimeBootstrap] ExecState.empty).1.traceRev =
    [.runtimeBootstrap] := by decide
#print axioms spec_unknown_control
#print axioms spec_zero_fuel_control
#print axioms spec_bootstrap_idempotent_control

open LakeportCli.InitCParser LakeportCli.InitSemanticPlanner

def fixtureHash (_ : String) : String := "1111111111111111111111111111111111111111111111111111111111111111"
def fixtureGuard : String := "static bool _G_initialized = false;\n"
def fixtureFn (localLines : String) : String :=
  "LEAN_EXPORT lean_object* initialize_Example(uint8_t builtin) {\n" ++
  "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n" ++
  "_G_initialized = true;\n" ++ localLines ++
  "return lean_io_result_mk_ok(lean_box(0));\n}\n"
def fixtureBase : String := "#include <lean/lean.h>\n" ++ fixtureGuard ++ fixtureFn ""
def fixtureHelper (rhs : String) : String :=
  "#include <lean/lean.h>\nstatic lean_object* l_Example_closed__0;\n" ++ fixtureGuard ++
  "static lean_object* _init_l_Example_closed__0(void) {\nlean_object* x_1;\n" ++
  "x_1 = " ++ rhs ++ ";\nreturn x_1;\n}\n" ++
  fixtureFn "l_Example_closed__0 = _init_l_Example_closed__0();\nlean_mark_persistent(l_Example_closed__0);\n"

def parsedInert (text : String) : Bool :=
  let p := parseGeneratedCUnit fixtureHash text "fixture"
  !p.hasForbiddenCtorOrAsm && p.inits.length == 1 &&
    p.inits.all (fun d => match d.localEffect with
      | .pureNoLocal | .pureLocalConsts _ => true
      | .effectfulOrUnknown _ => false)

def parsedEffectful (text : String) : Bool :=
  let p := parseGeneratedCUnit fixtureHash text "fixture"
  !p.hasForbiddenCtorOrAsm && p.inits.length == 1 &&
    p.inits.all (fun d => match d.localEffect with
      | .effectfulOrUnknown _ => true
      | _ => false)

def checkControl (label : String) (ok : Bool) : IO Unit := do
  unless ok do throw (IO.userError s!"FAILED {label}")
  IO.println s!"CONTROL_PASS|{label}"

def emittedOrderOk (code : String) : Bool :=
  (code.splitOn "  res = initialize_ASecond(builtin);").length == 2 &&
  (code.splitOn "  lean_initialize_runtime_module();").length == 2 &&
  match code.splitOn "  res = initialize_ZFirst(builtin);" with
  | [_, afterZ] =>
    match afterZ.splitOn "  lean_initialize_runtime_module();" with
    | [beforeBoot, afterBoot] =>
      hasSubstring beforeBoot "if (lean_io_result_is_error(res)) return res;" &&
      hasSubstring beforeBoot "lean_dec_ref(res);" &&
      !hasSubstring beforeBoot "res = initialize_ASecond(builtin);" &&
      hasSubstring afterBoot "res = initialize_ASecond(builtin);"
    | _ => false
  | _ => false

/-- Synthetic model records only. These are not observed C compilation receipts. -/
def modelReceipt : VerifiedMemberReceipt :=
  { objSha256 := fixtureHash "obj"
    cSha256 := fixtureHash fixtureBase
    parserVersion := currentParserVersion
    compileRecipeSha256 := fixtureHash "recipe"
    leanHeaderSha256 := fixtureHash "header"
    sectionAuditSha256 := fixtureHash "sections"
    cleanEnvKeyDigest := fixtureHash "environment"
    hasInitArray := false
    cModeVerified := true
    sectionAuditVerified := true }

def modelApp : ObjRecord :=
  { linkKey := { tag := "app", linkPos := some 0, groupRank := 0, archiveIdx := 0, memberIdx := 0, memberName := "app.o" }
    defs := [{ name := "initialize_App", binding := .strong }]
    undefs := ["initialize_Example"] }

def modelArchive : ObjRecord :=
  { linkKey := { tag := "closure", linkPos := some 1, groupRank := 1, archiveIdx := 0, memberIdx := 0, memberName := "example.o" }
    defs := [{ name := "initialize_Example", binding := .strong }]
    undefs := []
    objSha256 := fixtureHash "obj"
    parsedUnit := some (parseGeneratedCUnit fixtureHash fixtureBase "example")
    verifiedReceipt := some modelReceipt }

def main : IO Unit := do
  checkControl "parser-positive-guarded" (parsedInert fixtureBase)
  checkControl "parser-positive-local-box" (parsedInert (fixtureHelper "lean_box(0)"))
  checkControl "parser-unknown-helper-call" (parsedEffectful (fixtureHelper "unknown_ffi()"))
  checkControl "parser-uninitialized-global-read"
    (parsedEffectful (fixtureHelper "l_Example_closed__0"))
  for (label, fragment) in [
      ("parser-forbidden-include", "#include \"evil.h\"\n"),
      ("parser-forbidden-macro", "#define lean_initialize_runtime_module() unknown_ffi()\n"),
      ("parser-line-splice", "\\\n") ] do
    checkControl label (parseGeneratedCUnit fixtureHash (fragment ++ fixtureBase) "fixture").hasForbiddenCtorOrAsm
  checkControl "planner-empty-reference" (match decideInitTreeshakeWith fixtureHash [] false with
    | .fallbackReference (.noPrunableInertInit _) => true
    | _ => false)
  checkControl "planner-manual-reference" (match decideInitTreeshakeWith fixtureHash [] true with
    | .fallbackReference .manualDisableEnv => true
    | _ => false)
  checkControl "planner-model-records-admit"
    (match decideInitTreeshakeWith fixtureHash [modelApp, modelArchive] false with
    | .admittedPruned plan =>
      plan.prunedInertObjs.contains modelArchive.linkKey.keyId &&
      plan.stubs.any (fun st => st.sym == "initialize_Example" && st.guarded)
    | _ => false)
  checkControl "planner-model-missing-receipt-refuses"
    (match decideInitTreeshakeWith fixtureHash [modelApp, { modelArchive with verifiedReceipt := none }] false with
    | .fallbackReference _ => true
    | _ => false)
  let wrongReceipt := { modelReceipt with cSha256 := "2222222222222222222222222222222222222222222222222222222222222222" }
  checkControl "planner-model-source-digest-mismatch-refuses"
    (match decideInitTreeshakeWith fixtureHash [modelApp, { modelArchive with verifiedReceipt := some wrongReceipt }] false with
    | .fallbackReference _ => true
    | _ => false)
  let bad : StubEntry := { sym := "initialize_Bad", guarded := false, steps := [], isNoop := true }
  checkControl "emitter-unguarded-refusal" (match emitNonFlatteningCStubs [bad] with
    | .error _ => true
    | .ok _ => false)
  let good : StubEntry :=
    { sym := "initialize_Good"
      guarded := true
      steps := [.call "initialize_ZFirst", .runtimeBootstrap, .call "initialize_ASecond"]
      isNoop := false }
  match emitNonFlatteningCStubs [good] with
  | .error e => throw (IO.userError s!"emitter rejected valid order control: {e}")
  | .ok code =>
    checkControl "emitter-exact-direct-order" (emittedOrderOk code)
    let reversed := code.replace "initialize_ZFirst" "initialize_TEMP"
      |>.replace "initialize_ASecond" "initialize_ZFirst"
      |>.replace "initialize_TEMP" "initialize_ASecond"
    checkControl "order-oracle-rejects-reversal" (!emittedOrderOk reversed)
    checkControl "order-oracle-rejects-missing-error-check"
      (!emittedOrderOk (code.replace "if (lean_io_result_is_error(res)) return res;" ""))
  IO.println "INIT_PURE_CONTROLS_OK"
