import Lakeport.App.ViewPlan
namespace Lakeport.App
open Signals ViewApi

/-- Closed actions lowered after the transient transaction has allocated handles.
    They can alter only the existing SubTable, not canonical domain or graph. -/
inductive DeclarationAction where
  | subscribe (declaration : SubDecl)
  | unsubscribe (key : SubKey)
  deriving Repr, DecidableEq
inductive LoweringError where
  | schema | invalidDeclaration | resource
  deriving Repr, DecidableEq
/-- Static code, never a retained declaration authority or callback. -/
structure DeclarationPlan (s : Schema) where
  lower : Staged s → Except LoweringError (List DeclarationAction)

def DeclarationAction.toAction (action : DeclarationAction) : Action s :=
  match action with
  | .subscribe declaration => .subscribe declaration
  | .unsubscribe key => .unsubscribe key

def loweringProgram (plan : DeclarationPlan s) (state : Staged s) : Except LoweringError (TxnM s Unit) :=
  (plan.lower state).map (fun actions => dispatchActions s (actions.map DeclarationAction.toAction))

theorem declaration_action_frame (s : Schema) (before : Staged s) (action : DeclarationAction) (step : Nat)
    (after : Lakeport.Prepared (Staged s) Term)
    (done : applyAction s before action.toAction step = .ok after) :
    after.state.canonical = before.canonical ∧ after.commands = [] := by
  cases action with
  | subscribe declaration =>
    simp only [DeclarationAction.toAction, applyAction] at done
    split at done
    · contradiction
    · cases done; exact ⟨rfl, rfl⟩
  | unsubscribe key =>
    simp only [DeclarationAction.toAction, applyAction] at done
    split at done
    · contradiction
    · cases done; exact ⟨rfl, rfl⟩

/-- The actual existing action interpreter preserves canonical authority,
    accumulated commands and remaining read budget through a lowering fold. -/
theorem lowering_run_frame (s : Schema) (depth : Nat) (actions : List DeclarationAction)
    (before after : Scratch s)
    (done : run s depth (dispatchActions s (actions.map DeclarationAction.toAction)) before = .ok ((), after)) :
    after.state.canonical = before.state.canonical ∧ after.commands = before.commands ∧
      after.remaining = before.remaining := by
  induction actions generalizing before after with
  | nil => cases done; exact ⟨rfl, rfl, rfl⟩
  | cons action actions ih =>
    simp only [List.map_cons, dispatchActions, run] at done
    cases applied : applyAction s before.state action.toAction before.step with
    | error error => simp [applied] at done
    | ok prepared =>
      simp only [applied] at done
      have single := declaration_action_frame s before.state action before.step prepared applied
      have rest := ih ⟨prepared.state, before.commands ++ prepared.commands, before.remaining, before.step + 1⟩ after done
      exact ⟨rest.1.trans single.1, by simpa only [single.2, List.append_nil] using rest.2.1, rest.2.2⟩

/-- Only baseline Terms are retained; declarations and target codes remain in SubTable. -/
structure ObserverValue where
  subId : SubId
  lastSeen : Term
  lastAttempted : Term
  deriving Repr, DecidableEq
structure ObserverState where
  values : List ObserverValue := []
  dirty : List SubId := []
  deriving Repr, DecidableEq

inductive ObserverStatus where
  | current | pending | starved
  deriving Repr, DecidableEq

def observerStatus (state : ObserverState) (id : SubId) : Option ObserverStatus :=
  (state.values.find? (fun value => value.subId == id)).map (fun value =>
    if value.lastAttempted = value.lastSeen then .current
    else if id ∈ state.dirty then .pending else .starved)

theorem observer_current (state : ObserverState) (id : SubId) (value : ObserverValue)
    (found : state.values.find? (fun value => value.subId == id) = some value)
    (equal : value.lastAttempted = value.lastSeen) : observerStatus state id = some .current := by
  simp [observerStatus, found, equal]
theorem observer_pending (state : ObserverState) (id : SubId) (value : ObserverValue)
    (found : state.values.find? (fun value => value.subId == id) = some value)
    (changed : value.lastAttempted ≠ value.lastSeen) (queued : id ∈ state.dirty) :
    observerStatus state id = some .pending := by
  simp [observerStatus, found, changed, queued]
theorem observer_starved (state : ObserverState) (id : SubId) (value : ObserverValue)
    (found : state.values.find? (fun value => value.subId == id) = some value)
    (changed : value.lastAttempted ≠ value.lastSeen) (unqueued : id ∉ state.dirty) :
    observerStatus state id = some .starved := by
  simp [observerStatus, found, changed, unqueued]

/-- There is no separate, potentially smaller queue configuration. -/
def observerQueueBound (s : Schema) : Nat := s.maxSubscriptions

/-- Structural and typed-baseline validity only. Final-graph meaning of lastSeen
    is the separate independent ObserverCoherent obligation below. -/
def ObserverWF (s : Schema) (state : Staged s) (observers : ObserverState) : Prop :=
  observers.values.map ObserverValue.subId = state.subscriptions.records.map SubRecord.id ∧
  (∀ record ∈ state.subscriptions.records, ∀ value ∈ observers.values,
    value.subId = record.id → WT s.declarations record.declaration.target.outputCode value.lastSeen ∧
      WT s.declarations record.declaration.target.outputCode value.lastAttempted) ∧
  observers.dirty.Nodup ∧
  (∀ id ∈ observers.dirty, ∃ value ∈ observers.values, value.subId = id ∧ value.lastAttempted ≠ value.lastSeen) ∧
  observers.dirty.length ≤ observerQueueBound s

/-- Independent final-graph valuation, not an evaluator/cache-defined oracle.
    A runtime Settle implementation must earn this relation for every lastSeen;
    typed baseline storage by itself does not establish it. lastAttempted is
    historical and intentionally need not equal a final-graph value. -/
def ObserverCoherent (s : Schema) (state : Staged s) (observers : ObserverState) : Prop :=
  ∀ record ∈ state.subscriptions.records,
    ∃ value ∈ observers.values, value.subId = record.id ∧
      ∃ typed : WT s.declarations record.declaration.target.outputCode value.lastSeen,
      ∃ footprint, ValOf (graphOf s state.canonical) s.registry []
        (⟨record.declaration.target, rfl⟩ : TypedHandle record.declaration.target.outputCode)
        (.ok ⟨value.lastSeen, typed⟩) footprint

inductive Readiness where
  | drainObserver | acceptExternal | halted
  deriving Repr, DecidableEq
/-- Terminal readiness takes precedence; no unconditional queue/readiness iff. -/
def readiness (terminal : Bool) (observers : ObserverState) : Readiness :=
  if terminal then .halted else if observers.dirty.isEmpty then .acceptExternal else .drainObserver

theorem readiness_terminal (observers : ObserverState) : readiness true observers = .halted := rfl

/-- Closed candidate representation only. No settle algorithm, observer callback,
    execution status authority or publication operation is supplied by this type. -/
structure SettledCandidate (plan : ViewPlan s) (budget : Nat) where
  staged : Staged s
  stagedValid : StagedWF s staged
  presentation : PreparedView plan staged.canonical budget
  observers : ObserverState
  observerValid : ObserverWF s staged observers
  remaining : Nat
  bound : remaining ≤ presentation.remaining

theorem settled_budget (plan : ViewPlan s) (budget : Nat) (candidate : SettledCandidate plan budget) :
    candidate.remaining ≤ budget := Nat.le_trans candidate.bound candidate.presentation.bound

/- Runtime obligations, deliberately not represented as assumed implementation:
    settle reads view first, then ascending live SubIds with the same depth and
    threaded budget. IDs >= old.subscriptions.next seed both baselines without
    reaction. Survivors compare lastAttempted with final lastSeen; equal/removed
    dirty IDs drop, changed unmarked IDs append in ascending order. Failed queued
    attempts advance lastAttempted administratively; zero-budget/dead-owner pops
    do not. Settle/aggregate/driver definitions must establish these properties. -/
end Lakeport.App
