import LakeportSession.Supervisor.DriverForeignCalls
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_foreign (s : State) (message : External) (old : ForeignPurpose s.core) :
    ForeignPurpose (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | trapped token failure =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.trapped token failure)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | presentationFailed pub =>
    have safe := foreign_publish s (presentationFailedCore s.core pub) (0) old (foreign_presentation_failure s.core pub old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | remountPrepared token generation buffer =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | presented token commit count empty =>
    have safe := foreign_publish s (presentedReply s.core token commit count empty) (0) old (foreign_presented s.core token commit count empty old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | copied copy =>
    have safe := foreign_publish s (copied s.core copy) (copy.token.nonce) old (foreign_copied s.core copy old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | completion binding origin principal payload =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.completion binding origin principal payload)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | observeHost binding idle transient =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.observeHost binding idle transient)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | dispatchUnknown binding origin =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | typedPlan bytes =>
    have safe := foreign_publish s (Supervisor.prepare s.core (.typedPlan bytes)) (0) old (foreign_prepare s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | abortCandidate id =>
    have safe := foreign_publish s (reloadStep s.core (.abortCandidate id)) (0) old (foreign_reload s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | loaded token effects =>
    have safe := foreign_publish s (reloadStep s.core (.loaded token effects)) (0) old (foreign_reload s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | checkpoint token checkpoint =>
    have safe := foreign_publish s (checkpointCore s.core token checkpoint) (0) old (foreign_checkpoint s.core token checkpoint old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | activationAck token =>
    have safe := foreign_publish s (reloadStep s.core (.activationAck token)) (0) old (foreign_reload s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | offer candidate profile =>
    have safe := foreign_publish s (offerCore s.core candidate) (0) old (foreign_offer s.core candidate old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | validate token receipts dispositions commands buffer claim =>
    have safe := foreign_publish s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) (0) old (foreign_reload s.core _ old)
    simp only [receive]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | rejected token => exact foreign_reject_call s token old
  | accepted reply => exact foreign_accept_call s reply old
  | hostAck pub => exact foreign_start_ack_call s pub none old
  | copyFailed token => exact foreign_fail_copy_call s token old
  | remountFailed token failure => exact foreign_remount_failure_call s token failure old
  | resume key => exact foreign_resume_call s key old
  | remounted token =>
    simp only [receive]
    repeat' first
      | exact foreign_start_ack_call s _ _ old
      | exact foreign_denied s .stale old
      | split
      | dsimp only

theorem internal_foreign (s : State) (intent : Internal) (old : ForeignPurpose s.core) :
    ForeignPurpose (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact foreign_retry_ack_call s old
  | drain => exact foreign_drain_call s old
  | delivery origin => exact foreign_delivery_call s origin old
  | copy origin => exact foreign_copy_call s origin old
  | cut id =>
    have safe := foreign_publish s (cutCore s.core) 0 old (foreign_cut s.core old)
    simp only [executeInternal]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | activate id buffer =>
    have safe := foreign_publish s (reloadStep s.core (.activate id buffer)) 0 old (foreign_reload s.core _ old)
    simp only [executeInternal]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | revertPending id =>
    have safe := foreign_publish s (reloadStep s.core (.revert id)) 0 old (foreign_reload s.core _ old)
    simp only [executeInternal]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only
  | abandonCut id =>
    have safe := foreign_publish s (reloadStep s.core (.abortCandidate id)) 0 old (foreign_reload s.core _ old)
    simp only [executeInternal]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only

theorem event_foreign (s : State) (event : Event) (old : ForeignPurpose s.core) :
    ForeignPurpose (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_foreign s message old
  | internal intent => exact internal_foreign s intent old

theorem trace_foreign (s : State) (events : List Event) (old : ForeignPurpose s.core) :
    ForeignPurpose (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_foreign s event old)

theorem boot_trace_foreign (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    ForeignPurpose (trace initial events).core := by
  apply trace_foreign
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    exact foreign_empty _ rfl
  · simp at booted
end LakeportSession.Supervisor.Driver
