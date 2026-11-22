import LakeportSession.Supervisor.DriverValidationControls
import LakeportSession.Supervisor.DriverPausedStates
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety
theorem resume_validated (s : State) (key : RetryKey) (_health : LocalPausedInv s.core) (old : ValidatedDomain s.core) :
    ValidatedDomain (resume s key).state.core := by
  unfold resume
  split
  · exact old
  · cases key <;> exact old

theorem remount_failure_validated (s : State) (token : Token) (failure : RemountFailure) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) :
    ValidatedDomain (firstRemountFailure s token failure).state.core := by
  have published := publish_validated_domain s (fault s.core) 0 health old (fault_validated_domain s.core health old) (journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact published | split | dsimp only
theorem start_ack_validated (s : State) (pub : Publication) (remount : Option Token) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (startAck s pub remount).state.core := by
  have safe := publish_validated_domain s (ackCore s.core pub) 0 health old (ack_validated_domain s.core _ old) (by apply journal_ack_core)
  simp only [startAck]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem retry_ack_validated (s : State) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact old
  | some previous =>
    have safe := publish_validated_domain s (ackCore s.core previous.publication) 0 health old (ack_validated_domain s.core _ old) (by apply journal_ack_core)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact old | dsimp only | split

theorem drain_validated (s : State) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (startDrain s).state.core := by
  have safe := publish_validated_domain s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 health old (raw_prepare_validated_domain s.core _ health old) (by apply prepare_journal)
  simp only [startDrain]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem delivery_validated (s : State) (id : OriginId) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (startDelivery s id).state.core := by
  have safe := publish_validated_domain s (deliveryCore s.core id) 0 health old (delivery_validated_domain s.core _ old) (by apply journal_delivery_core)
  simp only [startDelivery]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem copy_validated (s : State) (id : OriginId) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (startCopy s id).state.core := by
  have safe := publish_validated_domain s (requestCopy s.core id) 0 health old (copy_request_validated_domain s.core _ old) (by apply journal_request_copy)
  simp only [startCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem reject_validated (s : State) (token : Token) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (rejectCall s token).state.core := by
  have safe := publish_validated_domain s (Supervisor.prepare s.core (.rejected token)) 0 health old (raw_prepare_validated_domain s.core _ health old) (by apply prepare_journal)
  simp only [rejectCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem fail_copy_validated (s : State) (token : Token) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (failCopy s token).state.core := by
  have safe := publish_validated_domain s (Supervisor.prepare s.core (.copyFailed token)) 0 health old (raw_prepare_validated_domain s.core _ health old) (by apply prepare_journal)
  simp only [failCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem accept_validated (s : State) (reply : Accepted) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (acceptCall s reply).state.core := by
  have safe := publish_validated_domain s (acceptCore s.core reply) 0 health old (accepted_validated_domain s.core _ health old) (by apply journal_accept_core)
  simp only [acceptCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem receive_validated (s : State) (message : External) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_validated s token health old
  | accepted reply =>
    exact accept_validated s reply health old
  | trapped token failure =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.trapped token failure)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_validated_domain s (presentationFailedCore s.core pub) 0 health old (by apply presentation_failure_validated_domain; exact health; exact old) (by apply journal_presentation_failure_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_validated s pub none health old
  | presented token commit count empty =>
    have safe := publish_validated_domain s (presentedReply s.core token commit count empty) 0 health old (by apply presented_validated_domain; exact health; exact old) (by apply journal_presented)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_validated_domain s (copied s.core copy) copy.token.nonce health old (by apply copied_validated_domain; exact old) (by apply journal_copied)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_validated s token health old
  | completion binding origin principal payload =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_validated s _ _ health old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_validated s token failure health old
  | resume key =>
    exact resume_validated s key health old
  | typedPlan bytes =>
    have safe := publish_validated_domain s (Supervisor.prepare s.core (.typedPlan bytes)) 0 health old (by apply raw_prepare_validated_domain; exact health; exact old) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_validated_domain s (reloadStep s.core (.abortCandidate id)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_validated_domain s (offerCore s.core candidate) 0 health old (by apply offer_validated_domain; exact old) (by apply journal_offer_core)
    simp only [receive]
    repeat' first | exact old | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_validated_domain s (reloadStep s.core (.loaded token effects)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_validated_domain s (checkpointCore s.core token checkpoint) 0 health old (by apply checkpoint_validated_domain; exact old) (by apply journal_checkpoint_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_validated_domain s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
      simp only [receive,hr]
      repeat' first | exact old | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_validated_domain s (reloadStep s.core (.activationAck token)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_validated (s : State) (intent : Internal) (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) : ValidatedDomain (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_validated s health old
  | drain => exact drain_validated s health old
  | delivery origin => exact delivery_validated s origin health old
  | copy origin => exact copy_validated s origin health old
  | cut id =>
    have safe := publish_validated_domain s (cutCore s.core) 0 health old (by apply cut_validated_domain; exact old) (by apply journal_cut_core)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_validated_domain s (reloadStep s.core (.activate id buffer)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_validated_domain s (reloadStep s.core (.revert id)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_validated_domain s (reloadStep s.core (.abortCandidate id)) 0 health old (by apply raw_reload_validated_domain; exact old) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split


theorem event_validated_domain (s : State) (event : Event) (health : LocalPausedInv s.core)
    (old : ValidatedDomain s.core) : ValidatedDomain (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_validated s message health old
  | internal intent => exact internal_validated s intent health old

theorem trace_validated_domain_driver (s : State) (events : List Event) (identity : CutIdentity s.core)
    (health : LocalPausedInv s.core) (old : ValidatedDomain s.core) :
    ValidatedDomain (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih =>
    exact ih _ (event_cut_identity s event identity) (event_local_paused s event identity health)
      (event_validated_domain s event health old)

theorem boot_trace_validated_domain (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    ValidatedDomain (trace initial events).core := by
  apply trace_validated_domain_driver
  · exact boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  · exact boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted
  · unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro reload present active
      simp [ValidatedPhase,bootstrap] at active
    · simp at booted

end LakeportSession.Supervisor.Driver
