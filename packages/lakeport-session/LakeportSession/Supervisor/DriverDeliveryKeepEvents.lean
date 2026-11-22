import LakeportSession.Supervisor.DriverDeliveryKeepCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_delivery_kept_other (s : State) (message : External)
    (notRejected : ∀ token, message ≠ .rejected token) (notResume : ∀ key, message ≠ .resume key) (notAccepted : ∀ reply, message ≠ .accepted reply) :
    DeliveryKeptUnderView s (receive s message).state := by
  cases message with
  | input binding bytes =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | trapped token failure =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.trapped token failure)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | presentationFailed pub =>
    have safe := publish_delivery_kept_under_view s (presentationFailedCore s.core pub) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | presented token commit count empty =>
    have safe := publish_delivery_kept_under_view s (presentedReply s.core token commit count empty) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | copied copy =>
    have safe := publish_delivery_kept_under_view s (copied s.core copy) (copy.token.nonce)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | completion binding origin principal payload =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | observeHost binding idle transient =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | typedPlan bytes =>
    have safe := publish_delivery_kept_under_view s (Supervisor.prepare s.core (.typedPlan bytes)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | abortCandidate id =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.abortCandidate id)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | loaded token effects =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.loaded token effects)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := publish_delivery_kept_under_view s (checkpointCore s.core token checkpoint) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | activationAck token =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.activationAck token)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | offer candidate profile =>
    have safe := publish_delivery_kept_under_view s (offerCore s.core candidate) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0)
    simp only [receive]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | rejected token => exact False.elim (notRejected token rfl)
  | resume key => exact False.elim (notResume key rfl)
  | accepted reply => exact False.elim (notAccepted reply rfl)
  | hostAck pub => exact start_ack_delivery_kept_under_view s pub none
  | copyFailed token => exact fail_copy_delivery_kept_under_view s token
  | remountFailed token failure => exact remount_failure_delivery_kept_under_view s token failure
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_delivery_kept_under_view s _ | exact start_ack_delivery_kept_under_view s _ _ | split | dsimp only

theorem internal_delivery_kept_other (s : State) (intent : Internal) (notRetry : ∀ origin, intent ≠ .delivery origin) :
    DeliveryKeptUnderView s (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_delivery_kept_under_view s
  | drain => exact drain_delivery_kept_under_view s
  | delivery origin => exact False.elim (notRetry origin rfl)
  | copy origin => exact copy_delivery_kept_under_view s origin
  | cut id =>
    have safe := publish_delivery_kept_under_view s (cutCore s.core) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | activate id buffer =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.activate id buffer)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | revertPending id =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.revert id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
  | abandonCut id =>
    have safe := publish_delivery_kept_under_view s (reloadStep s.core (.abortCandidate id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_delivery_kept_under_view s _ | split | dsimp only
end LakeportSession.Supervisor.Driver
