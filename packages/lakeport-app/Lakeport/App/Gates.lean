import Lakeport.App.Driver
namespace Lakeport.App
open Signals ViewApi

theorem readiness_external_iff (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (enabled : old.enabled = true) (nonterminal : old.terminal = false) :
    old.ready = .acceptExternal ↔ old.observers.dirty = [] := by
  simp [Aggregate.ready, readiness, enabled, nonterminal]

theorem readiness_drain_iff (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (enabled : old.enabled = true) (nonterminal : old.terminal = false) :
    old.ready = .drainObserver ↔ old.observers.dirty ≠ [] := by
  simp [Aggregate.ready, readiness, enabled, nonterminal]

theorem terminal_external_absorbing (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (terminal : old.terminal = true) (program : TxnM s Unit) (fuel : Nat) (accept : Bool) :
    (stepExternal s plan old accept program fuel).state = old ∧
    (stepExternal s plan old accept program fuel).commands = [] ∧
    (stepExternal s plan old accept program fuel).ready = .halted := by
  simp [stepExternal, prepareExternal, terminal, applyHost, Report.ready, Aggregate.ready, readiness]

theorem terminal_queued_absorbing (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (terminal : old.terminal = true) (fuel : Nat) (accept : Bool) :
    (runQueued s plan old accept fuel).state = old ∧
    (runQueued s plan old accept fuel).commands = [] ∧
    (runQueued s plan old accept fuel).ready = .halted := by
  simp [runQueued, prepareQueued, prepareQueuedCore, terminal, applyHost, Report.ready, Aggregate.ready, readiness]

theorem external_deferred (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (enabled : old.enabled = true) (nonterminal : old.terminal = false) (pending : old.observers.dirty ≠ [])
    (program : TxnM s Unit) (fuel : Nat) (accept : Bool) :
    (stepExternal s plan old accept program fuel).state = old ∧
    (stepExternal s plan old accept program fuel).commands = [] ∧
    (stepExternal s plan old accept program fuel).inputConsumed = false := by
  simp [stepExternal, prepareExternal, enabled, nonterminal, pending, applyHost]

theorem prepareQueued_kind (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat)
    (proposal : Proposal s plan old) (done : prepareQueued s plan old fuel = .prepared proposal) :
    proposal.kind ≠ .external := by
  unfold prepareQueued at done
  cases core : prepareQueuedCore s plan old fuel with
  | prepared candidate queued => simp only [core, Decision.prepared.injEq] at done; cases done; exact queued
  | idle notReady => simp only [core] at done; split at done <;> contradiction

theorem prepareQueued_ready (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat)
    (ready : old.ready = .drainObserver) : ∃ proposal, prepareQueued s plan old fuel = .prepared proposal := by
  cases core : prepareQueuedCore s plan old fuel with
  | prepared candidate queued => exact ⟨candidate, by simp [prepareQueued, core]⟩
  | idle notReady => exact False.elim (notReady ready)

theorem queued_proposal_progress (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat)
    (proposal : Proposal s plan old) (done : prepareQueued s plan old fuel = .prepared proposal) :
    queueRank s proposal.prepared.state < queueRank s old :=
  proposal.queueProgress (prepareQueued_kind s plan old fuel proposal done)

theorem rank_initial_bound (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) :
    queueRank s old ≤ old.jobsLeft + s.maxSubscriptions := by
  have bound := old.observerValid.2.2.2.2
  unfold observerQueueBound at bound
  unfold queueRank
  split <;> omega

/-- Explicit accepted-host/input-free execution, never an unconditional fairness
    claim. Every recursion crosses a strictly newer app commit identifier. -/
structure DrainResult (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  state : Aggregate plan
  steps : Nat
  finished : state.ready ≠ .drainObserver
  bound : steps ≤ queueRank s old
  commits : state.commitId.value = old.commitId.value + steps

def drainAccepted (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat) : DrainResult s plan old :=
  if ready : old.ready = .drainObserver then
    let found := prepareQueued_ready s plan old fuel ready
    match prepared : prepareQueued s plan old fuel with
    | .prepared proposal =>
      let next := drainAccepted s plan proposal.prepared.state fuel
      ⟨next.state, next.steps + 1, next.finished, by
        have decrease := queued_proposal_progress s plan old fuel proposal prepared
        have bound := next.bound
        omega, by
        have commit := proposal.commitStep
        have chain := next.commits
        omega⟩
    | .rejected _ | .deferred | .halted => False.elim (by
        obtain ⟨proposal, eq⟩ := found
        simp_all)
  else ⟨old, 0, ready, Nat.zero_le _, by simp⟩
termination_by queueRank s old
decreasing_by exact queued_proposal_progress s plan old fuel proposal prepared

theorem drain_progress_bound (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat) :
    (drainAccepted s plan old fuel).steps ≤ old.jobsLeft + s.maxSubscriptions :=
  Nat.le_trans (drainAccepted s plan old fuel).bound (rank_initial_bound s plan old)

theorem administrative_consumed_contract (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) (admin : proposal.kind = .adminConsumed ∨ proposal.kind = .skipped) :
    ∃ head tail, old.observers.dirty = head :: tail ∧
      (applyHost old true (.prepared proposal)).state.staged = old.staged ∧
      (applyHost old true (.prepared proposal)).state.tree = old.tree ∧
      (applyHost old true (.prepared proposal)).state.observers.dirty = tail ∧
      (applyHost old true (.prepared proposal)).commands = [] ∧
      (applyHost old true (.prepared proposal)).state.commitId.value = old.commitId.value + 1 ∧
      (applyHost old true (.prepared proposal)).state.jobsLeft = old.jobsLeft - 1 := by
  obtain ⟨head, tail, queue, same, commands⟩ := proposal.administrative admin
  exact ⟨head, tail, queue, by simp [applyHost, same, administrativeBase],
    by simp [applyHost, same, administrativeBase], by simp [applyHost, same, administrativeBase, poppedObservers],
    by simp [applyHost, commands], proposal.commitStep, by
      rcases admin with h | h <;> simpa [applyHost, h] using proposal.jobsRule⟩

theorem skipped_attempted_unchanged (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) (skipped : proposal.kind = .skipped) :
    (applyHost old true (.prepared proposal)).state.observers.values = old.observers.values := by
  obtain ⟨head, tail, queue, same, commands⟩ := proposal.administrative (.inr skipped)
  simp only [applyHost, same, skipped, administrativeBase, poppedObservers]
  change old.observers.values.map (advanceValue false head) = old.observers.values
  have identity : advanceValue false head = id := by funext value; simp [advanceValue]
  simp [identity]

theorem admin_attempted_to_seen (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) (admin : proposal.kind = .adminConsumed) :
    ∃ head tail, old.observers.dirty = head :: tail ∧
      (applyHost old true (.prepared proposal)).state.observers.values = old.observers.values.map (advanceValue true head) := by
  obtain ⟨head, tail, queue, same, commands⟩ := proposal.administrative (.inl admin)
  exact ⟨head, tail, queue, by simp [applyHost, same, admin, administrativeBase, poppedObservers]⟩

theorem external_reset_budget (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) (external : proposal.kind = .external) :
    (applyHost old true (.prepared proposal)).state.jobsLeft = plan.jobsBudget := by
  simpa [applyHost, external] using proposal.jobsRule

theorem sanitized_old_live (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fault : TxnFault)
    (handle : RawHandle) (exported : (sanitize old.staged.canonical.table fault).subject = .oldLive handle) :
    Live old.staged.canonical.table handle := sanitize_old_live _ _ _ exported

theorem prepareExternal_diagnostic_safe (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (program : TxnM s Unit) (fuel : Nat) (diagnostic : ExternalAbort)
    (done : prepareExternal s plan old program fuel = .rejected diagnostic) :
    SafeDiagnostic old (some diagnostic) := by
  unfold prepareExternal at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · cases done; exact fault_diagnostic_safe old _
      · split at done
        · cases done; exact fault_diagnostic_safe old _
        · contradiction

theorem accepted_diagnostic_safe (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) : SafeDiagnostic old (applyHost old true (.prepared proposal)).diagnostic :=
  proposal.diagnosticSafe

theorem named_raw_deferred (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : Aggregate plan) (codeId : Nat) (code : DataCode) (term : Term) (fuel : Nat)
    (enabled : old.enabled = true) (nonterminal : old.terminal = false) (pending : old.observers.dirty ≠ []) :
    prepareNamedTermExternal s plan registry old codeId code term fuel = .ok .deferred := by
  simp [prepareNamedTermExternal, enabled, nonterminal, pending]

theorem drain_finished (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat) :
    (drainAccepted s plan old fuel).state.ready = .acceptExternal ∨
    (drainAccepted s plan old fuel).state.ready = .halted := by
  have finished := (drainAccepted s plan old fuel).finished
  cases ready : (drainAccepted s plan old fuel).state.ready <;> simp_all

/-- A successful actual callback's final settle preserves the attemptedTo
    baseline staged in its popped inner base; it does not revert to the previous
    lastAttempted merely because the callback changes the target again. -/
theorem successful_attempt_baseline (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (head : SubId) (tail : List SubId) (queue : old.observers.dirty = head :: tail)
    (scratch : Scratch s) (valid : StagedWF s scratch.state)
    (work : SettledWork plan.view scratch.remaining)
    (done : lowerAndSettle plan.view plan.lowering old.staged.subscriptions.next
      (poppedObservers old.observers true head tail) plan.depth scratch valid = .ok work)
    (value : ObserverValue) (member : value ∈ work.settlement.candidate.observers.values)
    (same : value.subId = head) :
    ∃ previous ∈ old.observers.values, previous.subId = head ∧ value.lastAttempted = previous.lastSeen := by
  have before := aggregate_queue_id_lt s plan old head (by rw [queue]; simp)
  have paired := lowerAndSettle_observed plan.view plan.lowering old.staged.subscriptions.next
    (poppedObservers old.observers true head tail) plan.depth scratch valid work done
  obtain ⟨attempted, attemptedMember, attemptedId, sameAttempt⟩ := observed_old_values_preserved s _
    old.staged.subscriptions.next (poppedObservers old.observers true head tail).values _ _ paired value member (same ▸ before)
  obtain ⟨previous, previousMember, advanced⟩ := List.mem_map.mp attemptedMember
  subst attempted
  have previousId : previous.subId = head := by simpa [same] using attemptedId
  exact ⟨previous, previousMember, previousId, sameAttempt.trans (advance_attempted head previous previousId)⟩

inductive PublicationEvent where
  | snapshot (commit : CommitId)
  | observationPhase (commit : CommitId)
  deriving Repr, DecidableEq

/-- A pure protocol trace; this does not execute callbacks or host effects. -/
def Report.publicationTrace (report : Report plan) : List PublicationEvent :=
  match report.disposition with
  | .external | .observer | .adminConsumed | .skipped =>
      [.snapshot report.state.commitId, .observationPhase report.state.commitId]
  | _ => []

theorem one_publication_phase (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) :
    (applyHost old true (.prepared proposal)).publicationTrace =
      [.snapshot proposal.prepared.state.commitId, .observationPhase proposal.prepared.state.commitId] := by
  cases kind : proposal.kind <;> simp [Report.publicationTrace, applyHost, acceptedDisposition, kind]

theorem host_reject_no_publication (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) : (applyHost old false (.prepared proposal)).publicationTrace = [] := rfl
/-- Diagnostic reification only: a full-handle SubKey is explicitly not a
    durable checkpoint value. M6 must reconstruct a fresh epoch-bound key. -/
def subKeyCode (key : SubKey) : DataCode := .prod (.handle key.owner.outputCode) .nat
def subKeyTerm (key : SubKey) : Term := .pair (.handle key.owner) (.nat key.slot)
theorem subKey_wellTyped (ds : DataDecls) (key : SubKey) : WT ds (subKeyCode key) (subKeyTerm key) :=
  .pair (.handle rfl) .nat

theorem subKey_not_durable (ds : DataDecls) (key : SubKey) : ¬ Durable ds (subKeyCode key) := by
  intro durable
  exact durable (.handle key.owner.outputCode) (.step .refl .prodLeft) key.owner.outputCode rfl

theorem subKey_checkpoint_rejected (ds : DataDecls) (key : SubKey) :
    checkDurableValue ds (subKeyCode key) (subKeyTerm key) = none := by
  simp [checkDurableValue, durableCheck, subKeyCode, localSafe]
end Lakeport.App
