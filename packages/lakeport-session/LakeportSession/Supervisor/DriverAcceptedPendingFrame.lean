import LakeportSession.Supervisor.DriverDrainKeepEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem accept_reply_pending_frame (s : Supervisor.State) (reply : Accepted) :
    acceptReply s reply = reject s .stale ∨ (acceptReply s reply).state.flight = none := by
  unfold acceptReply
  repeat' first
    | exact Or.inl rfl
    | exact Or.inr rfl
    | (solve | apply Or.inr; unfold fault; dsimp only; split <;> rfl)
    | split
    | dsimp only

theorem positive_accept_reply_empty (s : Supervisor.State) (reply : Accepted)
    (success : (acceptReply s reply).error = none) : (acceptReply s reply).state.flight = none := by
  rcases accept_reply_pending_frame s reply with stale | empty
  · rw [stale] at success
    cases success
  · exact empty

theorem positive_accept_core_empty (s : Supervisor.State) (reply : Accepted)
    (success : (acceptCore s reply).error = none) : (acceptCore s reply).state.flight = none := by
  cases candidate : precandidatePending s reply.token with
  | none => simp only [acceptCore,candidate] at success ⊢; exact positive_accept_reply_empty s reply success
  | some candidateData =>
    simp only [acceptCore,candidate,candidateFault] at success
    cases success

theorem finish_positive_empty_flight (s : Supervisor.State) (raw : Supervisor.Result) (nonce : Nat)
    (success : raw.error = none) (empty : raw.state.flight = none) :
    (finishCore s raw nonce).state.flight = none := by
  have ordinary : (raw.error.isSome && raw.error != some .appContractFault) = false := by rw [success]; rfl
  simp only [finishCore,ordinary,Bool.false_eq_true,ite_false]
  change (admitProposal s raw).state.flight = none
  rcases TargetPolicy.admitted_fields s raw with good | bad
  · exact good.2.2.2.1.trans empty
  · exact bad.2.2.2.1

theorem accept_success_empty_flight (s : State) (reply : Accepted)
    (success : (publish s (acceptCore s.core reply)).error = none) :
    (acceptCall s reply).state.core.flight = none := by
  have rawSuccess := finish_success_raw_error s.core (acceptCore s.core reply) 0 success
  have empty := finish_positive_empty_flight s.core (acceptCore s.core reply) 0 rawSuccess (positive_accept_core_empty s.core reply rawSuccess)
  have published : (publish s (acceptCore s.core reply)).state.core.flight = none := by
    rw [publish_core]
    exact empty
  simp only [acceptCall]
  split <;> exact published
end LakeportSession.Supervisor.Driver
