import LakeportWeb.Session2.Input
import LakeportWeb.Session2.Recovery
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

/-- The public envelope and phase gates mirror the actual Machine prepare gate.
    No callback occurs on these rejection branches. -/
def prepare (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) : Preparation spec :=
  match prior with
  | .pending pending => preparePending spec pending request
  | .ready old =>
      if old.machine.phase == .retired then .rejected (.transport .retired)
      else if request.epoch.toCore != old.machine.epoch then .rejected (.transport (.legacy .epoch))
      else if request.transportSeq != old.machine.nextTransportSeq then .rejected (.transport (.legacy .sequence))
      else if !request.payload.valid then .rejected (.transport (.legacy .malformed))
      else match request.payload with
        | .initialize => .rejected (.transport .wrongPhase)
        | .ack generation commit => prepareAck spec old request.transportSeq generation commit
        | .retire => prepareRetire spec old request.transportSeq
        | .recoverHostInvariant generation => prepareRecovery spec old request.transportSeq generation
        | .presentationFailed generation => preparePresentationFailed spec old request.transportSeq generation
        | .capture serial capturedGen kind compSeq text origin =>
            if idle : old.machine.phase = .idle then
              prepareCapture spec old request serial capturedGen kind compSeq text origin idle
            else .rejected (.transport .wrongPhase)
        | .elementCapture serial capturedGen event =>
            if idle : old.machine.phase = .idle then
              prepareElementCapture spec old request serial capturedGen event idle
            else .rejected (.transport .wrongPhase)
        | .named id bytes =>
            if idle : old.machine.phase = .idle then prepareNamed spec old idle request.transportSeq id bytes
            else .rejected (.transport .wrongPhase)
        | .drain =>
            if idle : old.machine.phase = .idle then prepareDrain spec old idle request.transportSeq
            else .rejected (.transport .wrongPhase)

def step (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request)
    (verdict : EncodeVerdict) : Delivery spec :=
  match verdict with
  | .preflight => .preflight prior
  | _ => deliver spec prior (prepare spec prior request) verdict

theorem step_preflight (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) :
    step spec prior request .preflight = .preflight prior := rfl
theorem step_preflight_exact (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) :
    let result := step spec prior request .preflight
    result.state = prior ∧ result.inputConsumed = false ∧ result.commands = [] := ⟨rfl,rfl,rfl⟩
end Lakeport.Web.Session2
