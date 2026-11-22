import LakeportSession.Supervisor.DriverRetryResumed
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem publish_success_call_output (s : State) (raw : Supervisor.Result) (nonce : Nat) (token : Token)
    (success : (publish s raw nonce).error = none) (source : .call token ∈ raw.directives) :
    .call token ∈ (publish s raw nonce).directives := by
  have rawSuccess := finish_success_raw_error s.core raw nonce success
  have admitted := finish_success_admitted s.core raw nonce success
  change .call token ∈ (finishCore s.core raw nonce).directives
  simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
  rw [admitted]
  apply List.mem_append_left
  apply (ordinary_call_member _ token).mpr
  exact List.mem_append_left _ source

theorem publish_success_copy_output (s : State) (raw : Supervisor.Result) (nonce : Nat) (copy : Copy)
    (success : (publish s raw nonce).error = none) (source : .copyPayload copy ∈ raw.directives) :
    .copyPayload copy ∈ (publish s raw nonce).directives := by
  have rawSuccess := finish_success_raw_error s.core raw nonce success
  have admitted := finish_success_admitted s.core raw nonce success
  change .copyPayload copy ∈ (finishCore s.core raw nonce).directives
  simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
  rw [admitted]
  apply List.mem_append_left
  apply (ordinary_copy_member _ copy).mpr
  exact List.mem_append_left _ source

theorem publish_success_frontier_frame (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (success : (publish s raw nonce).error = none) : (publish s raw nonce).state.core.nextNonce = raw.state.nextNonce := by
  have rawSuccess := finish_success_raw_error s.core raw nonce success
  have admitted := finish_success_admitted s.core raw nonce success
  rw [publish_core]
  simp only [finishCore,rawSuccess,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,admitted]
  rfl

theorem successful_call_shape (s : State) (result : Result) (token : Token) (flight : Flight)
    (health : Healthy s result) (emitted : .call token ∈ result.directives)
    (pending : result.state.core.flight = some flight) :
    flight.token = token ∧ result.state.core.nextNonce = s.core.nextNonce + 1 := by
  have member := (call_mem_extracted result.directives token).mpr emitted
  rcases health.calls with empty | ⟨issued,actual,one,held,same,nonce,frontier⟩
  · change Calls.emittedCalls result.directives = [] at empty
    rw [empty] at member
    cases member
  · change Calls.emittedCalls result.directives = [issued] at one
    rw [one] at member
    have tokenEq := List.mem_singleton.mp member
    have flightEq := Option.some.inj (held.symm.trans pending)
    cases flightEq
    exact ⟨same.trans tokenEq.symm,frontier⟩
end LakeportSession.Supervisor.Driver
