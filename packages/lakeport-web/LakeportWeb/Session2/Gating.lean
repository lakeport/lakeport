import LakeportWeb.Session2.Sequence
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals

def producerPayload : Payload → Bool
  | .capture .. | .elementCapture .. | .named .. | .drain => true
  | _ => false

/-- Public producer-bearing requests resolve to a constant refusal before any
    callback when the actual machine is not Idle. Envelope errors may win first. -/
theorem nonidle_input_rejected (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (notIdle : old.machine.phase ≠ .idle)
    (input : producerPayload request.payload = true) :
    ∃ reason, prepare spec (.ready old) request = .rejected reason := by
  dsimp only [prepare]
  split
  · exact ⟨_,rfl⟩
  · split
    · exact ⟨_,rfl⟩
    · split
      · exact ⟨_,rfl⟩
      · split
        · exact ⟨_,rfl⟩
        · cases payload : request.payload <;> simp_all [producerPayload]

theorem nonidle_input_conservation (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (notIdle : old.machine.phase ≠ .idle)
    (input : producerPayload request.payload = true) (verdict : EncodeVerdict) :
    (step spec (.ready old) request verdict).state = .ready old ∧
    (step spec (.ready old) request verdict).commands = [] ∧
    (step spec (.ready old) request verdict).inputConsumed = false := by
  obtain ⟨reason,refused⟩ := nonidle_input_rejected spec old request notIdle input
  cases verdict <;> simp [step,deliver,refused,Delivery.state,Delivery.commands,Delivery.inputConsumed]
end Lakeport.Web.Session2
