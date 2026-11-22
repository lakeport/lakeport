import LakeportSession.Supervisor.DriverCopyTargetsEvents
import LakeportSession.Supervisor.PauseFrame
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

/-- While a Copy remains retained, these journal actions may record completion
or uncertainty. The predicate is proof-only and does not assert a reload pause. -/
def CopyJournalActions (result : Supervisor.Result) : Prop :=
  ∀ copy, result.state.copying = some copy → PauseActions result

theorem copy_journal_empty (result : Supervisor.Result) (empty : result.state.copying = none) : CopyJournalActions result := by
  intro copy stored
  rw [empty] at stored
  cases stored

theorem copy_journal_no_actions (result : Supervisor.Result) (empty : result.actions = []) : CopyJournalActions result := by
  intro copy stored
  exact pause_actions_empty result empty

theorem copy_journal_delta_absent (s : Supervisor.State) (result : Supervisor.Result)
    (absent : s.copying = none) (delta : CopySafety.CopyDelta s (.typedPlan ByteArray.empty) result.state) :
    CopyJournalActions result := by
  intro copy stored
  rcases delta copy stored with inherited | fresh
  · rw [absent] at inherited
    cases inherited
  · cases fresh.1

theorem copy_journal_origin_absent_free (s : Supervisor.State) (result : Supervisor.Result)
    (absent : s.copying = none) (origin : CopyEmissionOrigin s result) (free : CopyFree result) :
    CopyJournalActions result := by
  intro copy stored
  rcases origin copy stored with inherited | emitted
  · rw [absent] at inherited
    cases inherited
  · exact False.elim (free copy emitted)

theorem finish_copy_journal_actions (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (raw : CopyJournalActions result) : CopyJournalActions (finishCore s result nonce) := by
  intro copy pending action member
  unfold finishCore at pending member
  dsimp only at pending member
  split at pending
  · rename_i rejected
    simp only [ite_eq_left rejected] at member
    cases member
  · rename_i ordinary
    simp only [ite_eq_right ordinary] at member
    have admittedPending : (admitProposal s result).state.copying = some copy := pending
    have normal : admitProposal s result = withRetirements s result := by
      unfold admitProposal at admittedPending ⊢
      dsimp only at admittedPending ⊢
      split
      · rfl
      · rename_i denied
        rw [ite_eq_right denied] at admittedPending
        change (fault s).state.copying = some copy at admittedPending
        have empty : (fault s).state.copying = none := by unfold fault; dsimp only; split <;> rfl
        rw [empty] at admittedPending
        cases admittedPending
    rw [normal] at pending member
    exact raw copy pending action member

def CopyResultJournalActions (result : Result) : Prop := CopyJournalActions (erase result)

theorem publish_copy_journal_actions (s : State) (result : Supervisor.Result) (nonce : Nat)
    (raw : CopyJournalActions result) : CopyResultJournalActions (publish s result nonce) := by
  unfold CopyResultJournalActions
  change CopyJournalActions ⟨(publish s result nonce).state.core,(publish s result nonce).error,(publish s result nonce).directives,(publish s result nonce).actions⟩
  rw [publish_core]
  exact finish_copy_journal_actions s.core result nonce raw
end LakeportSession.Supervisor.Driver
