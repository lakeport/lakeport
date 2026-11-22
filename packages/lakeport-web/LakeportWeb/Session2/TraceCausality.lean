import LakeportWeb.Session2.AckCausality
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

theorem runCalls_occurrence_actual (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2) :
    step spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict = occurrence.delivery := by
  induction calls generalizing initial position with
  | nil => simp [runCalls] at member
  | cons call rest ih =>
      simp only [runCalls,List.mem_cons] at member
      cases member with
      | inl head => subst occurrence; rfl
      | inr tail => exact ih (step spec initial call.request call.verdict).state (position+1) tail

/-- Original trace positions and requests remain available for ACK causality;
    no user-supplied filtered Machine trace is used. -/
theorem runCalls_commands_only_ack (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2) (nonempty : occurrence.delivery.commands ≠ []) :
    ∃ candidate, occurrence.delivery = .installed candidate ∧ ∃ old : Ready spec,
      occurrence.prior = .ready old ∧ ∃ generation cid held,
      occurrence.invocation.request.payload = .ack generation cid ∧ old.machine.held = some held ∧
      held.commitId = cid ∧ cid = old.machine.commitId ∧ candidate.outcome = .presented cid ∧
      candidate.next.machine.held = none ∧ candidate.next.machine.phase = .idle ∧
      candidate.next.machine.releasedThrough = max old.machine.releasedThrough cid := by
  have actual := runCalls_occurrence_actual spec initial position calls occurrence member
  cases delivery : occurrence.delivery with
  | preflight returned => simp [delivery,Delivery.commands] at nonempty
  | rejected returned reason => simp [delivery,Delivery.commands] at nonempty
  | internalFault returned fault => simp [delivery,Delivery.commands] at nonempty
  | installed candidate =>
      refine ⟨candidate,rfl,?_⟩
      have installed : step spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict = .installed candidate := by
        simpa [delivery] using actual
      exact step_commands_only_matching_ack spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict
        candidate installed (by simpa [delivery,Delivery.commands] using nonempty)

theorem runCalls_commands_matching_ack_full (spec : Spec D Msg Meta Ref CE IE E F C) (initial : State spec)
    (position : Nat) (calls : List Invocation) (occurrence : Occurrence spec)
    (member : occurrence ∈ (runCalls spec initial position calls).2) (nonempty : occurrence.delivery.commands ≠ []) :
    ∃ candidate, occurrence.delivery = .installed candidate ∧ ∃ old : Ready spec,
      occurrence.prior = .ready old ∧ ∃ generation cid held,
      occurrence.invocation.request.payload = .ack generation cid ∧
      AckGates old.machine occurrence.invocation.request generation cid ∧ old.machine.held = some held ∧
      held.commitId = cid ∧ cid = old.machine.commitId ∧ candidate.outcome = .presented cid ∧
      candidate.next.machine.held = none ∧ candidate.next.machine.phase = .idle ∧
      candidate.next.machine.releasedThrough = max old.machine.releasedThrough cid := by
  have actual := runCalls_occurrence_actual spec initial position calls occurrence member
  cases delivery : occurrence.delivery with
  | preflight returned => simp [delivery,Delivery.commands] at nonempty
  | rejected returned reason => simp [delivery,Delivery.commands] at nonempty
  | internalFault returned fault => simp [delivery,Delivery.commands] at nonempty
  | installed candidate =>
      refine ⟨candidate,rfl,?_⟩
      have installed : step spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict = .installed candidate := by
        simpa [delivery] using actual
      exact step_commands_matching_ack_full spec occurrence.prior occurrence.invocation.request occurrence.invocation.verdict
        candidate installed (by simpa [delivery,Delivery.commands] using nonempty)
end Lakeport.Web.Session2
