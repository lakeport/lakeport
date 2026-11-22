import LakeportSession.Supervisor.DriverAckBirthCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem publish_ack_success_fields (s : State) (pub : Publication) (flight : Flight)
    (success : (publish s (ackCore s.core pub)).error = none)
    (stored : (publish s (ackCore s.core pub)).state.core.flight = some flight) :
    flight.token = controlToken s.core .presentationAck ∧
      .call flight.token ∈ (publish s (ackCore s.core pub)).directives ∧
      s.core.awaiting = some pub ∧ pub.binding = s.core.binding ∧ paused s.core = false := by
  let raw := ackCore s.core pub
  have rawSuccess := (publish_success_call_frame s raw 0 (ack_slot_frame s.core pub) success).2
  have rawCall := ack_success_raw_call s.core pub rawSuccess
  obtain ⟨tokenEqual,rawEqual,awaiting,binding,phase⟩ := ack_call_source s.core pub (controlToken s.core .presentationAck) rawCall
  change raw = ok (controlImage s.core .presentationAck) [.call (controlToken s.core .presentationAck)] at rawEqual
  have admitted := finish_success_admitted s.core raw 0 success
  have ordinary : (raw.error.isSome && raw.error != some .appContractFault) = false := by rw [rawEqual]; rfl
  have projected : (publish s raw).state.core.flight = raw.state.flight := by
    rw [publish_core]
    simp only [finishCore,ordinary,Bool.false_eq_true,ite_false,admitted]
    rfl
  have rawFlight : raw.state.flight = some ⟨controlToken s.core .presentationAck,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ := by rw [rawEqual]; rfl
  have exactFlight : flight = ⟨controlToken s.core .presentationAck,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ :=
    Option.some.inj (stored.symm.trans (projected.trans rawFlight))
  refine ⟨congrArg Flight.token exactFlight,?_,awaiting,binding,phase⟩
  rw [exactFlight]
  change .call (controlToken s.core .presentationAck) ∈ (finishCore s.core raw 0).directives
  simp only [finishCore,ordinary,Bool.false_eq_true,ite_false]
  rw [admitted]
  simp only [withRetirements,rawEqual,ok,List.cons_append,ordinaryDirectives,journalDirectives]
  exact List.mem_append_left _ List.mem_cons_self

theorem inherited_ack_none (before after : State) (old : before.retries.ack = none)
    (inherited : AckInherited before after) : after.retries.ack = none := by
  cases present : after.retries.ack with
  | none => rfl
  | some retry =>
    obtain ⟨previous,stored,source,pub⟩ := inherited retry present
    rw [old] at stored
    cases stored
end LakeportSession.Supervisor.Driver
