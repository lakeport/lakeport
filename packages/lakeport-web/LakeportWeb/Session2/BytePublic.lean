import LakeportWeb.Session2.ByteRecovery
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

theorem prepareReady_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec) (request : Request) :
    AllPrepared (ByteSafe spec (.ready old)) (prepare spec (.ready old) request) := by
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
              simpa only [payload] using prepareAck_bytes spec old request gate generation commit payload
          | retire =>
              simp only [payload]
              exact prepareRetire_bytes spec old request.transportSeq
          | recoverHostInvariant generation =>
              simpa only [payload] using prepareRecovery_bytes spec old request.transportSeq generation
          | presentationFailed generation =>
              simpa only [payload] using preparePresentationFailed_bytes spec old request.transportSeq generation
          | elementCapture serial capturedGen event =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareElementCapture_bytes spec old request gate serial capturedGen event idle
              · trivial
          | capture serial capturedGen kind compSeq text origin =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareCapture_bytes spec old request gate serial capturedGen kind compSeq text origin idle
              · trivial
          | named id bytes =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareNamed_bytes spec old request gate idle id bytes
              · trivial
          | drain =>
              simp only [payload]
              split
              · rename_i idle
                exact prepareDrain_bytes spec old request gate idle
              · trivial

theorem prepare_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) :
    AllPrepared (ByteSafe spec prior) (prepare spec prior request) := by
  cases prior with
  | pending pending => exact preparePending_bytes spec pending request
  | ready old => exact prepareReady_bytes spec old request

theorem step_installed_bytes (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec)
    (request : Request) (verdict : EncodeVerdict) (candidate : Prepared spec)
    (installed : step spec prior request verdict = .installed candidate) :
    verdict = .ok ∧ ByteSafe spec prior candidate := by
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
          exact ⟨rfl,by simpa [prepared,AllPrepared] using prepare_bytes spec prior request⟩

end Lakeport.Web.Session2
