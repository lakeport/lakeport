import LakeportSession.Supervisor.DriverDomainRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem receive_input_call_request (s : State) (binding : Binding) (bytes : ByteArray) (token : Token)
    (emitted : .call token ∈ (receive s (.input binding bytes)).directives) :
    peekRequest (receive s (.input binding bytes)).state token =
      some ⟨token,.domain s.profile.inputGrant,.input bytes s.profile.inputGrant⟩ := by
  by_cases failed : (publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))).error.isSome = true
  · simp only [receive,ite_eq_left failed] at emitted ⊢
    exact publish_input_call_request s binding bytes token emitted
  · simp only [receive,ite_eq_right failed] at emitted ⊢
    exact (request_metadata_frame (publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant))).state _ token rfl rfl rfl).trans
      (publish_input_call_request s binding bytes token emitted)

theorem drain_call_request (s : State) (token : Token)
    (emitted : .call token ∈ (startDrain s).directives) :
    peekRequest (startDrain s).state token =
      some ⟨token,.domain s.profile.observerGrant,.observer s.profile.observerGrant⟩ := by
  have published := publish_observer_call_request s token
  simp only [startDrain] at emitted ⊢
  repeat' first
    | exact published emitted
    | (solve | simp_all; try exact published emitted)
    | (solve | cases emitted)
    | split at emitted
    | dsimp only at emitted
  all_goals simp_all
  all_goals exact (request_metadata_frame (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant))).state _ token rfl rfl rfl).trans published

theorem internal_drain_call_request (s : State) (token : Token)
    (emitted : .call token ∈ (executeInternal s .drain).directives) :
    peekRequest (executeInternal s .drain).state token =
      some ⟨token,.domain s.profile.observerGrant,.observer s.profile.observerGrant⟩ := drain_call_request s token emitted

end LakeportSession.Supervisor.Driver
