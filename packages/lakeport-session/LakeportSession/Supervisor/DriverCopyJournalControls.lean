import LakeportSession.Supervisor.DriverCopyJournalPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem copy_journal_offer_core (s : State) (support : CopyTargetSupport s) (candidate : Candidate) :
    CopyJournalActions (offerCore s.core candidate) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_offer_core s.core candidate) (copy_free_offer_core s.core candidate)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [offerCore,unpaused,blocked,Bool.not_false,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only

theorem copy_journal_cut_core (s : State) (support : CopyTargetSupport s)  :
    CopyJournalActions (cutCore s.core) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_cut_core s.core) (copy_free_cut_core s.core)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [cutCore,blocked,Bool.not_false,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only

theorem copy_journal_checkpoint_core (s : State) (support : CopyTargetSupport s) (token : Token) (checkpoint : Checkpoint) :
    CopyJournalActions (checkpointCore s.core token checkpoint) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_checkpoint_core s.core token checkpoint) (copy_free_checkpoint_core s.core token checkpoint)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [checkpointCore,matching,empty,Option.any_none,Bool.false_and,Bool.not_false,Bool.true_or,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only

theorem copy_journal_ack_core (s : State) (support : CopyTargetSupport s) (pub : Publication) :
    CopyJournalActions (ackCore s.core pub) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_ack_core s.core pub) (copy_free_ack_core s.core pub)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [ackCore,beginCall,empty,unpaused,busy,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only

theorem copy_journal_accept_core (s : State) (support : CopyTargetSupport s) (reply : Accepted) :
    CopyJournalActions (acceptCore s.core reply) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_accept_core s.core reply) (copy_free_accept_core s.core reply)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [acceptCore,precandidatePending,acceptReply,matching,empty,Option.any_none,unpaused,Bool.false_and,Bool.not_false,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only
    all_goals cases retained : s.core.reload <;> simp_all

theorem copy_journal_presentation_failure_core (s : State) (support : CopyTargetSupport s) (pub : Publication) :
    CopyJournalActions (presentationFailedCore s.core pub) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_presentation_failure_core s.core pub) (copy_free_presentation_failure_core s.core pub)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [presentationFailedCore,beginCall,empty,unpaused,busy,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only

theorem copy_journal_delivery_core (s : State) (support : CopyTargetSupport s) (origin : OriginId) :
    CopyJournalActions (deliveryCore s.core origin) := by
  cases stored : s.core.copying with
  | none => exact copy_journal_origin_absent_free s.core _ stored (copy_origin_delivery_core s.core origin) (copy_free_delivery_core s.core origin)
  | some copy =>
    have empty := copying_call_empty s support copy stored
    have unpaused := copying_unpaused s.core copy support.paused stored
    have busy : s.core.copying.isSome = true := by rw [stored]; rfl
    have blocked : idle s.core = false := by simp [idle,stored]
    simp only [deliveryCore,beginCall,empty,unpaused,busy,Bool.true_or,Bool.or_true,ite_true]
    repeat' first
      | exact copy_journal_no_actions _ rfl
      | exact copy_journal_empty _ rfl
      | exact copy_journal_fault s.core
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
