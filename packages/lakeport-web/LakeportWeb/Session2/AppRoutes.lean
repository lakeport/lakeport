import LakeportWeb.Session2.AppReport
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer

theorem retained_event_decode (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (term : Term)
    (member : .inl term ∈ routeTerms old.machine.replica.replica.committed.tree) :
    ∃ event, decodeEvent plan.view old.machine.domain.staged.canonical plan.view.eventCode term = .ok event := by
  apply AppAdapter.live_event_route companion old.machine.domain term
  rw [old.viewCoherent] at member
  exact member

theorem retained_field_decode (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (term : Term)
    (member : .inr term ∈ routeTerms old.machine.replica.replica.committed.tree) :
    ∃ field, decodeField plan.view old.machine.domain.staged.canonical plan.view.fieldCode term = .ok field := by
  apply AppAdapter.live_field_route companion old.machine.domain term
  rw [old.viewCoherent] at member
  exact member
end Lakeport.Web.Session2.App
