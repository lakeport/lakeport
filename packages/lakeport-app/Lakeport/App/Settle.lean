import Lakeport.App.SettleTypes
namespace Lakeport.App
open Signals ViewApi

instance (s : Schema) (state : Staged s) (observers : ObserverState) : Decidable (ObserverWF s state observers) := by
  unfold ObserverWF
  infer_instance

structure TargetRead (s : Schema) (state : Canonical s) (handle : RawHandle) (budget : Nat) where
  value : Val s.declarations handle.outputCode
  remaining : Nat
  bound : remaining ≤ budget
  meaning : ∃ footprint, ValOf (graphOf s state) s.registry [] ⟨handle, rfl⟩ (.ok value) footprint

/-- Same ReadM charge as view demands: one outer read, fixed depth, threaded remainder. -/
def readTarget (s : Schema) (state : Canonical s) (depth budget step : Nat) (handle : RawHandle) :
    Except TxnFault (TargetRead s state handle budget) :=
  let target : TypedHandle handle.outputCode := ⟨handle, rfl⟩
  match evaluated : runBody (fun stack h fuel => valAt (graphOf s state) s.registry depth stack h fuel)
      [] (.read target .pure) budget with
  | .outOfFuel => .error ⟨.fuel, step, none, []⟩
  | .done (.fault error) _ _ _ _ => .error ⟨.semantic, step, some (faultHandle error), state.table.authority.issued⟩
  | .done (.ok value) direct footprint remaining bound =>
    .ok ⟨value, remaining, bound, by
      have semantic := staged_read_sound s state depth budget (.read target .pure) (.ok value) direct footprint remaining bound evaluated
      cases semantic with
      | body_read_ok h next readValue outcome direct readFoot tailFoot read tail =>
        cases tail
        exact ⟨readFoot, read⟩⟩

def BaselinePolicy (oldNext : Nat) (oldValues : List ObserverValue) (record : SubRecord) (value : ObserverValue) : Prop :=
  if record.id < oldNext then ∃ previous ∈ oldValues, previous.subId = record.id ∧ value.lastAttempted = previous.lastAttempted
  else value.lastAttempted = value.lastSeen

inductive Observed (s : Schema) (state : Canonical s) (oldNext : Nat) (oldValues : List ObserverValue) :
    SubRecord → ObserverValue → Prop where
  | intro (record : SubRecord) (value : ObserverValue) : value.subId = record.id →
      (typed : WT s.declarations record.declaration.target.outputCode value.lastSeen) →
      WT s.declarations record.declaration.target.outputCode value.lastAttempted →
      (∃ footprint, ValOf (graphOf s state) s.registry [] ⟨record.declaration.target, rfl⟩ (.ok ⟨value.lastSeen, typed⟩) footprint) →
      BaselinePolicy oldNext oldValues record value → Observed s state oldNext oldValues record value

inductive AllPairs (relation : α → β → Prop) : List α → List β → Prop where
  | nil : AllPairs relation [] []
  | cons : relation a b → AllPairs relation as bs → AllPairs relation (a :: as) (b :: bs)

structure ObserverBatch (s : Schema) (state : Canonical s) (oldNext : Nat) (oldValues : List ObserverValue)
    (records : List SubRecord) (budget : Nat) where
  values : List ObserverValue
  remaining : Nat
  bound : remaining ≤ budget
  observed : AllPairs (Observed s state oldNext oldValues) records values

/-- Ascending records are supplied by checked SubsWF; no callback executes here. -/
def collectObservers (s : Schema) (state : Canonical s) (oldNext : Nat) (oldValues : List ObserverValue)
    (depth step : Nat) (records : List SubRecord) (budget : Nat) :
    Except TxnFault (ObserverBatch s state oldNext oldValues records budget) :=
  match records with
  | [] => .ok ⟨[], budget, Nat.le_refl _, .nil⟩
  | record :: records =>
    match readTarget s state depth budget step record.declaration.target with
    | .error fault => .error fault
    | .ok read =>
      let attempted : Except TxnFault {term : Term //
          WT s.declarations record.declaration.target.outputCode term ∧
          BaselinePolicy oldNext oldValues record ⟨record.id, read.value.val, term⟩} :=
        if old : record.id < oldNext then
          match found : oldValues.find? (fun previous => previous.subId == record.id) with
          | none => .error ⟨.schema, step, none, []⟩
          | some previous =>
            if typed : WT s.declarations record.declaration.target.outputCode previous.lastAttempted then
              .ok ⟨previous.lastAttempted, typed, by
                simp only [BaselinePolicy, old, ↓reduceIte]
                exact ⟨previous, List.mem_of_find?_eq_some found,
                  by simpa using List.find?_some found, rfl⟩⟩
            else .error ⟨.schema, step, none, []⟩
        else .ok ⟨read.value.val, read.value.property, by simp [BaselinePolicy, old]⟩
      match attempted with
      | .error fault => .error fault
      | .ok previous =>
        match collectObservers s state oldNext oldValues depth (step + 1) records read.remaining with
        | .error fault => .error fault
        | .ok tail =>
          .ok ⟨⟨record.id, read.value.val, previous.val⟩ :: tail.values, tail.remaining,
            Nat.le_trans tail.bound read.bound,
            .cons (.intro record _ rfl read.value.property previous.property.1 read.meaning previous.property.2) tail.observed⟩

/-- First dirtiness keeps position; current/removed incarnations disappear. -/
def dirtyIds (values : List ObserverValue) : List SubId :=
  (values.filter (fun value => value.lastAttempted != value.lastSeen)).map ObserverValue.subId

def coalesce (oldQueue : List SubId) (values : List ObserverValue) : List SubId :=
  let dirty := dirtyIds values
  let kept := oldQueue.filter (fun id => id ∈ dirty)
  kept ++ dirty.filter (fun id => id ∉ kept)

theorem coalesce_member (oldQueue : List SubId) (values : List ObserverValue) (id : SubId) :
    id ∈ coalesce oldQueue values ↔ id ∈ dirtyIds values := by
  simp only [coalesce, List.mem_append, List.mem_filter, decide_eq_true_eq]
  constructor
  · rintro (⟨_, dirty⟩ | ⟨dirty, _⟩) <;> exact dirty
  · intro dirty
    by_cases old : id ∈ oldQueue
    · exact .inl ⟨old, dirty⟩
    · exact .inr ⟨dirty, by simp [old]⟩

theorem dirtyIds_member (values : List ObserverValue) (id : SubId) : id ∈ dirtyIds values ↔
    ∃ value ∈ values, value.subId = id ∧ value.lastAttempted ≠ value.lastSeen := by
  simp [dirtyIds, and_assoc, and_comm]

theorem coalesce_old_position (oldQueue : List SubId) (values : List ObserverValue) :
    (oldQueue.filter (fun id => id ∈ dirtyIds values)).IsPrefix (coalesce oldQueue values) := by
  exact ⟨_, rfl⟩

theorem observed_ids (s : Schema) (state : Canonical s) (oldNext : Nat) (oldValues : List ObserverValue)
    (records : List SubRecord) (values : List ObserverValue)
    (observed : AllPairs (Observed s state oldNext oldValues) records values) :
    values.map ObserverValue.subId = records.map SubRecord.id := by
  induction observed with
  | nil => rfl
  | cons head tail ih => cases head; simp_all

theorem observed_coherent (s : Schema) (state : Staged s) (oldNext : Nat) (oldValues : List ObserverValue)
    (values : List ObserverValue)
    (observed : AllPairs (Observed s state.canonical oldNext oldValues) state.subscriptions.records values) :
    ObserverCoherent s state ⟨values, queue⟩ := by
  intro record member
  have aux : ∀ (records : List SubRecord) (values : List ObserverValue),
      AllPairs (Observed s state.canonical oldNext oldValues) records values →
      ∀ record ∈ records, ∃ value ∈ values, value.subId = record.id ∧
        ∃ typed : WT s.declarations record.declaration.target.outputCode value.lastSeen,
        ∃ footprint, ValOf (graphOf s state.canonical) s.registry [] ⟨record.declaration.target, rfl⟩
          (.ok ⟨value.lastSeen, typed⟩) footprint := by
    intro records values observed
    induction observed with
    | nil => simp
    | @cons record value records values head tail ih =>
      intro chosen member
      rcases List.mem_cons.mp member with eq | member
      · subst chosen
        cases head with
        | intro id typed attempted meaning policy => exact ⟨value, by simp, id, typed, meaning⟩
      · obtain ⟨v, hm, hi, typed, meaning⟩ := ih chosen member
        exact ⟨v, List.mem_cons_of_mem _ hm, hi, typed, meaning⟩
  exact aux _ _ observed record member

def ViewMeaning (plan : ViewPlan s) (state : Canonical s)
    (input : Val s.declarations plan.inputCode) (tree : View Term Term) : Prop :=
  ∃ direct footprint typedTree,
    RunBody (graphOf s state) s.registry [] (plan.readInputs state) (.ok input) direct footprint ∧
    plan.render input = .ok typedTree ∧ tree = typedTree.map plan.eventRepr.toTerm plan.fieldRepr.toTerm

structure Settlement (plan : ViewPlan s) (budget : Nat) where
  candidate : SettledCandidate plan budget
  coherent : ObserverCoherent s candidate.staged candidate.observers
  viewMeaning : ViewMeaning plan candidate.staged.canonical candidate.presentation.input candidate.presentation.view.tree

def settle (plan : ViewPlan s) (state : Staged s) (valid : StagedWF s state)
    (oldNext : Nat) (oldObservers : ObserverState) (depth budget step : Nat) :
    Except TxnFault (Settlement plan budget) :=
  match prepared : prepareView plan state.canonical depth budget step with
  | .error fault => .error fault
  | .ok view =>
    match collectObservers s state.canonical oldNext oldObservers.values depth step state.subscriptions.records view.remaining with
    | .error fault => .error fault
    | .ok observed =>
      let observers : ObserverState := ⟨observed.values, coalesce oldObservers.dirty observed.values⟩
      if checked : ObserverWF s state observers then
        .ok ⟨⟨state, valid, view, observers, checked, observed.remaining, observed.bound⟩,
          observed_coherent s state oldNext oldObservers.values observed.values observed.observed,
          prepareView_sound plan state.canonical depth budget step view prepared⟩
      else .error ⟨.schema, step, none, []⟩
theorem settle_spec (plan : ViewPlan s) (state : Staged s) (valid : StagedWF s state)
    (oldNext : Nat) (oldObservers : ObserverState) (depth budget step : Nat)
    (result : Settlement plan budget)
    (done : settle plan state valid oldNext oldObservers depth budget step = .ok result) :
    result.candidate.staged = state ∧
      AllPairs (Observed s state.canonical oldNext oldObservers.values) state.subscriptions.records result.candidate.observers.values ∧
      result.candidate.observers.dirty = coalesce oldObservers.dirty result.candidate.observers.values := by
  unfold settle at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · rename_i observed _
      try dsimp only at done
      split at done
      · cases done; exact ⟨rfl, observed.observed, rfl⟩
      · contradiction

theorem settlement_queue_unique (result : Settlement plan budget) : result.candidate.observers.dirty.Nodup :=
  result.candidate.observerValid.2.2.1
theorem settlement_queue_bound (s : Schema) (plan : ViewPlan s) (budget : Nat) (result : Settlement plan budget) :
    result.candidate.observers.dirty.length ≤ s.maxSubscriptions := result.candidate.observerValid.2.2.2.2

theorem coalesce_removed_incarnation (oldQueue : List SubId) (values : List ObserverValue) (id : SubId)
    (absent : ∀ value ∈ values, value.subId ≠ id) : id ∉ coalesce oldQueue values := by
  intro member
  obtain ⟨value, hm, same, _⟩ := (dirtyIds_member values id).mp ((coalesce_member oldQueue values id).mp member)
  exact absent value hm same

theorem observed_seed (observed : Observed s state oldNext oldValues record value)
    (fresh : oldNext ≤ record.id) : value.lastAttempted = value.lastSeen := by
  cases observed with
  | intro id typed attempted meaning policy => simpa [BaselinePolicy, Nat.not_lt.mpr fresh] using policy

theorem observed_survivor (observed : Observed s state oldNext oldValues record value)
    (old : record.id < oldNext) :
    ∃ previous ∈ oldValues, previous.subId = record.id ∧ value.lastAttempted = previous.lastAttempted := by
  cases observed with
  | intro id typed attempted meaning policy => simpa [BaselinePolicy, old] using policy

theorem allPairs_right (relation : α → β → Prop) (as : List α) (bs : List β)
    (paired : AllPairs relation as bs) (b : β) (member : b ∈ bs) : ∃ a ∈ as, relation a b := by
  induction paired with
  | nil => contradiction
  | @cons a b' as bs head tail ih =>
    rcases List.mem_cons.mp member with same | member
    · subst b; exact ⟨a, by simp, head⟩
    · obtain ⟨a', member, related⟩ := ih member
      exact ⟨a', List.mem_cons_of_mem _ member, related⟩

theorem observed_new_values_equal (s : Schema) (state : Canonical s) (oldNext : Nat)
    (oldValues : List ObserverValue) (records : List SubRecord) (values : List ObserverValue)
    (observed : AllPairs (Observed s state oldNext oldValues) records values)
    (value : ObserverValue) (member : value ∈ values) (fresh : oldNext ≤ value.subId) :
    value.lastAttempted = value.lastSeen := by
  obtain ⟨record, member, related⟩ := allPairs_right _ records values observed value member
  cases related with
  | intro same typed attempted meaning policy => simpa [BaselinePolicy, Nat.not_lt.mpr (same ▸ fresh)] using policy

theorem observed_old_values_preserved (s : Schema) (state : Canonical s) (oldNext : Nat)
    (oldValues : List ObserverValue) (records : List SubRecord) (values : List ObserverValue)
    (observed : AllPairs (Observed s state oldNext oldValues) records values)
    (value : ObserverValue) (member : value ∈ values) (old : value.subId < oldNext) :
    ∃ previous ∈ oldValues, previous.subId = value.subId ∧ value.lastAttempted = previous.lastAttempted := by
  obtain ⟨record, member, related⟩ := allPairs_right _ records values observed value member
  cases related with
  | intro same typed attempted meaning policy => simpa [BaselinePolicy, ← same, old] using policy

theorem settle_observer_order (plan : ViewPlan s) (state : Staged s) (valid : StagedWF s state)
    (oldNext : Nat) (oldObservers : ObserverState) (depth budget step : Nat)
    (result : Settlement plan budget)
    (done : settle plan state valid oldNext oldObservers depth budget step = .ok result) :
    result.candidate.observers.values.map ObserverValue.subId = state.subscriptions.records.map SubRecord.id :=
  observed_ids s state.canonical oldNext oldObservers.values _ _ (settle_spec plan state valid oldNext oldObservers depth budget step result done).2.1

theorem settle_new_no_reaction (plan : ViewPlan s) (state : Staged s) (valid : StagedWF s state)
    (oldNext : Nat) (oldObservers : ObserverState) (depth budget step : Nat)
    (result : Settlement plan budget)
    (done : settle plan state valid oldNext oldObservers depth budget step = .ok result)
    (id : SubId) (fresh : oldNext ≤ id) : id ∉ result.candidate.observers.dirty := by
  have spec := settle_spec plan state valid oldNext oldObservers depth budget step result done
  rw [spec.2.2]
  intro queued
  obtain ⟨value, member, same, changed⟩ := (dirtyIds_member _ id).mp ((coalesce_member _ _ id).mp queued)
  exact changed (observed_new_values_equal s state.canonical oldNext oldObservers.values _ _ spec.2.1 value member (same ▸ fresh))

structure SettledWork (plan : ViewPlan s) (budget : Nat) where
  allowance : Nat
  allowanceBound : allowance ≤ budget
  settlement : Settlement plan allowance
  commands : List Term

/-- Lowering runs through the same transient TxnM; it never observes or publishes.
    Final view and observers then share the remaining transaction budget. -/
def lowerAndSettle (plan : ViewPlan s) (lowering : DeclarationPlan s) (oldNext : Nat)
    (oldObservers : ObserverState) (depth : Nat) (scratch : Scratch s) (valid : StagedWF s scratch.state) :
    Except TxnFault (SettledWork plan scratch.remaining) :=
  match _lowered : loweringProgram lowering scratch.state with
  | .error error => .error ⟨if error = .resource then .resource else .schema, scratch.step, none, []⟩
  | .ok program =>
    match executed : run s depth program scratch with
    | .error fault => .error fault
    | .ok (_, final) =>
      match settle plan final.state (run_preserves s depth program scratch final () valid executed).1
          oldNext oldObservers depth final.remaining final.step with
      | .error fault => .error fault
      | .ok settled => .ok ⟨final.remaining, run_budget s depth program scratch final () executed, settled, final.commands⟩
theorem lowerAndSettle_observed (plan : ViewPlan s) (lowering : DeclarationPlan s) (oldNext : Nat)
    (oldObservers : ObserverState) (depth : Nat) (scratch : Scratch s) (valid : StagedWF s scratch.state)
    (work : SettledWork plan scratch.remaining)
    (done : lowerAndSettle plan lowering oldNext oldObservers depth scratch valid = .ok work) :
    AllPairs (Observed s work.settlement.candidate.staged.canonical oldNext oldObservers.values)
      work.settlement.candidate.staged.subscriptions.records work.settlement.candidate.observers.values := by
  unfold lowerAndSettle at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · split at done
      · contradiction
      · rename_i settled completed
        cases done
        have spec := settle_spec plan _ _ oldNext oldObservers depth _ _ settled completed
        simpa only [spec.1] using spec.2.1
end Lakeport.App


