import LakeportWeb.Session2.RouteBridge
import LakeportWeb.Session2.AppCapture
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem route_press_kind (mounted : Mounted E F) (nodeId : NodeId) (kind : EventKind)
    (text : String) (term : E) (done : route mounted nodeId kind text = .ok (.press term)) : kind = .click := by
  unfold route at done
  cases found : findMounted? mounted nodeId with
  | none => simp [found] at done
  | some label =>
      simp only [found] at done
      cases node : label.2.2 <;> cases kind <;> simp [node,routeNode] at done ⊢
      all_goals repeat first | split at done | contradiction
      all_goals simp_all

theorem routeNode_member (node : TargetNode Term Term) (kind : EventKind)
    (text : String) (routed : Routed Term Term)
    (done : routeNode node kind text = .ok routed) :
    (match routed with | .press term => Sum.inl term | .edit term _ => Sum.inr term) ∈ nodeRoutes node := by
  cases node with
  | element props =>
    cases kind <;> simp only [routeNode] at done
    all_goals repeat first | split at done | contradiction
    all_goals try cases done
    all_goals simp_all [nodeRoutes, Lakeport.App.elementRouteTerms, List.mem_append]
    all_goals rename_i binding found
    all_goals have member := List.mem_of_find?_eq_some found
    all_goals simp_all [ViewApi.ElementBindings.find?, List.mem_map]
    all_goals exact Or.inl ⟨_, member, rfl⟩
  | _ =>
    cases kind <;> simp only [routeNode] at done
    all_goals repeat first | split at done | contradiction
    all_goals cases done <;> simp [nodeRoutes]

namespace App
open Lakeport.App Producer

theorem admitted_press_decode (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin) (term : Term)
    (source : CaptureOrigin _ old request serial capturedGen kind compSeq text origin (.press term)) :
    ∃ event, decodeEvent plan.view old.machine.domain.staged.canonical plan.view.eventCode term = .ok event := by
  obtain ⟨nodeId,admitted,resolved,accepted,routed⟩ := source
  have routeExact := admitCapture_route_sound old.machine.replica.replica.mounted old.machine.epoch old.machine.phase
    old.machine.replica.replica.lastValueWriteGen old.machine.generation old.machine.replica.replica.textRecords
    ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩ admitted (.press term) accepted routed
  have click := route_press_kind _ nodeId kind text term routeExact
  subst kind
  obtain ⟨segment,node,member,routedNode⟩ := route_press_lower_source old.machine.replica.replica.mounted
    old.machine.replica.replica.committed nodeId term text old.machine.replica.replica.projection routeExact
  exact retained_event_decode s plan companion mounted descriptor profile fuel mode old term
    (lower_route_member old.machine.replica.replica.committed.tree (.position 0)
      (segment,node) (.inl term) member (routeNode_member node .click text (.press term) routedNode))

theorem admitted_field_decode (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin) (term : Term)
    (source : CaptureOrigin _ old request serial capturedGen kind compSeq text origin (.edit term text)) :
    ∃ field, decodeField plan.view old.machine.domain.staged.canonical plan.view.fieldCode term = .ok field := by
  obtain ⟨nodeId,admitted,resolved,accepted,routed⟩ := source
  have routeExact := admitCapture_route_sound old.machine.replica.replica.mounted old.machine.epoch old.machine.phase
    old.machine.replica.replica.lastValueWriteGen old.machine.generation old.machine.replica.replica.textRecords
    ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩ admitted (.edit term text) accepted routed
  obtain ⟨segment,node,member,routedNode⟩ := route_edit_lower_source old.machine.replica.replica.mounted
    old.machine.replica.replica.committed nodeId kind term text old.machine.replica.replica.projection routeExact
  exact retained_field_decode s plan companion mounted descriptor profile fuel mode old term
    (lower_route_member old.machine.replica.replica.committed.tree (.position 0)
      (segment,node) (.inr term) member (routeNode_member node kind text (.edit term text) routedNode))
end App
end Lakeport.Web.Session2
