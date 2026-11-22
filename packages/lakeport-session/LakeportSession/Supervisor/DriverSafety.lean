import LakeportSession.Supervisor.DriverCallSafety
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem receive_safe (s : State) (message : External) : Safe s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_safe s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_safe s token
  | accepted reply =>
    exact accept_safe s reply
  | trapped token failure =>
    have safe := publish_safe s (Supervisor.prepare s.core (.trapped token failure)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_safe s (presentationFailedCore s.core pub) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_safe s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_safe s pub none
  | presented token commit count empty =>
    have safe := publish_safe s (presentedReply s.core token commit count empty) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_safe s (copied s.core copy) copy.token.nonce
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_safe s token
  | completion binding origin principal payload =>
    have safe := publish_safe s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_safe s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_safe s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_safe s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_safe s .stale | exact start_ack_safe s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_safe s token failure
  | resume key =>
    exact resume_safe s key
  | typedPlan bytes =>
    have safe := publish_safe s (Supervisor.prepare s.core (.typedPlan bytes)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_safe s (reloadStep s.core (.abortCandidate id)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_safe s (offerCore s.core candidate) 0
    simp only [receive]
    repeat' first | exact denied_safe s .stale | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_safe s (reloadStep s.core (.loaded token effects)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_safe s (checkpointCore s.core token checkpoint) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact denied_safe s .wrongPhase
    | some reload =>
      have safe := publish_safe s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0
      simp only [receive,hr]
      repeat' first | exact denied_safe s .denied | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_safe s (reloadStep s.core (.activationAck token)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_safe (s : State) (intent : Internal) : Safe s (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_safe s
  | drain => exact drain_safe s
  | delivery origin => exact delivery_safe s origin
  | copy origin => exact copy_safe s origin
  | cut id =>
    have safe := publish_safe s (cutCore s.core) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_safe s .stale | dsimp only | split
  | activate id buffer =>
    have safe := publish_safe s (reloadStep s.core (.activate id buffer)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_safe s .stale | dsimp only | split
  | revertPending id =>
    have safe := publish_safe s (reloadStep s.core (.revert id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_safe s .restartNeeded | dsimp only | split
  | abandonCut id =>
    have safe := publish_safe s (reloadStep s.core (.abortCandidate id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_safe s .wrongPhase | dsimp only | split
end LakeportSession.Supervisor.Driver
