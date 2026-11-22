import LakeportSession.Supervisor.DriverPendingTargetsCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_pending_targets_live (s : State) (message : External) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | trapped token failure =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.trapped token failure)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | presentationFailed pub =>
    have safe := publish_pending_targets_live s (presentationFailedCore s.core pub) (0) old (pending_plan_presentation_failure_core s.core pub)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | presented token commit count empty =>
    have safe := publish_pending_targets_live s (presentedReply s.core token commit count empty) (0) old (pending_plan_presented s.core token commit count empty)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | copied copy =>
    have safe := publish_pending_targets_live s (copied s.core copy) (copy.token.nonce) old (pending_plan_copied s.core copy)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | completion binding origin principal payload =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | observeHost binding idle transient =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | typedPlan bytes =>
    have safe := publish_pending_targets_live s (Supervisor.prepare s.core (.typedPlan bytes)) (0) old (pending_plan_prepare s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | abortCandidate id =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.abortCandidate id)) (0) old (pending_plan_reload s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | loaded token effects =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.loaded token effects)) (0) old (pending_plan_reload s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := publish_pending_targets_live s (checkpointCore s.core token checkpoint) (0) old (pending_plan_checkpoint_core s.core token checkpoint)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | activationAck token =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.activationAck token)) (0) old (pending_plan_reload s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | offer candidate profile =>
    have safe := publish_pending_targets_live s (offerCore s.core candidate) (0) old (pending_plan_offer_core s.core candidate)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) old (pending_plan_reload s.core _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | rejected token => exact pending_live_reject s token old
  | accepted reply => exact pending_live_accept s reply old
  | hostAck pub => exact pending_live_start_ack s pub none old
  | copyFailed token => exact pending_live_fail_copy s token old
  | remountFailed token failure => exact pending_live_remount_failure s token failure old
  | resume key => exact pending_live_resume s key old
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact pending_live_start_ack s _ _ old | split | dsimp only

theorem internal_pending_targets_live (s : State) (intent : Internal) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact pending_live_retry_ack s old
  | drain => exact pending_live_drain s old
  | delivery origin => exact pending_live_delivery s origin old
  | copy origin => exact pending_live_copy s origin old
  | cut id =>
    have safe := publish_pending_targets_live s (cutCore s.core) 0 old (pending_plan_cut_core s.core)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only
  | activate id buffer =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.activate id buffer)) 0 old (pending_plan_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only
  | revertPending id =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.revert id)) 0 old (pending_plan_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only
  | abandonCut id =>
    have safe := publish_pending_targets_live s (reloadStep s.core (.abortCandidate id)) 0 old (pending_plan_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only

theorem event_pending_targets_live (s : State) (event : Event) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_pending_targets_live s message old
  | internal intent => exact internal_pending_targets_live s intent old

theorem trace_pending_targets_live (s : State) (events : List Event) (old : PendingTargetsLive s.core) :
    PendingTargetsLive (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_pending_targets_live s event old)

/-- Logical pending-call isolation safety across actual arbitrary events. Host
termination/isolation, copy authority, and retry-slot completeness are separate. -/
theorem boot_trace_pending_targets_live (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    PendingTargetsLive (trace initial events).core := by
  apply trace_pending_targets_live
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    intro flight stored
    cases stored
  · simp at booted
end LakeportSession.Supervisor.Driver
