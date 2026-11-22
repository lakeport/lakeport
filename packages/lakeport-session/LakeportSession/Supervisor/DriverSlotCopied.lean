import LakeportSession.Supervisor.DriverSlotGoCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem receive_copied_slot_flight (s : State) (copy : Copy) (old : SlotFlight s)
    (exclusive : Calls.Exclusive s.core) : SlotFlight (receive s (.copied copy)).state := by
  by_cases denied : (barredInstance s.core s.core.binding.instanceId || paused s.core ||
      s.core.copying != some copy || copy.token.binding != s.core.binding) = true
  · have rawEqual : copied s.core copy = reject s.core .stale := by simp only [copied,ite_eq_left denied]
    simp only [receive,rawEqual]
    exact old
  · have copyStored : s.core.copying = some copy := by
      by_cases found : s.core.copying = some copy
      · exact found
      · have bad : (s.core.copying != some copy) = true := bne_iff_ne.mpr found
        simp [bad] at denied
    have calls := copy_pending_call_slots_dormant s old exclusive copy copyStored
    cases issued : (commitBegin s.core.broker copy.origin).go with
    | none =>
      have rawEqual : copied s.core copy = reject s.core .restartNeeded := by simp only [copied,ite_eq_right denied,issued]
      simp only [receive,rawEqual]
      exact old
    | some go =>
      let raw := ok {s.core with broker := (commitBegin s.core.broker copy.origin).state,copying := none}
        [.dispatchGo go copy.token.nonce] [.commitBegin copy.origin]
      have rawEqual : copied s.core copy = raw := by
        simp only [copied,ite_eq_right denied,issued]
        rfl
      have admitted := admit_go_directive s.core raw go copy.token.nonce rfl
      have errorFree : (publish s raw copy.token.nonce).error = none := by
        change (finishCore s.core raw copy.token.nonce).error = none
        simp only [finishCore,raw,ok,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
        change (admitProposal s.core raw).error = none
        rw [admitted]
        rfl
      have broker : (finishCore s.core raw copy.token.nonce).state.broker = (commitBegin s.core.broker copy.origin).state := by
        simp only [finishCore,raw,ok,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
        change LakeportSession.run s.core.broker (admitProposal s.core raw).actions = _
        rw [admitted]
        rfl
      have ordinary : ((finishCore s.core raw copy.token.nonce).error.isSome &&
          (finishCore s.core raw copy.token.nonce).error != some .appContractFault) = false := by
        change ((publish s raw copy.token.nonce).error.isSome && (publish s raw copy.token.nonce).error != some .appContractFault) = false
        rw [errorFree]
        rfl
      have baseCalls := adopt_call_slots_dormant s (finishCore s.core raw copy.token.nonce) calls
      simp only [receive,rawEqual]
      apply slot_flight_from_dormant_calls _ baseCalls
      intro retry stored flying
      have original := adopt_copy_subset s (finishCore s.core raw copy.token.nonce) retry stored
      obtain ⟨actual,pending,token,origin⟩ := old.copy retry original flying
      rw [copyStored] at pending
      cases pending
      have live := adopt_copy_eligible s (finishCore s.core raw copy.token.nonce) retry ordinary stored
      have blocked : eligible (finishCore s.core raw copy.token.nonce).state.broker copy.origin = false := by
        rw [broker]
        exact handout_blocks _ _ (commit_go_handed s.core.broker copy.origin go issued)
      rw [←origin,blocked] at live
      cases live
end LakeportSession.Supervisor.Driver
