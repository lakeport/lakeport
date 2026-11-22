import LakeportSession.Supervisor.DriverSlotAccepted
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem adopt_ack_awaited (s : State) (result : Supervisor.Result) (retry : AckRetry)
    (ordinary : (result.error.isSome && result.error != some .appContractFault) = false)
    (stored : (adoptCore s result).retries.ack = some retry) : result.state.awaiting = some retry.publication := by
  simp only [adoptCore,ordinary,Bool.false_eq_true,ite_false] at stored
  split at stored
  · cases stored
  · exact beq_iff_eq.mp (Option.filter_eq_some_iff.mp stored).2

theorem presented_reply_cases (s : Supervisor.State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) :
    presentedReply s token commit count ready = reject s .stale ∨
      presentedReply s token commit count ready = fault s ∨
      (presentedReply s token commit count ready).error = none := by
  unfold presentedReply
  repeat' first
    | exact Or.inl rfl
    | exact Or.inr (Or.inl rfl)
    | exact Or.inr (Or.inr rfl)
    | split
    | dsimp only

theorem presented_success_fields (s : Supervisor.State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) (success : (presentedReply s token commit count ready).error = none) :
    (∃ flight, s.flight = some flight ∧ flight.token = token ∧ flight.token.purpose = .presentationAck) ∧
      (presentedReply s token commit count ready).state.awaiting = none ∧
      (presentedReply s token commit count ready).directives = [] := by
  have positive := success
  simp only [presentedReply] at positive
  split at positive
  · cases positive
  · rename_i notStale
    have matchingTrue : matching s token = true := by cases value : matching s token <;> simp_all
    obtain ⟨flight,pending,same⟩ := slot_any_pending s token (by simp only [matching,Bool.and_eq_true] at matchingTrue; exact matchingTrue.1)
    cases retained : s.awaiting with
    | none => simp only [retained] at positive; rw [driver_fault_error] at positive; cases positive
    | some publication =>
      simp only [retained] at positive
      split at positive
      · rw [driver_fault_error] at positive; cases positive
      · rename_i checked
        have purpose : token.purpose = .presentationAck := by
          cases kind : token.purpose <;> simp_all
        cases published : publishActions s (publication.origins.map Action.releaseRecorded) with
        | none => simp only [published] at positive; rw [driver_fault_error] at positive; cases positive
        | some next =>
          have normal : presentedReply s token commit count ready =
              ok {next with flight := none,awaiting := none,remountBarrier := false,remountToken := none,remountAttempted := false,observerQueueEmpty := ready}
                [] (publication.origins.map Action.releaseRecorded) := by
            simp only [presentedReply,ite_eq_right notStale,retained,ite_eq_right checked,published]
          refine ⟨⟨flight,pending,same,by rw [same]; exact purpose⟩,?_,?_⟩
          · rw [normal]; rfl
          · rw [normal]; rfl
end LakeportSession.Supervisor.Driver
