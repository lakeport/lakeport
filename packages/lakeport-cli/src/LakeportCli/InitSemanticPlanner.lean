import LakeportCli.InitSemanticSpec
import LakeportCli.InitCParser

/-!
# LakeportCli.InitSemanticPlanner

Pure total Lean 4.35 implementation of the Verified Descriptor-Driven Non-Flattening
Inert Elimination (`vd-nfie/2`) planner, C stub emitter, certified plan checker
(`verifyComputedPlan`), and end-to-end soundness theorems connecting the ACTUAL executed
`decideInitTreeshakeWith` directly to `InitSemanticSpec.prunePreservesAdmissibleObservableTrace`.
The theorem requires the explicit `ProgramMatchesVerifiedObjs` model/TCB premise.
It does not certify the emitted C string, compilation, archive extraction or host runtime.

All functions are pure and total (zero `partial`, zero `unsafe`, zero `sorry`, zero custom `axiom`).
-/

namespace LakeportCli.InitSemanticPlanner

open LakeportCli.InitSemanticSpec

deriving instance ReflBEq for BootstrapKind
deriving instance ReflBEq for InitStep
deriving instance LawfulBEq for BootstrapKind
deriving instance LawfulBEq for InitStep

/-! ## Pure Utility Helpers -/

private def sortStrings (xs : List String) : List String :=
  (xs.toArray.qsort (· < ·)).toList

private def dedupSortStrings (xs : List String) : List String :=
  let arr := xs.toArray.qsort (· < ·)
  (arr.foldl (init := []) fun acc s =>
    match acc with
    | last :: _ => if last == s then acc else s :: acc
    | [] => [s]).reverse

private def lookupAssoc {α : Type} (xs : List (String × α)) (k : String) : Option α :=
  (xs.find? (fun p => p.1 == k)).map Prod.snd

private def insertAssoc {α : Type} (xs : List (String × α)) (k : String) (v : α) : List (String × α) :=
  (k, v) :: xs.filter (fun p => p.1 != k)

private def sortObjsByLinkKey (objs : List ObjRecord) : List ObjRecord :=
  (objs.toArray.qsort (fun a b => ObjLinkKey.lt a.linkKey b.linkKey)).toList

private def sortStubsBySym (stubs : List StubEntry) : List StubEntry :=
  (stubs.toArray.qsort (fun a b => a.sym < b.sym)).toList

def isLocallyInertDesc (d : InitDesc) : Bool :=
  d.guardVar.isSome &&
  d.bootstrap != .fullLean &&
  match d.localEffect with
  | .pureNoLocal => true
  | .pureLocalConsts _ => true
  | .effectfulOrUnknown _ => false

def descToSemanticNode (d : InitDesc) : SemanticInitNode :=
  { sym := d.sym
    guarded := d.guardVar.isSome
    steps := descToSteps d
    localEvents := []
    errorCode := none }

/-! ## Structural Input Validation & Conservative Symbol Provider Collection -/

private def validateObjsStructure (objs : List ObjRecord) : Option RejectReason :=
  let rec go (xs : List ObjRecord) (seenKeys : List String) : Option RejectReason :=
    match xs with
    | [] => none
    | o :: rest =>
      let oid := o.linkKey.keyId
      if seenKeys.contains oid then
        some (.duplicateObjectKey oid)
      else if (groupRankOfTag o.linkKey.tag).isNone then
        some (.invalidObjectTag o.linkKey.tag)
      else
        let badDef? := o.defs.findSome? fun sd =>
          if isModInitSym sd.name && !isValidCIdent sd.name then some sd.name else none
        match badDef? with
        | some s => some (.invalidInitCIdent s)
        | none =>
          let badUndef? := (o.undefs ++ o.weakUndefs).findSome? fun u =>
            if isModInitSym u && !isValidCIdent u then some u else none
          match badUndef? with
          | some s => some (.invalidInitCIdent s)
          | none => go rest (oid :: seenKeys)
  go objs []

structure ProviderEntry where
  oid     : String
  tag     : String
  binding : SymBinding
  deriving DecidableEq, Repr, BEq

def collectSymbolProviders (orderedObjs : List ObjRecord) :
    List (String × List ProviderEntry) × List (String × List String) :=
  let (symProvsRev, archInitProvsRev) :=
    orderedObjs.foldl (init := ([], [])) fun (sp, aip) o =>
      let oid := o.linkKey.keyId
      let tag := o.linkKey.tag
      o.defs.foldl (init := (sp, aip)) fun (spAcc, aipAcc) sd =>
        let entry : ProviderEntry := { oid, tag, binding := sd.binding }
        let curSp := (lookupAssoc spAcc sd.name).getD []
        let spAcc' := insertAssoc spAcc sd.name (entry :: curSp)
        let aipAcc' :=
          if tag != "app" && isModInitSym sd.name then
            let curAip := (lookupAssoc aipAcc sd.name).getD []
            if curAip.contains oid then aipAcc
            else insertAssoc aipAcc sd.name (oid :: curAip)
          else aipAcc
        (spAcc', aipAcc')
  (symProvsRev.map (fun (k, vs) => (k, vs.reverse)),
   archInitProvsRev.map (fun (k, vs) => (k, vs.reverse)))

/-- Resolve unique symbol owners for initializer lookups (first app strong, else first app,
    else first archive provider). Non-init extraction NEVER relies on a single global owner
    when multiple archive providers exist; `drainNonInitBfs` conservatively falls back. -/
def resolveInitOwnerMap (symProviders : List (String × List ProviderEntry)) : List (String × String) :=
  symProviders.filterMap fun (sym, provs) =>
    if !isModInitSym sym then none
    else
      match provs.find? (fun p => p.tag == "app" && p.binding == .strong) with
      | some p => some (sym, p.oid)
      | none =>
        match provs.find? (fun p => p.tag == "app") with
        | some p => some (sym, p.oid)
        | none =>
          match provs with
          | p :: _ => some (sym, p.oid)
          | [] => none

/-! ## Bidirectional Descriptor + Receipt + `nm` Cross-Check -/

def crossCheckObjectDescriptors (o : ObjRecord) (liveUndefs : List String) :
    Except String (List (String × InitDesc)) :=
  if o.ltoBitcode then
    .error s!"unsupported_lto_bitcode_bridge:{o.linkKey.keyId}"
  else if o.hasInitArray then
    .error s!"has_init_array_or_ctor_section:{o.linkKey.keyId}"
  else
    match o.parsedUnit with
    | none => .error "missing_semantic_descriptor"
    | some pu =>
      if pu.parserVersion != currentParserVersion then
        .error s!"parser_version_mismatch:{pu.parserVersion}"
      else if !isValidSha256Hex pu.sourceSha256 then
        .error "invalid_parsed_unit_source_sha256"
      else if pu.hasForbiddenCtorOrAsm then
        .error s!"forbidden_ctor_or_asm:{pu.forbiddenReason}"
      else
        match o.verifiedReceipt with
        | none => .error "missing_compile_receipt_binding"
        | some r =>
          if !isValidSha256Hex o.objSha256 then
            .error "missing_or_invalid_obj_sha256"
          else if r.objSha256 != o.objSha256 then
            .error "compile_receipt_obj_sha_mismatch"
          else if r.cSha256 != pu.sourceSha256 then
            .error "compile_receipt_c_sha_mismatch"
          else if r.parserVersion != currentParserVersion then
            .error s!"compile_receipt_parser_version_mismatch:{r.parserVersion}"
          else if !isValidSha256Hex r.compileRecipeSha256 then
            .error "invalid_compile_recipe_sha256"
          else if !isValidSha256Hex r.leanHeaderSha256 then
            .error "invalid_lean_header_sha256"
          else if !isValidSha256Hex r.sectionAuditSha256 then
            .error "invalid_section_audit_sha256"
          else if !isValidSha256Hex r.cleanEnvKeyDigest then
            .error "invalid_clean_env_key_digest"
          else if !r.sectionAuditVerified then
            .error "section_audit_unverified"
          else if r.hasInitArray then
            .error "compile_receipt_has_init_array"
          else if !r.cModeVerified then
            .error "compiler_c_mode_unverified"
          else
            -- Check duplicate descriptors & source sha match
            let descBuild : Except String (List (String × InitDesc)) :=
              pu.inits.foldlM (init := []) fun acc d =>
                if (lookupAssoc acc d.sym).isSome then
                  .error s!"duplicate_init_desc_in_parsed_unit:{d.sym}"
                else if d.sourceSha256 != pu.sourceSha256 then
                  .error s!"init_desc_source_sha_mismatch:{d.sym}"
                else
                  .ok ((d.sym, d) :: acc)
            match descBuild with
            | .error e => .error e
            | .ok descMapRev =>
              let descMap := descMapRev.reverse
              let nmInitDefs := dedupSortStrings (o.defs.filterMap fun sd =>
                if isModInitSym sd.name then some sd.name else none)
              let descInitSyms := dedupSortStrings (descMap.map Prod.fst)
              if nmInitDefs != descInitSyms then
                .error s!"nm_desc_init_bijection_mismatch:{o.linkKey.keyId}"
              else
                let nmAllUndefs := dedupSortStrings (o.undefs ++ o.weakUndefs)
                let nmInitUndefs := dedupSortStrings (nmAllUndefs.filter isModInitSym)
                let allParsedCalls := dedupSortStrings (descMap.foldl (init := []) fun acc (_, d) =>
                  let cs := if d.selfTailReturn then d.calls.filter (· != d.sym) else d.calls
                  cs ++ acc)
                let missingInNm := allParsedCalls.filter (fun c => !nmInitUndefs.contains c && !nmInitDefs.contains c)
                let extraInNm := nmInitUndefs.filter (fun u => !allParsedCalls.contains u)
                if !missingInNm.isEmpty then
                  .error s!"parsed_call_absent_from_nm:{o.linkKey.keyId}"
                else if !extraInNm.isEmpty then
                  .error s!"nm_extra_init_undefs_unparsed:{o.linkKey.keyId}"
                else
                  let anyFullLean := descMap.any (fun (_, d) => d.bootstrap == .fullLean)
                  if nmAllUndefs.contains "lean_initialize" && !anyFullLean then
                    .error s!"nm_unexpected_full_lean_bootstrap:{o.linkKey.keyId}"
                  else
                    -- Dead-store isolation check against live strong+weak undefs
                    let leakedGlobal? := descMap.findSome? fun (_, d) =>
                      match d.localEffect with
                      | .pureLocalConsts localGlobals =>
                        localGlobals.find? (fun g => liveUndefs.contains g)
                      | _ => none
                    match leakedGlobal? with
                    | some leaked => .error s!"local_const_referenced_by_live:{leaked}"
                    | none => .ok descMap

/-! ## Non-Init Liveness BFS & Effectful Promotion Fixed Point -/

private def drainNonInitBfsAux
    (objById : List (String × ObjRecord))
    (symProviders : List (String × List ProviderEntry))
    : Nat → List String → List String → Except (String × List String) (List String)
  | 0, _, liveObjs => .ok liveObjs
  | _, [], liveObjs => .ok liveObjs
  | fuel + 1, cur :: restQueue, liveObjs =>
    match lookupAssoc objById cur with
    | none => drainNonInitBfsAux objById symProviders fuel restQueue liveObjs
    | some curObj =>
      let strongDemands := curObj.undefs.filter (fun u => !isModInitSym u) |>.map (fun u => (u, false))
      let commonDemands := curObj.defs.filterMap fun sd =>
        if sd.binding == .common && !isModInitSym sd.name then some (sd.name, true) else none
      let demanded := strongDemands ++ commonDemands
      let stepRes : Except (String × List String) (List String × List String) :=
        demanded.foldlM (init := (liveObjs, restQueue)) fun (liveAcc, qAcc) (sym, fromCommon) =>
          match lookupAssoc symProviders sym with
          | none => .ok (liveAcc, qAcc)
          | some provs =>
            if !fromCommon && provs.any (fun p => p.tag == "app" && p.binding == .strong) then
              .ok (liveAcc, qAcc)
            else
              let archProvs0 := provs.filter (fun p => p.tag != "app")
              let archProvs := if fromCommon then archProvs0.filter (fun p => p.binding == .strong) else archProvs0
              match archProvs with
              | [] => .ok (liveAcc, qAcc)
              | [single] =>
                if liveAcc.contains single.oid then .ok (liveAcc, qAcc)
                else .ok (single.oid :: liveAcc, qAcc ++ [single.oid])
              | _ =>
                let pDesc := archProvs.map (fun p => s!"{p.oid}({p.binding.toTag})")
                .error (sym, pDesc)
      match stepRes with
      | .error amb => .error amb
      | .ok (liveNext, qNext) =>
        drainNonInitBfsAux objById symProviders fuel qNext liveNext

private structure PromotionState where
  liveObjs          : List String
  promotedEffectful : List String
  verifiedDescs     : List (String × InitDesc)
  verifiedObjIds    : List String
  failureReasons    : List (String × String)

private def walkInitWorklistAux
    (objById : List (String × ObjRecord))
    (initOwners : List (String × String))
    (liveObjs : List String)
    (liveUndefs : List String)
    : Nat → List String → List String → List (String × InitDesc) → List String →
      Sum (String × String) (List (String × InitDesc) × List String)
  | 0, _, _, vDescs, vObjs => .inr (vDescs, vObjs)
  | _, [], _, vDescs, vObjs => .inr (vDescs, vObjs)
  | fuel + 1, isym :: restW, seenInits, vDescs, vObjs =>
    match lookupAssoc initOwners isym with
    | none => walkInitWorklistAux objById initOwners liveObjs liveUndefs fuel restW seenInits vDescs vObjs
    | some owner =>
      if liveObjs.contains owner then
        match lookupAssoc objById owner with
        | none => walkInitWorklistAux objById initOwners liveObjs liveUndefs fuel restW seenInits vDescs vObjs
        | some o =>
          let (w', s') := (o.undefs ++ o.weakUndefs).foldl (init := (restW, seenInits)) fun (wa, sa) u =>
            if isModInitSym u && !sa.contains u then (wa ++ [u], u :: sa) else (wa, sa)
          walkInitWorklistAux objById initOwners liveObjs liveUndefs fuel w' s' vDescs vObjs
      else
        match lookupAssoc objById owner with
        | none => walkInitWorklistAux objById initOwners liveObjs liveUndefs fuel restW seenInits vDescs vObjs
        | some o =>
          match crossCheckObjectDescriptors o liveUndefs with
          | .error reason => .inl (owner, reason)
          | .ok descMap =>
            match lookupAssoc descMap isym with
            | none => .inl (owner, s!"missing_desc_for_init:{isym}")
            | some d =>
              if !isLocallyInertDesc d then
                let r := match d.localEffect with
                  | .effectfulOrUnknown msg => if msg.isEmpty then "unguarded" else msg
                  | _ => "unguarded"
                .inl (owner, r)
              else
                let vDescs' := insertAssoc vDescs isym d
                let vObjs' := if vObjs.contains owner then vObjs else owner :: vObjs
                let (w', s') := d.calls.foldl (init := (restW, seenInits)) fun (wa, sa) c =>
                  if !sa.contains c then (wa ++ [c], c :: sa) else (wa, sa)
                walkInitWorklistAux objById initOwners liveObjs liveUndefs fuel w' s' vDescs' vObjs'

private def promoteEffectfulLoop
    (objById : List (String × ObjRecord))
    (symProviders : List (String × List ProviderEntry))
    (initOwners : List (String × String))
    (bfsFuel initFuel : Nat)
    : Nat → List String → List String → List (String × String) →
      Except (String × List String) PromotionState
  | 0, liveObjs, promoted, reasons =>
    .ok { liveObjs, promotedEffectful := promoted, verifiedDescs := [], verifiedObjIds := [], failureReasons := reasons }
  | fuel + 1, liveObjs, promoted, reasons =>
    let liveUndefs := dedupSortStrings (liveObjs.foldl (init := []) fun acc oid =>
      match lookupAssoc objById oid with
      | none => acc
      | some o => o.undefs ++ o.weakUndefs ++ acc)
    let (initWork, seenInit) := (sortStrings liveObjs).foldl (init := ([], [])) fun (wa, sa) oid =>
      match lookupAssoc objById oid with
      | none => (wa, sa)
      | some o =>
        (o.undefs ++ o.weakUndefs).foldl (init := (wa, sa)) fun (wa2, sa2) u =>
          if isModInitSym u && !sa2.contains u then (wa2 ++ [u], u :: sa2) else (wa2, sa2)
    match walkInitWorklistAux objById initOwners liveObjs liveUndefs initFuel initWork seenInit [] [] with
    | .inr (vDescs, vObjs) =>
      .ok { liveObjs, promotedEffectful := promoted, verifiedDescs := vDescs, verifiedObjIds := vObjs, failureReasons := reasons }
    | .inl (owner, reason) =>
      let reasons' := insertAssoc reasons owner reason
      let live1 := if liveObjs.contains owner then liveObjs else owner :: liveObjs
      let promoted1 := if promoted.contains owner then promoted else owner :: promoted
      match drainNonInitBfsAux objById symProviders bfsFuel [owner] live1 with
      | .error amb => .error amb
      | .ok live2 =>
        promoteEffectfulLoop objById symProviders initOwners bfsFuel initFuel fuel live2 promoted1 reasons'

/-! ## Greatest Fixed Point (`transitivelyInert`) & Distance-Witnessed `inertNeedsRtBoot` -/

private def computeTransitivelyInertLoop
    (verifiedDescs : List (String × InitDesc))
    : Nat → List String → List String
  | 0, cur => cur
  | fuel + 1, cur =>
    let next := cur.filter fun sym =>
      match lookupAssoc verifiedDescs sym with
      | none => false
      | some d => d.calls.all (fun c => cur.contains c)
    if next.length == cur.length then cur
    else computeTransitivelyInertLoop verifiedDescs fuel next

private def computeRtBootWitnessLoop
    (verifiedDescs : List (String × InitDesc))
    (inertSet : List String)
    : Nat → Nat → List (String × Nat) → List (String × Nat)
  | 0, _, known => known
  | fuel + 1, dist, known =>
    let newlyFound := inertSet.filter fun sym =>
      (lookupAssoc known sym).isNone &&
      match lookupAssoc verifiedDescs sym with
      | none => false
      | some d => d.calls.any (fun c => (lookupAssoc known c).isSome)
    if newlyFound.isEmpty then known
    else
      let known' := newlyFound.foldl (init := known) fun acc s => (s, dist) :: acc
      computeRtBootWitnessLoop verifiedDescs inertSet fuel (dist + 1) known'

private def computeRtBootWitnesses (verifiedDescs : List (String × InitDesc))
    (inertSet : List String) : List (String × Nat) :=
  let base := inertSet.filterMap fun sym =>
    match lookupAssoc verifiedDescs sym with
    | some d => if d.bootstrap == .runtimeModule then some (sym, 0) else none
    | none => none
  computeRtBootWitnessLoop verifiedDescs inertSet (inertSet.length + 1) 1 base

/-! ## Non-Flattening Stub Construction & Verified C Stub Emitter -/

private def buildStubsLoop
    (verifiedDescs : List (String × InitDesc))
    (candidateDeadInits : List String)
    (inertSet inertNeedsRt : List String)
    : Nat → List String → List String → List StubEntry → List StubEntry
  | 0, _, _, acc => acc
  | _, [], _, acc => acc
  | fuel + 1, sym :: restW, needed, acc =>
    match lookupAssoc verifiedDescs sym with
    | none => buildStubsLoop verifiedDescs candidateDeadInits inertSet inertNeedsRt fuel restW needed acc
    | some d =>
      let steps := filterStubSteps inertSet inertNeedsRt false (descToSteps d)
      let callSyms := steps.filterMap fun st =>
        match st with
        | .call c => some c
        | _ => none
      let entry : StubEntry := {
        sym := sym
        guarded := true
        steps := steps
        isNoop := callSyms.isEmpty
      }
      let (w', needed') := callSyms.foldl (init := (restW, needed)) fun (wa, na) c =>
        if candidateDeadInits.contains c && !na.contains c then
          (wa ++ [c], c :: na)
        else (wa, na)
      buildStubsLoop verifiedDescs candidateDeadInits inertSet inertNeedsRt fuel w' needed' (entry :: acc)

def emitNonFlatteningCStubs (stubs : List StubEntry) : Except String String :=
  match stubs.find? (fun st => !st.guarded) with
  | some bad => .error s!"unguarded_stub_disallowed:{bad.sym}"
  | none => do
    let definedStubs := stubs.map (·.sym)
    let mut extDecls : List String := []
    let mut needsRtDecl : Bool := false
    for st in stubs do
      if !isValidCIdent st.sym then
        throw s!"invalid_stub_sym_ident:{st.sym}"
      for step in st.steps do
        match step with
        | .runtimeBootstrap => needsRtDecl := true
        | .fullLeanBootstrap => throw s!"full_lean_bootstrap_in_stub_disallowed:{st.sym}"
        | .call c =>
          if !isValidCIdent c then
            throw s!"invalid_stub_callee_ident:{c}"
          if !definedStubs.contains c && !extDecls.contains c then
            extDecls := c :: extDecls
    let mut lines : List String := [
      s!"/* Generated by Lakeport CLI VD-NFIE ({currentPlannerVersion}, {currentParserVersion}). */",
      "#include <lean/lean.h>",
      "static inline lean_object* lp_ts_noop(uint8_t builtin) { (void)builtin; return lean_io_result_mk_ok(lean_box(0)); }"
    ]
    if needsRtDecl then
      lines := lines ++ ["void lean_initialize_runtime_module();"]
    for ext in sortStrings extDecls do
      lines := lines ++ [s!"lean_object* {ext}(uint8_t builtin);"]
    for st in stubs do
      lines := lines ++ [s!"lean_object* {st.sym}(uint8_t builtin);"]
    for st in stubs do
      if st.steps.isEmpty then
        lines := lines ++ [s!"lean_object* {st.sym}(uint8_t builtin) \{ return lp_ts_noop(builtin); }"]
      else
        let hasCall := st.steps.any fun s => match s with | .call _ => true | _ => false
        lines := lines ++ [
          s!"static uint8_t _G_lpts_{st.sym} = 0;",
          s!"lean_object* {st.sym}(uint8_t builtin) \{"
        ]
        if hasCall then
          lines := lines ++ ["  lean_object* res;"]
        else
          lines := lines ++ ["  (void)builtin;"]
        lines := lines ++ [
          s!"  if (_G_lpts_{st.sym}) return lean_io_result_mk_ok(lean_box(0));",
          s!"  _G_lpts_{st.sym} = 1;"
        ]
        for step in st.steps do
          match step with
          | .runtimeBootstrap =>
            lines := lines ++ ["  lean_initialize_runtime_module();"]
          | .call c =>
            lines := lines ++ [s!"  res = {c}(builtin); if (lean_io_result_is_error(res)) return res; lean_dec_ref(res);"]
          | .fullLeanBootstrap =>
            throw s!"full_lean_bootstrap_in_stub_disallowed:{st.sym}"
        lines := lines ++ [
          "  return lean_io_result_mk_ok(lean_box(0));",
          "}"
        ]
    return "\n".intercalate lines ++ "\n"

/-! ## Certified Plan Verifier (`verifyComputedPlan`) -/

/-- Find a positively verified locally-inert `InitDesc` for `sym` directly inside `objs`. -/
def findVerifiedLocalInertDesc (objs : List ObjRecord) (sym : String) : Option InitDesc :=
  objs.findSome? fun o =>
    match o.parsedUnit, o.verifiedReceipt with
    | some pu, some rcpt =>
      if !pu.hasForbiddenCtorOrAsm &&
         pu.parserVersion == currentParserVersion &&
         rcpt.cModeVerified &&
         rcpt.sectionAuditVerified &&
         !rcpt.hasInitArray then
        pu.inits.find? (fun d => d.sym == sym && isLocallyInertDesc d)
      else none
    | _, _ => none

/-- Pure total decidable certificate checked right before `decideInitTreeshakeWith`
    returns `.admittedPruned plan`. Every clause corresponds 1-to-1 to `PlanMatchesProgram`. -/
def verifyComputedPlan (objs : List ObjRecord) (plan : AdmittedPrunedPlan)
    (rtWitness : List (String × Nat)) : Bool :=
  let inertClosedOk := plan.transitivelyInert.all fun s =>
    match findVerifiedLocalInertDesc objs s with
    | none => false
    | some d => d.calls.all (fun c => plan.transitivelyInert.contains c)
  let inertNeedsRtSubsetOk := plan.inertNeedsRtBoot.all fun s =>
    plan.transitivelyInert.contains s
  let inertNeedsRtWitnessOk :=
    plan.inertNeedsRtBoot.all (fun s => (lookupAssoc rtWitness s).isSome) &&
    rtWitness.all (fun p =>
      let s := p.1
      let dist := p.2
      plan.transitivelyInert.contains s &&
      match findVerifiedLocalInertDesc objs s with
      | none => false
      | some d =>
        if dist == 0 then d.bootstrap == .runtimeModule
        else d.calls.any fun c =>
          match lookupAssoc rtWitness c with
          | some dc => dc < dist
          | none => false)
  let inertNoRtClosedOk := plan.transitivelyInert.all fun s =>
    if plan.inertNeedsRtBoot.contains s then true
    else
      match findVerifiedLocalInertDesc objs s with
      | none => false
      | some d =>
        d.bootstrap != .runtimeModule &&
        d.calls.all (fun c => !plan.inertNeedsRtBoot.contains c)
  let stubsSoundOk := plan.stubs.all fun st =>
    st.guarded &&
    match findVerifiedLocalInertDesc objs st.sym with
    | none => false
    | some d =>
      st.steps == filterStubSteps plan.transitivelyInert plan.inertNeedsRtBoot false (descToSteps d)
  let liveUndefsCoveredOk := objs.all fun o =>
    if plan.liveObjs.contains o.linkKey.keyId then
      (o.undefs ++ o.weakUndefs).all fun u =>
        if plan.transitivelyInert.contains u then
          (plan.stubs.find? (fun st => st.sym == u)).isSome
        else true
    else true
  inertClosedOk && inertNeedsRtSubsetOk && inertNeedsRtWitnessOk &&
  inertNoRtClosedOk && stubsSoundOk && liveUndefsCoveredOk

/-! ## Top-Level Executed Planner (`decideInitTreeshakeWith`) -/

private def classifyZeroDeadReason (reasons : List String) : FallbackReason :=
  let hasSub (keys : List String) : Bool :=
    reasons.any (fun r => keys.any (fun k => InitCParser.hasSubstring r k))
  if !reasons.isEmpty && reasons.all (· == "missing_semantic_descriptor") then
    .missingSemanticDescriptor
  else if hasSub ["nm_desc_init_bijection_mismatch", "parsed_call_absent_from_nm",
                  "nm_extra_init_undefs_unparsed", "nm_unexpected_full_lean_bootstrap"] then
    .descriptorNmMismatch ("; ".intercalate reasons)
  else if hasSub ["missing_compile_receipt_binding", "missing_or_invalid_obj_sha256",
                  "compile_receipt_", "section_audit_unverified", "compiler_c_mode_unverified",
                  "invalid_parsed_unit_source_sha256", "invalid_compile_recipe_sha256",
                  "invalid_lean_header_sha256", "invalid_section_audit_sha256",
                  "invalid_clean_env_key_digest", "parser_version_mismatch",
                  "init_desc_source_sha_mismatch", "duplicate_init_desc_in_parsed_unit"] then
    .missingOrUnverifiedCompileReceipt ("; ".intercalate reasons)
  else if hasSub ["unsupported_lto_bitcode_bridge"] then
    .unsupportedLtoBitcodeBridge ("; ".intercalate reasons)
  else
    let msg := if reasons.isEmpty then "none dead" else "; ".intercalate reasons
    .noPrunableInertInit ("all reachable initializers are live or effectful/unverified: " ++ msg)

/-- Actual executed VD-NFIE planner.
    Requires verified C descriptors + observed compile/section receipts + clean linker
    ownership. Any missing/unverifiable evidence or multi-provider archive ambiguity
    selects `fallbackReference`, never fabricating unsafe pruning. -/
def decideInitTreeshakeWith (hashFn : String → String) (objs : List ObjRecord)
    (manualDisable : Bool := false) : InitTreeshakeDecision :=
  if manualDisable then
    .fallbackReference .manualDisableEnv
  else if objs.isEmpty then
    .fallbackReference (.noPrunableInertInit "no input object records")
  else
    match validateObjsStructure objs with
    | some rej => .rejected rej
    | none =>
      let ordered := sortObjsByLinkKey objs
      let objById := ordered.map (fun o => (o.linkKey.keyId, o))
      let (symProviders, archInitProviders) := collectSymbolProviders ordered
      match archInitProviders.find? (fun p => p.2.length > 1) with
      | some (dupSym, _) => .fallbackReference (.ambiguousDuplicateInitProvider dupSym)
      | none =>
        let initOwners := resolveInitOwnerMap symProviders
        let initialLive := ordered.filterMap fun o =>
          if o.linkKey.tag == "app" || o.wholeArchive || o.hasInitArray then
            some o.linkKey.keyId
          else none
        let bfsFuel := ordered.length * ordered.length + ordered.length + 16
        let initFuel := ordered.length * 16 + 64
        match drainNonInitBfsAux objById symProviders bfsFuel initialLive initialLive with
        | .error (ambSym, provs) => .fallbackReference (.ambiguousNonInitProvider ambSym provs)
        | .ok liveAfterInitBfs =>
          match promoteEffectfulLoop objById symProviders initOwners bfsFuel initFuel
              (ordered.length + 2) liveAfterInitBfs [] [] with
          | .error (ambSym, provs) => .fallbackReference (.ambiguousNonInitProvider ambSym provs)
          | .ok pst =>
            let liveSorted := dedupSortStrings pst.liveObjs
            let promotedSorted := dedupSortStrings pst.promotedEffectful
            let deadArchiveObjs := dedupSortStrings (ordered.filterMap fun o =>
              let oid := o.linkKey.keyId
              if o.linkKey.tag != "app" && !liveSorted.contains oid then some oid else none)
            if deadArchiveObjs.isEmpty then
              let reasons := dedupSortStrings (pst.failureReasons.map Prod.snd)
              .fallbackReference (classifyZeroDeadReason reasons)
            else
              let liveDefinedInits := dedupSortStrings (liveSorted.foldl (init := []) fun acc oid =>
                match lookupAssoc objById oid with
                | none => acc
                | some o =>
                  o.defs.foldl (init := acc) fun acc2 sd =>
                    if isModInitSym sd.name then sd.name :: acc2 else acc2)
              let candidateDeadInits := dedupSortStrings (pst.verifiedDescs.filterMap fun (sym, _) =>
                if !liveDefinedInits.contains sym then some sym else none)
              let inertSet := dedupSortStrings (computeTransitivelyInertLoop pst.verifiedDescs
                (candidateDeadInits.length + 1) candidateDeadInits)
              let rtWitness := computeRtBootWitnesses pst.verifiedDescs inertSet
              let inertNeedsRt := dedupSortStrings (rtWitness.map Prod.fst)
              -- Seed stub worklist from all strong + weak undefs of live objects
              let seedStubs := dedupSortStrings (liveSorted.foldl (init := []) fun acc oid =>
                match lookupAssoc objById oid with
                | none => acc
                | some o =>
                  (o.undefs ++ o.weakUndefs).foldl (init := acc) fun acc2 u =>
                    if candidateDeadInits.contains u then u :: acc2 else acc2)
              let rawStubs := buildStubsLoop pst.verifiedDescs candidateDeadInits inertSet inertNeedsRt
                (candidateDeadInits.length + 1) seedStubs seedStubs []
              let orderedStubs := sortStubsBySym rawStubs
              if orderedStubs.isEmpty then
                .fallbackReference (.noPrunableInertInit "no dead archive initializers referenced from live closure")
              else
                match emitNonFlatteningCStubs orderedStubs with
                | .error err => .fallbackReference (.noPrunableInertInit s!"stub_emit_refused:{err}")
                | .ok cSource =>
                  let verifiedObjIdsSorted := dedupSortStrings pst.verifiedObjIds
                  let manifestRows := verifiedObjIdsSorted.filterMap fun oid =>
                    match lookupAssoc objById oid with
                    | some o =>
                      match o.parsedUnit, o.verifiedReceipt with
                      | some pu, some r =>
                        some s!"{oid}|obj={o.objSha256}|c={pu.sourceSha256}|recipe={r.compileRecipeSha256}|hdr={r.leanHeaderSha256}|sec={r.sectionAuditSha256}|pv={r.parserVersion}"
                      | _, _ => none
                    | none => none
                  let descManifestSha := hashFn ("\n".intercalate manifestRows)
                  let plan : AdmittedPrunedPlan := {
                    plannerVersion := currentPlannerVersion
                    parserVersion := currentParserVersion
                    descManifestSha256 := descManifestSha
                    liveObjs := liveSorted
                    promotedEffectfulObjs := promotedSorted
                    prunedInertObjs := deadArchiveObjs
                    transitivelyInert := inertSet
                    inertNeedsRtBoot := inertNeedsRt
                    stubs := orderedStubs
                    cSource := cSource
                  }
                  if verifyComputedPlan objs plan rtWitness then
                    .admittedPruned plan
                  else
                    .fallbackReference (.noPrunableInertInit "plan_certificate_verification_failed")

/-! ## End-to-End Planner & Emitter Soundness Proofs (Standard Axioms Only, Zero `sorry`) -/

/-- Honest local C-to-model bridge for positively verified pure `InitDesc`s plus linker
    coverage of unstubbed non-inert callers. Never assumes trace equivalence. -/
structure ProgramMatchesVerifiedObjs (objs : List ObjRecord) (plan : AdmittedPrunedPlan)
    (refProg : InitProgram) : Prop where
  verifiedDescMatches :
    ∀ o pu rcpt d,
      o ∈ objs →
      o.parsedUnit = some pu →
      o.verifiedReceipt = some rcpt →
      pu.hasForbiddenCtorOrAsm = false →
      pu.parserVersion = currentParserVersion →
      rcpt.cModeVerified = true →
      rcpt.sectionAuditVerified = true →
      rcpt.hasInitArray = false →
      d ∈ pu.inits →
      isLocallyInertDesc d = true →
      refProg d.sym = some (descToSemanticNode d)
  liveCallsInUndefs :
    ∀ sym n c,
      plan.stubs.find? (fun st => st.sym == sym) = none →
      sym ∉ plan.transitivelyInert →
      refProg sym = some n →
      InitStep.call c ∈ n.steps →
      c ∈ plan.transitivelyInert →
      ∃ o, o ∈ objs ∧ o.linkKey.keyId ∈ plan.liveObjs ∧ c ∈ (o.undefs ++ o.weakUndefs)

private theorem findSome?_eq_some_iff {α β : Type} {f : α → Option β} {xs : List α} {b : β}
    (h : xs.findSome? f = some b) : ∃ a, a ∈ xs ∧ f a = some b := by
  induction xs with
  | nil => cases h
  | cons x rest ih =>
    simp only [List.findSome?] at h
    cases hfx : f x with
    | some y =>
      rw [hfx] at h
      injection h with hy; subst hy
      exact ⟨x, List.Mem.head _, hfx⟩
    | none =>
      rw [hfx] at h
      rcases ih h with ⟨a, ha, hfa⟩
      exact ⟨a, List.Mem.tail _ ha, hfa⟩

private theorem findVerifiedLocalInertDesc_sound {objs : List ObjRecord} {plan : AdmittedPrunedPlan}
    {refProg : InitProgram} (hBridge : ProgramMatchesVerifiedObjs objs plan refProg)
    {sym : String} {d : InitDesc}
    (hFind : findVerifiedLocalInertDesc objs sym = some d) :
    d.sym = sym ∧ isLocallyInertDesc d = true ∧ refProg sym = some (descToSemanticNode d) := by
  rcases findSome?_eq_some_iff hFind with ⟨o, hoMem, hoSome⟩
  cases hpu : o.parsedUnit with
  | none => simp [hpu] at hoSome
  | some pu =>
    cases hrc : o.verifiedReceipt with
    | none => simp [hpu, hrc] at hoSome
    | some rcpt =>
      simp only [hpu, hrc] at hoSome
      by_cases hOk : (!pu.hasForbiddenCtorOrAsm && pu.parserVersion == currentParserVersion &&
                      rcpt.cModeVerified && rcpt.sectionAuditVerified && !rcpt.hasInitArray) = true
      · simp only [hOk, ite_true] at hoSome
        have hPred := List.find?_some hoSome
        have hMem := List.mem_of_find?_eq_some hoSome
        have hSym : d.sym = sym := by
          have h1 := (Bool.and_eq_true _ _).mp hPred
          exact beq_iff_eq.mp h1.1
        have hLoc : isLocallyInertDesc d = true := ((Bool.and_eq_true _ _).mp hPred).2
        have hb1 := (Bool.and_eq_true _ _).mp hOk
        have hb2 := (Bool.and_eq_true _ _).mp hb1.1
        have hb3 := (Bool.and_eq_true _ _).mp hb2.1
        have hb4 := (Bool.and_eq_true _ _).mp hb3.1
        have hNoForb : pu.hasForbiddenCtorOrAsm = false := by
          cases hf : pu.hasForbiddenCtorOrAsm with
          | false => rfl
          | true => simp [hf] at hb4
        have hPv : pu.parserVersion = currentParserVersion := beq_iff_eq.mp hb4.2
        have hNoArr : rcpt.hasInitArray = false := by
          cases ha : rcpt.hasInitArray with
          | false => rfl
          | true => simp [ha] at hb1
        have hRef := hBridge.verifiedDescMatches o pu rcpt d hoMem hpu hrc hNoForb hPv hb3.2 hb2.2 hNoArr hMem hLoc
        rw [hSym] at hRef
        exact ⟨hSym, hLoc, hRef⟩
      · have hFalse : (!pu.hasForbiddenCtorOrAsm && pu.parserVersion == currentParserVersion &&
                       rcpt.cModeVerified && rcpt.sectionAuditVerified && !rcpt.hasInitArray) = false := by
          cases h : (!pu.hasForbiddenCtorOrAsm && pu.parserVersion == currentParserVersion &&
                     rcpt.cModeVerified && rcpt.sectionAuditVerified && !rcpt.hasInitArray) with
          | false => rfl
          | true => exact absurd h hOk
        simp [hFalse] at hoSome

private theorem descToSteps_call_iff (d : InitDesc) (c : String) :
    InitStep.call c ∈ descToSteps d ↔ c ∈ d.calls := by
  unfold descToSteps
  cases d.bootstrap with
  | none =>
    simp only [List.nil_append, List.mem_map]
    exact ⟨fun ⟨x, hx, he⟩ => by injection he with h; exact h ▸ hx,
           fun hc => ⟨c, hc, rfl⟩⟩
  | runtimeModule =>
    simp only [List.cons_append, List.nil_append, List.mem_cons, List.mem_map]
    exact ⟨fun h => by
             rcases h with h1 | ⟨x, hx, he⟩
             · cases h1
             · injection he with h; exact h ▸ hx,
           fun hc => Or.inr ⟨c, hc, rfl⟩⟩
  | fullLean =>
    simp only [List.cons_append, List.nil_append, List.mem_cons, List.mem_map]
    exact ⟨fun h => by
             rcases h with h1 | ⟨x, hx, he⟩
             · cases h1
             · injection he with h; exact h ▸ hx,
           fun hc => Or.inr ⟨c, hc, rfl⟩⟩

private theorem descToSteps_no_fullLean (d : InitDesc) (hNotFull : d.bootstrap ≠ .fullLean) :
    InitStep.fullLeanBootstrap ∉ descToSteps d := by
  unfold descToSteps
  cases hb : d.bootstrap with
  | none =>
    intro hm
    simp only [List.nil_append, List.mem_map] at hm
    rcases hm with ⟨_, _, he⟩; cases he
  | runtimeModule =>
    intro hm
    simp only [List.cons_append, List.nil_append, List.mem_cons, List.mem_map] at hm
    rcases hm with h1 | ⟨_, _, he⟩
    · cases h1
    · cases he
  | fullLean => exact absurd hb hNotFull

private theorem descToSteps_no_rtBoot (d : InitDesc) (hNotRt : d.bootstrap ≠ .runtimeModule) :
    InitStep.runtimeBootstrap ∉ descToSteps d := by
  unfold descToSteps
  cases hb : d.bootstrap with
  | none =>
    intro hm
    simp only [List.nil_append, List.mem_map] at hm
    rcases hm with ⟨_, _, he⟩; cases he
  | runtimeModule => exact absurd hb hNotRt
  | fullLean =>
    intro hm
    simp only [List.cons_append, List.nil_append, List.mem_cons, List.mem_map] at hm
    rcases hm with h1 | ⟨_, _, he⟩
    · cases h1
    · cases he

private theorem descToSteps_has_rtBoot (d : InitDesc) (hRt : d.bootstrap = .runtimeModule) :
    InitStep.runtimeBootstrap ∈ descToSteps d := by
  unfold descToSteps
  rw [hRt]
  exact List.Mem.head _

private theorem locallyInertDesc_implies_semanticallyLocallyInert (d : InitDesc)
    (hLoc : isLocallyInertDesc d = true) :
    SemanticallyLocallyInert (descToSemanticNode d) := by
  unfold isLocallyInertDesc at hLoc
  have h1 := (Bool.and_eq_true _ _).mp hLoc
  have h2 := (Bool.and_eq_true _ _).mp h1.1
  have hNotFull : d.bootstrap ≠ .fullLean := fun he => by
    have := h2.2; rw [he] at this; cases this
  exact ⟨h2.1, descToSteps_no_fullLean d hNotFull, rfl, rfl⟩

private theorem rtWitness_implies_reachable
    {objs : List ObjRecord} {plan : AdmittedPrunedPlan} {refProg : InitProgram}
    (hBridge : ProgramMatchesVerifiedObjs objs plan refProg)
    (rtWitness : List (String × Nat))
    (hWit : rtWitness.all (fun p =>
      plan.transitivelyInert.contains p.1 &&
      match findVerifiedLocalInertDesc objs p.1 with
      | none => false
      | some d =>
        if p.2 == 0 then d.bootstrap == .runtimeModule
        else d.calls.any fun c =>
          match lookupAssoc rtWitness c with
          | some dc => dc < p.2
          | none => false) = true) :
    ∀ (bound : Nat) (s : String) (dist : Nat),
      dist < bound →
      lookupAssoc rtWitness s = some dist →
      InertBootReachable refProg plan.transitivelyInert s := by
  intro bound
  induction bound with
  | zero => intro _ _ hlt; cases hlt
  | succ b ih =>
    intro s dist hlt hLook
    unfold lookupAssoc at hLook
    cases hFind : rtWitness.find? (fun p => p.1 == s) with
    | none => rw [hFind] at hLook; cases hLook
    | some p =>
      rw [hFind] at hLook
      simp only [Option.map_some] at hLook
      injection hLook with hp2
      have hpMem : p ∈ rtWitness := List.mem_of_find?_eq_some hFind
      have hp1 : p.1 = s := beq_iff_eq.mp (List.find?_some (p := fun q : String × Nat => q.1 == s) hFind)
      have hpOk := List.all_eq_true.mp hWit p hpMem
      have hSplit := (Bool.and_eq_true _ _).mp hpOk
      have hIn : s ∈ plan.transitivelyInert := by
        rw [← hp1]; exact List.contains_iff_mem.mp hSplit.1
      have hMatch := hSplit.2
      rw [hp1, hp2] at hMatch
      cases hDesc : findVerifiedLocalInertDesc objs s with
      | none => rw [hDesc] at hMatch; cases hMatch
      | some d =>
        rw [hDesc] at hMatch
        have ⟨_, _, hRef⟩ := findVerifiedLocalInertDesc_sound hBridge hDesc
        cases dist with
        | zero =>
          simp only [beq_self_eq_true, ite_true] at hMatch
          have hRt : d.bootstrap = .runtimeModule := beq_iff_eq.mp hMatch
          exact InertBootReachable.direct hIn hRef (descToSteps_has_rtBoot d hRt)
        | succ d' =>
          simp only at hMatch
          rcases List.any_eq_true.mp hMatch with ⟨c, hcCall, hcCheck⟩
          cases hLookC : lookupAssoc rtWitness c with
          | none => rw [hLookC] at hcCheck; cases hcCheck
          | some dc =>
            rw [hLookC] at hcCheck
            have hdcLt : dc < d' + 1 := of_decide_eq_true hcCheck
            have hdcLtB : dc < b := Nat.lt_of_lt_of_le hdcLt (Nat.le_of_lt_succ hlt)
            have hNext := ih c dc hdcLtB hLookC
            exact InertBootReachable.step hIn hRef ((descToSteps_call_iff d c).mpr hcCall) hNext

/-- Certificate soundness: whenever `verifyComputedPlan` returns `true` and the honest
    C-to-model bridge `ProgramMatchesVerifiedObjs` holds, `PlanMatchesProgram` holds. -/
theorem verifyComputedPlan_sound
    (objs : List ObjRecord) (plan : AdmittedPrunedPlan) (rtWitness : List (String × Nat))
    (refProg : InitProgram)
    (hBridge : ProgramMatchesVerifiedObjs objs plan refProg)
    (hCert : verifyComputedPlan objs plan rtWitness = true) :
    PlanMatchesProgram refProg plan := by
  unfold verifyComputedPlan at hCert
  have ha1 := (Bool.and_eq_true _ _).mp hCert
  have ha2 := (Bool.and_eq_true _ _).mp ha1.1
  have ha3 := (Bool.and_eq_true _ _).mp ha2.1
  have ha4 := (Bool.and_eq_true _ _).mp ha3.1
  have ha5 := (Bool.and_eq_true _ _).mp ha4.1
  have hInertClosedB := ha5.1
  have hSubsetB := ha5.2
  have hWitPairB := (Bool.and_eq_true _ _).mp ha4.2
  have hNoRtB := ha3.2
  have hStubsB := ha2.2
  have hLiveCovB := ha1.2
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · -- inertClosed
    intro s hs
    have hCheck := List.all_eq_true.mp hInertClosedB s hs
    cases hDesc : findVerifiedLocalInertDesc objs s with
    | none => rw [hDesc] at hCheck; cases hCheck
    | some d =>
      rw [hDesc] at hCheck
      have ⟨_, hLoc, hRef⟩ := findVerifiedLocalInertDesc_sound hBridge hDesc
      refine ⟨descToSemanticNode d, hRef, locallyInertDesc_implies_semanticallyLocallyInert d hLoc, ?_⟩
      intro c hc
      have hcMem := (descToSteps_call_iff d c).mp hc
      exact List.contains_iff_mem.mp (List.all_eq_true.mp hCheck c hcMem)
  · -- inertNeedsRtSubset
    intro s hs
    exact List.contains_iff_mem.mp (List.all_eq_true.mp hSubsetB s hs)
  · -- inertNeedsRtReachable
    intro s hs
    have hSome := List.all_eq_true.mp hWitPairB.1 s hs
    cases hLook : lookupAssoc rtWitness s with
    | none => rw [hLook] at hSome; cases hSome
    | some dist =>
      exact rtWitness_implies_reachable hBridge rtWitness hWitPairB.2 (dist + 1) s dist (Nat.lt_succ_self dist) hLook
  · -- inertNoRtClosed
    intro s n hsIn hsNoRt hRefN
    have hCheck := List.all_eq_true.mp hNoRtB s hsIn
    have hContFalse : plan.inertNeedsRtBoot.contains s = false := by
      cases h : plan.inertNeedsRtBoot.contains s with
      | false => rfl
      | true => exact absurd (List.contains_iff_mem.mp h) hsNoRt
    simp only [hContFalse] at hCheck
    cases hDesc : findVerifiedLocalInertDesc objs s with
    | none => rw [hDesc] at hCheck; cases hCheck
    | some d =>
      rw [hDesc] at hCheck
      have ⟨_, _, hRefD⟩ := findVerifiedLocalInertDesc_sound hBridge hDesc
      rw [hRefD] at hRefN; injection hRefN with heq; subst heq
      have hPair := (Bool.and_eq_true _ _).mp hCheck
      have hNotRt : d.bootstrap ≠ .runtimeModule := fun he => by
        have := hPair.1; rw [he] at this; cases this
      refine ⟨descToSteps_no_rtBoot d hNotRt, ?_⟩
      intro c hc hcRt
      have hcMem := (descToSteps_call_iff d c).mp hc
      have hNotCont := List.all_eq_true.mp hPair.2 c hcMem
      have hCont := List.contains_iff_mem.mpr hcRt
      rw [hCont] at hNotCont; cases hNotCont
  · -- stubsSound
    intro sym st hFind
    have hMem := List.mem_of_find?_eq_some hFind
    have hSymEq : st.sym = sym := beq_iff_eq.mp (List.find?_some (p := fun q : StubEntry => q.sym == sym) hFind)
    have hCheck := List.all_eq_true.mp hStubsB st hMem
    have hPair := (Bool.and_eq_true _ _).mp hCheck
    have hG : st.guarded = true := hPair.1
    have hMatch := hPair.2
    cases hDesc : findVerifiedLocalInertDesc objs st.sym with
    | none => rw [hDesc] at hMatch; cases hMatch
    | some d =>
      rw [hDesc] at hMatch
      have ⟨_, hLoc, hRef⟩ := findVerifiedLocalInertDesc_sound hBridge hDesc
      rw [hSymEq] at hRef
      exact ⟨hSymEq, hG, descToSemanticNode d, hRef,
             locallyInertDesc_implies_semanticallyLocallyInert d hLoc,
             beq_iff_eq.mp hMatch⟩
  · -- unstubbedCallsAdmissible
    intro sym n c hFindNone hNotInert hRefN hCallC hcInert
    rcases hBridge.liveCallsInUndefs sym n c hFindNone hNotInert hRefN hCallC hcInert with
      ⟨o, hoMem, hoLive, hcUndef⟩
    have hoCheck := List.all_eq_true.mp hLiveCovB o hoMem
    have hoLiveCont : plan.liveObjs.contains o.linkKey.keyId = true := List.contains_iff_mem.mpr hoLive
    simp only [hoLiveCont, ite_true] at hoCheck
    have huCheck := List.all_eq_true.mp hoCheck c hcUndef
    have hcInertCont : plan.transitivelyInert.contains c = true := List.contains_iff_mem.mpr hcInert
    simp only [hcInertCont, ite_true] at huCheck
    exact huCheck

/-- Main end-to-end planner soundness theorem:
    Whenever the ACTUAL executed `decideInitTreeshakeWith` admits a pruned plan `plan`,
    and the honest local C-to-model bridge `ProgramMatchesVerifiedObjs` holds for `refProg`,
    then `plan` satisfies `PrunePreservesAdmissibleObservableTraceSpec refProg plan`! -/
theorem decideInitTreeshakeWith_sound
    (hashFn : String → String) (objs : List ObjRecord) (manualDisable : Bool)
    (plan : AdmittedPrunedPlan) (refProg : InitProgram)
    (hAdmit : decideInitTreeshakeWith hashFn objs manualDisable = .admittedPruned plan)
    (hBridge : ProgramMatchesVerifiedObjs objs plan refProg) :
    PrunePreservesAdmissibleObservableTraceSpec refProg plan := by
  unfold decideInitTreeshakeWith at hAdmit
  dsimp only at hAdmit
  cases hProviders : collectSymbolProviders (sortObjsByLinkKey objs) with
  | mk symProviders archInitProviders =>
    simp only [hProviders] at hAdmit
    split at hAdmit
    · cases hAdmit
    · split at hAdmit
      · cases hAdmit
      · split at hAdmit
        · cases hAdmit
        · split at hAdmit
          · cases hAdmit
          · split at hAdmit
            · cases hAdmit
            · split at hAdmit
              · cases hAdmit
              · split at hAdmit
                · cases hAdmit
                · split at hAdmit
                  · cases hAdmit
                  · split at hAdmit
                    · cases hAdmit
                    · split at hAdmit
                      · rename_i hCert
                        injection hAdmit with hEq
                        subst hEq
                        exact prunePreservesAdmissibleObservableTrace refProg _
                          (verifyComputedPlan_sound objs _ _ refProg hBridge hCert)
                      · cases hAdmit

theorem decideInitTreeshakeWith_manualDisable_fallback
    (hashFn : String → String) (objs : List ObjRecord) :
    decideInitTreeshakeWith hashFn objs true = .fallbackReference .manualDisableEnv := rfl

theorem decideInitTreeshakeWith_empty_fallback
    (hashFn : String → String) :
    decideInitTreeshakeWith hashFn [] false =
      .fallbackReference (.noPrunableInertInit "no input object records") := rfl

theorem emitNonFlatteningCStubs_rejects_unguarded (stubs : List StubEntry) (st : StubEntry)
    (hMem : st ∈ stubs) (hUnguarded : st.guarded = false) :
    ∃ err, emitNonFlatteningCStubs stubs = .error err := by
  unfold emitNonFlatteningCStubs
  cases hFind : stubs.find? (fun s => !s.guarded) with
  | some bad => exact ⟨s!"unguarded_stub_disallowed:{bad.sym}", rfl⟩
  | none =>
    have hNone := List.find?_eq_none.mp hFind st hMem
    simp [hUnguarded] at hNone

end LakeportCli.InitSemanticPlanner
