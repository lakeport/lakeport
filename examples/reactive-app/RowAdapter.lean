import Candidate
import AppValidity
namespace ReactiveApp.RowAdapter
open AuthoringTrial
abbrev Prepared := Lakeport.Prepared State Command

/-- Pure inner validation preserves the legacy base-action failure ordering.
    Neither this function nor prepare publishes or releases a command. -/
def basePrepare (s : State) (action : AppSlice.Action) : Except Error Prepared :=
  match AppSlice.prepare s.base ⟨s.base.epoch, action⟩ with
  | .error error => .error (.base error)
  | .ok p =>
    let next := {s with base := p.state}
    let next := match action with
      | .reload _ => {next with pending := [], answers := []}
      | .rows (.remove key) => AuthoringCandidate.clean next key
      | _ => next
    .ok ⟨next, p.commands.map Command.base⟩

def removePrepare (s : State) (key : Nat) : Except Error Prepared :=
  if s.base.rows.any (fun row => row.key == key) then
    basePrepare s (.rows (.remove key)) else .error .missingRow

def prepare (s : State) (e : Event) : Except Error Prepared :=
  if e.epoch ≠ s.base.epoch then .error (.base .staleEpoch)
  else match e.action with
  | .base (.rows (.remove key)) => removePrepare s key
  | .base action => basePrepare s action
  | .add label => basePrepare s (.rows (.append s.base.nextKey label))
  | .remove key => removePrepare s key
  | .request key =>
    match s.base.rows.find? (fun row => row.key == key) with
    | none => .error .missingRow
    | some row =>
      let serial := s.serial + 1
      let ticket : RowTicket := ⟨s.base.epoch, key, serial⟩
      let next := {AuthoringCandidate.clean s key with
        serial := serial
        pending := (s.pending.filter (fun t => t.key != key)) ++ [ticket]}
      .ok ⟨next, [.fetch ticket row.label]⟩
  | .reply ticket value =>
    if ticket.epoch = s.base.epoch ∧ ticket ∈ s.pending ∧
        s.base.rows.any (fun row => row.key == ticket.key) = true then
      let next := {s with
        pending := s.pending.filter (fun t => t != ticket)
        answers := (s.answers.filter (fun a => a.1 != ticket.key)) ++ [(ticket.key, value)]}
      .ok ⟨next, []⟩
    else .error .staleReply

def publish (s : State) (p : Except Error Prepared) : Output :=
  Lakeport.publishChecked AuthoringCandidate.view .viewInvalid s p

theorem base_correspondence (s : State) (action : AppSlice.Action) :
    publish s (basePrepare s action) = AuthoringCandidate.baseAction s action := by
  unfold basePrepare AuthoringCandidate.baseAction AppSlice.hostStep
  cases h : AppSlice.prepare s.base ⟨s.base.epoch, action⟩ with
  | error error => rfl
  | ok p =>
    simp [Lakeport.publishChecked, app_view_valid, publish, AuthoringCandidate.publish] <;> rfl

theorem remove_correspondence (s : State) (key : Nat) :
    publish s (removePrepare s key) = AuthoringCandidate.removeRow s key := by
  unfold removePrepare AuthoringCandidate.removeRow
  split
  · exact base_correspondence s _
  · rfl

theorem correspondence (s : State) (e : Event) :
    publish s (prepare s e) = AuthoringCandidate.step s e := by
  unfold prepare AuthoringCandidate.step
  split
  · rfl
  · cases e.action with
    | base action =>
      cases action with
      | rows action => cases action <;> first | exact remove_correspondence s _ | exact base_correspondence s _
      | counter action => exact base_correspondence s _
      | form action => exact base_correspondence s _
      | request => exact base_correspondence s _
      | reply ticket value => exact base_correspondence s _
      | reload schema => exact base_correspondence s _
    | add label => exact base_correspondence s _
    | remove key => exact remove_correspondence s _
    | request key =>
      simp only
      cases found : s.base.rows.find? (fun row => row.key == key) <;> simp [found, publish, AuthoringCandidate.publish, AuthoringCandidate.reject, Lakeport.publishChecked]
    | reply ticket value => simp only; split <;> simp_all [publish, AuthoringCandidate.publish, AuthoringCandidate.reject, Lakeport.publishChecked]
end ReactiveApp.RowAdapter
