import LakeportSession.Supervisor.DriverSlotCallDormant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem adopt_copy_subset (s : State) (result : Supervisor.Result) (retry : OriginRetry)
    (stored : (adoptCore s result).retries.copy = some retry) : s.retries.copy = some retry := by
  simp only [adoptCore] at stored
  repeat' first
    | exact stored
    | (solve | cases stored)
    | (solve | exact (Option.filter_eq_some_iff.mp stored).1)
    | split at stored
    | dsimp only at stored

theorem publish_ok_empty_error (s : State) (next : Supervisor.State) :
    (publish s (ok next [])).error = none := by
  have admitted := admit_empty_directives s.core (ok next []) rfl
  change (finishCore s.core (ok next [])).error = none
  simp only [finishCore,ok,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]
  change (admitProposal s.core (ok next [])).error = none
  rw [admitted]
  rfl

theorem fail_copy_slot_flight (s : State) (response : Token) (old : SlotFlight s)
    (exclusive : Calls.Exclusive s.core) : SlotFlight (failCopy s response).state := by
  by_cases correlated : s.core.copying.any (fun copied => copied.token == response) = true
  · have source : ∃ copied, s.core.copying = some copied ∧ copied.token = response := by
      cases stored : s.core.copying with
      | none => simp only [stored,Option.any_none,Bool.false_eq_true] at correlated
      | some copied =>
        simp only [stored,Option.any_some,beq_iff_eq] at correlated
        exact ⟨copied,rfl,correlated⟩
    obtain ⟨copied,copyStored,responseEq⟩ := source
    have calls := copy_pending_call_slots_dormant s old exclusive copied copyStored
    let raw := ok {s.core with copying := none} []
    have rawEqual : Supervisor.prepare s.core (.copyFailed response) = raw := by
      simp only [Supervisor.prepare,correlated,ite_true]
      rfl
    have errorFree : (publish s raw).error = none := publish_ok_empty_error s _
    have baseCalls := adopt_call_slots_dormant s (finishCore s.core raw) calls
    simp only [failCopy,rawEqual,errorFree,Option.isSome_none,Bool.false_eq_true,ite_false]
    cases retained : s.retries.copy with
    | none =>
      apply slot_flight_from_dormant_calls _ baseCalls
      intro retry stored flying
      have original := adopt_copy_subset s (finishCore s.core raw) retry stored
      rw [retained] at original
      cases original
    | some previous =>
      dsimp only
      split
      · rename_i unmatched
        apply slot_flight_from_dormant_calls _ baseCalls
        intro retry stored flying
        have original := adopt_copy_subset s (finishCore s.core raw) retry stored
        rw [retained] at original
        cases original
        obtain ⟨actual,pending,attempt,origin⟩ := old.copy previous retained flying
        rw [copyStored] at pending
        cases pending
        have same : previous.attempt = response := attempt.symm.trans responseEq
        simp only [flying,same,bne_self_eq_false,Bool.false_or,Bool.false_eq_true] at unmatched
      · refine slot_flight_from_dormant_calls _ ?_ ?_
        · exact ⟨baseCalls.ack,baseCalls.drain,baseCalls.delivery⟩
        · intro retry stored flying
          cases stored
          exact False.elim (after_rejection_not_flying _ _ flying)
  · have rawEqual : Supervisor.prepare s.core (.copyFailed response) = reject s.core .stale := by
      simp only [Supervisor.prepare,ite_eq_right correlated]
    simp only [failCopy,rawEqual]
    exact old
end LakeportSession.Supervisor.Driver
