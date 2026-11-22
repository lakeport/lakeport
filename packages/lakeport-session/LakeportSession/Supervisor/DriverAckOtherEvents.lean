import LakeportSession.Supervisor.DriverAckOtherCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_ack_inherited_other (s : State) (message : External)
    (notHost : ∀ pub, message ≠ .hostAck pub) (notRemounted : ∀ token, message ≠ .remounted token) : AckInherited s (receive s message).state := by
  cases message with
  | input binding bytes =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_ack_inherited s token
  | accepted reply =>
    exact accept_ack_inherited s reply
  | trapped token failure =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.trapped token failure)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_ack_inherited s (presentationFailedCore s.core pub) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub => exact False.elim (notHost pub rfl)
  | presented token commit count empty =>
    have safe := publish_ack_inherited s (presentedReply s.core token commit count empty) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_ack_inherited s (copied s.core copy) copy.token.nonce
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_ack_inherited s token
  | completion binding origin principal payload =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token => exact False.elim (notRemounted token rfl)
  | remountFailed token failure =>
    exact remount_failure_ack_inherited s token failure
  | resume key =>
    exact resume_ack_inherited s key
  | typedPlan bytes =>
    have safe := publish_ack_inherited s (Supervisor.prepare s.core (.typedPlan bytes)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_ack_inherited s (reloadStep s.core (.abortCandidate id)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_ack_inherited s (offerCore s.core candidate) 0
    simp only [receive]
    repeat' first | exact ack_inherited_frame s _ rfl | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_ack_inherited s (reloadStep s.core (.loaded token effects)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_ack_inherited s (checkpointCore s.core token checkpoint) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact ack_inherited_frame s _ rfl
    | some reload =>
      have safe := publish_ack_inherited s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0
      simp only [receive,hr]
      repeat' first | exact ack_inherited_frame s _ rfl | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_ack_inherited s (reloadStep s.core (.activationAck token)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_ack_inherited (s : State) (intent : Internal)  : AckInherited s (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_inherited s
  | drain => exact drain_ack_inherited s
  | delivery origin => exact delivery_ack_inherited s origin
  | copy origin => exact copy_ack_inherited s origin
  | cut id =>
    have safe := publish_ack_inherited s (cutCore s.core) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_inherited_frame s _ rfl | dsimp only | split
  | activate id buffer =>
    have safe := publish_ack_inherited s (reloadStep s.core (.activate id buffer)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_inherited_frame s _ rfl | dsimp only | split
  | revertPending id =>
    have safe := publish_ack_inherited s (reloadStep s.core (.revert id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_inherited_frame s _ rfl | dsimp only | split
  | abandonCut id =>
    have safe := publish_ack_inherited s (reloadStep s.core (.abortCandidate id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact ack_inherited_frame s _ rfl | dsimp only | split

end LakeportSession.Supervisor.Driver
