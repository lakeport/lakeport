import Interface

namespace AuthoringCandidate
open AuthoringTrial

def initial : State := ⟨AppSlice.initial, 0, [], []⟩

def rowView (s : State) (row : ViewApi.KeyedList.Row) : ViewApi.View Event AppSlice.Field :=
  .group [.text row.label,
    .element { content := .button, label := "Remove", enabled := true, bindings := .ofList [⟨.click, ⟨s.base.epoch, .remove row.key⟩⟩] } [(.position 0, .text "Remove")],
    .element { content := .button, label := "Request", enabled := true, bindings := .ofList [⟨.click, ⟨s.base.epoch, .request row.key⟩⟩] } [(.position 0, .text "Request")]]

def view (s : State) : ViewApi.View Event AppSlice.Field :=
  .group [
    (AppSlice.view s.base).map (fun e => ⟨e.epoch, .base e.action⟩) id,
    .element { content := .button, label := "Add item", enabled := true, bindings := .ofList [⟨.click, ⟨s.base.epoch, .add "New"⟩⟩] } [(.position 0, .text "Add item")],
    .group [.element {} (s.base.rows.map fun row =>
      (.keyed (ViewApi.KeyedList.identity (AppSlice.listState s.base) row), rowView s row))]]

def checkedView (s : State) : Option (ViewApi.CheckedView Event AppSlice.Field) :=
  if h : (view s).valid = true then some ⟨view s, h⟩ else none

def reject (s : State) (error : Error) : Output := ⟨s, [], some error⟩

def publish (old next : State) (commands : List Command) : Output :=
  Lakeport.publishChecked view .viewInvalid old (.ok ⟨next, commands⟩)

def clean (s : State) (key : Nat) : State :=
  {s with
    pending := s.pending.filter (fun t => t.key != key)
    answers := s.answers.filter (fun a => a.1 != key)}

def baseAction (s : State) (action : AppSlice.Action) : Output :=
  let out := AppSlice.hostStep s.base ⟨s.base.epoch, action⟩
  match out.rejected with
  | some error => reject s (.base error)
  | none =>
    let next := {s with base := out.state}
    let next := match action with
      | .reload _ => {next with pending := [], answers := []}
      | .rows (.remove key) => clean next key
      | _ => next
    publish s next (out.commands.map Command.base)

def removeRow (s : State) (key : Nat) : Output :=
  if s.base.rows.any (fun row => row.key == key) then
    baseAction s (.rows (.remove key))
  else reject s .missingRow

def step (s : State) (e : Event) : Output :=
  if e.epoch ≠ s.base.epoch then reject s (.base .staleEpoch)
  else match e.action with
  | .base (.rows (.remove key)) => removeRow s key
  | .base action => baseAction s action
  | .add label => baseAction s (.rows (.append s.base.nextKey label))
  | .remove key => removeRow s key
  | .request key =>
    match s.base.rows.find? (fun row => row.key == key) with
    | none => reject s .missingRow
    | some row =>
      let serial := s.serial + 1
      let ticket : RowTicket := ⟨s.base.epoch, key, serial⟩
      let next := {clean s key with
        serial := serial
        pending := (s.pending.filter (fun t => t.key != key)) ++ [ticket]}
      publish s next [.fetch ticket row.label]
  | .reply ticket value =>
    if ticket.epoch = s.base.epoch ∧ ticket ∈ s.pending ∧
        s.base.rows.any (fun row => row.key == ticket.key) = true then
      let next := {s with
        pending := s.pending.filter (fun t => t != ticket),
        answers := (s.answers.filter (fun a => a.1 != ticket.key)) ++ [(ticket.key, value)]}
      publish s next []
    else reject s .staleReply

-- The envelope guard precedes even missing-row validation.
example : (step initial ⟨⟨7, 0, 1⟩, .remove 999⟩).rejected = some (.base .staleEpoch) := by decide
end AuthoringCandidate
