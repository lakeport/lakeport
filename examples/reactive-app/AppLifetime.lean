import AppProductivity
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi

def BaseLive (table : IdentityTable []) : Prop :=
  ∀ b ∈ (baseTable table.authority.graphEpoch).bindings, Live table b.handle

theorem binding_unique (bs : List (Binding [])) (unique : (bs.map Binding.handle).Nodup)
    (a b : Binding []) (ma : a ∈ bs) (mb : b ∈ bs) (eq : a.handle = b.handle) : a = b := by
  induction bs with
  | nil => simp at ma
  | cons head tail ih =>
    simp only [List.map_cons,List.nodup_cons] at unique
    rcases List.mem_cons.mp ma with rfl | tailA
    · rcases List.mem_cons.mp mb with rfl | tailB
      · rfl
      · exact False.elim (unique.1 (eq ▸ List.mem_map.mpr ⟨b,tailB,rfl⟩))
    · rcases List.mem_cons.mp mb with rfl | tailB
      · exact False.elim (unique.1 (eq.symm ▸ List.mem_map.mpr ⟨a,tailA,rfl⟩))
      · exact ih unique.2 tailA tailB

theorem base_not_row (epoch : Nat) (b : Binding []) (member : b ∈ (baseTable epoch).bindings)
    (p : Nat) (recipe : b.recipe = .source p) (row : p ≥ 100) : False := by
  have all : (baseTable epoch).bindings.all (fun b => match b.recipe with
      | .source p => p < 100 | .node _ => true) = true := by
    simp [baseTable,bindings,sourceBinding]
  have good := List.all_eq_true.mp all b member
  simp [recipe] at good
  omega

theorem row_root_different (state : Canonical schema) (wf : TableWF state.table)
    (valid : tableValid state.decoded state.table = true)
    (root : Binding []) (rootMem : root ∈ (baseTable state.table.authority.graphEpoch).bindings)
    (binding : Binding []) (member : binding ∈ state.table.bindings)
    (p : Nat) (recipe : binding.recipe = .source p) (row : p ≥ 100) :
    binding.handle ≠ root.handle := by
  intro eq
  have same := binding_unique _ wf.1 binding root member (base_member state valid root rootMem) eq
  subst binding
  exact base_not_row _ root rootMem p recipe row

def retirement (s : AppSlice.State) (authority : Authority) (b : Binding []) : Authority :=
  match b.recipe with
  | .source p => if p ≥ 100 && !rowPresent s (p-100) && !(b.handle ∈ authority.disposed) then
      markDisposed authority b.handle else authority
  | .node _ => authority

theorem retirement_epoch (s : AppSlice.State) (authority : Authority) (b : Binding []) :
    (retirement s authority b).graphEpoch = authority.graphEpoch := by
  unfold retirement
  split
  · split <;> rfl
  · rfl

theorem retirement_live (s : AppSlice.State) (table : IdentityTable []) (b : Binding []) (h : RawHandle)
    (live : Live table h)
    (different : ∀ p, b.recipe = .source p → p ≥ 100 → b.handle ≠ h) :
    Live {table with authority := retirement s table.authority b} h := by
  unfold retirement
  split
  · rename_i p recipe
    split
    · rename_i cond
      simp only [Bool.and_eq_true, decide_eq_true_eq] at cond
      have row : p ≥ 100 := cond.1.1
      have ne := different p recipe row
      simpa [Live,markDisposed,ne,Ne.symm ne] using live
    · exact live
  · exact live

theorem retire_fold_live (s : AppSlice.State) (bs : List (Binding [])) (table : IdentityTable []) (h : RawHandle)
    (live : Live table h)
    (different : ∀ b ∈ bs, ∀ p, b.recipe = .source p → p ≥ 100 → b.handle ≠ h) :
    Live {table with authority := bs.foldl (retirement s) table.authority} h := by
  induction bs generalizing table with
  | nil => exact live
  | cons b bs ih =>
    have first := retirement_live s table b h live (different b (by simp))
    exact ih {table with authority := retirement s table.authority b} first
      (fun b member => different b (by simp [member]))

theorem retire_fold_epoch (s : AppSlice.State) (bs : List (Binding [])) (authority : Authority) :
    (bs.foldl (retirement s) authority).graphEpoch = authority.graphEpoch := by
  induction bs generalizing authority with
  | nil => rfl
  | cons b bs ih => exact (ih _).trans (retirement_epoch s authority b)

theorem retireMissing_base_live (state : Canonical schema) (wf : TableWF state.table)
    (valid : tableValid state.decoded state.table = true) (ready : RootsLive state) (next : AppSlice.State) :
    BaseLive (retireMissing next state.table) := by
  intro root member
  have epoch : (retireMissing next state.table).authority.graphEpoch = state.table.authority.graphEpoch :=
    retire_fold_epoch next state.table.bindings state.table.authority
  rw [epoch] at member
  exact retire_fold_live next state.table.bindings state.table root.handle (ready root member)
    (fun binding mem p recipe row => row_root_different state wf valid root member binding mem p recipe row)


theorem allocation_live (table : IdentityTable []) (owner generation : Nat) (code : DataCode)
    (recipe : Recipe []) (h : RawHandle) (live : Live table h) :
    Live (allocate table owner generation code recipe).1 h := by
  rcases live with ⟨epoch,moduleEpoch,namespaceId,issued,disposed⟩
  refine ⟨epoch,moduleEpoch,namespaceId,?_,disposed⟩
  exact List.mem_append_left _ issued

def rowAddition (table : IdentityTable []) (row : KeyedList.Row) : IdentityTable [] :=
  if table.bindings.any (fun b => match b.recipe with
    | .source p => p == 100 + row.key && !(b.handle ∈ table.authority.disposed)
    | .node _ => false) then table
  else (allocate table (row.key+8) 0 (.prod .nat .string) (.source (100+row.key))).1

theorem rowAddition_epoch (table : IdentityTable []) (row : KeyedList.Row) :
    (rowAddition table row).authority.graphEpoch = table.authority.graphEpoch := by
  unfold rowAddition
  split <;> rfl

theorem rowAddition_base_live (table : IdentityTable []) (ready : BaseLive table) (row : KeyedList.Row) :
    BaseLive (rowAddition table row) := by
  intro b member
  rw [rowAddition_epoch] at member
  have live := ready b member
  unfold rowAddition
  split
  · exact live
  · exact allocation_live table _ _ _ _ b.handle live

theorem addRows_base_live (rows : List KeyedList.Row) (table : IdentityTable []) (ready : BaseLive table) :
    BaseLive (addRows rows table) := by
  change BaseLive (rows.foldl rowAddition table)
  induction rows generalizing table with
  | nil => exact ready
  | cons row rows ih => exact ih _ (rowAddition_base_live table ready row)

theorem baseTable_live (epoch : Nat) : BaseLive (baseTable epoch) := by
  intro b member
  obtain ⟨original, originalMem, eq⟩ := List.mem_map.mp member
  cases eq
  have all : bindings.all (fun b => b.handle.moduleEpoch == 0 && b.handle.namespaceId == 7) = true := by decide
  have metadata := List.all_eq_true.mp all original originalMem
  simp only [Bool.and_eq_true, beq_iff_eq] at metadata
  refine ⟨rfl,metadata.1,metadata.2,?_,by simp [baseTable]⟩
  exact List.mem_map.mpr ⟨_,List.mem_map.mpr ⟨original,originalMem,rfl⟩,rfl⟩

theorem reconcile_roots_live (state : Canonical schema) (wf : TableWF state.table)
    (valid : tableValid state.decoded state.table = true) (ready : RootsLive state)
    (next : AppSlice.State) (table : IdentityTable [])
    (done : reconcile state.decoded state.table next = .ok table) : BaseLive table := by
  unfold reconcile at done
  split at done
  · cases done
    exact addRows_base_live _ _ (retireMissing_base_live state wf valid ready next)
  · cases done
    exact addRows_base_live _ _ (baseTable_live _)


theorem graph_table_wf (state : Canonical schema) (wf : (graphOf schema state).WF) : TableWF state.table := by
  refine ⟨?_,wf.2.1,?_⟩
  · simpa [graphOf,Graph.keys,List.map_map,Function.comp_def] using wf.1
  · intro b member
    have entry := wf.2.2 b.handle (cellOf schema state.decoded b)
      (List.mem_map.mpr ⟨b,member,rfl⟩)
    exact ⟨entry.1,entry.2.1,entry.2.2.1,entry.2.2.2.1⟩

theorem stage_roots_live (state : Canonical schema) (wf : SchemaWF schema state) (ready : RootsLive state)
    (event : AppSlice.Event) (step : Nat) (after : Lakeport.Prepared (Canonical schema) Term)
    (done : stage schema state event step = .ok after) : RootsLive after.state := by
  unfold stage at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · rename_i table reconciled
      have live := reconcile_roots_live state (graph_table_wf state wf.2.1) wf.1 ready _ table reconciled
      dsimp only at done
      split at done
      · try dsimp only at done
        split at done
        · contradiction
        · cases done
          intro b member
          exact (live_prune_iff table b.handle).mpr (live b member)
      · contradiction

theorem stage_projection (state : Canonical schema) (event : AppSlice.Event) (step : Nat)
    (after : Lakeport.Prepared (Canonical schema) Term) (done : stage schema state event step = .ok after) :
    ∃ checked, checkProjection schema after.state = .ok checked := by
  unfold stage at done
  split at done
  · contradiction
  · split at done
    · contradiction
    · dsimp only at done
      split at done
      · try dsimp only at done
        split at done
        · contradiction
        · rename_i checked checkedEq
          cases done
          exact ⟨checked,checkedEq⟩
      · contradiction

/-- Domain-event reachability through the actual admission/staging operation;
    declaration edits preserve the canonical state separately. -/
inductive Reachable : Canonical schema → Prop where
  | initial : Reachable (canonical AppSlice.initial)
  | event {before : Canonical schema} (reachable : Reachable before)
      (event : AppSlice.Event) (step : Nat) (after : Lakeport.Prepared (Canonical schema) Term)
      (done : stage schema before event step = .ok after) : Reachable after.state

theorem reachable_invariant (state : Canonical schema) (reachable : Reachable state) :
    RootsLive state ∧ ∃ checked, checkProjection schema state = .ok checked := by
  induction reachable with
  | initial => exact ⟨initial_roots_live,initialize_success⟩
  | event previous event step after done ih =>
    obtain ⟨ready,checked,checkedEq⟩ := ih
    exact ⟨stage_roots_live _ (checked_schemaWF _ _ checked) ready event step after done,
      stage_projection _ event step after done⟩

theorem reachable_view_productive (state : Canonical schema) (reachable : Reachable state) :
    ∃ depth budget, ∃ result : PreparedView viewPlan state budget,
      prepareView viewPlan state depth budget 0 = .ok result := by
  obtain ⟨ready,checked,checkedEq⟩ := reachable_invariant state reachable
  exact live_view_productive state (checked_schemaWF _ _ checked) ready checked.known
end ReactiveApp
