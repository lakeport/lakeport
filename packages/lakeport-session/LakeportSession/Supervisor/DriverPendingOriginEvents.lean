import LakeportSession.Supervisor.DriverPendingOriginCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_pending_origin (s : State) (message : External) : PendingResultOrigin s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | trapped token failure =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.trapped token failure)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | presentationFailed pub =>
    have safe := pending_origin_published s (presentationFailedCore s.core pub) (0) (pending_origin_presentation_failure_core s.core pub)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | presented token commit count empty =>
    have safe := pending_origin_published s (presentedReply s.core token commit count empty) (0) (pending_origin_presented s.core token commit count empty)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | copied copy =>
    have safe := pending_origin_published s (copied s.core copy) (copy.token.nonce) (pending_origin_copied s.core copy)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | completion binding origin principal payload =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | observeHost binding idle transient =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | typedPlan bytes =>
    have safe := pending_origin_published s (Supervisor.prepare s.core (.typedPlan bytes)) (0) (pending_origin_prepare s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | abortCandidate id =>
    have safe := pending_origin_published s (reloadStep s.core (.abortCandidate id)) (0) (pending_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | loaded token effects =>
    have safe := pending_origin_published s (reloadStep s.core (.loaded token effects)) (0) (pending_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := pending_origin_published s (checkpointCore s.core token checkpoint) (0) (pending_origin_checkpoint_core s.core token checkpoint)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | activationAck token =>
    have safe := pending_origin_published s (reloadStep s.core (.activationAck token)) (0) (pending_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | offer candidate profile =>
    have safe := pending_origin_published s (offerCore s.core candidate) (0) (pending_origin_offer_core s.core candidate)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := pending_origin_published s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) (pending_origin_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | rejected token => exact pending_origin_reject s token
  | accepted reply => exact pending_origin_accept s reply
  | hostAck pub => exact pending_origin_start_ack s pub none
  | copyFailed token => exact pending_origin_fail_copy s token
  | remountFailed token failure => exact pending_origin_remount_failure s token failure
  | resume key => exact pending_origin_resume s key
  | remounted token =>
    simp only [receive]
    repeat' first | exact pending_origin_denied s _ | exact pending_origin_start_ack s _ _ | split | dsimp only

theorem internal_pending_origin (s : State) (intent : Internal) : PendingResultOrigin s (executeInternal s intent) := by
  cases intent with
  | ack => exact pending_origin_retry_ack s
  | drain => exact pending_origin_drain s
  | delivery origin => exact pending_origin_delivery s origin
  | copy origin => exact pending_origin_copy s origin
  | cut id =>
    have safe := pending_origin_published s (cutCore s.core) 0 (pending_origin_cut_core s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | activate id buffer =>
    have safe := pending_origin_published s (reloadStep s.core (.activate id buffer)) 0 (pending_origin_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | revertPending id =>
    have safe := pending_origin_published s (reloadStep s.core (.revert id)) 0 (pending_origin_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only
  | abandonCut id =>
    have safe := pending_origin_published s (reloadStep s.core (.abortCandidate id)) 0 (pending_origin_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact pending_origin_denied s _ | split | dsimp only

/-- Actual transition token provenance, including a matching rebuild patch
alternative rather than treating activation as an app call. -/
theorem event_pending_origin (s : State) (event : Event) : PendingResultOrigin s (eventStep s event) := by
  cases event with
  | external message => exact receive_pending_origin s message
  | internal intent => exact internal_pending_origin s intent

theorem event_pending_nonrebuild_origin (s : State) (event : Event) (flight : Flight)
    (pending : (eventStep s event).state.core.flight = some flight) (notRebuild : flight.token.purpose ≠ .rebuild) :
    (∃ previous, s.core.flight = some previous ∧ flight.token = previous.token) ∨
      Directive.call flight.token ∈ (eventStep s event).directives := by
  rcases event_pending_origin s event flight pending with inherited | called | patched
  · exact Or.inl inherited
  · exact Or.inr called
  · exact False.elim (notRebuild patched.1)
end LakeportSession.Supervisor.Driver
