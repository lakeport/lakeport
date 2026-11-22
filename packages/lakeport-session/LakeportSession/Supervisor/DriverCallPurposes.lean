import LakeportSession.Supervisor.DriverCallRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof-only classification of actual call outputs, with no scheduling authority. -/
def CallPurpose (result : Supervisor.Result) (purpose : Purpose) : Prop :=
  ∀ token, .call token ∈ result.directives → token.purpose = purpose

theorem publish_call_purpose (s : State) (raw : Supervisor.Result) (nonce : Nat) (purpose : Purpose)
    (classified : CallPurpose raw purpose) (token : Token)
    (emitted : .call token ∈ (publish s raw nonce).directives) : token.purpose = purpose := by
  exact classified token (finish_authority_source s.core raw nonce (.call token) token.binding emitted rfl)

theorem input_call_purpose (s : Supervisor.State) (binding : Binding) (bytes : ByteArray) (grant : Grant) :
    CallPurpose (Supervisor.prepare s (.input binding bytes grant)) .input := by
  intro token emitted
  rw [(input_call_source s binding bytes grant token emitted).1]
  rfl

theorem observer_call_purpose (s : Supervisor.State) (binding : Binding) (grant : Grant) :
    CallPurpose (Supervisor.prepare s (.drainObserver binding grant)) .drainObserver := by
  intro token emitted
  rw [(observer_call_source s binding grant token emitted).1]
  rfl

theorem ack_call_purpose (s : Supervisor.State) (pub : Publication) : CallPurpose (ackCore s pub) .presentationAck := by
  intro token emitted
  rw [(ack_call_source s pub token emitted).1]
  rfl

theorem remount_call_purpose (s : Supervisor.State) (pub : Publication) : CallPurpose (presentationFailedCore s pub) .remount := by
  intro token emitted
  rw [(remount_call_source s pub token emitted).1]
  rfl

theorem offer_call_purpose (s : Supervisor.State) (candidate : Candidate) : CallPurpose (offerCore s candidate) .load := by
  intro token emitted
  rcases offer_core_cases s candidate with rejected | accepted
  · obtain ⟨error,_,equal⟩ := rejected
    rw [equal] at emitted
    cases emitted
  · rw [accepted.1] at emitted
    have equal : token = ⟨{s.binding with instanceId := candidate.instanceId},s.nextNonce,.load⟩ := by
      simpa only [offeredResult,ok,List.mem_singleton,Directive.call.injEq] using emitted
    rw [equal]

theorem checkpoint_call_purpose (s : Supervisor.State) (oldToken : Token) (checkpoint : Checkpoint) :
    CallPurpose (checkpointCore s oldToken checkpoint) .rebuild := by
  intro token emitted
  obtain ⟨reload,cut,_,_,_,_,_,_,_,_,equal⟩ := checkpoint_call_source s oldToken checkpoint token emitted
  rw [equal]
  rfl

theorem cut_call_purpose (s : Supervisor.State) : CallPurpose (cutCore s) .checkpoint := by
  intro token emitted
  obtain ⟨reload,_,_,equal⟩ := cut_call_source s token emitted
  rw [equal]
  rfl

theorem delivery_call_purpose (s : Supervisor.State) (origin : OriginId) : CallPurpose (deliveryCore s origin) .delivery := by
  intro token emitted
  obtain ⟨owner,payload,_,_,equal,_⟩ := delivery_call_source s origin token emitted
  rw [equal]
  rfl
end LakeportSession.Supervisor.Driver
