import LakeportSession.Supervisor.DriverCommitSites
import LakeportSession.Supervisor.DriverDispatchProofs
import LakeportSession.Supervisor.DriverCopyInvariant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open CopySafety

theorem go_ids_commit_member (broker : Broker) (actions : List Action) (id : OriginId)
    (member : id ∈ goIds broker actions) : Action.commitBegin id ∈ actions := by
  induction actions generalizing broker with
  | nil => simp [goIds] at member
  | cons action rest ih =>
    simp only [goIds, List.mem_append] at member
    rcases member with head | tail
    · cases found : (LakeportSession.step broker action).go with
      | none => simp [found] at head
      | some go =>
        have same : go.origin = id := by
          simp only [found, Option.toList_some, List.map_cons, List.map_nil, List.mem_singleton] at head
          exact head.symm
        have actionEq := broker_go_action broker action go found
        rw [same] at actionEq
        exact List.mem_cons.mpr (Or.inl actionEq.symm)
    · exact List.mem_cons.mpr (Or.inr (ih _ tail))

theorem event_go_payload (s : State) (event : Event) (go : Go) (nonce : Nat)
    (valid : CopyMatches s.core)
    (emitted : Directive.dispatchGo go nonce ∈ (eventStep s event).directives) :
    ∃ copy, event = .external (.copied copy) ∧ go.origin = copy.origin ∧
      nonce = copy.token.nonce ∧ s.core.copying = some copy ∧
      copy.token.binding = s.core.binding ∧
      lookup s.core.broker go.origin = some copy.payload := by
  have ids : go.origin ∈ dispatchIds (eventStep s event).directives := by
    exact List.mem_filterMap.mpr ⟨.dispatchGo go nonce, emitted, rfl⟩
  rw [event_go_matches s event] at ids
  obtain ⟨copy, eventEq⟩ := event_commit_message s event go.origin
    (go_ids_commit_member _ _ _ ids)
  subst event
  change Directive.dispatchGo go nonce ∈ (Supervisor.step s.core (.copied copy)).directives at emitted
  obtain ⟨confirmed, messageEq, originEq, nonceEq, stored, bindingEq, payloadEq⟩ :=
    step_go_payload s.core (.copied copy) go nonce valid emitted
  cases messageEq
  exact ⟨copy,rfl,originEq,nonceEq,stored,bindingEq,payloadEq⟩
/-- Logical envelope/payload provenance; physical copy truth remains a port obligation. -/
theorem boot_event_go_payload (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (event : Event) (go : Go) (nonce : Nat)
    (emitted : Directive.dispatchGo go nonce ∈ (eventStep (trace initial events) event).directives) :
    ∃ copy, event = .external (.copied copy) ∧ go.origin = copy.origin ∧
      nonce = copy.token.nonce ∧ (trace initial events).core.copying = some copy ∧
      copy.token.binding = (trace initial events).core.binding ∧
      lookup (trace initial events).core.broker go.origin = some copy.payload :=
  event_go_payload _ event go nonce
    (boot_trace_copy_matches binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted
end LakeportSession.Supervisor.Driver
