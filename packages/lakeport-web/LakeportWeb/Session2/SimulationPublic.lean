import LakeportWeb.Session2.SimulationCapture
import LakeportWeb.Session2.SimulationAck
import LakeportWeb.Session2.SimulationBoot
import LakeportWeb.Session2.SimulationRecovery
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem prepareReady_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (request : Request) :
    AllPrepared (Mirrors spec (.ready old) request) (prepare spec (.ready old) request) := by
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
        · let gate : EnvelopeGate old.machine request :=
            ⟨by simpa using live,by simpa using epoch,by simpa using sequence⟩
          cases payload : request.payload with
          | «initialize» => simp [payload,AllPrepared]
          | ack generation commit =>
              simpa only [payload] using prepareAck_mirror spec old request gate generation commit payload
          | retire =>
              simp only [payload]
              apply retired_mirror spec old request gate .retire
              · simp [retirePayload,payload]
              · rfl
          | recoverHostInvariant generation =>
              simpa only [payload] using prepareRecovery_mirror spec old request gate generation payload
          | presentationFailed generation =>
              simpa only [payload] using preparePresentationFailed_mirror spec old request gate generation payload
          | elementCapture serial capturedGen event =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareElementCapture_mirror spec old request gate serial capturedGen event idle
              · trivial
          | capture serial capturedGen kind compSeq text origin =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareCapture_mirror spec old request gate serial capturedGen kind compSeq text origin idle
              · trivial
          | named id bytes =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareNamed_mirror spec old request gate idle id bytes
              · trivial
          | drain =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareDrain_mirror spec old request gate idle
              · trivial

theorem prepare_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) :
    AllPrepared (Mirrors spec prior request) (prepare spec prior request) := by
  cases prior with
  | pending pending => exact preparePending_mirror spec pending request
  | ready old => exact prepareReady_mirror spec old request

theorem step_installed_mirror (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) :
    verdict = .ok ∧ Mirrors spec prior request candidate := by
  cases verdict with
  | preflight => contradiction
  | capacity publicNeed heldNeed =>
      cases prepared : prepare spec prior request <;> simp [step,deliver,prepared] at installed
  | resource reason =>
      cases prepared : prepare spec prior request <;> simp [step,deliver,prepared] at installed
  | fault =>
      cases prepared : prepare spec prior request <;> simp [step,deliver,prepared] at installed
  | ok =>
      cases prepared : prepare spec prior request with
      | rejected reason => simp [step,deliver,prepared] at installed
      | internalFault fault => simp [step,deliver,prepared] at installed
      | prepared next =>
          simp [step,deliver,prepared] at installed
          subst candidate
          exact ⟨rfl,by simpa [prepared,AllPrepared] using prepare_mirror spec prior request⟩

theorem step_rejected_prior (spec : Spec D Msg Meta Ref CE IE E F C) (prior returned : State spec)
    (request : Request) (verdict : EncodeVerdict) (reason : Reject Ref CE IE)
    (rejected : step spec prior request verdict = .rejected returned reason) : returned = prior := by
  cases verdict <;> cases preparation : prepare spec prior request <;>
    simp [step,deliver,preparation] at rejected <;> simp_all

theorem step_fault_prior (spec : Spec D Msg Meta Ref CE IE E F C) (prior returned : State spec)
    (request : Request) (verdict : EncodeVerdict) (fault : Fault CE)
    (failed : step spec prior request verdict = .internalFault returned fault) : returned = prior := by
  cases verdict <;> cases preparation : prepare spec prior request <;>
    simp [step,deliver,preparation] at failed <;> simp_all

theorem step_preflight_prior (spec : Spec D Msg Meta Ref CE IE E F C) (prior returned : State spec)
    (request : Request) (verdict : EncodeVerdict)
    (failed : step spec prior request verdict = .preflight returned) : returned = prior := by
  cases verdict <;> cases preparation : prepare spec prior request <;>
    simp [step,deliver,preparation] at failed <;> simp_all
end Lakeport.Web.Session2
