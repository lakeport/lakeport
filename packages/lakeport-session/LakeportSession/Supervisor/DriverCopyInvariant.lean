import LakeportSession.Supervisor.DriverCopyControls
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation CopySafety
theorem resume_copy_matches (s : State) (key : RetryKey) (old : CopyMatches s.core) :
    CopyMatches (resume s key).state.core := by
  unfold resume
  split
  · exact old
  · cases key <;> exact old

theorem remount_failure_copy_matches (s : State) (token : Token) (failure : RemountFailure) (old : CopyMatches s.core) :
    CopyMatches (firstRemountFailure s token failure).state.core := by
  have published := publish_copy_matches s (fault s.core) 0 old (copy_matches_fault s.core old) (journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact published | split | dsimp only
theorem start_ack_copy_matches (s : State) (pub : Publication) (remount : Option Token) (old : CopyMatches s.core) : CopyMatches (startAck s pub remount).state.core := by
  have safe := publish_copy_matches s (ackCore s.core pub) 0 old (copy_matches_ack_core s.core _ old) (by apply journal_ack_core)
  simp only [startAck]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem retry_ack_copy_matches (s : State) (old : CopyMatches s.core) : CopyMatches (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact old
  | some previous =>
    have safe := publish_copy_matches s (ackCore s.core previous.publication) 0 old (copy_matches_ack_core s.core _ old) (by apply journal_ack_core)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact old | dsimp only | split

theorem drain_copy_matches (s : State) (old : CopyMatches s.core) : CopyMatches (startDrain s).state.core := by
  have safe := publish_copy_matches s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (copy_matches_prepare s.core _ old) (by apply prepare_journal)
  simp only [startDrain]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem delivery_copy_matches (s : State) (id : OriginId) (old : CopyMatches s.core) : CopyMatches (startDelivery s id).state.core := by
  have safe := publish_copy_matches s (deliveryCore s.core id) 0 old (copy_matches_delivery_core s.core _ old) (by apply journal_delivery_core)
  simp only [startDelivery]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem copy_copy_matches (s : State) (id : OriginId) (old : CopyMatches s.core) : CopyMatches (startCopy s id).state.core := by
  have safe := publish_copy_matches s (requestCopy s.core id) 0 old (copy_matches_request s.core _ old) (by apply journal_request_copy)
  simp only [startCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem reject_copy_matches (s : State) (token : Token) (old : CopyMatches s.core) : CopyMatches (rejectCall s token).state.core := by
  have safe := publish_copy_matches s (Supervisor.prepare s.core (.rejected token)) 0 old (copy_matches_prepare s.core _ old) (by apply prepare_journal)
  simp only [rejectCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem fail_copy_copy_matches (s : State) (token : Token) (old : CopyMatches s.core) : CopyMatches (failCopy s token).state.core := by
  have safe := publish_copy_matches s (Supervisor.prepare s.core (.copyFailed token)) 0 old (copy_matches_prepare s.core _ old) (by apply prepare_journal)
  simp only [failCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem accept_copy_matches (s : State) (reply : Accepted) (old : CopyMatches s.core) : CopyMatches (acceptCall s reply).state.core := by
  have safe := publish_copy_matches s (acceptCore s.core reply) 0 old (copy_matches_accept_core s.core _ old) (by apply journal_accept_core)
  simp only [acceptCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem receive_copy_matches (s : State) (message : External) (old : CopyMatches s.core) : CopyMatches (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_copy_matches s token old
  | accepted reply =>
    exact accept_copy_matches s reply old
  | trapped token failure =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.trapped token failure)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_copy_matches s (presentationFailedCore s.core pub) 0 old (by apply copy_matches_presentation_failure_core; exact old) (by apply journal_presentation_failure_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_copy_matches s pub none old
  | presented token commit count empty =>
    have safe := publish_copy_matches s (presentedReply s.core token commit count empty) 0 old (by apply copy_matches_presented; exact old) (by apply journal_presented)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_copy_matches s (copied s.core copy) copy.token.nonce old (by apply copy_matches_copied; exact old) (by apply journal_copied)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_copy_matches s token old
  | completion binding origin principal payload =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_copy_matches s _ _ old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_copy_matches s token failure old
  | resume key =>
    exact resume_copy_matches s key old
  | typedPlan bytes =>
    have safe := publish_copy_matches s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old (by apply copy_matches_prepare; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_copy_matches s (reloadStep s.core (.abortCandidate id)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_copy_matches s (offerCore s.core candidate) 0 old (by apply copy_matches_offer_core; exact old) (by apply journal_offer_core)
    simp only [receive]
    repeat' first | exact old | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_copy_matches s (reloadStep s.core (.loaded token effects)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_copy_matches s (checkpointCore s.core token checkpoint) 0 old (by apply copy_matches_checkpoint_core; exact old) (by apply journal_checkpoint_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_copy_matches s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
      simp only [receive,hr]
      repeat' first | exact old | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_copy_matches s (reloadStep s.core (.activationAck token)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_copy_matches (s : State) (intent : Internal) (old : CopyMatches s.core) : CopyMatches (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_copy_matches s old
  | drain => exact drain_copy_matches s old
  | delivery origin => exact delivery_copy_matches s origin old
  | copy origin => exact copy_copy_matches s origin old
  | cut id =>
    have safe := publish_copy_matches s (cutCore s.core) 0 old (by apply copy_matches_cut_core; exact old) (by apply journal_cut_core)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_copy_matches s (reloadStep s.core (.activate id buffer)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_copy_matches s (reloadStep s.core (.revert id)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_copy_matches s (reloadStep s.core (.abortCandidate id)) 0 old (by apply copy_matches_reload; exact old) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split


theorem event_copy_matches (s : State) (event : Event) (old : CopyMatches s.core) :
    CopyMatches (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_copy_matches s message old
  | internal intent => exact internal_copy_matches s intent old

theorem trace_copy_matches (s : State) (events : List Event) (old : CopyMatches s.core) :
    CopyMatches (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_copy_matches s event old)

theorem boot_trace_copy_matches (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    CopyMatches (trace initial events).core := by
  apply trace_copy_matches
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    intro copy stored
    cases stored
  · simp at booted

end LakeportSession.Supervisor.Driver
