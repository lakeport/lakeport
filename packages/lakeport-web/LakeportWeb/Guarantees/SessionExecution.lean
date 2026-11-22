import LakeportWeb.Session2.TraceCausality
import LakeportWeb.Session2.Sequence
import LakeportWeb.Session2.CommandAssignment
namespace Lakeport.Web.Guarantees.SessionExecution
open Session2 Host Host.Protocol Host.Renderer
variable {D Msg Meta Ref CE IE E F C : Type}
variable (spec : Spec D Msg Meta Ref CE IE E F C)

def released : State spec → Nat
  | .pending _ => 0
  | .ready old => old.machine.releasedThrough

/-- All failures, including arbitrary pending and ready inputs, retain the full
    prior state and issue no commands or consumed-input report. -/
theorem failure_exact (prior : State spec) (request : Request) (verdict : EncodeVerdict)
    (delivery : Delivery spec) (actual : step spec prior request verdict = delivery)
    (notInstalled : ∀ candidate, delivery ≠ .installed candidate) :
    delivery.state = prior ∧ delivery.commands = [] ∧ delivery.inputConsumed = false :=
  actual_noninstalled_stutter spec prior ⟨request,verdict⟩ delivery actual notInstalled

theorem installed_watermark (old : Ready spec) (request : Request) (verdict : EncodeVerdict)
    (candidate : Session2.Prepared spec) (actual : step spec (.ready old) request verdict = .installed candidate) :
    old.machine.releasedThrough ≤ candidate.next.machine.releasedThrough := by
  obtain ⟨_,before,input,found,stateEq,_,_,_⟩ := step_installed_mirror spec (.ready old) request verdict candidate actual
  have beforeEq := projected_ready_before spec old request candidate before input found
  subst before
  rw [← stateEq]
  exact Machine.step_watermark_mono old.machine input

/-- Includes refusals/preflight/faults and initial mount; no filtered history is supplied. -/
theorem step_watermark (prior : State spec) (request : Request) (verdict : EncodeVerdict) :
    released spec prior ≤ released spec (step spec prior request verdict).state := by
  generalize actual : step spec prior request verdict = delivery
  cases delivery with
  | installed candidate =>
      cases prior with
      | pending pending => exact Nat.zero_le _
      | ready old => exact installed_watermark spec old request verdict candidate actual
  | preflight returned =>
      have same := step_preflight_prior spec prior returned request verdict actual
      subst returned
      exact Nat.le_refl _
  | rejected returned reason =>
      have same := step_rejected_prior spec prior returned request verdict reason actual
      subst returned
      exact Nat.le_refl _
  | internalFault returned fault =>
      have same := step_fault_prior spec prior returned request verdict fault actual
      subst returned
      exact Nat.le_refl _

/-- Corrective no-commit batches retain the domain and delivery commit even
    when they contain text/value corrections or advance the generation. -/
theorem noCommit_exact (old : Ready spec) (request : Request) (verdict : EncodeVerdict)
    (candidate : Session2.Prepared spec) (cause : NoCommitCause)
    (actual : step spec (.ready old) request verdict = .installed candidate)
    (outcome : candidate.outcome = .noCommit cause) :
    candidate.next.machine.domain = old.machine.domain ∧
    candidate.next.machine.commitId = old.machine.commitId ∧ candidate.presented = [] := by
  obtain ⟨_,before,input,found,stateEq,_,_,ids⟩ := step_installed_mirror spec (.ready old) request verdict candidate actual
  simp only [projectedInput,outcome] at found
  change some (old.machine, ⟨⟨request.epoch.toCore,request.transportSeq,true⟩,
    .preparedNoCommit cause candidate.next.machine.replica candidate.ops⟩) = some (before,input) at found
  have found' := found
  cases found'
  have law := Machine.step_preparedNoCommit_keeps_domain_commit old.machine
    ⟨request.epoch.toCore,request.transportSeq,true⟩ cause candidate.next.machine.replica candidate.ops
  refine ⟨?_,?_,?_⟩
  · rw [← stateEq]; exact law.1
  · rw [← stateEq]; exact law.2.1
  · have empty : candidate.presented.map (·.id) = [] := by rw [← ids,law.2.2]; rfl
    simpa using empty
/-- Watermarks advance monotonically through the entire actual invocation list. -/
theorem trace_watermark (initial : State spec) (position : Nat) (calls : List Invocation) :
    released spec initial ≤ released spec (runCalls spec initial position calls).1 := by
  induction calls generalizing initial position with
  | nil => exact Nat.le_refl _
  | cons call rest ih =>
      exact Nat.le_trans (step_watermark spec initial call.request call.verdict)
        (ih (step spec initial call.request call.verdict).state (position+1))

/-- Freshness bounds refer to IDs issued by actual invocations, including all
    rejected calls and arbitrary pending/ready initial states. -/
theorem trace_id_bounds (initial : State spec) (position : Nat) (calls : List Invocation)
    (id : CommandId) (member : id ∈ issuedIds (runCalls spec initial position calls).2) :
    released spec initial < id.commitId ∧ id.commitId ≤ released spec (runCalls spec initial position calls).1 := by
  let execution := runCalls spec initial position calls
  let projected := projectCalls spec execution.2
  have correspondence := runCalls_projection spec initial position calls
  change projectedRun (traceSeed initial projected) projected =
    (erasedMachine execution.1,issuedIds execution.2) at correspondence
  cases seeded : traceSeed initial projected with
  | none =>
      have ids := congrArg Prod.snd correspondence
      have empty : issuedIds execution.2 = [] := by simpa [seeded,projectedRun] using ids.symm
      change id ∈ issuedIds execution.2 at member
      rw [empty] at member
      contradiction
  | some machine =>
      have invariant := runCalls_seed_invariant spec initial position calls machine seeded
      have ids := congrArg Prod.snd correspondence
      have same : (Machine.runTrace machine (projected.map (·.input))).2 = issuedIds execution.2 := by
        simpa [seeded,projectedRun] using ids
      have bounds := Machine.runTrace_id_bounds machine (projected.map (·.input)) invariant id
        (by rw [same]; exact member)
      have states : some (Machine.runTrace machine (projected.map (·.input))).1 = erasedMachine execution.1 := by
        simpa [seeded,projectedRun] using congrArg Prod.fst correspondence
      have final : (Machine.runTrace machine (projected.map (·.input))).1.releasedThrough =
          released spec execution.1 := by
        cases last : execution.1 with
        | pending pending => simp [last,erasedMachine] at states
        | ready ready =>
            simp only [last,erasedMachine,Option.some.injEq] at states
            rw [states]
            rfl
      refine ⟨?_,by simpa [final] using bounds.2⟩
      cases initial with
      | pending pending => exact Nat.lt_of_le_of_lt (Nat.zero_le _) bounds.1
      | ready ready =>
          simp only [traceSeed,Option.some.injEq] at seeded
          subst machine
          exact bounds.1

/-- No command ID repeats anywhere in an actual history. -/
theorem trace_commands_once (initial : State spec) (position : Nat) (calls : List Invocation) :
    (issuedIds (runCalls spec initial position calls).2).Nodup :=
  runCalls_commandIds_nodup spec initial position calls

end Lakeport.Web.Guarantees.SessionExecution
