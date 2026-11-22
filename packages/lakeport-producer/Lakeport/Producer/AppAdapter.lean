import Lakeport.Producer.Neutral
import Lakeport.Producer
namespace Lakeport.Producer.AppAdapter
open App Signals
variable {s : Schema} {plan : RuntimePlan s}
structure Metadata where
  disposition : Disposition
  diagnostic : Option ExternalAbort
inductive Message where
  | named (id : Nat) (code : DataCode) (term : Term)
abbrev NeutralDecision (plan : RuntimePlan s) := ProducerNeutral.Decision (Aggregate plan) Term Metadata Refusal
abbrev NeutralPublication (plan : RuntimePlan s) := ProducerNeutral.Publication (Aggregate plan) Term Metadata Refusal

def adapt (old : Aggregate plan) : Outcome s plan old → NeutralDecision plan
  | .accepted p => .accepted p.prepared.state p.prepared.commands
      ⟨acceptedDisposition p.kind,p.diagnostic⟩ (p.kind == .external)
  | .consumedReject d => .consumedNoCommit ⟨.rejected,some d⟩
  | .notConsumed r => .notConsumed r

def inputRequest : ProducerNeutral.Input Term Term Message → Request
  | .event term payload => .event term payload
  | .edit term text => .edit term text
  | .message (.named id code term) => .named id code term

def readiness (old : Aggregate plan) : ProducerNeutral.Readiness :=
  match old.ready with
  | .acceptExternal => .acceptExternal
  | .drainObserver => .drainObserver
  | .halted => .halted

/-- A concrete instance using actual App preparation, without caller-supplied laws. -/
def interface (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan) :
    ProducerNeutral.Interface (Aggregate plan) Term Term Term Message Metadata Refusal where
  view := fun old => old.tree
  readiness := readiness
  prepare := fun old input fuel => adapt old (Producer.prepare s plan companion old (inputRequest input) fuel)
  drain := fun old fuel => adapt old (Producer.prepare s plan companion old .drain fuel)

def installedReport (r : ProducerNeutral.Installed (Aggregate plan) Term Metadata) : Report plan :=
  ⟨r.state,r.commands,r.metadata.disposition,r.metadata.diagnostic,r.inputConsumed⟩

theorem accepted_full_report (old : Aggregate plan) (p : Proposal s plan old) :
    ProducerNeutral.publish old true (adapt old (.accepted p)) = .installed
      ⟨(applyHost old true (.prepared p)).state,(applyHost old true (.prepared p)).commands,
       ⟨(applyHost old true (.prepared p)).disposition,(applyHost old true (.prepared p)).diagnostic⟩,
       (applyHost old true (.prepared p)).inputConsumed⟩ := rfl

theorem accepted_installed_report (old : Aggregate plan) (p : Proposal s plan old) :
    installedReport (⟨p.prepared.state,p.prepared.commands,⟨acceptedDisposition p.kind,p.diagnostic⟩,
      p.kind == .external⟩ : ProducerNeutral.Installed (Aggregate plan) Term Metadata) = applyHost old true (.prepared p) := rfl

theorem rejected_full_report (old : Aggregate plan) (d : ExternalAbort) :
    installedReport (⟨old,[],⟨.rejected,some d⟩,true⟩ : ProducerNeutral.Installed (Aggregate plan) Term Metadata) =
      applyHost old true (.rejected d) := rfl

theorem installed_correspondence (old : Aggregate plan) (d : Decision s plan old)
    (r : ProducerNeutral.Installed (Aggregate plan) Term Metadata)
    (installed : ProducerNeutral.publish old true (adapt old (classify d)) = .installed r) :
    installedReport r = applyHost old true d := by
  cases d with
  | prepared p => cases installed; rfl
  | rejected d => cases installed; rfl
  | deferred => contradiction
  | halted => contradiction

theorem refused_image (old : Aggregate plan) (r : Refusal) (deliver : Bool) :
    ProducerNeutral.publish old deliver (adapt old (.notConsumed r)) = .refused old r := rfl
theorem refused_conservation (old : Aggregate plan) (r : Refusal) (deliver : Bool) :
    let result := ProducerNeutral.publish old deliver (adapt old (.notConsumed r))
    result.state = old ∧ result.commands = [] ∧ result.inputConsumed = false := ⟨rfl,rfl,rfl⟩
theorem not_delivered_conservation (old : Aggregate plan) (o : Outcome s plan old) :
    (ProducerNeutral.publish old false (adapt old o)).state = old ∧
    (ProducerNeutral.publish old false (adapt old o)).commands = [] ∧
    (ProducerNeutral.publish old false (adapt old o)).inputConsumed = false := ProducerNeutral.unpublished_conservation old _
theorem admin_commit (old : Aggregate plan) (p : Proposal s plan old)
    (h : p.kind = .adminConsumed ∨ p.kind = .skipped) :
    let result := ProducerNeutral.publish old true (adapt old (.accepted p))
    result.state.commitId.value = old.commitId.value + 1 ∧ result.commands = [] ∧ result.inputConsumed = false := by
  have admin := administrative_preserved old p h
  exact ⟨p.commitStep,admin.1,admin.2.1⟩
theorem view_image (companion : Companion s plan) (old : Aggregate plan) :
    (interface s plan companion).view old = old.tree := rfl
theorem readiness_image (companion : Companion s plan) (old : Aggregate plan) :
    (interface s plan companion).readiness old = readiness old := rfl
theorem prepare_image (companion : Companion s plan) (old : Aggregate plan)
    (input : ProducerNeutral.Input Term Term Message) (fuel : Nat) :
    (interface s plan companion).prepare old input fuel =
      adapt old (Producer.prepare s plan companion old (inputRequest input) fuel) := rfl
theorem drain_image (companion : Companion s plan) (old : Aggregate plan) (fuel : Nat) :
    (interface s plan companion).drain old fuel = adapt old (Producer.prepare s plan companion old .drain fuel) := rfl
theorem live_event_route (companion : Companion s plan) (old : Aggregate plan) (term : Term)
    (member : .inl term ∈ routeTerms ((interface s plan companion).view old).tree) :
    ∃ event, decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .ok event :=
  live_event_decode old term member
theorem live_field_route (companion : Companion s plan) (old : Aggregate plan) (term : Term)
    (member : .inr term ∈ routeTerms ((interface s plan companion).view old).tree) :
    ∃ field, decodeField plan.view old.staged.canonical plan.view.fieldCode term = .ok field :=
  live_field_decode old term member
theorem installed_readiness (old : Aggregate plan) (d : Decision s plan old)
    (r : ProducerNeutral.Installed (Aggregate plan) Term Metadata)
    (installed : ProducerNeutral.publish old true (adapt old (classify d)) = .installed r) :
    (installedReport r).ready = (applyHost old true d).ready :=
  congrArg Report.ready (installed_correspondence old d r installed)
theorem accepted_queue_progress (old : Aggregate plan) (p : Proposal s plan old) (queued : p.kind ≠ .external) :
    queueRank s (ProducerNeutral.publish old true (adapt old (.accepted p))).state < queueRank s old :=
  p.queueProgress queued
theorem consumed_rejection_image (old : Aggregate plan) (d : ExternalAbort) :
    ProducerNeutral.publish old true (adapt old (.consumedReject d)) =
      .installed ⟨old,[],⟨.rejected,some d⟩,true⟩ ∧
    ProducerNeutral.publish old false (adapt old (.consumedReject d)) = .notDelivered old := ⟨rfl,rfl⟩
theorem inputRequest_event_exact (term : Term) (payload : ViewApi.ElementEvent) :
    inputRequest (.event term payload) = .event term payload := rfl
theorem inputRequest_never_unsupported (input : ProducerNeutral.Input Term Term Message) :
    inputRequest input ≠ .unsupportedEvent := by
  cases input with
  | event term payload => intro h; cases h
  | edit term text => intro h; cases h
  | message m => cases m; intro h; cases h
theorem all_event_kinds_dispatched (companion : Companion s plan) (old : Aggregate plan)
    (term : Term) (k : ViewApi.ElementEventKind) (d : ViewApi.ElementEventData k)
    (e : s.Event) (fuel : Nat) (ready : old.ready = .acceptExternal)
    (decoded : decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .ok e) :
    (interface s plan companion).prepare old (.event term ⟨k, d⟩) fuel =
      adapt old (classify (prepareExternal s plan old (companion.event e ⟨k, d⟩) fuel)) := by
  simp [interface, inputRequest, event_payload_image companion old term ⟨k, d⟩ e fuel ready decoded]
end Lakeport.Producer.AppAdapter
