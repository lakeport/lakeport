import Domain.Board
/-!
# `Domain.BoardLaws` — properties of the Workspace Board domain

Proof-only module (no runtime bytes: nothing in the app imports it). Statements are about the
pure Lean model in `Domain.Board`; they are not runtime conformance claims for the compiled bundle.

* `move_preserves_task_count`, `drop_preserves_task_count`: moving a task never adds or loses tasks.
* `savedRev_le_commitRev`: along *any* sequence of events, edits, acknowledgements and drops from
  the initial board, the saved revision never exceeds the committed revision.
* `addTask_rejects_blank`: a blank draft title adds nothing, saves nothing and shows the error.
* `addTask_appends`: a non-blank draft title adds exactly one task.
* `applyEvent_saves_at_most_once`: every event emits at most one save, for revision `commitRev + 1`.
* `clearDone_leaves_no_done`: after Clear Done no task is in the Done column.
-/
namespace Domain.Board

/-! ## Task counts -/

theorem filter_split_length (l : List Task) (id : Nat) :
    (l.filter (fun t => t.id != id)).length + (l.filter (fun t => t.id == id)).length = l.length := by
  induction l with
  | nil => rfl
  | cons t rest ih =>
    by_cases h : t.id = id
    · simp only [List.filter_cons, h, bne_self_eq_false, beq_self_eq_true, Bool.false_eq_true, ite_false, ite_true,
        List.length_cons]
      omega
    · have h1 : (t.id != id) = true := by simpa using h
      have h2 : (t.id == id) = false := by simpa using h
      simp only [List.filter_cons, h1, h2, Bool.false_eq_true, ite_false, ite_true, List.length_cons]
      omega

theorem relocate_length (s : BoardState) (id : Nat) (c : Column) :
    (relocate s id c).tasks.length = s.tasks.length := by
  simp only [relocate, List.length_append, List.length_map]
  exact filter_split_length s.tasks id

theorem move_preserves_task_count (s : BoardState) (id : Nat) (c : Column) :
    (move s id c).1.tasks.length = s.tasks.length := by
  unfold move
  split
  · rfl
  · split
    · rfl
    · simp only [commit]; exact relocate_length s id c

theorem drop_preserves_task_count (s : BoardState) (taskId zone : Nat) :
    (drop s taskId zone).1.tasks.length = s.tasks.length := by
  unfold drop
  split
  · exact move_preserves_task_count s taskId _
  · rfl

/-! ## Saved revision never runs ahead of the committed revision -/

def Inv (s : BoardState) : Prop := s.savedRev ≤ s.commitRev

theorem commit_inv {s : BoardState} (h : Inv s) : Inv (commit s).1 := by
  simp only [Inv, commit] at *; omega

theorem move_inv {s : BoardState} (h : Inv s) (id : Nat) (c : Column) : Inv (move s id c).1 := by
  unfold move
  split
  · exact h
  · split
    · exact h
    · exact commit_inv (s := relocate s id c) h

theorem applyEvent_inv {s : BoardState} (h : Inv s) (e : BoardEvent) : Inv (applyEvent s e).1 := by
  cases e with
  | setDraftPriority p => exact h
  | addTask =>
    simp only [applyEvent, addTask]
    split
    · exact h
    · exact commit_inv (s := { s with tasks := _, nextId := _, draftTitle := _, draftError := _ }) h
  | setFilter f => exact h
  | clearDone =>
    simp only [applyEvent, clearDone]
    split
    · exact h
    · exact commit_inv (s := { s with tasks := _, selectedId := _ }) h
  | move id c => exact move_inv h id c
  | openDetails id =>
    simp only [applyEvent]
    split <;> exact h
  | closeDetails => exact h
  | setTaskPriority p =>
    simp only [applyEvent]
    split
    · exact h
    · split
      · exact h
      · exact commit_inv (s := updateTask s _ _) h
  | setTaskColumn c =>
    simp only [applyEvent]
    split
    · exact h
    · exact move_inv h _ c
  | deleteTask =>
    simp only [applyEvent]
    split
    · exact h
    · exact commit_inv (s := { s with tasks := _, selectedId := none }) h

theorem applyEdit_inv {s : BoardState} (h : Inv s) (f : BoardField) (text : String) (r : BoardState × List Nat)
    (hr : applyEdit s f text = some r) : Inv r.1 := by
  cases f with
  | newTitle => simp only [applyEdit, Option.some.injEq] at hr; subst hr; exact h
  | search => simp only [applyEdit, Option.some.injEq] at hr; subst hr; exact h
  | taskTitle =>
    simp only [applyEdit] at hr
    obtain ⟨t, _, rfl⟩ := Option.map_eq_some_iff.mp hr
    split
    · exact h
    · exact commit_inv (s := updateTask s t.id _) h
  | taskNotes =>
    simp only [applyEdit] at hr
    obtain ⟨t, _, rfl⟩ := Option.map_eq_some_iff.mp hr
    split
    · exact h
    · exact commit_inv (s := updateTask s t.id _) h

theorem ack_inv {s : BoardState} (h : Inv s) (rev : Nat) : Inv (ack s rev) := by
  simp only [Inv, ack] at *; omega

theorem drop_inv {s : BoardState} (h : Inv s) (taskId zone : Nat) : Inv (drop s taskId zone).1 := by
  unfold drop
  split
  · exact move_inv h taskId _
  · exact h

/-- Everything that can happen to a board. -/
inductive Step where
  | event (e : BoardEvent)
  | edit (f : BoardField) (text : String)
  | saved (rev : Nat)
  | dropped (taskId zone : Nat)

def Step.apply (s : BoardState) : Step → BoardState
  | .event e => (applyEvent s e).1
  | .edit f text => match applyEdit s f text with | some r => r.1 | none => s
  | .saved rev => ack s rev
  | .dropped taskId zone => (drop s taskId zone).1

def run (s : BoardState) (steps : List Step) : BoardState := steps.foldl Step.apply s

theorem step_inv {s : BoardState} (h : Inv s) (st : Step) : Inv (st.apply s) := by
  cases st with
  | event e => exact applyEvent_inv h e
  | edit f text =>
    cases hr : applyEdit s f text with
    | none => simp only [Step.apply, hr]; exact h
    | some r => simp only [Step.apply, hr]; exact applyEdit_inv h f text r hr
  | saved rev => exact ack_inv h rev
  | dropped taskId zone => exact drop_inv h taskId zone

theorem run_inv {s : BoardState} (h : Inv s) (steps : List Step) : Inv (run s steps) := by
  induction steps generalizing s with
  | nil => exact h
  | cons st rest ih => exact ih (step_inv h st)

theorem initial_inv : Inv initial := Nat.le_refl 0

/-- The save pill never claims more than was committed, along any run from the initial board. -/
theorem savedRev_le_commitRev (steps : List Step) :
    (run initial steps).savedRev ≤ (run initial steps).commitRev :=
  run_inv initial_inv steps

/-! ## Adding tasks -/

theorem addTask_rejects_blank (s : BoardState) (blank : isBlank s.draftTitle = true) :
    (applyEvent s .addTask).1.tasks = s.tasks ∧ (applyEvent s .addTask).2 = [] ∧
      (applyEvent s .addTask).1.draftError = some "Please enter a task title" := by
  simp [applyEvent, addTask, blank, keep]

theorem addTask_appends (s : BoardState) (filled : isBlank s.draftTitle = false) :
    (applyEvent s .addTask).1.tasks.length = s.tasks.length + 1 ∧
      (applyEvent s .addTask).2 = [s.commitRev + 1] := by
  simp [applyEvent, addTask, filled, commit]

/-! ## Saves -/

theorem commit_saves (s : BoardState) : (commit s).2 = [s.commitRev + 1] := rfl

theorem move_saves (s : BoardState) (id : Nat) (c : Column) :
    (move s id c).2 = [] ∨ (move s id c).2 = [s.commitRev + 1] := by
  unfold move
  split
  · exact Or.inl rfl
  · split
    · exact Or.inl rfl
    · exact Or.inr rfl

theorem applyEvent_saves_at_most_once (s : BoardState) (e : BoardEvent) :
    (applyEvent s e).2 = [] ∨ (applyEvent s e).2 = [s.commitRev + 1] := by
  cases e with
  | addTask => simp only [applyEvent, addTask]; split <;> simp [keep, commit]
  | clearDone => simp only [applyEvent, clearDone]; split <;> simp [keep, commit]
  | move id c => exact move_saves s id c
  | openDetails id => simp only [applyEvent]; split <;> simp [keep]
  | setTaskPriority p =>
    simp only [applyEvent]; split
    · simp [keep]
    · split <;> simp [keep, commit, updateTask]
  | setTaskColumn c =>
    simp only [applyEvent]; split
    · simp [keep]
    · exact move_saves s _ c
  | deleteTask => simp only [applyEvent]; split <;> simp [keep, commit]
  | setDraftPriority p => simp [applyEvent, keep]
  | setFilter f => simp [applyEvent, keep]
  | closeDetails => simp [applyEvent, keep]

/-! ## Clear Done -/

theorem clearDone_leaves_no_done (s : BoardState) (t : Task) (ht : t ∈ (applyEvent s .clearDone).1.tasks) :
    t.column ≠ .done ∨ countIn .done s.tasks = 0 := by
  simp only [applyEvent, clearDone] at ht
  by_cases hz : countIn .done s.tasks = 0
  · exact Or.inr hz
  · left
    have hb : (countIn .done s.tasks == 0) = false := by simpa using hz
    simp only [hb, Bool.false_eq_true, ite_false, commit, List.mem_filter] at ht
    simpa using ht.2


/-! ## Drag and drop (inbound named message `dragDropId = 2`)

`drop s taskId zone` is what the app runs for `Msg.dropped taskId zone`. The statements below are
about that pure function; they say nothing about whether a renderer delivers the message. -/

/-- Task ids on the board, in board order. -/
def ids (s : BoardState) : List Nat := s.tasks.map Task.id

theorem keep_fst (s : BoardState) : (keep s).1 = s := rfl
theorem commit_ids (s : BoardState) : ids (commit s).1 = ids s := rfl

/-- A dropped payload on a zone that names no column changes nothing and saves nothing. -/
theorem drop_unknown_zone (s : BoardState) (taskId zone : Nat) (h : Column.ofCode zone = none) :
    drop s taskId zone = (s, []) := by
  simp [drop, h, keep]

theorem Column.ofCode_ge_three (zone : Nat) (h : 3 ≤ zone) : Column.ofCode zone = none := by
  match zone, h with
  | n + 3, _ => rfl

theorem drop_zone_out_of_range (s : BoardState) (taskId zone : Nat) (h : 3 ≤ zone) :
    drop s taskId zone = (s, []) :=
  drop_unknown_zone s taskId zone (Column.ofCode_ge_three zone h)

theorem move_unknown_task (s : BoardState) (id : Nat) (c : Column)
    (h : s.tasks.find? (fun t => t.id == id) = none) : move s id c = (s, []) := by
  simp [move, h, keep]

/-- Dropping an id that is not on the board changes nothing and saves nothing. -/
theorem drop_unknown_task (s : BoardState) (taskId zone : Nat)
    (h : s.tasks.find? (fun t => t.id == taskId) = none) : drop s taskId zone = (s, []) := by
  unfold drop
  split
  · exact move_unknown_task s taskId _ h
  · rfl

theorem drop_saves_at_most_once (s : BoardState) (taskId zone : Nat) :
    (drop s taskId zone).2 = [] ∨ (drop s taskId zone).2 = [s.commitRev + 1] := by
  unfold drop
  split
  · exact move_saves s taskId _
  · exact Or.inl rfl

theorem filter_not_bne (l : List Task) (id : Nat) :
    l.filter (fun x => !(x.id != id)) = l.filter (fun x => x.id == id) := by
  congr 1
  funext x
  cases h : (x.id == id) <;> simp [bne, h]

theorem relocate_ids_perm (s : BoardState) (id : Nat) (c : Column) :
    (ids (relocate s id c)).Perm (ids s) := by
  have hp := (List.filter_append_perm (fun t : Task => t.id != id) s.tasks).map Task.id
  rw [filter_not_bne] at hp
  simp only [List.map_append] at hp
  simp only [ids, relocate, List.map_append, List.map_map]
  exact hp

/-- Moving permutes the task ids: nothing is duplicated, lost or renumbered. -/
theorem move_ids_perm (s : BoardState) (id : Nat) (c : Column) :
    (ids (move s id c).1).Perm (ids s) := by
  unfold move
  split
  · exact List.Perm.refl _
  · split
    · exact List.Perm.refl _
    · exact relocate_ids_perm s id c

theorem drop_ids_perm (s : BoardState) (taskId zone : Nat) :
    (ids (drop s taskId zone).1).Perm (ids s) := by
  unfold drop
  split
  · exact move_ids_perm s taskId _
  · exact List.Perm.refl _

/-- Unique task ids stay unique after any drop. -/
theorem drop_preserves_unique_ids (s : BoardState) (taskId zone : Nat) (h : (ids s).Nodup) :
    (ids (drop s taskId zone).1).Nodup :=
  (drop_ids_perm s taskId zone).nodup_iff.mpr h

/-- The same ids are on the board before and after a drop. -/
theorem drop_preserves_id_membership (s : BoardState) (taskId zone i : Nat) :
    i ∈ ids (drop s taskId zone).1 ↔ i ∈ ids s :=
  (drop_ids_perm s taskId zone).mem_iff

theorem eq_of_id_eq_of_nodup : ∀ {l : List Task}, (l.map Task.id).Nodup →
    ∀ {u v : Task}, u ∈ l → v ∈ l → u.id = v.id → u = v
  | [], _, _, _, hu, _, _ => nomatch hu
  | t :: rest, hnd, u, v, hu, hv, he => by
    rw [List.map_cons, List.nodup_cons] at hnd
    rcases List.mem_cons.mp hu with rfl | hu'
    · rcases List.mem_cons.mp hv with rfl | hv'
      · rfl
      · exact absurd (he ▸ List.mem_map_of_mem hv') hnd.1
    · rcases List.mem_cons.mp hv with rfl | hv'
      · exact absurd (he ▸ List.mem_map_of_mem hu') hnd.1
      · exact eq_of_id_eq_of_nodup hnd.2 hu' hv' he

/-- With unique ids, the dropped task ends up in the target column (whether it moved or was
already there). -/
theorem drop_lands_in_target (s : BoardState) (taskId zone : Nat) (c : Column)
    (hu : (ids s).Nodup) (hz : Column.ofCode zone = some c) :
    ∀ u ∈ (drop s taskId zone).1.tasks, u.id = taskId → u.column = c := by
  intro u hmem hid
  simp only [drop, hz] at hmem
  unfold move at hmem
  split at hmem
  · exact absurd (List.find?_eq_none.mp ‹_› u hmem) (by simp [hid])
  · rename_i t ht
    have htm := List.mem_of_find?_eq_some ht
    have htid : t.id = taskId := by simpa using List.find?_some ht
    split at hmem
    · rename_i hc
      have : u = t := eq_of_id_eq_of_nodup hu hmem htm (hid.trans htid.symm)
      subst this
      simpa using hc
    · simp only [commit, relocate, List.mem_append, List.mem_filter, List.mem_map] at hmem
      rcases hmem with ⟨_, hne⟩ | ⟨w, _, rfl⟩
      · simp [hid] at hne
      · rfl

/-- A drop changes no task other than the dropped one. -/
theorem drop_leaves_others (s : BoardState) (taskId zone : Nat) :
    ∀ u ∈ (drop s taskId zone).1.tasks, u.id ≠ taskId → u ∈ s.tasks := by
  intro u hmem hne
  unfold drop at hmem
  split at hmem
  · unfold move at hmem
    split at hmem
    · exact hmem
    · split at hmem
      · exact hmem
      · simp only [commit, relocate, List.mem_append, List.mem_filter, List.mem_map] at hmem
        rcases hmem with ⟨hm, _⟩ | ⟨w, hw, rfl⟩
        · exact hm
        · exact absurd (by simpa using hw.2) hne
  · exact hmem

/-- A drop touches nothing but the task list and the revision counter. -/
theorem drop_keeps_other_state (s : BoardState) (taskId zone : Nat) :
    (drop s taskId zone).1.nextId = s.nextId ∧ (drop s taskId zone).1.selectedId = s.selectedId ∧
      (drop s taskId zone).1.savedRev = s.savedRev ∧ (drop s taskId zone).1.filter = s.filter := by
  unfold drop
  split
  · unfold move
    split
    · exact ⟨rfl, rfl, rfl, rfl⟩
    · split <;> exact ⟨rfl, rfl, rfl, rfl⟩
  · exact ⟨rfl, rfl, rfl, rfl⟩

/-! ## Unique ids along any run

`IdsOk`: ids are pairwise distinct and all below `nextId` (so Quick Add never reuses one). -/

def IdsOk (s : BoardState) : Prop := (ids s).Nodup ∧ ∀ i ∈ ids s, i < s.nextId

theorem idsOk_of_perm {s s' : BoardState} (h : IdsOk s) (hp : (ids s').Perm (ids s))
    (hn : s'.nextId = s.nextId) : IdsOk s' :=
  ⟨hp.nodup_iff.mpr h.1, fun i hi => hn ▸ h.2 i (hp.mem_iff.mp hi)⟩

theorem idsOk_of_sublist {s s' : BoardState} (h : IdsOk s) (hs : (ids s').Sublist (ids s))
    (hn : s'.nextId = s.nextId) : IdsOk s' :=
  ⟨List.Nodup.sublist hs h.1, fun i hi => hn ▸ h.2 i (hs.subset hi)⟩

theorem filter_ids_sublist (s : BoardState) (p : Task → Bool) :
    (s.tasks.filter p).map Task.id |>.Sublist (ids s) :=
  (List.filter_sublist ..).map Task.id

theorem map_ids_of_preserving (l : List Task) (id : Nat) (f : Task → Task) (hf : ∀ t, (f t).id = t.id) :
    (l.map (fun t => if t.id == id then f t else t)).map Task.id = l.map Task.id := by
  induction l with
  | nil => rfl
  | cons t rest ih =>
    simp only [List.map_cons, ih]
    by_cases h : t.id = id <;> simp [h, hf]

theorem updateTask_idsOk {s : BoardState} (h : IdsOk s) (id : Nat) (f : Task → Task)
    (hf : ∀ t, (f t).id = t.id) : IdsOk (updateTask s id f) := by
  have he : ids (updateTask s id f) = ids s := map_ids_of_preserving s.tasks id f hf
  exact ⟨he ▸ h.1, fun i hi => h.2 i (he ▸ hi)⟩

theorem move_idsOk {s : BoardState} (h : IdsOk s) (id : Nat) (c : Column) : IdsOk (move s id c).1 :=
  idsOk_of_perm h (move_ids_perm s id c) (by
    unfold move; split
    · rfl
    · split <;> rfl)

theorem addTask_idsOk {s : BoardState} (h : IdsOk s) : IdsOk (addTask s).1 := by
  unfold addTask
  split
  · exact h
  · simp only [commit, IdsOk, ids, List.map_append, List.map_cons, List.map_nil]
    refine ⟨?_, ?_⟩
    · rw [List.nodup_append]
      refine ⟨h.1, by simp, ?_⟩
      intro a ha b hb
      rw [List.mem_singleton] at hb
      have := h.2 a ha
      omega
    · intro i hi
      rcases List.mem_append.mp hi with hi | hi
      · have := h.2 i hi; omega
      · rw [List.mem_singleton] at hi; omega

theorem applyEvent_idsOk {s : BoardState} (h : IdsOk s) (e : BoardEvent) : IdsOk (applyEvent s e).1 := by
  cases e with
  | setDraftPriority p => exact h
  | addTask => exact addTask_idsOk h
  | setFilter f => exact h
  | clearDone =>
    simp only [applyEvent, clearDone]
    split
    · exact h
    · exact idsOk_of_sublist h (filter_ids_sublist s _) rfl
  | move id c => exact move_idsOk h id c
  | openDetails id =>
    simp only [applyEvent]
    split <;> exact h
  | closeDetails => exact h
  | setTaskPriority p =>
    simp only [applyEvent]
    split
    · exact h
    · split
      · exact h
      · exact updateTask_idsOk h _ _ (fun _ => rfl)
  | setTaskColumn c =>
    simp only [applyEvent]
    split
    · exact h
    · exact move_idsOk h _ c
  | deleteTask =>
    simp only [applyEvent]
    split
    · exact h
    · exact idsOk_of_sublist h (filter_ids_sublist s _) rfl

theorem applyEdit_idsOk {s : BoardState} (h : IdsOk s) (f : BoardField) (text : String) (r : BoardState × List Nat)
    (hr : applyEdit s f text = some r) : IdsOk r.1 := by
  cases f with
  | newTitle => simp only [applyEdit, Option.some.injEq] at hr; subst hr; exact h
  | search => simp only [applyEdit, Option.some.injEq] at hr; subst hr; exact h
  | taskTitle =>
    simp only [applyEdit] at hr
    obtain ⟨t, _, rfl⟩ := Option.map_eq_some_iff.mp hr
    split
    · exact h
    · exact updateTask_idsOk h t.id _ (fun _ => rfl)
  | taskNotes =>
    simp only [applyEdit] at hr
    obtain ⟨t, _, rfl⟩ := Option.map_eq_some_iff.mp hr
    split
    · exact h
    · exact updateTask_idsOk h t.id _ (fun _ => rfl)

theorem drop_idsOk {s : BoardState} (h : IdsOk s) (taskId zone : Nat) : IdsOk (drop s taskId zone).1 :=
  idsOk_of_perm h (drop_ids_perm s taskId zone) (drop_keeps_other_state s taskId zone).1

theorem step_idsOk {s : BoardState} (h : IdsOk s) (st : Step) : IdsOk (st.apply s) := by
  cases st with
  | event e => exact applyEvent_idsOk h e
  | edit f text =>
    cases hr : applyEdit s f text with
    | none => simp only [Step.apply, hr]; exact h
    | some r => simp only [Step.apply, hr]; exact applyEdit_idsOk h f text r hr
  | saved rev => exact h
  | dropped taskId zone => exact drop_idsOk h taskId zone

theorem run_idsOk {s : BoardState} (h : IdsOk s) (steps : List Step) : IdsOk (run s steps) := by
  induction steps generalizing s with
  | nil => exact h
  | cons st rest ih => exact ih (step_idsOk h st)

theorem initial_idsOk : IdsOk initial := by
  refine ⟨?_, ?_⟩ <;> simp [ids, initial, starter]

/-- Task ids stay unique along *any* sequence of events, edits, acknowledgements and drops from
the initial board — so a drop always names at most one card. -/
theorem run_unique_ids (steps : List Step) : (ids (run initial steps)).Nodup :=
  (run_idsOk initial_idsOk steps).1

/-- Along any run, a drop on a column puts the dropped task (if present) in that column. -/
theorem run_drop_lands_in_target (steps : List Step) (taskId zone : Nat) (c : Column)
    (hz : Column.ofCode zone = some c) :
    ∀ u ∈ (drop (run initial steps) taskId zone).1.tasks, u.id = taskId → u.column = c :=
  drop_lands_in_target _ taskId zone c (run_unique_ids steps) hz

end Domain.Board
