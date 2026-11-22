import LakeportWeb.Session2.AdmittedLiveness
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem route_edit_text (mounted : Mounted E F) (nodeId : NodeId) (kind : EventKind)
    (text value : String) (field : F) (done : route mounted nodeId kind text = .ok (.edit field value)) : value = text := by
  unfold route at done
  cases found : findMounted? mounted nodeId with
  | none => simp [found] at done
  | some label =>
      simp only [found] at done
      cases node : label.2.2 <;> cases kind <;> simp [node,routeNode] at done
      all_goals repeat first | split at done | contradiction
      all_goals simp_all

namespace App
open Lakeport.App Producer
variable {s : Schema} {plan : RuntimePlan s}

def RoutedDecode (old : Aggregate plan) : Routed Term Term → Prop
  | .press term => ∃ event, decodeEvent plan.view old.staged.canonical plan.view.eventCode term = .ok event
  | .edit term _ => ∃ field, decodeField plan.view old.staged.canonical plan.view.fieldCode term = .ok field

theorem admitted_routed_decode (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode)) (request : Request)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (routed : Routed Term Term) (source : CaptureOrigin _ old request serial capturedGen kind compSeq text origin routed) :
    RoutedDecode old.machine.domain routed := by
  cases routed with
  | press term =>
      exact admitted_press_decode s plan companion mounted descriptor profile fuel mode old request
        serial capturedGen kind compSeq text origin term source
  | edit term value =>
      obtain ⟨nodeId,admitted,resolved,accepted,routed⟩ := source
      have routeExact := admitCapture_route_sound old.machine.replica.replica.mounted old.machine.epoch old.machine.phase
        old.machine.replica.replica.lastValueWriteGen old.machine.generation old.machine.replica.replica.textRecords
        ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩ admitted (.edit term value) accepted routed
      have valueExact := route_edit_text _ nodeId kind text value term routeExact
      subst value
      exact admitted_field_decode s plan companion mounted descriptor profile fuel mode old request
        serial capturedGen kind compSeq text origin term ⟨nodeId,admitted,resolved,accepted,routed⟩

/-- Exported capture gate: observation image or an actual admitted, decodable
    retained route and full actual App report. No route validity premise. -/
theorem capture_step_live_report (s : Schema) (plan : RuntimePlan s) (companion : Companion s plan)
    (mounted : CommandBytes.Mounted s) (descriptor : Bytes) (profile : Profile) (fuel : Nat) (mode : Mode)
    (old : Ready (specification s plan companion mounted descriptor profile fuel mode))
    (request : Request) (verdict : EncodeVerdict)
    (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat) (text : String) (origin : Origin)
    (payload : request.payload = .capture serial capturedGen kind compSeq text origin)
    (candidate : Prepared (specification s plan companion mounted descriptor profile fuel mode))
    (installed : step (specification s plan companion mounted descriptor profile fuel mode) (.ready old) request verdict = .installed candidate) :
    CaptureObservation _ old candidate ∨ ∃ routed,
      CaptureOrigin _ old request serial capturedGen kind compSeq text origin routed ∧
      RoutedDecode old.machine.domain routed ∧
      installedReport _ candidate = outcomeReport old.machine.domain
        (Producer.prepare s plan companion old.machine.domain (AppAdapter.inputRequest (routedInput routed)) fuel) := by
  rcases capture_step_full_report s plan companion mounted descriptor profile fuel mode old request verdict
      serial capturedGen kind compSeq text origin payload candidate installed with observation | ⟨routed,source,report⟩
  · exact Or.inl observation
  · exact Or.inr ⟨routed,source,admitted_routed_decode s plan companion mounted descriptor profile fuel mode old request
      serial capturedGen kind compSeq text origin routed source,report⟩
end App
end Lakeport.Web.Session2
