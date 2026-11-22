import LakeportWeb.Session2.SimulationPublic
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

structure Invocation where
  request : Request
  verdict : EncodeVerdict

/-- Proof/model history only, not additional session-retained state. Position is
    the original call index, independent of the transport sequence/rejections. -/
structure Occurrence (spec : Spec D Msg Meta Ref CE IE E F C) where
  position : Nat
  prior : State spec
  invocation : Invocation
  delivery : Delivery spec

def runCalls (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) : List Invocation → State spec × List (Occurrence spec)
  | [] => (initial,[])
  | call::rest =>
      let delivery := step spec initial call.request call.verdict
      let tail := runCalls spec delivery.state (position+1) rest
      (tail.1,⟨position,initial,call,delivery⟩::tail.2)

structure ProjectedCall (D E F C : Type) where
  position : Nat
  before : ModelState D E F C
  input : ModelInput D E F C

/-- The fits=true projection is used only for installed modeled-ok deliveries;
    it is never evidence of encoded size, copying, or pre-mount physical DOM. -/
def projectOccurrence (spec : Spec D Msg Meta Ref CE IE E F C) (occurrence : Occurrence spec) : Option (ProjectedCall D E F C) :=
  match occurrence.delivery with
  | .installed candidate => (projectedInput spec occurrence.prior occurrence.invocation.request candidate).map
      fun (before,input) => ⟨occurrence.position,before,input⟩
  | _ => none

def projectCalls (spec : Spec D Msg Meta Ref CE IE E F C) (occurrences : List (Occurrence spec)) : List (ProjectedCall D E F C) :=
  occurrences.filterMap (projectOccurrence spec)

def traceSeed {spec : Spec D Msg Meta Ref CE IE E F C} (initial : State spec) (projected : List (ProjectedCall D E F C)) : Option (ModelState D E F C) :=
  match initial with
  | .ready old => some old.machine
  | .pending _ => projected.head?.map (·.before)

def projectedRun (seed : Option (ModelState D E F C)) (projected : List (ProjectedCall D E F C)) :
    Option (ModelState D E F C) × List CommandId :=
  match seed with
  | none => (none,[])
  | some old =>
      let result := Machine.runTrace old (projected.map (·.input))
      (some result.1,result.2)

def issuedIds (occurrences : List (Occurrence spec)) : List CommandId :=
  occurrences.flatMap (fun occurrence => occurrence.delivery.commands.map (·.id))

theorem option_pair_first (value : Option α) (before : β) (f : α → γ) (after : β) (result : γ)
    (found : value.map (fun x => (before,f x)) = some (after,result)) : after = before := by
  cases value with
  | none => contradiction
  | some x => cases found; rfl

theorem projected_ready_before (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (candidate : Prepared spec) (before : ModelState D E F C) (input : ModelInput D E F C)
    (found : projectedInput spec (.ready old) request candidate = some (before,input)) : before = old.machine :=
  option_pair_first _ old.machine
    (fun p => (⟨⟨request.epoch.toCore,request.transportSeq,true⟩,p⟩ : ModelInput D E F C)) before input found

theorem projected_pending_before (spec : Spec D Msg Meta Ref CE IE E F C) (pending : Pending spec)
    (request : Request) (candidate : Prepared spec) (before : ModelState D E F C) (input : ModelInput D E F C)
    (found : projectedInput spec (.pending pending) request candidate = some (before,input)) :
    before = bootSeed spec pending candidate.next.machine.replica := by
  unfold projectedInput at found
  cases payload : request.payload <;> simp [payload] at found
  exact found.1.symm

theorem actual_noninstalled_stutter (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (call : Invocation) (delivery : Delivery spec)
    (actual : step spec prior call.request call.verdict = delivery)
    (notInstalled : ∀ candidate, delivery ≠ .installed candidate) :
    delivery.state = prior ∧ delivery.commands = [] ∧ delivery.inputConsumed = false := by
  cases delivery with
  | installed candidate => exact False.elim (notInstalled candidate rfl)
  | preflight returned =>
      have same := step_preflight_prior spec prior returned call.request call.verdict actual
      subst returned
      exact ⟨rfl,rfl,rfl⟩
  | rejected returned reason =>
      have same := step_rejected_prior spec prior returned call.request call.verdict reason actual
      subst returned
      exact ⟨rfl,rfl,rfl⟩
  | internalFault returned fault =>
      have same := step_fault_prior spec prior returned call.request call.verdict fault actual
      subst returned
      exact ⟨rfl,rfl,rfl⟩
theorem traceSeed_projected_head (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (candidate : Prepared spec) (before : ModelState D E F C) (input : ModelInput D E F C)
    (found : projectedInput spec prior request candidate = some (before,input))
    (position : Nat) (rest : List (ProjectedCall D E F C)) :
    traceSeed prior (⟨position,before,input⟩::rest) = some before := by
  cases prior with
  | pending pending => rfl
  | ready old =>
      have same := projected_ready_before spec old request candidate before input found
      subst before
      rfl

/-- Every original request/verdict is executed by actual step. Noninstalled calls
    remain in runCalls with their positions, and are erased only in this projection. -/
theorem runCalls_projection (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) :
    let execution := runCalls spec initial position calls
    let projected := projectCalls spec execution.2
    projectedRun (traceSeed initial projected) projected =
      (erasedMachine execution.1,issuedIds execution.2) := by
  induction calls generalizing initial position with
  | nil => cases initial <;> rfl
  | cons call rest ih =>
      cases actual : step spec initial call.request call.verdict with
      | preflight returned =>
          have same := step_preflight_prior spec initial returned call.request call.verdict actual
          subst returned
          simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,issuedIds,Delivery.state,Delivery.commands] using
            ih (initial := initial) (position := position+1)
      | rejected returned reason =>
          have same := step_rejected_prior spec initial returned call.request call.verdict reason actual
          subst returned
          simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,issuedIds,Delivery.state,Delivery.commands] using
            ih (initial := initial) (position := position+1)
      | internalFault returned fault =>
          have same := step_fault_prior spec initial returned call.request call.verdict fault actual
          subst returned
          simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,issuedIds,Delivery.state,Delivery.commands] using
            ih (initial := initial) (position := position+1)
      | installed candidate =>
          obtain ⟨_,before,input,found,stateEq,_,_,idsEq⟩ :=
            step_installed_mirror spec initial call.request call.verdict candidate actual
          let tail := runCalls spec (.ready candidate.next) (position+1) rest
          let projected := projectCalls spec tail.2
          have tailProof : projectedRun (some candidate.next.machine) projected =
              (erasedMachine tail.1,issuedIds tail.2) := by
            simpa [tail,projected,traceSeed] using
              ih (initial := .ready candidate.next) (position := position+1)
          have seedEq := traceSeed_projected_head spec initial call.request candidate before input found position projected
          let prepend := fun result : Option (ModelState D E F C) × List CommandId =>
            (result.1,candidate.presented.map (·.id) ++ result.2)
          have lifted := congrArg prepend tailProof
          simp only [runCalls,actual,Delivery.state,projectCalls,List.filterMap_cons,
            projectOccurrence,found,Option.map_some,issuedIds,List.flatMap_cons,Delivery.commands]
          change projectedRun (traceSeed initial (⟨position,before,input⟩::projected))
            (⟨position,before,input⟩::projected) =
              (erasedMachine tail.1,candidate.presented.map (·.id) ++ issuedIds tail.2)
          rw [seedEq]
          simpa [projectedRun,Machine.runTrace,stateEq,idsEq,prepend] using lifted
theorem runCalls_seed_invariant (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (machine : ModelState D E F C)
    (seeded : traceSeed initial (projectCalls spec (runCalls spec initial position calls).2) = some machine) :
    Machine.Invariant machine := by
  cases initial with
  | ready old =>
      simp [traceSeed] at seeded
      subst machine
      exact old.machineInvariant
  | pending pending =>
      induction calls generalizing position with
      | nil => simp [runCalls,projectCalls,traceSeed] at seeded
      | cons call rest ih =>
          cases actual : step spec (.pending pending) call.request call.verdict with
          | preflight returned =>
              have same := step_preflight_prior spec (.pending pending) returned call.request call.verdict actual
              subst returned
              apply ih (position := position+1)
              simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,Delivery.state] using seeded
          | rejected returned reason =>
              have same := step_rejected_prior spec (.pending pending) returned call.request call.verdict reason actual
              subst returned
              apply ih (position := position+1)
              simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,Delivery.state] using seeded
          | internalFault returned fault =>
              have same := step_fault_prior spec (.pending pending) returned call.request call.verdict fault actual
              subst returned
              apply ih (position := position+1)
              simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,Delivery.state] using seeded
          | installed candidate =>
              obtain ⟨_,before,input,found,_,_,_,_⟩ :=
                step_installed_mirror spec (.pending pending) call.request call.verdict candidate actual
              have beforeEq := projected_pending_before spec pending call.request candidate before input found
              have same : before = machine := by
                simpa [runCalls,actual,projectCalls,List.filterMap_cons,projectOccurrence,found,traceSeed,Delivery.state] using seeded
              rw [← same,beforeEq]
              exact bootSeed_invariant spec pending candidate.next.machine.replica

/-- No filtered-trace assumption: IDs are collected from the actual delivery
    history produced by arbitrary original request/verdict calls. -/
theorem runCalls_commandIds_nodup (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) :
    (issuedIds (runCalls spec initial position calls).2).Nodup := by
  let execution := runCalls spec initial position calls
  let projected := projectCalls spec execution.2
  have correspondence := runCalls_projection spec initial position calls
  change projectedRun (traceSeed initial projected) projected =
    (erasedMachine execution.1,issuedIds execution.2) at correspondence
  cases seeded : traceSeed initial projected with
  | none =>
      have ids := congrArg Prod.snd correspondence
      have empty : issuedIds execution.2 = [] := by simpa [seeded,projectedRun] using ids.symm
      rw [empty]
      exact List.nodup_nil
  | some machine =>
      have invariant := runCalls_seed_invariant spec initial position calls machine seeded
      have model := Machine.runTrace_commandIds_nodup machine (projected.map (·.input)) invariant
      have ids := congrArg Prod.snd correspondence
      have same : (Machine.runTrace machine (projected.map (·.input))).2 = issuedIds execution.2 := by
        simpa [seeded,projectedRun] using ids
      rw [← same]
      exact model
end Lakeport.Web.Session2
