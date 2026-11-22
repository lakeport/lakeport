import AppRender
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi

theorem count_source (s : AppSlice.State) (stack : List RawHandle)
    (fresh : countHandle.val ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack countHandle
      (.ok ⟨.nat s.counter.count, .nat⟩) [countHandle.val] := by
  apply Ev.val_source countHandle (.nat s.counter.count) fresh
  · change resolve table.authority countHandle.val .nat = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_1 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 1 .string) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 1 .string, rfl⟩
      (.ok ⟨.string s.form.draft, .string⟩) [handle 1 .string] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 1 .string) .string = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_2 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 2 (.option .string)) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 2 (.option .string), rfl⟩
      (.ok ⟨optionName s.form.submitted, name_typed _⟩) [handle 2 (.option .string)] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 2 (.option .string)) (.option .string) = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_3 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 3 (.list (.prod .nat .string))) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 3 (.list (.prod .nat .string)), rfl⟩
      (.ok ⟨rowsTerm s.rows, rows_typed _⟩) [handle 3 (.list (.prod .nat .string))] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 3 (.list (.prod .nat .string))) (.list (.prod .nat .string)) = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_4 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 4 .nat) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 4 .nat, rfl⟩
      (.ok ⟨.nat s.nextKey, .nat⟩) [handle 4 .nat] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 4 .nat) .nat = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_7 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 7 .nat) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 7 .nat, rfl⟩
      (.ok ⟨.nat s.epoch.owner, .nat⟩) [handle 7 .nat] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 7 .nat) .nat = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_8 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 8 .nat) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 8 .nat, rfl⟩
      (.ok ⟨.nat s.epoch.lifetime, .nat⟩) [handle 8 .nat] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 8 .nat) .nat = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_9 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 9 .nat) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 9 .nat, rfl⟩
      (.ok ⟨.nat s.epoch.reload, .nat⟩) [handle 9 .nat] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 9 .nat) .nat = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_10 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 10 .nat) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 10 .nat, rfl⟩
      (.ok ⟨.nat s.serial, .nat⟩) [handle 10 .nat] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 10 .nat) .nat = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_5 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 5 .bool) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 5 .bool, rfl⟩
      (.ok ⟨.bool s.pending, .bool⟩) [handle 5 .bool] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 5 .bool) .bool = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem source_6 (s : AppSlice.State) (stack : List RawHandle)
    (fresh : (handle 6 (.option .nat)) ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack ⟨handle 6 (.option .nat), rfl⟩
      (.ok ⟨optionNat s.answer, nat_typed _⟩) [handle 6 (.option .nat)] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority (handle 6 (.option .nat)) (.option .nat) = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl

theorem text_source (s : AppSlice.State) :
    ValOf (graphOf schema (canonical s)) registry [] textHandle
      (.ok ⟨.string (toString s.counter.count), .string⟩) [textHandle.val, countHandle.val] := by
  apply Ev.val_node textHandle textNode _ [.saw (observe countHandle ⟨.nat s.counter.count, .nat⟩)] [countHandle.val]
  · simp
  · change resolve table.authority textHandle.val .string = .ok ()
    rfl
  · simp only [graphOf, canonical, decoded_encoded]
    rfl
  · apply Ev.node_run textHandle textNode _ _ _ _
    · exact activate_sound registry textHandle textNode _ rfl
    · change RunBody _ _ [textHandle.val]
        (.read countHandle (fun v => .pure (⟨.string (toString (natValue v)), .string⟩ : Val [] .string))) _ _ _
      apply Ev.body_read_ok countHandle _ ⟨.nat s.counter.count, .nat⟩ _ [] [countHandle.val] []
      · exact count_source s _ (by decide)
      · exact Ev.body_pure _


/-- Independent reference derivation: roots contain the intended projections,
    and the named node really reads count to produce the displayed text. -/
theorem inputs_reference (s : AppSlice.State) : ∃ direct footprint,
    RunBody (graphOf schema (canonical s)) registry [] (readInputs (canonical s))
      (.ok (intendedInput s)) direct footprint := by
  apply Exists.intro
  apply Exists.intro
  unfold readInputs
  apply Ev.body_read_ok _ _ (⟨.nat s.counter.count, .nat⟩ : Val [] .nat)
  · exact count_source s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.string s.form.draft, .string⟩ : Val [] .string)
  · exact source_1 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨optionName s.form.submitted, name_typed _⟩ : Val [] (.option .string))
  · exact source_2 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨rowsTerm s.rows, rows_typed _⟩ : Val [] (.list (.prod .nat .string)))
  · exact source_3 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat s.nextKey, .nat⟩ : Val [] .nat)
  · exact source_4 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat s.epoch.owner, .nat⟩ : Val [] .nat)
  · exact source_7 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat s.epoch.lifetime, .nat⟩ : Val [] .nat)
  · exact source_8 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat s.epoch.reload, .nat⟩ : Val [] .nat)
  · exact source_9 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.nat s.serial, .nat⟩ : Val [] .nat)
  · exact source_10 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.bool s.pending, .bool⟩ : Val [] .bool)
  · exact source_5 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨optionNat s.answer, nat_typed _⟩ : Val [] (.option .nat))
  · exact source_6 s _ (by simp)
  apply Ev.body_read_ok _ _ (⟨.string (toString s.counter.count), .string⟩ : Val [] .string)
  · exact text_source s
  exact Ev.body_pure _

theorem actual_inputs (s : AppSlice.State) (value : Val [] inputCode) (direct footprint)
    (run : RunBody (graphOf schema (canonical s)) registry [] (readInputs (canonical s))
      (.ok value) direct footprint) : value = intendedInput s := by
  obtain ⟨expectedDirect, expectedFoot, expected⟩ := inputs_reference s
  have same := (body_functional _ _ _ _ run expected).1
  cases same
  rfl

theorem actual_retained_tree (s : AppSlice.State) (depth budget step : Nat)
    (result : PreparedView viewPlan (canonical s) budget)
    (done : prepareView viewPlan (canonical s) depth budget step = .ok result) :
    result.view.tree = (AppSlice.view s).map Routes.eventTerm Routes.fieldTerm := by
  obtain ⟨direct, footprint, tree, run, rendered, exactTree⟩ :=
    prepareView_sound viewPlan (canonical s) depth budget step result done
  apply retained_tree_exact s (canonical s) depth budget step result done
  exact actual_inputs s result.input direct footprint run


theorem payload_intended (s : AppSlice.State) :
    payloadCheck viewPlan (canonical s)
      ((AppSlice.view s).map Routes.eventTerm Routes.fieldTerm) = true := by
  simp [payloadCheck, routeTerms, elementRouteTerms, View.group, ElementProps.map, ElementContent.map, ElementBindings.mapHandlers, ElementBindings.ofList, AppSlice.view, Counter.view, Form.view,
    KeyedList.view, keyed, KeyedList.children, KeyedList.rowView, View.map,
    routeValid, admitRoute, viewPlan, Routes.eventRepr, Routes.fieldRepr,
    Routes.event_roundtrip, Routes.field_roundtrip, canonical, decoded_encoded,
    Routes.eventCode, Routes.fieldCode, Routes.actionCode, Routes.epochCode, refsKnown]


theorem projection_success (s : AppSlice.State) (valid : tableValid s table = true) :
    ∃ checked, checkProjection schema (canonical s) = .ok checked := by
  have known : projectionsKnown schema (canonical s) = true := by rfl
  have wf : SchemaWF schema (canonical s) := by
    refine ⟨?_, graph_structural s, graph_activated s⟩
    change tableValid (canonical s).decoded table = true
    simpa [canonical, decoded_encoded] using valid
  have structuralProof := (structural_iff _).mpr wf.2.1
  have activated : activationCheck (graphOf schema (canonical s)) registry = true := rfl
  have owners : tableValid (canonical s).decoded (canonical s).table = true := by
    change tableValid (encoded schema s table).decoded table = true
    simpa only [decoded_encoded] using valid
  simp only [checkProjection, known, structuralProof, activated, owners, ↓reduceDIte]
  exact ⟨⟨owners, known, wf.2.1, wf.2.2⟩, trivial⟩

/-- Every supported canonical projection has a productive finite-budget view;
    the proof uses the actual reference derivation and completeness theorem. -/
theorem prepareView_productive (s : AppSlice.State) (valid : tableValid s table = true) :
    ∃ depth budget, ∃ result : PreparedView viewPlan (canonical s) budget,
      prepareView viewPlan (canonical s) depth budget 0 = .ok result := by
  obtain ⟨direct, foot, reference⟩ := inputs_reference s
  obtain ⟨fuel, rem, bound, evaluated⟩ := evalBodyFuel_complete _ _ _ _ _ _ _ reference
  obtain ⟨checkedProjection, projected⟩ := projection_success s valid
  have known : planCodesKnown viewPlan = true := rfl
  have checkedTree : ∃ checked, checkView ((AppSlice.view s).map Routes.eventTerm Routes.fieldTerm) = some checked := by
    refine ⟨⟨(AppSlice.view s).map Routes.eventTerm Routes.fieldTerm, ?_⟩, ?_⟩
    · rw [ViewMapping.map_valid]; exact app_view_valid s
    · simp [checkView, ViewMapping.map_valid, app_view_valid]
  obtain ⟨checked, checkedEq⟩ := checkedTree
  have treeExact := checked_tree_exact _ checked checkedEq
  have routes : payloadCheck viewPlan (canonical s) checked.tree = true := by
    rw [treeExact]; exact payload_intended s
  refine ⟨fuel, fuel, ?_⟩
  unfold evalBodyFuel at evaluated
  change runBody (fun stack h b => valAt (graphOf schema (canonical s)) schema.registry fuel stack h b)
    [] (viewPlan.readInputs (canonical s)) fuel = .done (.ok (intendedInput s)) direct foot rem bound at evaluated
  change checkView ((AppSlice.view s).map viewPlan.eventRepr.toTerm viewPlan.fieldRepr.toTerm) = some checked at checkedEq
  have rendered : viewPlan.render (intendedInput s) = .ok (AppSlice.view s) := render_intended s
  simp only [prepareView, projected, known, evaluated, rendered,
    checkedEq, routes, ↓reduceDIte, ite_true]
  exact ⟨_, rfl⟩


/-- Typed view computation, before route encoding or retained-tree validation. -/
def renderViaSignals (state : Canonical schema) (depth budget : Nat) :
    Except ViewError (View AppSlice.Event AppSlice.Field) :=
  match runBody (fun stack h b => valAt (graphOf schema state) schema.registry depth stack h b)
      [] (readInputs state) budget with
  | .outOfFuel => .error .resource
  | .done (.fault _) _ _ _ _ => .error .schema
  | .done (.ok input) _ _ _ _ => render input

theorem renderViaSignals_legacy (s : AppSlice.State) (depth budget : Nat)
    (tree : View AppSlice.Event AppSlice.Field)
    (done : renderViaSignals (canonical s) depth budget = .ok tree) :
    tree = AppSlice.view s := by
  unfold renderViaSignals at done
  split at done
  · contradiction
  · contradiction
  · rename_i input direct footprint remaining bound evaluated
    have reference := staged_read_sound schema (canonical s) depth budget (readInputs (canonical s))
      (.ok input) direct footprint remaining bound evaluated
    have intended := actual_inputs s input direct footprint reference
    rw [intended, render_intended] at done
    cases done
    rfl

theorem renderViaSignals_productive (s : AppSlice.State) :
    ∃ depth budget, renderViaSignals (canonical s) depth budget = .ok (AppSlice.view s) := by
  obtain ⟨direct, foot, reference⟩ := inputs_reference s
  obtain ⟨fuel, rem, bound, evaluated⟩ := evalBodyFuel_complete _ _ _ _ _ _ _ reference
  refine ⟨fuel, fuel, ?_⟩
  unfold evalBodyFuel at evaluated
  unfold renderViaSignals
  rw [evaluated]
  exact render_intended s
end ReactiveApp
