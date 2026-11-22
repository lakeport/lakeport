import RouteCodec
namespace ReactiveApp
open Lakeport Lakeport.App Lakeport.Signals ViewApi

def rootHandle (state : Canonical schema) (index : Nat) (code : DataCode) : TypedHandle code :=
  ⟨rebaseHandle state.table.authority.graphEpoch (handle index code), rfl⟩
def pairVal (a : Val [] ca) (b : Val [] cb) : Val [] (.prod ca cb) :=
  ⟨.pair a.val b.val, .pair a.property b.property⟩
def inputCode : DataCode := .prod domainCode .string

/-- Every domain projection is demanded from the staged graph. The final string
    is separately demanded from the actual named derived node. -/
def readInputs (state : Canonical schema) : ReadM [] (Val [] inputCode) :=
  .read (rootHandle state 0 .nat) fun count =>
  .read (rootHandle state 1 .string) fun draft =>
  .read (rootHandle state 2 (.option .string)) fun submitted =>
  .read (rootHandle state 3 (.list (.prod .nat .string))) fun rows =>
  .read (rootHandle state 4 .nat) fun nextKey =>
  .read (rootHandle state 7 .nat) fun owner =>
  .read (rootHandle state 8 .nat) fun lifetime =>
  .read (rootHandle state 9 .nat) fun reload =>
  .read (rootHandle state 10 .nat) fun serial =>
  .read (rootHandle state 5 .bool) fun pending =>
  .read (rootHandle state 6 (.option .nat)) fun answer =>
  .read (rootHandle state 11 .string) fun text =>
  .pure (pairVal (pairVal count (pairVal draft (pairVal submitted (pairVal rows
    (pairVal nextKey (pairVal owner (pairVal lifetime (pairVal reload
      (pairVal serial (pairVal pending answer)))))))))) text)

def stringValue (value : Val [] .string) : String := by
  rcases value with ⟨term, typed⟩
  cases term
  case string s => exact s
  all_goals exact False.elim (by cases typed)

/-- Render inputs are the graph-produced closed data. Invalid canonical data or
    a derived/source disagreement rejects the candidate. -/
def render (input : Val [] inputCode) : Except ViewError (View AppSlice.Event AppSlice.Field) :=
  match input.val with
  | .pair domain (.string text) =>
    match decode domain with
    | none => .error .schema
    | some s =>
      if text = toString s.counter.count then
        .ok (.group [
          .group [.text text, .element { content := .button, label := "Increment", enabled := s.counter.count < 10, bindings := .ofList [⟨.click, ⟨s.epoch, .counter .increment⟩⟩] } [(.position 0, .text "Increment")]],
          (Form.view s.form).map (fun e => ⟨s.epoch, .form e⟩) (fun f => ⟨s.epoch, f⟩),
          (KeyedList.view (AppSlice.listState s)).map (fun e => ⟨s.epoch, .rows e⟩) Empty.elim,
          .element { content := .button, label := "Search", enabled := true, bindings := .ofList [⟨.click, ⟨s.epoch, .request⟩⟩] } [(.position 0, .text "Search")],
          .text (if s.pending then "Pending" else toString s.answer)])
      else .error .schema
  | _ => .error .schema

def intendedInput (s : AppSlice.State) : Val [] inputCode :=
  pairVal ⟨encode s, encode_typed s⟩ ⟨.string (toString s.counter.count), .string⟩

theorem render_intended (s : AppSlice.State) : render (intendedInput s) = .ok (AppSlice.view s) := by
  simp [render, intendedInput, pairVal, roundtrip, AppSlice.view, Counter.view, View.map, View.group, ElementProps.map, ElementContent.map, ElementBindings.mapHandlers, ElementBindings.ofList]

def viewPlan : ViewPlan schema where
  Field := AppSlice.Field
  eventCode := Routes.eventCode
  eventRepr := Routes.eventRepr
  fieldCode := Routes.fieldCode
  fieldRepr := Routes.fieldRepr
  inputCode := inputCode
  readInputs := readInputs
  render := render
  eventCurrent := fun state event => decide (event.epoch = state.decoded.epoch)
  fieldCurrent := fun state field => decide (field.epoch = state.decoded.epoch)

theorem render_canonical (s : AppSlice.State) :
    viewPlan.render (intendedInput s) = .ok (AppSlice.view s) := render_intended s

theorem retained_tree_exact (s : AppSlice.State) (state : Canonical schema)
    (depth budget step : Nat) (result : PreparedView viewPlan state budget)
    (done : prepareView viewPlan state depth budget step = .ok result)
    (inputs : result.input = intendedInput s) :
    result.view.tree = (AppSlice.view s).map Routes.eventTerm Routes.fieldTerm := by
  obtain ⟨_, _, tree, _, rendered, exactTree⟩ := prepareView_sound viewPlan state depth budget step result done
  rw [inputs, render_canonical] at rendered
  cases rendered
  exact exactTree


theorem render_decode_reject (input : Val [] inputCode) (domain : Term) (text : String)
    (shape : input.val = .pair domain (.string text)) (bad : decode domain = none) :
    render input = .error .schema := by
  simp [render,shape,bad]

theorem viewPlan_stale_event (state : Canonical schema) (event : AppSlice.Event)
    (stale : event.epoch ≠ state.decoded.epoch) :
    decodeEvent viewPlan state Routes.eventCode (Routes.eventTerm event) = .error .stale := by
  exact Routes.stale_event_denied state.decoded event stale
end ReactiveApp
