import LakeportSession.Supervisor.DriverCommitCalls
import LakeportSession.Supervisor.DriverBrokerLifecycle
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_commit_absent_other (s : State) (message : External)
    (notCopied : ∀ copy, message ≠ .copied copy) : CommitAbsent (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_commit_absent s token
  | accepted reply =>
    exact accept_commit_absent s reply
  | trapped token failure =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.trapped token failure)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_commit_absent s (presentationFailedCore s.core pub) 0 (presentation_failure_commit_free s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_commit_absent s pub none
  | presented token commit count empty =>
    exact publish_commit_absent s (presentedReply s.core token commit count empty) 0
      (prepare_commit_free s.core (.presented token commit count empty) (by intros; simp))
  | copied copy => exact False.elim (notCopied copy rfl)
  | copyFailed token =>
    exact fail_copy_commit_absent s token
  | completion binding origin principal payload =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_commit_absent s .stale | exact start_ack_commit_absent s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_commit_absent s token failure
  | resume key =>
    exact resume_commit_absent s key
  | typedPlan bytes =>
    have safe := publish_commit_absent s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (by apply prepare_commit_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_commit_absent s (reloadStep s.core (.abortCandidate id)) 0 (reload_no_commit s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_commit_absent s (offerCore s.core candidate) 0 (offer_commit_free s.core _)
    simp only [receive]
    repeat' first | exact denied_commit_absent s .stale | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_commit_absent s (reloadStep s.core (.loaded token effects)) 0 (reload_no_commit s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_commit_absent s (checkpointCore s.core token checkpoint) 0 (checkpoint_commit_free s.core _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact denied_commit_absent s .stale
    | some reload =>
      have safe := publish_commit_absent s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (reload_no_commit s.core _)
      simp only [receive,hr]
      repeat' first | exact denied_commit_absent s .stale | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_commit_absent s (reloadStep s.core (.activationAck token)) 0 (reload_no_commit s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_commit_absent (s : State) (intent : Internal)  : CommitAbsent (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_commit_absent s
  | drain => exact drain_commit_absent s
  | delivery origin => exact delivery_commit_absent s origin
  | copy origin => exact copy_commit_absent s origin
  | cut id =>
    have safe := publish_commit_absent s (cutCore s.core) 0 (cut_commit_free s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_commit_absent s .stale | dsimp only | split
  | activate id buffer =>
    have safe := publish_commit_absent s (reloadStep s.core (.activate id buffer)) 0 (reload_no_commit s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_commit_absent s .stale | dsimp only | split
  | revertPending id =>
    have safe := publish_commit_absent s (reloadStep s.core (.revert id)) 0 (reload_no_commit s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_commit_absent s .stale | dsimp only | split
  | abandonCut id =>
    have safe := publish_commit_absent s (reloadStep s.core (.abortCandidate id)) 0 (reload_no_commit s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_commit_absent s .stale | dsimp only | split

theorem event_commit_message (s : State) (event : Event) (id : OriginId)
    (member : Action.commitBegin id ∈ (eventStep s event).actions) :
    ∃ copy, event = .external (.copied copy) := by
  cases event with
  | external message =>
    cases message
    case copied copy => exact ⟨copy,rfl⟩
    all_goals
      apply False.elim
      refine receive_commit_absent_other s _ ?_ id member
      intros; simp
  | internal intent => exact False.elim (internal_commit_absent s intent id member)
end LakeportSession.Supervisor.Driver
