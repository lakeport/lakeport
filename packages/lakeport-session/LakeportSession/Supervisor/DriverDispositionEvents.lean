import LakeportSession.Supervisor.DriverDispositionCore
import LakeportSession.Supervisor.DriverPausedStates
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

def DomainNext (s : State) (next : Supervisor.State) : Prop :=
  DispositionFrame s.core next ∨ ¬ValidatedPhase next

theorem resume_domain_next (s : State) (key : RetryKey) (old : LocalPausedInv s.core) :
    DomainNext s (resume s key).state.core := by
  unfold resume
  split
  · exact Or.inl (disposition_frame_refl s.core)
  · cases key <;> exact Or.inl (disposition_frame_refl s.core)

theorem remount_failure_domain_next (s : State) (token : Token) (failure : RemountFailure) (old : LocalPausedInv s.core) :
    DomainNext s (firstRemountFailure s token failure).state.core := by
  have published := publish_domain_cases s (fault s.core) 0 old (domain_fault_cases s.core old) (journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact Or.inl (disposition_frame_refl s.core) | exact published | split | dsimp only
theorem start_ack_domain_next (s : State) (pub : Publication) (remount : Option Token) (old : LocalPausedInv s.core) : DomainNext s (startAck s pub remount).state.core := by
  have safe := publish_domain_cases s (ackCore s.core pub) 0 old (disposition_ack_core s.core _) (by apply journal_ack_core)
  simp only [startAck]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem retry_ack_domain_next (s : State) (old : LocalPausedInv s.core) : DomainNext s (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact Or.inl (disposition_frame_refl s.core)
  | some previous =>
    have safe := publish_domain_cases s (ackCore s.core previous.publication) 0 old (disposition_ack_core s.core _) (by apply journal_ack_core)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem drain_domain_next (s : State) (old : LocalPausedInv s.core) : DomainNext s (startDrain s).state.core := by
  have safe := publish_domain_cases s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (prepare_domain_cases s.core _ old) (by apply prepare_journal)
  simp only [startDrain]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem delivery_domain_next (s : State) (id : OriginId) (old : LocalPausedInv s.core) : DomainNext s (startDelivery s id).state.core := by
  have safe := publish_domain_cases s (deliveryCore s.core id) 0 old (disposition_delivery_core s.core _) (by apply journal_delivery_core)
  simp only [startDelivery]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem copy_domain_next (s : State) (id : OriginId) (old : LocalPausedInv s.core) : DomainNext s (startCopy s id).state.core := by
  have safe := publish_domain_cases s (requestCopy s.core id) 0 old (domain_copy s.core _) (by apply journal_request_copy)
  simp only [startCopy]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem reject_domain_next (s : State) (token : Token) (old : LocalPausedInv s.core) : DomainNext s (rejectCall s token).state.core := by
  have safe := publish_domain_cases s (Supervisor.prepare s.core (.rejected token)) 0 old (prepare_domain_cases s.core _ old) (by apply prepare_journal)
  simp only [rejectCall]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem fail_copy_domain_next (s : State) (token : Token) (old : LocalPausedInv s.core) : DomainNext s (failCopy s token).state.core := by
  have safe := publish_domain_cases s (Supervisor.prepare s.core (.copyFailed token)) 0 old (prepare_domain_cases s.core _ old) (by apply prepare_journal)
  simp only [failCopy]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem accept_domain_next (s : State) (reply : Accepted) (old : LocalPausedInv s.core) : DomainNext s (acceptCall s reply).state.core := by
  have safe := publish_domain_cases s (acceptCore s.core reply) 0 old (disposition_accept_core s.core _ old) (by apply journal_accept_core)
  simp only [acceptCall]
  repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split

theorem receive_domain_next (s : State) (message : External) (old : LocalPausedInv s.core) : DomainNext s (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_domain_next s token old
  | accepted reply =>
    exact accept_domain_next s reply old
  | trapped token failure =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.trapped token failure)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_domain_cases s (presentationFailedCore s.core pub) 0 old (by apply disposition_presentation_failure_core; exact old) (by apply journal_presentation_failure_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_domain_next s pub none old
  | presented token commit count empty =>
    have safe := publish_domain_cases s (presentedReply s.core token commit count empty) 0 old (by apply domain_presented; exact old) (by apply journal_presented)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_domain_cases s (copied s.core copy) copy.token.nonce old (by apply domain_copied) (by apply journal_copied)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_domain_next s token old
  | completion binding origin principal payload =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact Or.inl (disposition_frame_refl s.core) | exact start_ack_domain_next s _ _ old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_domain_next s token failure old
  | resume key =>
    exact resume_domain_next s key old
  | typedPlan bytes =>
    have safe := publish_domain_cases s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old (by apply prepare_domain_cases; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_domain_cases s (reloadStep s.core (.abortCandidate id)) 0 old (by apply domain_reload) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_domain_cases s (offerCore s.core candidate) 0 old (by apply disposition_offer_core) (by apply journal_offer_core)
    simp only [receive]
    repeat' first | exact Or.inl (disposition_frame_refl s.core) | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_domain_cases s (reloadStep s.core (.loaded token effects)) 0 old (by apply domain_reload) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_domain_cases s (checkpointCore s.core token checkpoint) 0 old (by apply disposition_checkpoint_core) (by apply journal_checkpoint_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact Or.inl (disposition_frame_refl s.core)
    | some reload =>
      have safe := publish_domain_cases s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old (by apply domain_reload) (by apply journal_reload)
      simp only [receive,hr]
      repeat' first | exact Or.inl (disposition_frame_refl s.core) | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_domain_cases s (reloadStep s.core (.activationAck token)) 0 old (by apply domain_reload) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_domain_next (s : State) (intent : Internal) (old : LocalPausedInv s.core) : DomainNext s (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_domain_next s old
  | drain => exact drain_domain_next s old
  | delivery origin => exact delivery_domain_next s origin old
  | copy origin => exact copy_domain_next s origin old
  | cut id =>
    have safe := publish_domain_cases s (cutCore s.core) 0 old (by apply disposition_cut_core) (by apply journal_cut_core)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split
  | activate id buffer =>
    have safe := publish_domain_cases s (reloadStep s.core (.activate id buffer)) 0 old (by apply domain_reload) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split
  | revertPending id =>
    have safe := publish_domain_cases s (reloadStep s.core (.revert id)) 0 old (by apply domain_reload) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split
  | abandonCut id =>
    have safe := publish_domain_cases s (reloadStep s.core (.abortCandidate id)) 0 old (by apply domain_reload) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl (disposition_frame_refl s.core) | dsimp only | split


theorem event_domain_next (s : State) (event : Event) (health : LocalPausedInv s.core) :
    DomainNext s (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_domain_next s message health
  | internal intent => exact internal_domain_next s intent health

theorem boot_trace_next_disposition_frame (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (event : Event) (validated : ValidatedPhase (eventStep (trace initial events) event).state.core) :
    DispositionFrame (trace initial events).core (eventStep (trace initial events) event).state.core := by
  have health := boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted
  rcases event_domain_next (trace initial events) event health with frame | inactive
  · exact frame
  · exact False.elim (inactive validated)

end LakeportSession.Supervisor.Driver
