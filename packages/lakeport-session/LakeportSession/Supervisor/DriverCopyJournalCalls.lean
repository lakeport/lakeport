import LakeportSession.Supervisor.DriverCopyJournalControls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem copy_journal_start_ack (s : State) (pub : Publication) (remount : Option Token) (support : CopyTargetSupport s) :
    CopyResultJournalActions (startAck s pub remount) := by
  have safe := publish_copy_journal_actions s (ackCore s.core pub) 0 (copy_journal_ack_core s support pub)
  simp only [startAck]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_drain (s : State)  (support : CopyTargetSupport s) :
    CopyResultJournalActions (startDrain s) := by
  have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (copy_journal_prepare s support _)
  simp only [startDrain]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_delivery (s : State) (id : OriginId) (support : CopyTargetSupport s) :
    CopyResultJournalActions (startDelivery s id) := by
  have safe := publish_copy_journal_actions s (deliveryCore s.core id) 0 (copy_journal_delivery_core s support id)
  simp only [startDelivery]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_copy (s : State) (id : OriginId) :
    CopyResultJournalActions (startCopy s id) := by
  have safe := publish_copy_journal_actions s (requestCopy s.core id) 0 (copy_journal_request s.core id)
  simp only [startCopy]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_reject (s : State) (token : Token) (support : CopyTargetSupport s) :
    CopyResultJournalActions (rejectCall s token) := by
  have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.rejected token)) 0 (copy_journal_prepare s support _)
  simp only [rejectCall]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_fail_copy (s : State) (token : Token) (support : CopyTargetSupport s) :
    CopyResultJournalActions (failCopy s token) := by
  have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.copyFailed token)) 0 (copy_journal_prepare s support _)
  simp only [failCopy]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_accept (s : State) (reply : Accepted) (support : CopyTargetSupport s) :
    CopyResultJournalActions (acceptCall s reply) := by
  have safe := publish_copy_journal_actions s (acceptCore s.core reply) 0 (copy_journal_accept_core s support reply)
  simp only [acceptCall]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_remount_failure (s : State) (token : Token) (failure : RemountFailure) :
    CopyResultJournalActions (firstRemountFailure s token failure) := by
  have safe := publish_copy_journal_actions s (fault s.core) 0 (copy_journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_retry_ack (s : State) (support : CopyTargetSupport s) :
    CopyResultJournalActions (retryAck s) := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact copy_journal_no_actions _ rfl
  | some previous =>
    have safe := publish_copy_journal_actions s (ackCore s.core previous.publication) 0 (copy_journal_ack_core s support _)
    simp only [retryAck,stored]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem copy_journal_resume (s : State) (key : RetryKey) :
    CopyResultJournalActions (resume s key) := by
  simp only [resume]
  repeat' first | exact copy_journal_no_actions _ rfl | split | dsimp only
end LakeportSession.Supervisor.Driver
