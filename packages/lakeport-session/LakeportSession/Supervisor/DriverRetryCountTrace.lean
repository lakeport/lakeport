import LakeportSession.Supervisor.DriverRetryCountRecovery
import LakeportSession.Supervisor.DriverProfiles
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_counts (s : State) (message : External) (old : RetryCounts s) (healthy : ProfileHealthy s) : RetryCounts (receive s message).state := by
  cases message with
  | input binding bytes =>
    have safe := publish_counts s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | rejected token =>
    exact rejected_counts s token old
  | accepted reply =>
    exact accepted_counts s reply old
  | trapped token failure =>
    have safe := publish_counts s (Supervisor.prepare s.core (.trapped token failure)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_counts s (presentationFailedCore s.core pub) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_counts s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | hostAck pub =>
    exact start_ack_counts s pub none old healthy
  | presented token commit count empty =>
    have safe := publish_counts s (presentedReply s.core token commit count empty) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | copied copy =>
    have safe := publish_counts s (copied s.core copy) copy.token.nonce old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | copyFailed token =>
    exact copy_failure_counts s token old
  | completion binding origin principal payload =>
    have safe := publish_counts s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_counts s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_counts s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_counts s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_counts s _ _ old healthy | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_counts s token failure old
  | resume key =>
    exact retry_counts_resume s key old
  | typedPlan bytes =>
    have safe := publish_counts s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | abortCandidate id =>
    have safe := publish_counts s (reloadStep s.core (.abortCandidate id)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | offer candidate profile =>
    have safe := publish_counts s (offerCore s.core candidate) 0 old
    simp only [receive]
    repeat' first | exact old | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | loaded token effects =>
    have safe := publish_counts s (reloadStep s.core (.loaded token effects)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_counts s (checkpointCore s.core token checkpoint) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_counts s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old
      simp only [receive,hr]
      repeat' first | exact old | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split
  | activationAck token =>
    have safe := publish_counts s (reloadStep s.core (.activationAck token)) 0 old
    simp only [receive]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | dsimp only | split

theorem internal_counts (s : State) (intent : Internal) (old : RetryCounts s) (healthy : ProfileHealthy s) : RetryCounts (executeInternal s intent).state := by
  cases intent with
  | ack => exact retry_ack_counts s old
  | drain => exact drain_counts s old healthy
  | delivery origin => exact delivery_counts s origin old healthy
  | copy origin => exact copy_counts s origin old healthy
  | cut id =>
    have safe := publish_counts s (cutCore s.core) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_counts s (reloadStep s.core (.activate id buffer)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_counts s (reloadStep s.core (.revert id)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_counts s (reloadStep s.core (.abortCandidate id)) 0 old
    simp only [executeInternal]
    repeat' first | exact safe | exact counts_frame _ _ safe rfl rfl | exact old | dsimp only | split

theorem event_counts (s : State) (event : Event) (old : RetryCounts s) (healthy : ProfileHealthy s) :
    RetryCounts (eventStep s event).state := by
  cases event with
  | external message => exact receive_counts s message old healthy
  | internal intent => exact internal_counts s intent old healthy

theorem trace_counts (s : State) (events : List Event) (old : RetryCounts s) (healthy : ProfileHealthy s) :
    RetryCounts (trace s events) := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_counts s event old healthy) (event_profile s event healthy)

theorem boot_trace_counts (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State) (events : List Event)
    (admitted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    RetryCounts (trace s events) := by
  have healthy := boot_profile_healthy binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile s admitted
  apply trace_counts s events _ healthy
  unfold boot at admitted
  split at admitted
  · simp only [Except.ok.injEq] at admitted
    subst s
    exact counts_empty _ rfl
  · simp at admitted
end LakeportSession.Supervisor.Driver
