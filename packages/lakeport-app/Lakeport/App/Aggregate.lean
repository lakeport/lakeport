import Lakeport.App.Settle
import Lakeport.App.Reaction
namespace Lakeport.App
open Signals ViewApi

/-- Static executable code and limits; never retained in an Aggregate. -/
structure RuntimePlan (s : Schema) where
  view : ViewPlan s
  lowering : DeclarationPlan s
  reactions : ReactionRegistry s
  depth : Nat
  jobsBudget : Nat

/-- Closed authoritative fields, plus earned proof evidence. No graph/cache,
    transient typed domain/routes, program, diagnostic or provenance is retained. -/
structure Aggregate (plan : RuntimePlan s) where
  staged : Staged s
  stagedValid : StagedWF s staged
  observers : ObserverState
  observerValid : ObserverWF s staged observers
  observerCoherent : ObserverCoherent s staged observers
  input : Val s.declarations plan.view.inputCode
  tree : CheckedView Term Term
  routes : payloadCheck plan.view staged.canonical tree.tree = true
  viewMeaning : ViewMeaning plan.view staged.canonical input tree.tree
  commitId : CommitId
  jobsLeft : Nat
  enabled : Bool := true
  terminal : Bool := false

def Aggregate.ready (aggregate : Aggregate plan) : Readiness :=
  readiness (aggregate.terminal || !aggregate.enabled) aggregate.observers

def aggregateOfSettlement (plan : RuntimePlan s) (result : Settlement plan.view budget)
    (commitId : CommitId) (jobsLeft : Nat) (enabled terminal : Bool) : Aggregate plan where
  staged := result.candidate.staged
  stagedValid := result.candidate.stagedValid
  observers := result.candidate.observers
  observerValid := result.candidate.observerValid
  observerCoherent := result.coherent
  input := result.candidate.presentation.input
  tree := result.candidate.presentation.view
  routes := result.candidate.presentation.routes
  viewMeaning := result.viewMeaning
  commitId := commitId
  jobsLeft := jobsLeft
  enabled := enabled
  terminal := terminal

/-- Initialization is a validated reconstruction, not checkpoint resumption.
    Imported Terms/tables/declarations are checked, then all subscriptions seed. -/
def initializeApp (plan : RuntimePlan s) (term : Term) (table : IdentityTable s.declarations)
    (subscriptions : SubTable) (fuel : Nat) : Except ExternalAbort (Aggregate plan) :=
  match admitted : admitCanonical s term table with
  | .error _ => .error ⟨.schema, 0, .none⟩
  | .ok canonical =>
    if validSubs : SubsWF canonical.table s.reactions s.maxSubscriptions subscriptions then
      let state : Staged s := ⟨canonical, subscriptions⟩
      let valid : StagedWF s state := ⟨(admitted_preserves s term table canonical admitted).2.2, validSubs⟩
      match lowerAndSettle plan.view plan.lowering 0 {} plan.depth ⟨state, [], fuel, 0⟩ valid with
      | .error fault => .error (sanitize table fault)
      | .ok work => .ok (aggregateOfSettlement plan work.settlement ⟨0⟩ plan.jobsBudget true false)
    else .error ⟨.schema, 0, .none⟩

def advanceValue (attempt : Bool) (id : SubId) (value : ObserverValue) : ObserverValue :=
  if attempt && value.subId == id then {value with lastAttempted := value.lastSeen} else value
@[simp] theorem advance_id (attempt : Bool) (id : SubId) (value : ObserverValue) :
    (advanceValue attempt id value).subId = value.subId := by unfold advanceValue; split <;> rfl
@[simp] theorem advance_seen (attempt : Bool) (id : SubId) (value : ObserverValue) :
    (advanceValue attempt id value).lastSeen = value.lastSeen := by unfold advanceValue; split <;> rfl

theorem advance_attempted (id : SubId) (value : ObserverValue) (same : value.subId = id) :
    (advanceValue true id value).lastAttempted = value.lastSeen := by simp [advanceValue, same]
theorem advance_other (attempt : Bool) (id : SubId) (value : ObserverValue) (different : value.subId ≠ id) :
    advanceValue attempt id value = value := by simp [advanceValue, different]

def poppedObservers (observers : ObserverState) (attempt : Bool) (head : SubId) (tail : List SubId) : ObserverState :=
  ⟨observers.values.map (advanceValue attempt head), tail⟩

theorem popped_observer_wf (s : Schema) (state : Staged s) (observers : ObserverState)
    (valid : ObserverWF s state observers) (head : SubId) (tail : List SubId)
    (queue : observers.dirty = head :: tail) (attempt : Bool) :
    ObserverWF s state (poppedObservers observers attempt head tail) := by
  rcases valid with ⟨ids, typed, unique, pending, bound⟩
  have uniqueTail := (List.nodup_cons.mp (queue ▸ unique)).2
  have headAbsent := (List.nodup_cons.mp (queue ▸ unique)).1
  refine ⟨?_, ?_, uniqueTail, ?_, ?_⟩
  · simpa [poppedObservers, List.map_map, Function.comp_def] using ids
  · intro record member value valueMember same
    obtain ⟨previous, previousMember, eq⟩ := List.mem_map.mp valueMember
    subst value
    have checked := typed record member previous previousMember (by simpa using same)
    refine ⟨by simpa using checked.1, ?_⟩
    unfold advanceValue
    split
    · exact checked.1
    · exact checked.2
  · intro id member
    obtain ⟨previous, previousMember, same, changed⟩ := pending id (queue ▸ List.mem_cons_of_mem head member)
    have different : previous.subId ≠ head := by
      intro eq
      exact headAbsent (eq ▸ same ▸ member)
    refine ⟨advanceValue attempt head previous, List.mem_map.mpr ⟨previous, previousMember, rfl⟩, ?_, ?_⟩
    · simpa using same
    · simpa [advanceValue, different] using changed
  · have length : tail.length ≤ observers.dirty.length := by rw [queue]; simp
    exact Nat.le_trans length bound

theorem popped_observer_coherent (s : Schema) (state : Staged s) (observers : ObserverState)
    (coherent : ObserverCoherent s state observers) (head : SubId) (tail : List SubId) (attempt : Bool) :
    ObserverCoherent s state (poppedObservers observers attempt head tail) := by
  intro record member
  obtain ⟨value, valueMember, same, typed, meaning⟩ := coherent record member
  refine ⟨advanceValue attempt head value, List.mem_map.mpr ⟨value, valueMember, rfl⟩, ?_, ?_, ?_⟩
  · simpa using same
  · simpa using typed
  · simpa using meaning

theorem aggregate_queue_id_lt (s : Schema) (plan : RuntimePlan s) (old : Aggregate plan)
    (id : SubId) (queued : id ∈ old.observers.dirty) : id < old.staged.subscriptions.next := by
  obtain ⟨value, member, same, changed⟩ := old.observerValid.2.2.2.1 id queued
  have ids : id ∈ old.observers.values.map ObserverValue.subId := List.mem_map.mpr ⟨value, member, same⟩
  rw [old.observerValid.1] at ids
  obtain ⟨record, member, same⟩ := List.mem_map.mp ids
  exact same ▸ old.stagedValid.2.1 record member

/-- Pure inner candidate: the pop and attempted baseline are never published alone.
    Every accepted positive-budget pop consumes one scheduler attempt, including skips. -/
def administrativeBase (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) (attempt : Bool) : Aggregate plan where
  staged := old.staged
  stagedValid := old.stagedValid
  observers := poppedObservers old.observers attempt head tail
  observerValid := popped_observer_wf _ _ _ old.observerValid head tail queue attempt
  observerCoherent := popped_observer_coherent _ _ _ old.observerCoherent head tail attempt
  input := old.input
  tree := old.tree
  routes := old.routes
  viewMeaning := old.viewMeaning
  commitId := ⟨old.commitId.value + 1⟩
  jobsLeft := old.jobsLeft - 1
  enabled := old.enabled
  terminal := old.terminal

theorem administrative_frame (old : Aggregate plan) (head : SubId) (tail : List SubId)
    (queue : old.observers.dirty = head :: tail) (attempt : Bool) :
    (administrativeBase old head tail queue attempt).staged = old.staged ∧
    (administrativeBase old head tail queue attempt).tree = old.tree ∧
    (administrativeBase old head tail queue attempt).observers.dirty = tail ∧
    (administrativeBase old head tail queue attempt).commitId.value = old.commitId.value + 1 ∧
    (administrativeBase old head tail queue attempt).jobsLeft = old.jobsLeft - 1 :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩
end Lakeport.App
