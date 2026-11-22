import Lakeport.App.Aggregate
namespace Lakeport.App
open Signals ViewApi

/-- Piecewise scheduling rank, not the unqualified jobsLeft+queue.length. -/
def queueRank (s : Schema) {plan : RuntimePlan s} (aggregate : Aggregate plan) : Nat :=
  if aggregate.jobsLeft = 0 then aggregate.observers.dirty.length else aggregate.jobsLeft + s.maxSubscriptions

theorem positive_rank_drop (s : Schema) (plan : RuntimePlan s) (old next : Aggregate plan)
    (positive : 0 < old.jobsLeft) (decrement : next.jobsLeft = old.jobsLeft - 1) :
    queueRank s next < queueRank s old := by
  have bound := next.observerValid.2.2.2.2
  unfold observerQueueBound at bound
  unfold queueRank
  split <;> split <;> omega

theorem administrative_rank_drop (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (head : SubId) (tail : List SubId) (queue : old.observers.dirty = head :: tail) (attempt : Bool) :
    queueRank s (administrativeBase old head tail queue attempt) < queueRank s old := by
  by_cases positive : 0 < old.jobsLeft
  · exact positive_rank_drop s plan old _ positive rfl
  · have zero : old.jobsLeft = 0 := by omega
    simp [queueRank, administrativeBase, poppedObservers, zero, queue]

inductive AcceptedKind where
  | external | observer | adminConsumed | skipped
  deriving Repr, DecidableEq

def SafeDiagnostic (old : Aggregate plan) (diagnostic : Option ExternalAbort) : Prop :=
  ∀ abort, diagnostic = some abort → ∀ handle, abort.subject = .oldLive handle → Live old.staged.canonical.table handle

theorem no_diagnostic_safe (old : Aggregate plan) : SafeDiagnostic old none := by intro abort impossible; contradiction
theorem fault_diagnostic_safe (old : Aggregate plan) (fault : TxnFault) :
    SafeDiagnostic old (some (sanitize old.staged.canonical.table fault)) := by
  intro abort same handle exported
  cases same
  exact sanitize_old_live _ _ _ exported

/-- One outer candidate. All proof fields are established by the actual driver. -/
structure Proposal (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  prepared : Lakeport.Prepared (Aggregate plan) Term
  kind : AcceptedKind
  diagnostic : Option ExternalAbort := none
  diagnosticSafe : SafeDiagnostic old diagnostic
  commitStep : prepared.state.commitId.value = old.commitId.value + 1
  jobsRule : prepared.state.jobsLeft = if kind = .external then plan.jobsBudget else old.jobsLeft - 1
  queueProgress : kind ≠ .external → queueRank s prepared.state < queueRank s old
  administrative : kind = .adminConsumed ∨ kind = .skipped →
    ∃ head tail, ∃ queue : old.observers.dirty = head :: tail,
      prepared.state = administrativeBase old head tail queue (kind == .adminConsumed) ∧ prepared.commands = []

inductive Decision (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  | prepared (proposal : Proposal s plan old)
  | rejected (diagnostic : ExternalAbort)
  | deferred
  | halted

inductive Disposition where
  | external | observer | adminConsumed | skipped | rejected | deferred | halted | hostRejected
  deriving Repr, DecidableEq

structure Report (plan : RuntimePlan s) where
  state : Aggregate plan
  commands : List Term
  disposition : Disposition
  diagnostic : Option ExternalAbort
  inputConsumed : Bool

def Report.ready (report : Report plan) : Readiness := report.state.ready

def acceptedDisposition : AcceptedKind → Disposition
  | .external => .external | .observer => .observer | .adminConsumed => .adminConsumed | .skipped => .skipped

/-- Generic outer host gate. It models only acceptance/rejection of the complete
    local candidate, not presentation ack, physical effects, or wire capacity. -/
def applyHost {s : Schema} {plan : RuntimePlan s} (old : Aggregate plan) (accept : Bool) (decision : Decision s plan old) : Report plan :=
  match decision with
  | .prepared proposal => if accept then
      ⟨proposal.prepared.state, proposal.prepared.commands, acceptedDisposition proposal.kind,
        proposal.diagnostic, proposal.kind == .external⟩
    else ⟨old, [], .hostRejected, none, false⟩
  | .rejected diagnostic => ⟨old, [], .rejected, some diagnostic, true⟩
  | .deferred => ⟨old, [], .deferred, none, false⟩
  | .halted => ⟨old, [], .halted, none, false⟩

def externalProposal (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (work : SettledWork plan.view budget) :
    Proposal s plan old where
  prepared := ⟨aggregateOfSettlement plan work.settlement ⟨old.commitId.value + 1⟩ plan.jobsBudget old.enabled old.terminal, work.commands⟩
  kind := .external
  diagnosticSafe := no_diagnostic_safe old
  commitStep := rfl
  jobsRule := by simp [aggregateOfSettlement]
  queueProgress := by intro impossible; exact False.elim (impossible rfl)
  administrative := by intro impossible; rcases impossible with impossible | impossible <;> contradiction

/-- External input is untouched while dirty jobs remain; terminal/disabled wins. -/
def prepareExternal (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (program : TxnM s Unit)
    (fuel : Nat) : Decision s plan old :=
  if old.terminal || !old.enabled then .halted
  else if !old.observers.dirty.isEmpty then .deferred
  else
    match executed : run s plan.depth program ⟨old.staged, [], fuel, 0⟩ with
    | .error fault => .rejected (sanitize old.staged.canonical.table fault)
    | .ok (_, scratch) =>
      match lowerAndSettle plan.view plan.lowering old.staged.subscriptions.next old.observers plan.depth scratch
          (run_preserves s plan.depth program _ scratch () old.stagedValid executed).1 with
      | .error fault => .rejected (sanitize old.staged.canonical.table fault)
      | .ok work => .prepared (externalProposal s plan old work)

def adminProposal (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) (attempt : Bool) (diagnostic : Option ExternalAbort) (safe : SafeDiagnostic old diagnostic) :
    Proposal s plan old where
  prepared := ⟨administrativeBase old head tail queue attempt, []⟩
  kind := if attempt then .adminConsumed else .skipped
  diagnostic := diagnostic
  diagnosticSafe := safe
  commitStep := rfl
  jobsRule := by cases attempt <;> simp [administrativeBase]
  queueProgress := fun _ => administrative_rank_drop s plan old head tail queue attempt
  administrative := by intro _; cases attempt <;> exact ⟨head, tail, queue, rfl, rfl⟩

def observerProposal (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (work : SettledWork plan.view budget)
    (positive : 0 < old.jobsLeft) : Proposal s plan old where
  prepared := ⟨aggregateOfSettlement plan work.settlement ⟨old.commitId.value + 1⟩ (old.jobsLeft - 1) old.enabled old.terminal, work.commands⟩
  kind := .observer
  diagnosticSafe := no_diagnostic_safe old
  commitStep := rfl
  jobsRule := by simp [aggregateOfSettlement]
  queueProgress := fun _ => positive_rank_drop s plan old _ positive rfl
  administrative := by intro impossible; rcases impossible with impossible | impossible <;> contradiction

theorem reaction_on_valid_subscription (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (head : SubId) (record : SubRecord) (value : ObserverValue)
    (recordFound : old.staged.subscriptions.records.find? (fun record => record.id == head) = some record)
    (valueFound : old.observers.values.find? (fun value => value.subId == head) = some value)
    (admitted : DeclOK old.staged.canonical.table s.reactions record.declaration) :
    ∃ program, reactionTxn s plan.reactions record.declaration value.lastAttempted value.lastSeen = .ok program := by
  have recordId : record.id = head := by simpa using List.find?_some recordFound
  have valueId : value.subId = head := by simpa using List.find?_some valueFound
  have typed := old.observerValid.2.1 record (List.mem_of_find?_eq_some recordFound)
    value (List.mem_of_find?_eq_some valueFound) (valueId.trans recordId.symm)
  rcases admitted with ⟨owner, ownerBound, target, targetBound, signatureOK⟩
  cases known : s.reactions record.declaration.reaction with
  | none => simp [known] at signatureOK
  | some signature =>
    simp only [known] at signatureOK
    rcases signatureOK with ⟨parameterKnown, targetKnown, targetCode, parameterTyped⟩
    have previous : WT s.declarations signature.target value.lastAttempted := targetCode ▸ typed.2
    have current : WT s.declarations signature.target value.lastSeen := targetCode ▸ typed.1
    unfold reactionTxn
    split
    · rename_i absent
      simp [known] at absent
    · rename_i selected selectedKnown
      have same : signature = selected := Option.some.inj (known.symm.trans selectedKnown)
      subst selected
      simp only [parameterKnown, targetKnown, Bool.and_self, ↓reduceIte, parameterTyped, previous, current]
      exact ⟨_, rfl⟩

/-- Internal queued decision carries proof that an idle result is not drain-ready;
    this is earned at the terminal/empty branches, never supplied by a caller. -/
inductive QueuedDecision (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) where
  | prepared (proposal : Proposal s plan old) (queued : proposal.kind ≠ .external)
  | idle (notReady : old.ready ≠ .drainObserver)

def queuedAdmin (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) (attempt : Bool) (diagnostic : Option ExternalAbort) (safe : SafeDiagnostic old diagnostic) :
    QueuedDecision s plan old :=
  .prepared (adminProposal s plan old head tail queue attempt diagnostic safe)
    (by cases attempt <;> simp [adminProposal])
def queuedObserver (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (work : SettledWork plan.view budget)
    (positive : 0 < old.jobsLeft) : QueuedDecision s plan old :=
  .prepared (observerProposal s plan old work positive) (by simp [observerProposal])

/-- Pop and attempted metadata live only in an unexposed inner base. A body
    failure consumes that base administratively, with no candidate commands. -/
def prepareQueuedCore (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat) : QueuedDecision s plan old :=
  if stopped : old.terminal || !old.enabled then .idle (by simp [Aggregate.ready, readiness, stopped])
  else match queue : old.observers.dirty with
  | [] => .idle (by unfold Aggregate.ready readiness; split <;> simp_all)
  | head :: tail =>
    if positive : 0 < old.jobsLeft then
      match recordFound : old.staged.subscriptions.records.find? (fun record => record.id == head),
          valueFound : old.observers.values.find? (fun value => value.subId == head) with
      | some record, some value =>
        if admitted : DeclOK old.staged.canonical.table s.reactions record.declaration then
          let base := administrativeBase old head tail queue true
          match activated : reactionTxn s plan.reactions record.declaration value.lastAttempted value.lastSeen with
          | .error _ => False.elim (by
              obtain ⟨program, ready⟩ := reaction_on_valid_subscription s plan old head record value recordFound valueFound admitted
              simp_all)
          | .ok program =>
            match executed : run s plan.depth program ⟨base.staged, [], fuel, 0⟩ with
            | .error fault => queuedAdmin s plan old head tail queue true
                (some (sanitize old.staged.canonical.table fault)) (fault_diagnostic_safe old fault)
            | .ok (_, scratch) =>
              match lowerAndSettle plan.view plan.lowering base.staged.subscriptions.next base.observers plan.depth scratch
                  (run_preserves s plan.depth program _ scratch () base.stagedValid executed).1 with
              | .error fault => queuedAdmin s plan old head tail queue true
                  (some (sanitize old.staged.canonical.table fault)) (fault_diagnostic_safe old fault)
              | .ok work => queuedObserver s plan old work positive
        else queuedAdmin s plan old head tail queue false none (no_diagnostic_safe old)
      | _, _ => queuedAdmin s plan old head tail queue false none (no_diagnostic_safe old)
    else queuedAdmin s plan old head tail queue false none (no_diagnostic_safe old)


def prepareQueued (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (fuel : Nat) : Decision s plan old :=
  match prepareQueuedCore s plan old fuel with
  | .prepared proposal _ => .prepared proposal
  | .idle _ => if old.terminal || !old.enabled then .halted else .deferred

def stepExternal (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (accept : Bool)
    (program : TxnM s Unit) (fuel : Nat) : Report plan := applyHost old accept (prepareExternal s plan old program fuel)
def runQueued (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan) (accept : Bool) (fuel : Nat) :
    Report plan := applyHost old accept (prepareQueued s plan old fuel)

theorem host_rejection_exact {s : Schema} {plan : RuntimePlan s} (old : Aggregate plan) (proposal : Proposal s plan old) :
    (applyHost old false (.prepared proposal)).state = old ∧
      (applyHost old false (.prepared proposal)).commands = [] ∧
      (applyHost old false (.prepared proposal)).inputConsumed = false := ⟨rfl, rfl, rfl⟩

theorem external_failure_exact {s : Schema} {plan : RuntimePlan s} (old : Aggregate plan) (diagnostic : ExternalAbort) :
    (applyHost old accept (.rejected diagnostic)).state = old ∧
      (applyHost old accept (.rejected diagnostic)).commands = [] := ⟨rfl, rfl⟩

theorem deferred_exact {s : Schema} {plan : RuntimePlan s} (old : Aggregate plan) :
    (applyHost old accept (.deferred : Decision s plan old)).state = old ∧
      (applyHost old accept (.deferred : Decision s plan old)).commands = [] ∧
      (applyHost old accept (.deferred : Decision s plan old)).inputConsumed = false := ⟨rfl, rfl, rfl⟩

theorem accepted_commit_once {s : Schema} {plan : RuntimePlan s} (old : Aggregate plan) (proposal : Proposal s plan old) :
    (applyHost old true (.prepared proposal)).state.commitId.value = old.commitId.value + 1 := proposal.commitStep
/-- Named direct transactions compose checked static activation with the same
    outer queue/admission boundary. The only extra failure is a finite activation
    enum; no internal fault or provenance is exposed. -/
def prepareNamedExternal (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : Aggregate plan) (reference : TxnRef s.declarations) (fuel : Nat) :
    Except TxnActivationError (Decision s plan old) :=
  if old.terminal || !old.enabled then .ok .halted
  else if !old.observers.dirty.isEmpty then .ok .deferred
  else (activateTxn registry reference).map (fun program => prepareExternal s plan old program fuel)

def prepareNamedTermExternal (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : Aggregate plan) (codeId : Nat) (code : DataCode) (term : Term) (fuel : Nat) :
    Except TxnActivationError (Decision s plan old) :=
  if old.terminal || !old.enabled then .ok .halted
  else if !old.observers.dirty.isEmpty then .ok .deferred
  else (checkTxnRef s codeId code term).bind (fun reference => prepareNamedExternal s plan registry old reference fuel)

theorem named_external_composition (s : Schema) (plan : RuntimePlan s) (registry : CheckedTxnRegistry s)
    (old : Aggregate plan) (reference : TxnRef s.declarations) (program : TxnM s Unit) (fuel : Nat)
    (enabled : old.enabled = true) (nonterminal : old.terminal = false) (idle : old.observers.dirty = [])
    (activated : activateTxn registry reference = .ok program) :
    prepareNamedExternal s plan registry old reference fuel = .ok (prepareExternal s plan old program fuel) := by
  simp [prepareNamedExternal, enabled, nonterminal, idle, activated, Except.map]
end Lakeport.App
