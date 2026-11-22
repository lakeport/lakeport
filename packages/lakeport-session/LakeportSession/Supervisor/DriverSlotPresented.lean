import LakeportSession.Supervisor.DriverSlotPresentedCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem positive_presented_slot_flight (s : State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) (old : SlotFlight s) (exclusive : Calls.Exclusive s.core)
    (success : (presentedReply s.core token commit count ready).error = none) :
    SlotFlight (publish s (presentedReply s.core token commit count ready)).state := by
  let raw := presentedReply s.core token commit count ready
  obtain ⟨⟨flight,pending,same,purpose⟩,awaitEmpty,directives⟩ := presented_success_fields s.core token commit count ready success
  have admitted := admit_empty_directives s.core raw directives
  have ordinary : (raw.error.isSome && raw.error != some .appContractFault) = false := by rw [success]; rfl
  have finalError : (finishCore s.core raw).error = none := by
    simp only [finishCore,ordinary,Bool.false_eq_true,ite_false,admitted]
    exact success
  have finalAwait : (finishCore s.core raw).state.awaiting = none := by
    simp only [finishCore,ordinary,Bool.false_eq_true,ite_false,admitted]
    exact awaitEmpty
  have finalOrdinary : ((finishCore s.core raw).error.isSome && (finishCore s.core raw).error != some .appContractFault) = false := by
    rw [finalError]
    rfl
  have copyEmpty : s.core.copying = none := by
    rcases exclusive with empty | empty
    · rw [pending] at empty; cases empty
    · exact empty
  apply dormant_slot_flight
  constructor
  · intro retry stored flying
    have awaited := adopt_ack_awaited s (finishCore s.core raw) retry finalOrdinary stored
    rw [finalAwait] at awaited
    cases awaited
  · intro retry stored flying
    have original := adopt_drain_subset s (finishCore s.core raw) retry stored
    obtain ⟨actual,held,attempt,kind⟩ := old.drain retry original flying
    rw [pending] at held
    cases held
    rw [purpose] at kind
    cases kind
  · intro retry stored flying
    have original := adopt_delivery_subset s (finishCore s.core raw) retry stored
    obtain ⟨actual,held,attempt,kind,origin⟩ := old.delivery retry original flying
    rw [pending] at held
    cases held
    rw [purpose] at kind
    cases kind
  · intro retry stored flying
    have original := adopt_copy_subset s (finishCore s.core raw) retry stored
    obtain ⟨copied,held,attempt,origin⟩ := old.copy retry original flying
    rw [copyEmpty] at held
    cases held

theorem receive_presented_slot_flight (s : State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) (old : SlotFlight s) (exclusive : Calls.Exclusive s.core) :
    SlotFlight (receive s (.presented token commit count ready)).state := by
  rcases presented_reply_cases s.core token commit count ready with stale | faulted | success
  · simp only [receive,stale]
    exact old
  · simp only [receive,faulted]
    exact publish_fault_slot_flight s
  · exact positive_presented_slot_flight s token commit count ready old exclusive success
end LakeportSession.Supervisor.Driver
