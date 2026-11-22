import LakeportSession.Supervisor.DriverCopyOriginsCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_copy_origin (s : State) (message : External) : CopyResultOrigin s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | trapped token failure =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.trapped token failure)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | presentationFailed pub =>
    have safe := publish_copy_origin s (presentationFailedCore s.core pub) (0) (copy_origin_presentation_failure_core s.core pub)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | presented token commit count empty =>
    have safe := publish_copy_origin s (presentedReply s.core token commit count empty) (0) (copy_origin_presented s.core token commit count empty)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | copied copy =>
    have safe := publish_copy_origin s (copied s.core copy) (copy.token.nonce) (copy_origin_copied s.core copy)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | completion binding origin principal payload =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | observeHost binding idle transient =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | typedPlan bytes =>
    have safe := publish_copy_origin s (Supervisor.prepare s.core (.typedPlan bytes)) (0) (copy_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | abortCandidate id =>
    have safe := publish_copy_origin s (reloadStep s.core (.abortCandidate id)) (0) (copy_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | loaded token effects =>
    have safe := publish_copy_origin s (reloadStep s.core (.loaded token effects)) (0) (copy_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := publish_copy_origin s (checkpointCore s.core token checkpoint) (0) (copy_origin_checkpoint_core s.core token checkpoint)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | activationAck token =>
    have safe := publish_copy_origin s (reloadStep s.core (.activationAck token)) (0) (copy_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | offer candidate profile =>
    have safe := publish_copy_origin s (offerCore s.core candidate) (0) (copy_origin_offer_core s.core candidate)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_copy_origin s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) (copy_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | rejected token => exact copy_origin_reject s token
  | accepted reply => exact copy_origin_accept s reply
  | hostAck pub => exact copy_origin_start_ack s pub none
  | copyFailed token => exact copy_origin_fail_copy s token
  | remountFailed token failure => exact copy_origin_remount_failure s token failure
  | resume key => exact copy_origin_resume s key
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_copy_origin s _ | exact copy_origin_start_ack s _ _ | split | dsimp only

theorem internal_copy_origin (s : State) (intent : Internal) : CopyResultOrigin s (executeInternal s intent) := by
  cases intent with
  | ack => exact copy_origin_retry_ack s
  | drain => exact copy_origin_drain s
  | delivery origin => exact copy_origin_delivery s origin
  | copy origin => exact copy_origin_copy s origin
  | cut id =>
    have safe := publish_copy_origin s (cutCore s.core) 0 (copy_origin_cut_core s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | activate id buffer =>
    have safe := publish_copy_origin s (reloadStep s.core (.activate id buffer)) 0 (copy_origin_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | revertPending id =>
    have safe := publish_copy_origin s (reloadStep s.core (.revert id)) 0 (copy_origin_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only
  | abandonCut id =>
    have safe := publish_copy_origin s (reloadStep s.core (.abortCandidate id)) 0 (copy_origin_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_origin s _ | split | dsimp only

theorem event_copy_origin (s : State) (event : Event) : CopyResultOrigin s (eventStep s event) := by
  cases event with
  | external message => exact receive_copy_origin s message
  | internal intent => exact internal_copy_origin s intent
end LakeportSession.Supervisor.Driver
