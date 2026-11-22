import RuntimeEvidence
namespace RuntimeMutationWitnesses
open Lakeport Lakeport.App Lakeport.Signals ViewApi
set_option maxRecDepth 4000
set_option maxHeartbeats 1000000

/-- Exact changed poppedObservers expression. The production proof remains intact. -/
def retainedHead (observers : ObserverState) (attempt : Bool) (head : SubId) (tail : List SubId) : ObserverState :=
  ⟨observers.values.map (advanceValue attempt head), head :: tail⟩
theorem retained_head_falsifies_wf (s : Schema) (state : Staged s) (old : ObserverState) (head : SubId) (tail : List SubId) :
    ¬ ObserverWF s state (retainedHead old true head tail) := by
  intro valid
  obtain ⟨value, member, same, changed⟩ := valid.2.2.2.1 head (by simp [retainedHead])
  obtain ⟨previous, member, sameValue⟩ := List.mem_map.mp member
  subst value
  have id : previous.subId = head := by simpa using same
  exact changed (by simp [advanceValue, id])

/-- Exact changed adminProposal Prepared.commands field at a validated admin base. -/
def adminCommands (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) : Lakeport.Prepared (Aggregate plan) Term :=
  ⟨administrativeBase old head tail queue true, [.unit]⟩
theorem admin_commands_falsify_required_field (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) : ¬ (adminCommands old head tail queue).commands = [] := by
  simp [adminCommands]

def consumedDeferred (old : Aggregate plan) : Report plan := ⟨old, [], .deferred, none, true⟩
theorem consumed_defer_falsifies_frame (old : Aggregate plan) : (consumedDeferred old).inputConsumed ≠ false := by change true ≠ false; decide

/-- The threshold edit makes fresh id=frontier enter an empty old-baseline lookup.
    This is the exact forgetful result of that reduced attempted-baseline branch. -/
def earlySeedLeaf (value : Val [] .nat) : Except TxnFault (Val [] .nat) :=
  if (0 : Nat) ≤ 0 then .error ⟨.schema, 0, none, []⟩ else .ok value
theorem early_seed_falsifies_productive_seed (value : Val [] .nat) : earlySeedLeaf value ≠ .ok value := by
  simp [earlySeedLeaf]

def earlyDirty (values : List ObserverValue) : List SubId := values.map ObserverValue.subId

def missingCommit (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) : Aggregate plan :=
  {administrativeBase old head tail queue true with commitId := old.commitId}
theorem missing_commit_falsifies_frame (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) :
    (missingCommit old head tail queue).commitId.value ≠ old.commitId.value + 1 := by
  simp [missingCommit]

def resetMissing (plan : RuntimePlan s) (old : Aggregate plan) (work : SettledWork plan.view budget) : Aggregate plan :=
  aggregateOfSettlement plan work.settlement ⟨old.commitId.value + 1⟩ old.jobsLeft old.enabled old.terminal
theorem missing_reset_falsifies_jobsRule (plan : RuntimePlan s) (old : Aggregate plan) (work : SettledWork plan.view budget)
    (oldJobs : old.jobsLeft = 2) (configured : plan.jobsBudget = 3) :
    (resetMissing plan old work).jobsLeft ≠ plan.jobsBudget := by
  simp [resetMissing, aggregateOfSettlement, oldJobs, configured]

def decrementMissing (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) : Aggregate plan :=
  {administrativeBase old head tail queue true with jobsLeft := old.jobsLeft}
theorem missing_decrement_falsifies_frame (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) (positive : 0 < old.jobsLeft) :
    (decrementMissing old head tail queue).jobsLeft ≠ old.jobsLeft - 1 := by
  change old.jobsLeft ≠ old.jobsLeft - 1
  omega

def baselineNotAdvanced (attempt : Bool) (id : SubId) (value : ObserverValue) : ObserverValue :=
  if attempt && value.subId == id then {value with lastAttempted := value.lastAttempted} else value
theorem baseline_falsifies_attemptedTo (value : ObserverValue) (changed : value.lastAttempted ≠ value.lastSeen) :
    (baselineNotAdvanced true value.subId value).lastAttempted ≠ value.lastSeen := by
  simpa [baselineNotAdvanced] using changed

/-- Exact changed coalesce body, retaining all previous IDs even after ABA. -/
def abaRetained (oldQueue : List SubId) (values : List ObserverValue) : List SubId :=
  let dirty := dirtyIds values
  let kept := oldQueue.filter (fun id => id ∈ dirty ∨ id ∈ oldQueue)
  kept ++ dirty.filter (fun id => id ∉ kept)

def skipAdvanced (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) : Aggregate plan := administrativeBase old head tail queue true

def recursiveObserver (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (accept : Bool)
    (program : TxnM s Unit) (fuel : Nat) : Report plan :=
  let committed := applyHost old accept (prepareExternal s plan old program fuel)
  if committed.ready = .drainObserver then applyHost committed.state accept (prepareQueued s plan committed.state fuel)
  else committed

theorem recursive_observer_falsifies_deferral (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (program : TxnM s Unit) (fuel : Nat) (enabled : old.enabled = true) (nonterminal : old.terminal = false)
    (pending : old.observers.dirty ≠ []) (proposal : Proposal s plan old)
    (queued : prepareQueued s plan old fuel = .prepared proposal) :
    (recursiveObserver s plan old true program fuel).state.commitId.value ≠ old.commitId.value := by
  have ready := (readiness_drain_iff s plan old enabled nonterminal).mpr pending
  have external : prepareExternal s plan old program fuel = .deferred := by
    simp [prepareExternal, enabled, nonterminal, pending]
  unfold recursiveObserver
  rw [external]
  change (if old.ready = .drainObserver then applyHost old true (prepareQueued s plan old fuel)
    else _).state.commitId.value ≠ old.commitId.value
  simp only [ready, ↓reduceIte]
  rw [queued]
  change proposal.prepared.state.commitId.value ≠ old.commitId.value
  rw [proposal.commitStep]
  omega

def duplicatedPublicationTrace (report : Report plan) : List PublicationEvent :=
  match report.disposition with
  | .external | .observer | .adminConsumed | .skipped =>
      [.snapshot report.state.commitId, .observationPhase report.state.commitId,
       .snapshot report.state.commitId, .observationPhase report.state.commitId]
  | _ => []
theorem duplicated_trace_falsifies_one_phase (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (proposal : Proposal s plan old) :
    (duplicatedPublicationTrace (applyHost old true (.prepared proposal))).length ≠ 2 := by
  cases kind : proposal.kind <;> simp [duplicatedPublicationTrace, applyHost, acceptedDisposition, kind]

-- Executable concrete valid inputs use the unchanged checked initialization and
-- public driver. None of these functions runs an uncompiled production mutant.
def withPending (test : Aggregate (RuntimeSmoke.plan 3) → Bool) : Bool :=
  (RuntimeSmoke.initial 3 0 0).toOption.any (fun initial =>
    let pending := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) initial true (RuntimeSmoke.event 1) 20
    pending.state.observers.dirty == [0] && test pending.state)

def retainedfailedhead_witness : Bool := withPending (fun old => match _queue : old.observers.dirty with
  | [] => false
  | head :: tail => !decide (ObserverWF RuntimeSmoke.schema old.staged (retainedHead old.observers true head tail)))
def admincommands_witness : Bool := withPending (fun old => match queue : old.observers.dirty with
  | [] => false
  | head :: tail => (adminCommands old head tail queue).commands != [])
def consumeddeferredinput_witness : Bool := withPending (fun old => (consumedDeferred old).inputConsumed != false)
def earlyseed_witness : Bool :=
  (initializeApp (RuntimeSmoke.plan 3) (.nat 2) RuntimeSmoke.table {} 20).toOption.any (fun old =>
    (run RuntimeSmoke.schema 8 (.dispatch (.subscribe (RuntimeSmoke.declaration 0)) (.pure ()))
      ⟨old.staged, [], 20, 0⟩).toOption.any (fun staged =>
      staged.2.state.subscriptions.records == [⟨0, RuntimeSmoke.declaration 0⟩] &&
      old.staged.subscriptions.next == 0 && old.observers.values == [] &&
      match readTarget RuntimeSmoke.schema staged.2.state.canonical 8 5 0 RuntimeSmoke.hCount.val with
      | .error _ => false
      | .ok read => read.value.val == .nat 2 && (earlySeedLeaf read.value).toOption.isNone))
def earlyreaction_witness : Bool := (RuntimeSmoke.initial 3 0 0).toOption.any (fun old =>
  old.observers.values == [⟨0, .nat 0, .nat 0⟩] && earlyDirty old.observers.values == [0] && dirtyIds old.observers.values == [])
def missingadmincommit_witness : Bool := withPending (fun old => match queue : old.observers.dirty with
  | [] => false
  | head :: tail => (missingCommit old head tail queue).commitId.value != old.commitId.value + 1)
def budgetreset_witness : Bool := withPending (fun old => match queue : old.observers.dirty with
  | [] => false
  | head :: tail =>
    let consumed := administrativeBase old head tail queue true
    (lowerAndSettle RuntimeSmoke.view (RuntimeSmoke.plan 3).lowering consumed.staged.subscriptions.next
      consumed.observers 8 ⟨consumed.staged, [], 20, 0⟩ consumed.stagedValid).toOption.any
        (fun work => consumed.jobsLeft == 2 && (resetMissing (RuntimeSmoke.plan 3) consumed work).jobsLeft != 3))
def budgetdecrement_witness : Bool := withPending (fun old => match queue : old.observers.dirty with
  | [] => false
  | head :: tail => old.jobsLeft == 3 && (decrementMissing old head tail queue).jobsLeft != 2)
def correctedbaseline_witness : Bool := withPending (fun old => old.observers.values.any (fun value =>
  value.lastAttempted == .nat 0 && value.lastSeen == .nat 1 &&
    (baselineNotAdvanced true value.subId value).lastAttempted != value.lastSeen))
def ABA_witness : Bool := (RuntimeSmoke.twoInitial 6).toOption.any (fun old =>
  let pending := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 1) 20
  let first := runQueued RuntimeSmoke.schema (RuntimeSmoke.plan 3) pending.state true 20
  pending.state.observers.dirty == [0, 1] && first.state.observers.dirty == [0] &&
    abaRetained [1] first.state.observers.values == [1, 0] && !(1 ∈ dirtyIds first.state.observers.values))
def skipmetadata_witness : Bool := withPending (fun old => match queue : old.observers.dirty with
  | [] => false
  | head :: tail =>
    let candidate := skipAdvanced old head tail queue
    old.observers.values == [⟨0, .nat 1, .nat 0⟩] && candidate.observers.values == [⟨0, .nat 1, .nat 1⟩] &&
      candidate.observers.values != old.observers.values)
def recursiveobserver_witness : Bool := withPending (fun old =>
  let changed := recursiveObserver RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 2) 20
  old.commitId.value == 1 && changed.state.commitId.value == 2 && changed.commands == [.nat 1001])
def nestedpublish_witness : Bool := (RuntimeSmoke.initial 3 0 0).toOption.any (fun old =>
  let accepted := stepExternal RuntimeSmoke.schema (RuntimeSmoke.plan 3) old true (RuntimeSmoke.event 1) 20
  accepted.publicationTrace.length == 2 && (duplicatedPublicationTrace accepted).length == 4 && accepted.state.commitId.value == 1)

def checks : List (String × Bool) :=
  [("retainedfailedhead", retainedfailedhead_witness), ("admincommands", admincommands_witness),
   ("consumeddeferredinput", consumeddeferredinput_witness), ("earlyseed", earlyseed_witness),
   ("earlyreaction", earlyreaction_witness), ("missingadmincommit", missingadmincommit_witness),
   ("budgetreset", budgetreset_witness), ("budgetdecrement", budgetdecrement_witness),
   ("correctedbaseline", correctedbaseline_witness), ("ABA", ABA_witness),
   ("skipmetadata", skipmetadata_witness), ("recursiveobserver", recursiveobserver_witness),
   ("nestedpublish", nestedpublish_witness)]
end RuntimeMutationWitnesses

def main : IO Unit := do
  for (name, passed) in RuntimeMutationWitnesses.checks do
    unless passed do throw (IO.userError ("FAIL semantic counterexample: " ++ name))
    IO.println ("SEMANTIC_WITNESS " ++ name ++ " PASS")
