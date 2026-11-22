import LakeportSession.Supervisor.DriverCopyTargetsCalls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_copy_targets_live (s : State) (message : External) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | trapped token failure =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.trapped token failure)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | presentationFailed pub =>
    have safe := publish_copy_targets_live s (presentationFailedCore s.core pub) (0) old (copy_authority_plan_presentation_failure_core s support pub)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | remountPrepared token generation buffer =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | presented token commit count empty =>
    have safe := publish_copy_targets_live s (presentedReply s.core token commit count empty) (0) old (copy_authority_plan_presented s support token commit count empty)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | copied copy =>
    have safe := publish_copy_targets_live s (copied s.core copy) (copy.token.nonce) old (copy_authority_plan_copied s support copy)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | completion binding origin principal payload =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | observeHost binding idle transient =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | dispatchUnknown binding origin =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | typedPlan bytes =>
    have safe := publish_copy_targets_live s (Supervisor.prepare s.core (.typedPlan bytes)) (0) old (copy_authority_plan_prepare s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | abortCandidate id =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.abortCandidate id)) (0) old (copy_authority_plan_reload s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | loaded token effects =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.loaded token effects)) (0) old (copy_authority_plan_reload s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | checkpoint token checkpoint =>
    have safe := publish_copy_targets_live s (checkpointCore s.core token checkpoint) (0) old (copy_authority_plan_checkpoint_core s support token checkpoint)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | activationAck token =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.activationAck token)) (0) old (copy_authority_plan_reload s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | offer candidate profile =>
    have safe := publish_copy_targets_live s (offerCore s.core candidate) (0) old (copy_authority_plan_offer_core s support candidate)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) old (copy_authority_plan_reload s support _)
    simp only [receive]
    repeat' first | exact old | exact safe | split | dsimp only
  | rejected token => exact copy_live_reject s token support old
  | accepted reply => exact copy_live_accept s reply support old
  | hostAck pub => exact copy_live_start_ack s pub none support old
  | copyFailed token => exact copy_live_fail_copy s token support old
  | remountFailed token failure => exact copy_live_remount_failure s token failure old
  | resume key => exact copy_live_resume s key old
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact copy_live_start_ack s _ _ support old | split | dsimp only

theorem internal_copy_targets_live (s : State) (intent : Internal) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact copy_live_retry_ack s support old
  | drain => exact copy_live_drain s support old
  | delivery origin => exact copy_live_delivery s origin support old
  | copy origin => exact copy_live_copy s origin support old
  | cut id =>
    have safe := publish_copy_targets_live s (cutCore s.core) 0 old (copy_authority_plan_cut_core s support)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only
  | activate id buffer =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.activate id buffer)) 0 old (copy_authority_plan_reload s support _)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only
  | revertPending id =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.revert id)) 0 old (copy_authority_plan_reload s support _)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only
  | abandonCut id =>
    have safe := publish_copy_targets_live s (reloadStep s.core (.abortCandidate id)) 0 old (copy_authority_plan_reload s support _)
    simp only [executeInternal]
    repeat' first | exact old | exact safe | split | dsimp only

theorem event_copy_targets_live (s : State) (event : Event) (support : CopyTargetSupport s) (old : CopyTargetsLive s.core) :
    CopyTargetsLive (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_copy_targets_live s message support old
  | internal intent => exact internal_copy_targets_live s intent support old

structure CopyAuthorityContext (s : State) : Prop where
  support : CopyTargetSupport s
  cut : ActivationSafety.CutIdentity s.core
  live : CopyTargetsLive s.core

theorem event_copy_authority_context (s : State) (event : Event) (old : CopyAuthorityContext s) :
    CopyAuthorityContext (eventStep s event).state :=
  ⟨⟨event_copy_binding s event old.support.binding old.support.paused,
     event_profile s event old.support.profiles,
     event_local_paused s event old.cut old.support.paused,
     event_exclusive s event old.support.exclusive⟩,
   event_cut_identity s event old.cut,event_copy_targets_live s event old.support old.live⟩

theorem trace_copy_authority_context (s : State) (events : List Event) (old : CopyAuthorityContext s) :
    CopyAuthorityContext (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_copy_authority_context s event old)

/-- Retained-copy app authority is outside logical quarantine/retirement after
arbitrary checked-boot events. Bytes are sourced from the coordinator journal;
physical isolation/termination and the flying-intent converse remain separate. -/
theorem boot_trace_copy_targets_live (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    CopyTargetsLive (trace initial events).core := by
  have support : CopyTargetSupport initial :=
    ⟨boot_trace_copy_binding binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
     boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial booted,
     boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted,
     boot_trace_exclusive binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted⟩
  have seed : CopyTargetsLive initial.core := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro copy stored
      cases stored
    · simp at booted
  have cut := boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  exact (trace_copy_authority_context initial events ⟨support,cut,seed⟩).live
end LakeportSession.Supervisor.Driver
