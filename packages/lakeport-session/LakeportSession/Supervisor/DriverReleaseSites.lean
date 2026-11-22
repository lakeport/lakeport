import LakeportSession.Supervisor.DriverReleaseCalls
import LakeportSession.Supervisor.DriverBrokerLifecycle
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem receive_release_absent_other (s : State) (message : External)
    (notPresented : ∀ token commit count ready, message ≠ .presented token commit count ready) : ReleaseAbsent (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_release_absent s token
  | accepted reply =>
    exact accept_release_absent s reply
  | trapped token failure =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.trapped token failure)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_release_absent s (presentationFailedCore s.core pub) 0 (presentation_failure_release_free s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_release_absent s pub none
  | presented token commit count empty => exact False.elim (notPresented token commit count empty rfl)
  | copied copy =>
    have safe := publish_release_absent s (copied s.core copy) copy.token.nonce (prepare_release_free s.core (.copied copy) (by intros; simp))
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_release_absent s token
  | completion binding origin principal payload =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact denied_release_absent s .stale | exact start_ack_release_absent s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_release_absent s token failure
  | resume key =>
    exact resume_release_absent s key
  | typedPlan bytes =>
    have safe := publish_release_absent s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (by apply prepare_release_free <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_release_absent s (reloadStep s.core (.abortCandidate id)) 0 (reload_no_release s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_release_absent s (offerCore s.core candidate) 0 (offer_release_free s.core _)
    simp only [receive]
    repeat' first | exact denied_release_absent s .stale | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_release_absent s (reloadStep s.core (.loaded token effects)) 0 (reload_no_release s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_release_absent s (checkpointCore s.core token checkpoint) 0 (checkpoint_release_free s.core _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact denied_release_absent s .stale
    | some reload =>
      have safe := publish_release_absent s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (reload_no_release s.core _)
      simp only [receive,hr]
      repeat' first | exact denied_release_absent s .stale | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_release_absent s (reloadStep s.core (.activationAck token)) 0 (reload_no_release s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_release_absent (s : State) (intent : Internal)  : ReleaseAbsent (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_release_absent s
  | drain => exact drain_release_absent s
  | delivery origin => exact delivery_release_absent s origin
  | copy origin => exact copy_release_absent s origin
  | cut id =>
    have safe := publish_release_absent s (cutCore s.core) 0 (cut_release_free s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_release_absent s .stale | dsimp only | split
  | activate id buffer =>
    have safe := publish_release_absent s (reloadStep s.core (.activate id buffer)) 0 (reload_no_release s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_release_absent s .stale | dsimp only | split
  | revertPending id =>
    have safe := publish_release_absent s (reloadStep s.core (.revert id)) 0 (reload_no_release s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_release_absent s .stale | dsimp only | split
  | abandonCut id =>
    have safe := publish_release_absent s (reloadStep s.core (.abortCandidate id)) 0 (reload_no_release s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact denied_release_absent s .stale | dsimp only | split

theorem event_release_provenance (s : State) (event : Event) (id : OriginId)
    (member : Action.releaseRecorded id ∈ (eventStep s event).actions) :
    ∃ token commit count ready, event = .external (.presented token commit count ready) ∧
      matching s.core token = true ∧ token.purpose = .presentationAck ∧
      ∃ publication, s.core.awaiting = some publication ∧ publication.presentation = commit ∧
        publication.origins.length = count ∧ id ∈ publication.origins := by
  cases event
  case external message =>
    cases message
    case presented token commit count ready =>
      have raw := finish_release_source s.core (presentedReply s.core token commit count ready) 0 id member
      exact ⟨token,commit,count,ready,rfl,presented_release_provenance s.core token commit count ready id raw⟩
    all_goals
      apply False.elim
      refine receive_release_absent_other s _ ?_ id member
      intros; simp
  case internal intent => exact False.elim (internal_release_absent s intent id member)

/-- Actual newly appended broker release membership, not merely an offered
instruction, has the same correlated Presented provenance. -/
theorem event_newly_released_provenance (s : State) (event : Event) (id : OriginId)
    (member : id ∈ (eventStep s event).state.core.broker.released)
    (fresh : id ∉ s.core.broker.released) :
    ∃ token commit count ready, event = .external (.presented token commit count ready) ∧
      matching s.core token = true ∧ token.purpose = .presentationAck ∧
      ∃ publication, s.core.awaiting = some publication ∧ publication.presentation = commit ∧
        publication.origins.length = count ∧ id ∈ publication.origins := by
  rw [event_broker_embedding] at member
  rcases broker_run_release_delta s.core.broker (eventStep s event).actions id member with old | released
  · exact False.elim (fresh old)
  · exact event_release_provenance s event id released
end LakeportSession.Supervisor.Driver
