import AppReadProofs
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi

theorem find_key (xs : List (RawHandle × Cell [])) (h : RawHandle) (cell : Cell [])
    (unique : (xs.map Prod.fst).Nodup) (member : (h,cell) ∈ xs) :
    xs.find? (fun pair => pair.1 == h) = some (h,cell) := by
  induction xs with
  | nil => simp at member
  | cons pair xs ih =>
    simp only [List.map_cons, List.nodup_cons] at unique
    rcases List.mem_cons.mp member with eq | member
    · cases eq
      simp
    · have different : pair.1 ≠ h := by
        intro eq
        apply unique.1
        rw [eq]
        exact List.mem_map.mpr ⟨(h,cell),member,rfl⟩
      have bad : (pair.1 == h) = false := by simp_all
      simp [List.find?, bad, ih unique.2 member]

theorem binding_lookup (state : Canonical schema) (wf : (graphOf schema state).WF)
    (binding : Binding []) (member : binding ∈ state.table.bindings) :
    (graphOf schema state).lookup binding.handle = some (cellOf schema state.decoded binding) := by
  unfold Graph.lookup
  rw [find_key _ _ _ wf.1]
  · rfl
  · exact List.mem_map.mpr ⟨binding,member,rfl⟩

theorem base_member (state : Canonical schema)
    (valid : tableValid state.decoded state.table = true) (b : Binding [])
    (member : b ∈ (baseTable state.table.authority.graphEpoch).bindings) :
    b ∈ state.table.bindings := by
  simp only [tableValid, Bool.and_eq_true] at valid
  exact of_decide_eq_true (List.all_eq_true.mp valid.1.1.2 b member)

theorem source_success (g : Graph []) (h : TypedHandle code) (term : Term)
    (lookup : g.lookup h.val = some (.source (some term)))
    (run : ValOf g registry stack h (.ok value) footprint) : value.val = term := by
  cases run with
  | val_source _ t _ _ found typed =>
    have eq := lookup.symm.trans found
    cases eq
    rfl
  | val_node _ _ _ _ _ _ _ found _ => simp [lookup] at found


theorem root_lookup_0 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 0 .nat).val = some (.source (some (.nat state.decoded.counter.count))) := by
  have member : (⟨(rootHandle state 0 .nat).val, .source 0⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 0 .nat, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 0 .nat).val, .source 0⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_1 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 1 .string).val = some (.source (some (.string state.decoded.form.draft))) := by
  have member : (⟨(rootHandle state 1 .string).val, .source 1⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 1 .string, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 1 .string).val, .source 1⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_2 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 2 (.option .string)).val = some (.source (some (optionName state.decoded.form.submitted))) := by
  have member : (⟨(rootHandle state 2 (.option .string)).val, .source 2⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 2 (.option .string), by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 2 (.option .string)).val, .source 2⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_3 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 3 (.list (.prod .nat .string))).val = some (.source (some (rowsTerm state.decoded.rows))) := by
  have member : (⟨(rootHandle state 3 (.list (.prod .nat .string))).val, .source 3⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 3 (.list (.prod .nat .string)), by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 3 (.list (.prod .nat .string))).val, .source 3⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_4 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 4 .nat).val = some (.source (some (.nat state.decoded.nextKey))) := by
  have member : (⟨(rootHandle state 4 .nat).val, .source 4⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 4 .nat, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 4 .nat).val, .source 4⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_7 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 7 .nat).val = some (.source (some (.nat state.decoded.epoch.owner))) := by
  have member : (⟨(rootHandle state 7 .nat).val, .source 7⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 7 .nat, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 7 .nat).val, .source 7⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_8 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 8 .nat).val = some (.source (some (.nat state.decoded.epoch.lifetime))) := by
  have member : (⟨(rootHandle state 8 .nat).val, .source 8⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 8 .nat, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 8 .nat).val, .source 8⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_9 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 9 .nat).val = some (.source (some (.nat state.decoded.epoch.reload))) := by
  have member : (⟨(rootHandle state 9 .nat).val, .source 9⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 9 .nat, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 9 .nat).val, .source 9⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_10 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 10 .nat).val = some (.source (some (.nat state.decoded.serial))) := by
  have member : (⟨(rootHandle state 10 .nat).val, .source 10⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 10 .nat, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 10 .nat).val, .source 10⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_5 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 5 .bool).val = some (.source (some (.bool state.decoded.pending))) := by
  have member : (⟨(rootHandle state 5 .bool).val, .source 5⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 5 .bool, by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 5 .bool).val, .source 5⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found

theorem root_lookup_6 (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 6 (.option .nat)).val = some (.source (some (optionNat state.decoded.answer))) := by
  have member : (⟨(rootHandle state 6 (.option .nat)).val, .source 6⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    exact List.mem_map.mpr ⟨sourceBinding 6 (.option .nat), by simp [bindings], rfl⟩
  have found := binding_lookup state wf ⟨(rootHandle state 6 (.option .nat)).val, .source 6⟩ member
  simpa [cellOf, projection, schema, sources, source, rootHandle, rebaseHandle, handle] using found


theorem read_success_inv (g : Graph []) (h : TypedHandle code) (next : Val [] code → ReadM [] α)
    (run : RunBody g registry stack (.read h next) (.ok value) direct footprint) :
    ∃ readValue readFoot tailDirect tailFoot,
      ValOf g registry stack h (.ok readValue) readFoot ∧
      RunBody g registry stack (next readValue) (.ok value) tailDirect tailFoot := by
  cases run with
  | body_read_ok _ _ readValue _ tailDirect readFoot tailFoot read tail =>
    exact ⟨readValue, readFoot, tailDirect, tailFoot, read, tail⟩

theorem actual_input_domain (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) (value : Val [] inputCode)
    (direct footprint) (run : RunBody (graphOf schema state) registry [] (readInputs state)
      (.ok value) direct footprint) :
    ∃ text, value.val = .pair (encode state.decoded) (.string text) := by
  unfold readInputs at run
  obtain ⟨v0, _, _, _, read0, run⟩ := read_success_inv _ _ _ run
  have eq0 : v0 = (⟨.nat state.decoded.counter.count, .nat⟩ : Val [] .nat) :=
    Subtype.ext (source_success _ _ _ (root_lookup_0 state wf valid) read0)
  subst v0
  obtain ⟨v1, _, _, _, read1, run⟩ := read_success_inv _ _ _ run
  have eq1 : v1 = (⟨.string state.decoded.form.draft, .string⟩ : Val [] .string) :=
    Subtype.ext (source_success _ _ _ (root_lookup_1 state wf valid) read1)
  subst v1
  obtain ⟨v2, _, _, _, read2, run⟩ := read_success_inv _ _ _ run
  have eq2 : v2 = (⟨optionName state.decoded.form.submitted, name_typed _⟩ : Val [] (.option .string)) :=
    Subtype.ext (source_success _ _ _ (root_lookup_2 state wf valid) read2)
  subst v2
  obtain ⟨v3, _, _, _, read3, run⟩ := read_success_inv _ _ _ run
  have eq3 : v3 = (⟨rowsTerm state.decoded.rows, rows_typed _⟩ : Val [] (.list (.prod .nat .string))) :=
    Subtype.ext (source_success _ _ _ (root_lookup_3 state wf valid) read3)
  subst v3
  obtain ⟨v4, _, _, _, read4, run⟩ := read_success_inv _ _ _ run
  have eq4 : v4 = (⟨.nat state.decoded.nextKey, .nat⟩ : Val [] .nat) :=
    Subtype.ext (source_success _ _ _ (root_lookup_4 state wf valid) read4)
  subst v4
  obtain ⟨v7, _, _, _, read7, run⟩ := read_success_inv _ _ _ run
  have eq7 : v7 = (⟨.nat state.decoded.epoch.owner, .nat⟩ : Val [] .nat) :=
    Subtype.ext (source_success _ _ _ (root_lookup_7 state wf valid) read7)
  subst v7
  obtain ⟨v8, _, _, _, read8, run⟩ := read_success_inv _ _ _ run
  have eq8 : v8 = (⟨.nat state.decoded.epoch.lifetime, .nat⟩ : Val [] .nat) :=
    Subtype.ext (source_success _ _ _ (root_lookup_8 state wf valid) read8)
  subst v8
  obtain ⟨v9, _, _, _, read9, run⟩ := read_success_inv _ _ _ run
  have eq9 : v9 = (⟨.nat state.decoded.epoch.reload, .nat⟩ : Val [] .nat) :=
    Subtype.ext (source_success _ _ _ (root_lookup_9 state wf valid) read9)
  subst v9
  obtain ⟨v10, _, _, _, read10, run⟩ := read_success_inv _ _ _ run
  have eq10 : v10 = (⟨.nat state.decoded.serial, .nat⟩ : Val [] .nat) :=
    Subtype.ext (source_success _ _ _ (root_lookup_10 state wf valid) read10)
  subst v10
  obtain ⟨v5, _, _, _, read5, run⟩ := read_success_inv _ _ _ run
  have eq5 : v5 = (⟨.bool state.decoded.pending, .bool⟩ : Val [] .bool) :=
    Subtype.ext (source_success _ _ _ (root_lookup_5 state wf valid) read5)
  subst v5
  obtain ⟨v6, _, _, _, read6, run⟩ := read_success_inv _ _ _ run
  have eq6 : v6 = (⟨optionNat state.decoded.answer, nat_typed _⟩ : Val [] (.option .nat)) :=
    Subtype.ext (source_success _ _ _ (root_lookup_6 state wf valid) read6)
  subst v6
  obtain ⟨text, _, _, _, _, run⟩ := read_success_inv _ _ _ run
  cases run
  rcases text with ⟨term, typed⟩
  cases typed with
  | string => exact ⟨_, rfl⟩

theorem render_domain_exact (state : Canonical schema) (value : Val [] inputCode)
    (input : ∃ text, value.val = .pair (encode state.decoded) (.string text))
    (tree : View AppSlice.Event AppSlice.Field) (rendered : render value = .ok tree) :
    tree = AppSlice.view state.decoded := by
  obtain ⟨text, eq⟩ := input
  unfold render at rendered
  simp only [eq, roundtrip] at rendered
  split at rendered
  · rename_i same
    subst text
    have expected := render_intended state.decoded
    simp only [render, intendedInput, pairVal, roundtrip, ↓reduceIte] at expected
    exact (Except.ok.inj (rendered.symm.trans expected))
  · contradiction

theorem all_tables_retained_tree (state : Canonical schema) (depth budget step : Nat)
    (result : PreparedView viewPlan state budget)
    (done : prepareView viewPlan state depth budget step = .ok result) :
    result.view.tree = (AppSlice.view state.decoded).map Routes.eventTerm Routes.fieldTerm := by
  have wf := prepareView_schema viewPlan state depth budget step result done
  obtain ⟨direct, footprint, tree, run, rendered, exactTree⟩ :=
    prepareView_sound viewPlan state depth budget step result done
  have input := actual_input_domain state wf.2.1 wf.1 result.input direct footprint run
  have same := render_domain_exact state result.input input tree rendered
  rw [same] at exactTree
  exact exactTree


theorem all_tables_renderViaSignals_legacy (state : Canonical schema)
    (wf : SchemaWF schema state) (depth budget : Nat)
    (tree : View AppSlice.Event AppSlice.Field)
    (done : renderViaSignals state depth budget = .ok tree) :
    tree = AppSlice.view state.decoded := by
  unfold renderViaSignals at done
  split at done
  · contradiction
  · contradiction
  · rename_i input direct footprint remaining bound evaluated
    have run := staged_read_sound schema state depth budget (readInputs state)
      (.ok input) direct footprint remaining bound evaluated
    exact render_domain_exact state input
      (actual_input_domain state wf.2.1 wf.1 input direct footprint run) tree done
end ReactiveApp
