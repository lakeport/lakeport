import LakeportSession.Supervisor.DriverAckRecords
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_ack_record_other (s : State) (message : External)
    (notHost : ∀ pub, message ≠ .hostAck pub) (notRemounted : ∀ token, message ≠ .remounted token)
    (notRejected : ∀ token, message ≠ .rejected token) (notResume : ∀ key, message ≠ .resume key) : AckRecordInherited s (receive s message).state := by
  cases message with
  | input binding bytes =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token => exact False.elim (notRejected token rfl)
  | accepted reply =>
    exact accept_ack_record s reply
  | trapped token failure =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.trapped token failure)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_ack_record s (presentationFailedCore s.core pub) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub => exact False.elim (notHost pub rfl)
  | presented token commit count empty =>
    have safe := publish_ack_record s (presentedReply s.core token commit count empty) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_ack_record s (copied s.core copy) copy.token.nonce
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_ack_record s token
  | completion binding origin principal payload =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token => exact False.elim (notRemounted token rfl)
  | remountFailed token failure =>
    exact remount_failure_ack_record s token failure
  | resume key => exact False.elim (notResume key rfl)
  | typedPlan bytes =>
    have safe := publish_ack_record s (Supervisor.prepare s.core (.typedPlan bytes)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_ack_record s (reloadStep s.core (.abortCandidate id)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_ack_record s (offerCore s.core candidate) 0
    simp only [receive]
    repeat' first | exact ack_record_frame s _ rfl | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_ack_record s (reloadStep s.core (.loaded token effects)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_ack_record s (checkpointCore s.core token checkpoint) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact ack_record_frame s _ rfl
    | some reload =>
      have safe := publish_ack_record s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0
      simp only [receive,hr]
      repeat' first | exact ack_record_frame s _ rfl | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_ack_record s (reloadStep s.core (.activationAck token)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_ack_record_other (s : State) (intent : Internal) (notRetry : intent ≠ .ack) : AckRecordInherited s (executeInternal s intent).state := by
  cases intent with
  | ack => exact False.elim (notRetry rfl)
  | drain => exact drain_ack_record s
  | delivery origin => exact delivery_ack_record s origin
  | copy origin => exact copy_ack_record s origin
  | cut id =>
    have safe := publish_ack_record s (cutCore s.core) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_record_frame s _ rfl | dsimp only | split
  | activate id buffer =>
    have safe := publish_ack_record s (reloadStep s.core (.activate id buffer)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_record_frame s _ rfl | dsimp only | split
  | revertPending id =>
    have safe := publish_ack_record s (reloadStep s.core (.revert id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_record_frame s _ rfl | dsimp only | split
  | abandonCut id =>
    have safe := publish_ack_record s (reloadStep s.core (.abortCandidate id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_record_frame s _ rfl | dsimp only | split

end LakeportSession.Supervisor.Driver
