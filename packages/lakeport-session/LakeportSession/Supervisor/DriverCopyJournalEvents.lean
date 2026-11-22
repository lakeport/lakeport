import LakeportSession.Supervisor.DriverCopyJournalCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_copy_journal_actions (s : State) (message : External) (support : CopyTargetSupport s) :
    CopyResultJournalActions (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | trapped token failure =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.trapped token failure)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | presentationFailed pub =>
    have safe := publish_copy_journal_actions s (presentationFailedCore s.core pub) (0) (copy_journal_presentation_failure_core s support pub)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | presented token commit count empty =>
    have safe := publish_copy_journal_actions s (presentedReply s.core token commit count empty) (0) (copy_journal_presented s support token commit count empty)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | copied copy =>
    have safe := publish_copy_journal_actions s (copied s.core copy) (copy.token.nonce) (copy_journal_copied s.core copy)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | completion binding origin principal payload =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | observeHost binding idle transient =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | typedPlan bytes =>
    have safe := publish_copy_journal_actions s (Supervisor.prepare s.core (.typedPlan bytes)) (0) (copy_journal_prepare s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | abortCandidate id =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.abortCandidate id)) (0) (copy_journal_reload s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | loaded token effects =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.loaded token effects)) (0) (copy_journal_reload s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := publish_copy_journal_actions s (checkpointCore s.core token checkpoint) (0) (copy_journal_checkpoint_core s support token checkpoint)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | activationAck token =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.activationAck token)) (0) (copy_journal_reload s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | offer candidate profile =>
    have safe := publish_copy_journal_actions s (offerCore s.core candidate) (0) (copy_journal_offer_core s support candidate)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) (copy_journal_reload s support _)
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | rejected token => exact copy_journal_reject s token support 
  | accepted reply => exact copy_journal_accept s reply support 
  | hostAck pub => exact copy_journal_start_ack s pub none support 
  | copyFailed token => exact copy_journal_fail_copy s token support 
  | remountFailed token failure => exact copy_journal_remount_failure s token failure 
  | resume key => exact copy_journal_resume s key 
  | remounted token =>
    simp only [receive]
    repeat' first | exact copy_journal_no_actions _ rfl | exact copy_journal_start_ack s _ _ support  | split | dsimp only

theorem internal_copy_journal_actions (s : State) (intent : Internal) (support : CopyTargetSupport s) :
    CopyResultJournalActions (executeInternal s intent) := by
  cases intent with
  | ack => exact copy_journal_retry_ack s support 
  | drain => exact copy_journal_drain s support 
  | delivery origin => exact copy_journal_delivery s origin support 
  | copy origin => exact copy_journal_copy s origin 
  | cut id =>
    have safe := publish_copy_journal_actions s (cutCore s.core) 0 (copy_journal_cut_core s support)
    simp only [executeInternal]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | activate id buffer =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.activate id buffer)) 0 (copy_journal_reload s support _)
    simp only [executeInternal]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | revertPending id =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.revert id)) 0 (copy_journal_reload s support _)
    simp only [executeInternal]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only
  | abandonCut id =>
    have safe := publish_copy_journal_actions s (reloadStep s.core (.abortCandidate id)) 0 (copy_journal_reload s support _)
    simp only [executeInternal]
    repeat' first | exact copy_journal_no_actions _ rfl | exact safe | split | dsimp only

theorem event_copy_journal_actions (s : State) (event : Event) (support : CopyTargetSupport s) :
    CopyResultJournalActions (eventStep s event) := by
  cases event with
  | external message => exact receive_copy_journal_actions s message support 
  | internal intent => exact internal_copy_journal_actions s intent support 


/-- An actual event retaining a Copy has only completion/unknown journal
transitions. The fixed broker interpreter supplies the structural frame. -/
theorem event_copy_journal_frame (s : State) (event : Event) (support : CopyTargetSupport s) (copy : Copy)
    (pending : (eventStep s event).state.core.copying = some copy) :
    ActivationSafety.PauseFrame s.core.broker (eventStep s event).state.core.broker := by
  rw [event_broker_embedding]
  apply ActivationSafety.broker_pause_run
  exact event_copy_journal_actions s event support copy pending

theorem event_copy_eligible_frame (s : State) (event : Event) (support : CopyTargetSupport s) (copy : Copy) (origin : OriginId)
    (pending : (eventStep s event).state.core.copying = some copy) :
    eligible (eventStep s event).state.core.broker origin = eligible s.core.broker origin := by
  have frame := event_copy_journal_frame s event support copy pending
  simp only [eligible,lookup,frame.table,frame.released,frame.handedOut,frame.withdrawn]
end LakeportSession.Supervisor.Driver
