import RowSchema
import RowRouteCodec
import AppProjectionProofs
namespace ReactiveApp.Rows
open Lakeport Lakeport.App Lakeport.Signals ViewApi AuthoringTrial

def rootHandle (state : Canonical schema) (index : Nat) (code : DataCode) : TypedHandle code :=
  ⟨rebaseHandle state.table.authority.graphEpoch (handle index code), rfl⟩
def inputCode : DataCode := .prod RowCodec.code .string
/-- Reference renderer deliberately demands the whole encoded resource state.
    Decode/pure computation is not bounded by graph-demand fuel. The separate
    derived text output is consumed and checked before constructing the tree. -/
def readInputs (state : Canonical schema) : ReadM [] (Val [] inputCode) :=
  .read (rootHandle state 15 RowCodec.code) fun domain =>
  .read (rootHandle state 11 .string) fun text =>
  .pure (pairVal domain text)
def intendedInput (s : State) : Val [] inputCode :=
  pairVal ⟨RowCodec.encode s,RowCodec.typed s⟩ ⟨.string (toString s.base.counter.count),.string⟩
def decodeInput (term : Term) : Except ViewError State :=
  match RowCodec.decode term with
  | some state => .ok state
  | none => .error .schema
def render (input : Val [] inputCode) : Except ViewError (View Event AppSlice.Field) :=
  match input.val with
  | .pair domain (.string text) => do
      let s ← decodeInput domain
      let base ← ReactiveApp.render (pairVal ⟨ReactiveApp.encode s.base,ReactiveApp.encode_typed s.base⟩ ⟨.string text,.string⟩)
      return .group [base.map (fun event => ⟨event.epoch,.base event.action⟩) id,
        .element { content := .button, label := "Add item", enabled := true, bindings := .ofList [⟨.click, ⟨s.base.epoch,.add "New"⟩⟩] } [(.position 0, .text "Add item")],
        .group [.element {} (s.base.rows.map fun row =>
          (.keyed (KeyedList.identity (AppSlice.listState s.base) row),
            .group [.text row.label,
              .element { content := .button, label := "Remove", enabled := true, bindings := .ofList [⟨.click, ⟨s.base.epoch,.remove row.key⟩⟩] } [(.position 0, .text "Remove")],
              .element { content := .button, label := "Request", enabled := true, bindings := .ofList [⟨.click, ⟨s.base.epoch,.request row.key⟩⟩] } [(.position 0, .text "Request")]]))]]
  | _ => .error .schema

theorem render_intended (s : State) : render (intendedInput s) = .ok (AuthoringCandidate.view s) := by
  simp only [render,intendedInput,pairVal,decodeInput,RowCodec.roundtrip]
  change (do
    let base ← ReactiveApp.render (ReactiveApp.intendedInput s.base)
    pure _) = _
  rw [ReactiveApp.render_intended]
  rfl

def viewPlan : ViewPlan schema where
  Field := AppSlice.Field
  eventCode := RowRoutes.eventCode
  eventRepr := RowRoutes.eventRepr
  fieldCode := Routes.fieldCode
  fieldRepr := Routes.fieldRepr
  inputCode := inputCode
  readInputs := readInputs
  render := render
  eventCurrent := fun state event => decide (event.epoch = state.decoded.base.epoch)
  fieldCurrent := fun state field => decide (field.epoch = state.decoded.base.epoch)

/-- Independent reference valuation for the graph's whole-domain source. -/
theorem domain_source (s : State) :
    ValOf (graphOf schema (canonical s)) registry [] ⟨handle 15 RowCodec.code,rfl⟩
      (.ok ⟨RowCodec.encode s,RowCodec.typed s⟩) [handle 15 RowCodec.code] := by
  refine Ev.val_source _ _ (by simp) ?_ ?_ _
  · change resolve table.authority (handle 15 RowCodec.code) RowCodec.code = .ok ()
    rfl
  · simp only [graphOf,canonical,decoded_encoded]
    rfl

theorem count_source (s : State) (stack : List RawHandle) (fresh : countHandle.val ∉ stack) :
    ValOf (graphOf schema (canonical s)) registry stack countHandle
      (.ok ⟨.nat s.base.counter.count,.nat⟩) [countHandle.val] := by
  refine Ev.val_source _ _ fresh ?_ ?_ _
  · change resolve table.authority countHandle.val .nat = .ok ()
    rfl
  · simp only [graphOf,canonical,decoded_encoded]
    rfl

theorem text_source (s : State) :
    ValOf (graphOf schema (canonical s)) registry [] textHandle
      (.ok ⟨.string (toString s.base.counter.count),.string⟩) [textHandle.val,countHandle.val] := by
  apply Ev.val_node textHandle textNode _ [.saw (observe countHandle ⟨.nat s.base.counter.count,.nat⟩)] [countHandle.val]
  · simp
  · change resolve table.authority textHandle.val .string = .ok ()
    rfl
  · simp only [graphOf,canonical,decoded_encoded]
    rfl
  · apply Ev.node_run textHandle textNode _ _ _ _
    · exact activate_sound registry textHandle textNode _ rfl
    · change RunBody _ _ [textHandle.val]
        (.read countHandle (fun v => .pure (⟨.string (toString (natValue v)),.string⟩ : Val [] .string))) _ _ _
      apply Ev.body_read_ok countHandle _ ⟨.nat s.base.counter.count,.nat⟩ _ [] [countHandle.val] []
      · exact count_source s _ (by decide)
      · exact Ev.body_pure _

def inputDirect (s : State) : List DirectObs :=
  [.saw (observe ⟨handle 15 RowCodec.code,rfl⟩ ⟨RowCodec.encode s,RowCodec.typed s⟩),
   .saw (observe (ds := []) textHandle ⟨.string (toString s.base.counter.count),.string⟩)]
def inputFoot : List RawHandle := [handle 15 RowCodec.code,textHandle.val,countHandle.val]

theorem read_reference (s : State) :
    RunBody (graphOf schema (canonical s)) registry [] (readInputs (canonical s))
      (.ok (intendedInput s)) (inputDirect s) inputFoot := by
  change RunBody _ _ []
    (.read (⟨handle 15 RowCodec.code,rfl⟩ : TypedHandle RowCodec.code) fun domain =>
      .read textHandle fun text => .pure (pairVal domain text)) _ _ _
  unfold inputDirect inputFoot
  apply Ev.body_read_ok _ _ _ _ _ [handle 15 RowCodec.code] [textHandle.val,countHandle.val]
  · exact domain_source s
  · apply Ev.body_read_ok _ _ _ _ [] [textHandle.val,countHandle.val] []
    · exact text_source s
    · exact Ev.body_pure _

/-- Actual successful demand output equals the independently specified input;
    no premise assumes input equality. This applies to all modeled resource
    states using the admitted initial-layout table, including noninitial data. -/
theorem read_success_exact (s : State) (fuel : Nat) (value : Val [] inputCode)
    (direct : List DirectObs) (foot : List RawHandle) (remaining : Nat) (bound : remaining ≤ fuel)
    (done : evalBodyFuel (graphOf schema (canonical s)) registry fuel [] (readInputs (canonical s)) =
      .done (.ok value) direct foot remaining bound) : value = intendedInput s := by
  have actual := evalBodyFuel_sound _ _ fuel [] _ (.ok value) direct foot remaining bound done
  exact Outcome.ok.inj (body_functional _ _ [] _ actual (read_reference s)).1

theorem eval_render_exact (s : State) (fuel : Nat) (value : Val [] inputCode)
    (direct : List DirectObs) (foot : List RawHandle) (remaining : Nat) (bound : remaining ≤ fuel)
    (done : evalBodyFuel (graphOf schema (canonical s)) registry fuel [] (readInputs (canonical s)) =
      .done (.ok value) direct foot remaining bound) : render value = .ok (AuthoringCandidate.view s) := by
  rw [read_success_exact s fuel value direct foot remaining bound done]
  exact render_intended s

theorem binding_lookup (state : Canonical schema) (wf : (graphOf schema state).WF)
    (binding : Binding []) (member : binding ∈ state.table.bindings) :
    (graphOf schema state).lookup binding.handle = some (cellOf schema state.decoded binding) := by
  unfold Graph.lookup
  rw [ReactiveApp.find_key _ _ _ wf.1]
  · rfl
  · exact List.mem_map.mpr ⟨binding,member,rfl⟩

theorem base_member (state : Canonical schema)
    (valid : tableValid state.decoded state.table = true) (b : Binding [])
    (member : b ∈ (baseTable state.table.authority.graphEpoch).bindings) :
    b ∈ state.table.bindings := by
  simp only [tableValid,Bool.and_eq_true] at valid
  exact of_decide_eq_true (List.all_eq_true.mp valid.1.1.2 b member)

theorem domain_lookup (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) :
    (graphOf schema state).lookup (rootHandle state 15 RowCodec.code).val =
      some (.source (some (RowCodec.encode state.decoded))) := by
  have member : (⟨(rootHandle state 15 RowCodec.code).val,.source 23⟩ : Binding []) ∈ state.table.bindings := by
    apply base_member state valid
    simp [baseTable,extraBindings,rootHandle,ReactiveApp.baseTable]
  have found := binding_lookup state wf ⟨(rootHandle state 15 RowCodec.code).val,.source 23⟩ member
  simpa [cellOf,projection,schema,sources,source,rootHandle,rebaseHandle,handle] using found

theorem source_success (g : Graph []) (h : TypedHandle code) (term : Term)
    (lookup : g.lookup h.val = some (.source (some term)))
    (run : ValOf g registry stack h (.ok value) footprint) : value.val = term := by
  cases run with
  | val_source _ t _ _ found typed =>
    have eq := lookup.symm.trans found
    cases eq
    rfl
  | val_node _ _ _ _ _ _ _ found _ => simp [lookup] at found

theorem read_success_inv (g : Graph []) (h : TypedHandle code) (next : Val [] code → ReadM [] α)
    (run : RunBody g registry stack (.read h next) (.ok value) direct footprint) :
    ∃ readValue readFoot tailDirect tailFoot,
      ValOf g registry stack h (.ok readValue) readFoot ∧
      RunBody g registry stack (next readValue) (.ok value) tailDirect tailFoot := by
  cases run with
  | body_read_ok _ _ readValue _ tailDirect readFoot tailFoot read tail =>
    exact ⟨readValue,readFoot,tailDirect,tailFoot,read,tail⟩

theorem actual_input_domain (state : Canonical schema) (wf : (graphOf schema state).WF)
    (valid : tableValid state.decoded state.table = true) (value : Val [] inputCode)
    (direct footprint) (run : RunBody (graphOf schema state) registry [] (readInputs state)
      (.ok value) direct footprint) :
    ∃ text, value.val = .pair (RowCodec.encode state.decoded) (.string text) := by
  unfold readInputs at run
  obtain ⟨domain,_,_,_,read,run⟩ := read_success_inv _ _ _ run
  have same : domain = (⟨RowCodec.encode state.decoded,RowCodec.typed _⟩ : Val [] RowCodec.code) :=
    Subtype.ext (source_success _ _ _ (domain_lookup state wf valid) read)
  subst domain
  obtain ⟨text,_,_,_,_,run⟩ := read_success_inv _ _ _ run
  cases run
  rcases text with ⟨term,typed⟩
  cases typed with
  | string => exact ⟨_,rfl⟩

theorem render_domain_exact (state : Canonical schema) (value : Val [] inputCode)
    (input : ∃ text,value.val = .pair (RowCodec.encode state.decoded) (.string text))
    (tree : View Event AppSlice.Field) (rendered : render value = .ok tree) :
    tree = AuthoringCandidate.view state.decoded := by
  obtain ⟨text,eq⟩ := input
  by_cases same : text = toString state.decoded.base.counter.count
  · subst text
    have inputEq : value = intendedInput state.decoded := Subtype.ext eq
    rw [inputEq,render_intended] at rendered
    exact (Except.ok.inj rendered).symm
  · change text ≠ state.decoded.base.counter.count.repr at same
    simp [render,eq,decodeInput,RowCodec.roundtrip,ReactiveApp.render,pairVal,
      ReactiveApp.roundtrip,Bind.bind,Except.bind] at rendered
    simp only [ite_eq_right same] at rendered
    cases rendered

/-- All successful final reads, including reconciled/reloaded tables, yield
    exactly the legacy typed view before any route mapping. -/
theorem all_tables_render_exact (state : Canonical schema) (wf : SchemaWF schema state)
    (value : Val [] inputCode) (direct footprint)
    (run : RunBody (graphOf schema state) registry [] (readInputs state) (.ok value) direct footprint)
    (tree : View Event AppSlice.Field) (rendered : render value = .ok tree) :
    tree = AuthoringCandidate.view state.decoded :=
  render_domain_exact state value (actual_input_domain state wf.2.1 wf.1 value direct footprint run) tree rendered

theorem retained_tree_exact (state : Canonical schema) (depth budget step : Nat)
    (result : PreparedView viewPlan state budget)
    (done : prepareView viewPlan state depth budget step = .ok result) :
    result.view.tree = (AuthoringCandidate.view state.decoded).map RowRoutes.eventTerm Routes.fieldTerm := by
  have wf := prepareView_schema viewPlan state depth budget step result done
  obtain ⟨direct,footprint,tree,run,rendered,exactTree⟩ :=
    prepareView_sound viewPlan state depth budget step result done
  have same := all_tables_render_exact state wf result.input direct footprint run tree rendered
  rw [same] at exactTree
  exact exactTree

/-- Typed signal view computation before closed route mapping. -/
def renderViaSignals (state : Canonical schema) (depth budget : Nat) :
    Except ViewError (View Event AppSlice.Field) :=
  match runBody (fun stack h b => valAt (graphOf schema state) schema.registry depth stack h b)
      [] (readInputs state) budget with
  | .outOfFuel => .error .resource
  | .done (.fault _) _ _ _ _ => .error .schema
  | .done (.ok input) _ _ _ _ => render input

theorem all_tables_renderViaSignals_legacy (state : Canonical schema) (wf : SchemaWF schema state)
    (depth budget : Nat) (tree : View Event AppSlice.Field)
    (done : renderViaSignals state depth budget = .ok tree) :
    tree = AuthoringCandidate.view state.decoded := by
  unfold renderViaSignals at done
  split at done
  · contradiction
  · contradiction
  · rename_i input direct footprint remaining bound evaluated
    have run := staged_read_sound schema state depth budget (readInputs state)
      (.ok input) direct footprint remaining bound evaluated
    exact all_tables_render_exact state wf input direct footprint run tree done

theorem renderViaSignals_productive (s : State) :
    ∃ depth budget,renderViaSignals (canonical s) depth budget = .ok (AuthoringCandidate.view s) := by
  obtain ⟨fuel,remaining,bound,evaluated⟩ := evalBodyFuel_complete _ _ _ _ _ _ _ (read_reference s)
  refine ⟨fuel,fuel,?_⟩
  unfold evalBodyFuel at evaluated
  unfold renderViaSignals
  rw [evaluated]
  exact render_intended s

end ReactiveApp.Rows
