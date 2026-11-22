import LakeportWeb.Session2.AppOffsetBoot
import LakeportWeb.Session2.Trace
namespace Lakeport.Web.Session2.App
open Lakeport.App Producer Signals DataCodec Host Host.Protocol Host.Renderer
section
variable {s : Schema} {plan : RuntimePlan s} {companion : Companion s plan}
  {mounted : CommandBytes.Mounted s} {descriptor : Bytes} {profile : Profile} {fuel : Nat} {mode : Mode}
local notation "configured" => specification s plan companion mounted descriptor profile fuel mode

theorem ready_offset_all (old : Ready configured) (offset : Offset configured old) (request : Request) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepare configured (.ready old) request) := by
  dsimp only [prepare]
  split
  · trivial
  · rename_i live
    split
    · trivial
    · rename_i epoch
      split
      · trivial
      · rename_i sequence
        split
        · trivial
        · cases payload : request.payload with
          | «initialize» => simp [payload,AllPrepared]
          | ack generation commit =>
              simpa only [payload] using ack_offset_all old offset request.transportSeq generation commit
          | retire =>
              simp only [payload]
              exact retire_offset_all old offset request.transportSeq
          | recoverHostInvariant generation =>
              simpa only [payload] using recovery_offset_all old offset request.transportSeq generation
          | presentationFailed generation =>
              simpa only [payload] using presentationFailed_offset_all old offset request.transportSeq generation
          | elementCapture serial capturedGen event =>
              simp only [payload]
              split
              · rename_i idle
                exact elementCapture_offset_all old offset request serial capturedGen event idle
              · trivial
          | capture serial capturedGen kind compSeq text origin =>
              simp only [payload]
              split
              · rename_i idle
                exact capture_offset_all old offset request serial capturedGen kind compSeq text origin idle
              · trivial
          | named id bytes =>
              simp only [payload]
              split
              · rename_i idle
                exact named_offset_all old offset idle request.transportSeq id bytes
              · trivial
          | drain =>
              simp only [payload]
              split
              · rename_i idle
                exact drain_offset_all old offset idle request.transportSeq
              · trivial


def StateOffset : State configured → Prop
  | .pending _ => True
  | .ready old => Offset configured old

theorem prepare_offset_all (prior : State configured) (offset : StateOffset prior) (request : Request) :
    AllPrepared (fun candidate => Offset configured candidate.next) (prepare configured prior request) := by
  cases prior with
  | pending pending => exact pending_offset_all pending request
  | ready old => exact ready_offset_all old offset request

theorem step_offset (prior : State configured) (offset : StateOffset prior)
    (request : Request) (verdict : EncodeVerdict) :
    StateOffset (step configured prior request verdict).state := by
  cases actual : step configured prior request verdict with
  | installed candidate =>
      have prepared := step_installed_preparation configured prior request verdict candidate actual
      have preserved := prepare_offset_all prior offset request
      simpa [prepared,AllPrepared,StateOffset,Delivery.state] using preserved
  | preflight returned =>
      have same := step_preflight_prior configured prior returned request verdict actual
      subst returned
      exact offset
  | rejected returned reason =>
      have same := step_rejected_prior configured prior returned request verdict reason actual
      subst returned
      exact offset
  | internalFault returned fault =>
      have same := step_fault_prior configured prior returned request verdict fault actual
      subst returned
      exact offset

/-- The mounted genesis is chosen by actual Pending initialization. Every actual
    invocation/verdict, including all stutters and recovery, preserves its offset. -/
theorem runCalls_offset (initial : State configured) (offset : StateOffset initial)
    (position : Nat) (calls : List Invocation) :
    StateOffset (runCalls configured initial position calls).1 := by
  induction calls generalizing initial position with
  | nil => exact offset
  | cons call rest ih =>
      exact ih (step configured initial call.request call.verdict).state
        (step_offset initial offset call.request call.verdict) (position+1)

theorem pending_trace_offset (pending : Pending configured) (calls : List Invocation) :
    StateOffset (runCalls configured (.pending pending) 0 calls).1 :=
  runCalls_offset (.pending pending) True.intro 0 calls
end
end Lakeport.Web.Session2.App
