import LakeportSession.Supervisor.DriverAckTraceOrigins
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem publish_ack_emission (s : State) (pub : Publication) (token : Token)
    (emitted : .call token ∈ (publish s (ackCore s.core pub)).directives) :
    (publish s (ackCore s.core pub)).error = none ∧
      ∃ flight, (publish s (ackCore s.core pub)).state.core.flight = some flight ∧ flight.token = token := by
  let raw := ackCore s.core pub
  have normal := finish_authority_normal s.core raw 0 (.call token) token.binding emitted rfl
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨tokenEqual,rawEqual,awaited,binding,phase⟩ := ack_call_source s.core pub token source
  change raw = ok (controlImage s.core .presentationAck) [.call (controlToken s.core .presentationAck)] at rawEqual
  have success : (publish s raw).error = none := by
    change (finishCore s.core raw 0).error = none
    simp only [finishCore,ite_eq_right normal.1,normal.2]
    change raw.error = none
    rw [rawEqual]
    rfl
  have request := publish_ack_call_request s pub token emitted
  obtain ⟨flight,pending,same,rest⟩ := request_retained (publish s raw).state token _ request
  exact ⟨success,flight,pending,same⟩
end LakeportSession.Supervisor.Driver
