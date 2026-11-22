import AppProjectionProofs
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi

/-- Lifetime condition stronger than structural schema safety. Disposal of a
    renderer root is a diagnosed read failure, not a productive view. -/
def RootsLive (state : Canonical schema) : Prop :=
  ∀ b ∈ (baseTable state.table.authority.graphEpoch).bindings, Live state.table b.handle

theorem initial_roots_live : RootsLive (canonical AppSlice.initial) := by
  intro b member
  have all : (baseTable (canonical AppSlice.initial).table.authority.graphEpoch).bindings.all
      (fun b => decide (Live (canonical AppSlice.initial).table b.handle)) = true := by decide
  exact of_decide_eq_true (List.all_eq_true.mp all b member)

theorem base_live (state : Canonical schema) (ready : RootsLive state)
    (binding : Binding []) (member : binding ∈ bindings) :
    Live state.table (rebaseHandle state.table.authority.graphEpoch binding.handle) := by
  apply ready ⟨rebaseHandle state.table.authority.graphEpoch binding.handle,
    match binding.recipe with
    | .source p => .source p
    | .node _ => .node {textNode with parameter :=
        ⟨.handle (rebaseHandle state.table.authority.graphEpoch countHandle.val), .handle rfl⟩}⟩
  exact List.mem_map.mpr ⟨binding,member,rfl⟩

theorem source_reference (state : Canonical schema) (wf : SchemaWF schema state)
    (ready : RootsLive state) (index : Nat) (code : DataCode)
    (member : sourceBinding index code ∈ bindings) (term : Term) (typed : WT [] code term)
    (found : (graphOf schema state).lookup (rootHandle state index code).val = some (.source (some term)))
    (stack : List RawHandle) (fresh : (rootHandle state index code).val ∉ stack) :
    ValOf (graphOf schema state) registry stack (rootHandle state index code)
      (.ok ⟨term, typed⟩) [(rootHandle state index code).val] := by
  apply Ev.val_source _ _ fresh
  · have live := base_live state ready (sourceBinding index code) member
    apply (resolve_ok_iff _ _ _).mpr
    exact ⟨live.1,live.2.1,live.2.2.1,live.2.2.2.1,live.2.2.2.2,rfl⟩
  · exact found

def currentTextNode (state : Canonical schema) : NodeInstance [] :=
  {textNode with parameter := ⟨.handle (rootHandle state 0 .nat).val, .handle rfl⟩}

theorem text_lookup (state : Canonical schema) (wf : SchemaWF schema state) :
    (graphOf schema state).lookup (rootHandle state 11 .string).val = some (.node (currentTextNode state)) := by
  have member : (⟨(rootHandle state 11 .string).val, .node (currentTextNode state)⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state wf.1
    exact List.mem_map.mpr ⟨⟨textHandle.val, .node textNode⟩, by simp [bindings], rfl⟩
  exact binding_lookup state wf.2.1 _ member

theorem text_reference (state : Canonical schema) (wf : SchemaWF schema state) (ready : RootsLive state) :
    ValOf (graphOf schema state) registry [] (rootHandle state 11 .string)
      (.ok ⟨.string (toString state.decoded.counter.count), .string⟩)
      [(rootHandle state 11 .string).val,(rootHandle state 0 .nat).val] := by
  apply Ev.val_node _ (currentTextNode state) _
    [.saw (observe (rootHandle state 0 .nat) ⟨.nat state.decoded.counter.count,.nat⟩)]
    [(rootHandle state 0 .nat).val]
  · simp
  · have live := base_live state ready ⟨textHandle.val,.node textNode⟩ (by simp [bindings])
    apply (resolve_ok_iff _ _ _).mpr
    exact ⟨live.1,live.2.1,live.2.2.1,live.2.2.2.1,live.2.2.2.2,rfl⟩
  · exact text_lookup state wf
  · apply Ev.node_run (rootHandle state 11 .string) (currentTextNode state) _ _ _ _
    · exact activate_sound registry (rootHandle state 11 .string) (currentTextNode state) _ rfl
    · change RunBody _ _ [(rootHandle state 11 .string).val]
        (.read (rootHandle state 0 .nat) (fun v => .pure
          (⟨.string (toString (natValue v)),.string⟩ : Val [] .string))) _ _ _
      apply Ev.body_read_ok _ _ (⟨.nat state.decoded.counter.count,.nat⟩ : Val [] .nat) _ [] [(rootHandle state 0 .nat).val] []
      · exact source_reference state wf ready 0 .nat (by simp [bindings]) _ .nat
          (root_lookup_0 state wf.2.1 wf.1) _ (by simp [rootHandle,rebaseHandle,handle])
      · exact Ev.body_pure _


theorem live_inputs_reference (state : Canonical schema) (wf : SchemaWF schema state)
    (ready : RootsLive state) : ∃ direct footprint,
    RunBody (graphOf schema state) registry [] (readInputs state)
      (.ok (intendedInput state.decoded)) direct footprint := by
  apply Exists.intro
  apply Exists.intro
  unfold readInputs
  apply Ev.body_read_ok _ _ (⟨.nat state.decoded.counter.count, .nat⟩ : Val [] .nat)
  · exact source_reference state wf ready 0 .nat (by simp [bindings]) _ _
      (root_lookup_0 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.string state.decoded.form.draft, .string⟩ : Val [] .string)
  · exact source_reference state wf ready 1 .string (by simp [bindings]) _ _
      (root_lookup_1 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨optionName state.decoded.form.submitted, name_typed _⟩ : Val [] (.option .string))
  · exact source_reference state wf ready 2 (.option .string) (by simp [bindings]) _ _
      (root_lookup_2 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨rowsTerm state.decoded.rows, rows_typed _⟩ : Val [] (.list (.prod .nat .string)))
  · exact source_reference state wf ready 3 (.list (.prod .nat .string)) (by simp [bindings]) _ _
      (root_lookup_3 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat state.decoded.nextKey, .nat⟩ : Val [] .nat)
  · exact source_reference state wf ready 4 .nat (by simp [bindings]) _ _
      (root_lookup_4 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat state.decoded.epoch.owner, .nat⟩ : Val [] .nat)
  · exact source_reference state wf ready 7 .nat (by simp [bindings]) _ _
      (root_lookup_7 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat state.decoded.epoch.lifetime, .nat⟩ : Val [] .nat)
  · exact source_reference state wf ready 8 .nat (by simp [bindings]) _ _
      (root_lookup_8 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat state.decoded.epoch.reload, .nat⟩ : Val [] .nat)
  · exact source_reference state wf ready 9 .nat (by simp [bindings]) _ _
      (root_lookup_9 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat state.decoded.serial, .nat⟩ : Val [] .nat)
  · exact source_reference state wf ready 10 .nat (by simp [bindings]) _ _
      (root_lookup_10 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.bool state.decoded.pending, .bool⟩ : Val [] .bool)
  · exact source_reference state wf ready 5 .bool (by simp [bindings]) _ _
      (root_lookup_5 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨optionNat state.decoded.answer, nat_typed _⟩ : Val [] (.option .nat))
  · exact source_reference state wf ready 6 (.option .nat) (by simp [bindings]) _ _
      (root_lookup_6 state wf.2.1 wf.1) _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.string (toString state.decoded.counter.count),.string⟩ : Val [] .string)
  · exact text_reference state wf ready
  exact Ev.body_pure _

theorem live_render_productive (state : Canonical schema) (wf : SchemaWF schema state) (ready : RootsLive state) :
    ∃ depth budget, renderViaSignals state depth budget = .ok (AppSlice.view state.decoded) := by
  obtain ⟨direct, foot, reference⟩ := live_inputs_reference state wf ready
  obtain ⟨fuel, rem, bound, evaluated⟩ := evalBodyFuel_complete _ _ _ _ _ _ _ reference
  refine ⟨fuel, fuel, ?_⟩
  unfold evalBodyFuel at evaluated
  unfold renderViaSignals
  rw [evaluated]
  exact render_intended state.decoded

theorem live_payload (state : Canonical schema) :
    payloadCheck viewPlan state
      ((AppSlice.view state.decoded).map Routes.eventTerm Routes.fieldTerm) = true := by
  simp [payloadCheck, routeTerms, elementRouteTerms, View.group, ElementProps.map, ElementContent.map, ElementBindings.mapHandlers, ElementBindings.ofList, AppSlice.view, Counter.view, Form.view,
    KeyedList.view, keyed, KeyedList.children, KeyedList.rowView, View.map,
    routeValid, admitRoute, viewPlan, Routes.eventRepr, Routes.fieldRepr,
    Routes.event_roundtrip, Routes.field_roundtrip,
    Routes.eventCode, Routes.fieldCode, Routes.actionCode, Routes.epochCode, refsKnown]

theorem activated_check (state : Canonical schema) (wf : SchemaWF schema state) :
    activationCheck (graphOf schema state) registry = true := by
  unfold activationCheck
  rw [Bool.and_eq_true]
  refine ⟨by simpa using wf.2.2.1, ?_⟩
  apply List.all_eq_true.mpr
  intro entry member
  rcases entry with ⟨h,cell⟩
  cases cell with
  | source value => rfl
  | node node =>
    have found : (graphOf schema state).lookup h = some (.node node) := by
      unfold Graph.lookup
      rw [find_key _ _ _ wf.2.1.1 member]
      rfl
    obtain ⟨body,activated⟩ := wf.2.2.2 h.outputCode ⟨h,rfl⟩ node found
    simp only [entryActivated, activate_complete registry ⟨h,rfl⟩ node body activated]

theorem live_view_productive (state : Canonical schema) (wf : SchemaWF schema state)
    (ready : RootsLive state) (known : projectionsKnown schema state = true) :
    ∃ depth budget, ∃ result : PreparedView viewPlan state budget,
      prepareView viewPlan state depth budget 0 = .ok result := by
  obtain ⟨direct, foot, reference⟩ := live_inputs_reference state wf ready
  obtain ⟨fuel, rem, bound, evaluated⟩ := evalBodyFuel_complete _ _ _ _ _ _ _ reference
  have structuralProof := (structural_iff _).mpr wf.2.1
  have activated := activated_check state wf
  have projected : ∃ checked, checkProjection schema state = .ok checked := by
    have owners : schema.tableValid state.decoded state.table = true := wf.1
    unfold checkProjection
    rw [dif_pos owners, dif_pos known, dif_pos structuralProof, dif_pos activated]
    exact ⟨_,rfl⟩
  obtain ⟨checkedProjection, projected⟩ := projected
  have codesKnown : planCodesKnown viewPlan = true := rfl
  have valid : ((AppSlice.view state.decoded).map Routes.eventTerm Routes.fieldTerm).valid = true := by
    rw [ViewMapping.map_valid]; exact app_view_valid _
  let checked : CheckedView Term Term := ⟨_,valid⟩
  have checkedEq : checkView ((AppSlice.view state.decoded).map viewPlan.eventRepr.toTerm viewPlan.fieldRepr.toTerm) = some checked := by
    change checkView ((AppSlice.view state.decoded).map Routes.eventTerm Routes.fieldTerm) = some checked
    simp [checkView,valid,checked]
  have routes : payloadCheck viewPlan state checked.tree = true := live_payload state
  refine ⟨fuel,fuel,?_⟩
  unfold evalBodyFuel at evaluated
  change runBody (fun stack h b => valAt (graphOf schema state) schema.registry fuel stack h b)
    [] (viewPlan.readInputs state) fuel = .done (.ok (intendedInput state.decoded)) direct foot rem bound at evaluated
  have rendered : viewPlan.render (intendedInput state.decoded) = .ok (AppSlice.view state.decoded) := render_intended _
  simp only [prepareView,projected,codesKnown,evaluated,rendered,checkedEq,routes,↓reduceDIte,ite_true]
  exact ⟨_,rfl⟩
end ReactiveApp
