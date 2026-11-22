import LakeportSession.Supervisor.DriverMintCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem receive_healthy (s : State) (message : External) : Healthy s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_health s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (health_prepare s.core (.input binding bytes s.profile.inputGrant))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_healthy s token
  | accepted reply =>
    exact accept_healthy s reply
  | trapped token failure =>
    have safe := publish_health s (Supervisor.prepare s.core (.trapped token failure)) 0 (health_prepare s.core (.trapped token failure))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_health s (presentationFailedCore s.core pub) 0 (health_presentation_failure s.core pub)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_health s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (health_prepare s.core (.remountPrepared token generation buffer))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_healthy s pub none
  | presented token commit count empty =>
    have safe := publish_health s (presentedReply s.core token commit count empty) 0 (health_prepare s.core (.presented token commit count empty))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_health s (copied s.core copy) copy.token.nonce (health_prepare s.core (.copied copy))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_healthy s token
  | completion binding origin principal payload =>
    have safe := publish_health s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (health_prepare s.core (.completion binding origin principal payload))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_health s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (health_prepare s.core (.observeHost binding idle transient))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_health s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (health_prepare s.core (.composition binding node incarnation sequence started))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_health s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (health_prepare s.core (.dispatchUnknown binding origin))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_health s _ | exact start_ack_healthy s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_healthy s token failure
  | resume key =>
    exact resume_healthy s key
  | typedPlan bytes =>
    have safe := publish_health s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (health_prepare s.core (.typedPlan bytes))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_health s (reloadStep s.core (.abortCandidate id)) 0 (health_prepare s.core (.abortCandidate id))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_health s (offerCore s.core candidate) 0 (health_offer s.core candidate)
    simp only [receive]
    repeat' first | exact denied_health s _ | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_health s (reloadStep s.core (.loaded token effects)) 0 (health_prepare s.core (.loaded token effects))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_health s (checkpointCore s.core token checkpoint) 0 (health_checkpoint s.core token checkpoint)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact denied_health s .wrongPhase
    | some reload =>
      have safe := publish_health s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (health_prepare s.core (.validate token receipts dispositions commands buffer claim))
      simp only [receive,hr]
      repeat' first | exact denied_health s .denied | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_health s (reloadStep s.core (.activationAck token)) 0 (health_prepare s.core (.activationAck token))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_healthy (s : State) (intent : Internal) : Healthy s (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_healthy s
  | drain => exact drain_healthy s
  | delivery origin => exact delivery_healthy s origin
  | copy origin => exact copy_healthy s origin
  | cut id =>
    have safe := publish_health s (cutCore s.core) 0 (health_cut s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_health s _ | dsimp only | split
  | activate id buffer =>
    have safe := publish_health s (reloadStep s.core (.activate id buffer)) 0 (health_prepare s.core (.activate id buffer))
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_health s _ | dsimp only | split
  | revertPending id =>
    have safe := publish_health s (reloadStep s.core (.revert id)) 0 (health_prepare s.core (.revert id))
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_health s .restartNeeded | dsimp only | split
  | abandonCut id =>
    have safe := publish_health s (reloadStep s.core (.abortCandidate id)) 0 (health_prepare s.core (.abortCandidate id))
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_health s .wrongPhase | dsimp only | split
end LakeportSession.Supervisor.Driver
