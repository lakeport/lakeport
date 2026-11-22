import LakeportSession.Supervisor.DriverCopyFreeCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_copy_absent (s : State) (message : External) : CopyAbsent (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_copy_absent s token
  | accepted reply =>
    exact accept_copy_absent s reply
  | trapped token failure =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.trapped token failure)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_copy_absent s (presentationFailedCore s.core pub) 0 (copy_free_presentation_failure_core s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    exact safe
  | hostAck pub =>
    exact start_ack_copy_absent s pub none
  | presented token commit count empty =>
    have safe := publish_copy_absent s (presentedReply s.core token commit count empty) 0 (copy_free_presented s.core _ _ _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_copy_absent s (copied s.core copy) copy.token.nonce (copy_free_copied s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_copy_absent s token
  | completion binding origin principal payload =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_copy_absent s .stale | exact start_ack_copy_absent s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_copy_absent s token failure
  | resume key =>
    exact resume_copy_absent s key
  | typedPlan bytes =>
    have safe := publish_copy_absent s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (by apply copy_free_prepare <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_copy_absent s (reloadStep s.core (.abortCandidate id)) 0 (copy_free_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_copy_absent s (offerCore s.core candidate) 0 (copy_free_offer_core s.core _)
    simp only [receive]
    repeat' first | exact denied_copy_absent s .stale | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_copy_absent s (reloadStep s.core (.loaded token effects)) 0 (copy_free_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_copy_absent s (checkpointCore s.core token checkpoint) 0 (copy_free_checkpoint_core s.core _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact denied_copy_absent s .wrongPhase
    | some reload =>
      have safe := publish_copy_absent s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (copy_free_reload s.core _)
      simp only [receive,hr]
      repeat' first | exact denied_copy_absent s .denied | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_copy_absent s (reloadStep s.core (.activationAck token)) 0 (copy_free_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_copy_absent_other (s : State) (intent : Internal) (notCopy : ∀ origin, intent ≠ .copy origin) : CopyAbsent (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_copy_absent s
  | drain => exact drain_copy_absent s
  | delivery origin => exact delivery_copy_absent s origin
  | copy origin => exact False.elim (notCopy origin rfl)
  | cut id =>
    have safe := publish_copy_absent s (cutCore s.core) 0 (copy_free_cut_core s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_absent s .stale | dsimp only | split
  | activate id buffer =>
    have safe := publish_copy_absent s (reloadStep s.core (.activate id buffer)) 0 (copy_free_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_absent s .stale | dsimp only | split
  | revertPending id =>
    have safe := publish_copy_absent s (reloadStep s.core (.revert id)) 0 (copy_free_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_absent s .restartNeeded | dsimp only | split
  | abandonCut id =>
    have safe := publish_copy_absent s (reloadStep s.core (.abortCandidate id)) 0 (copy_free_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_copy_absent s .wrongPhase | dsimp only | split

theorem event_copy_payload_site (s : State) (event : Event) (copy : Copy)
    (emitted : .copyPayload copy ∈ (eventStep s event).directives) :
    ∃ origin, event = .internal (.copy origin) := by
  cases event with
  | external message => exact False.elim (receive_copy_absent s message copy emitted)
  | internal intent =>
    cases intent
    case copy origin => exact ⟨origin,rfl⟩
    all_goals exact False.elim (internal_copy_absent_other s _ (by intros; simp) copy emitted)
end LakeportSession.Supervisor.Driver
