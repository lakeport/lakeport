import LakeportSession.Supervisor.DriverCopyBindingControls
import LakeportSession.Supervisor.DriverPausedStates
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation CopySafety
theorem resume_copy_binding (s : State) (key : RetryKey) (old : CopyCurrentBinding s.core) :
    CopyCurrentBinding (resume s key).state.core := by
  unfold resume
  split
  · exact old
  · cases key <;> exact old

theorem remount_failure_copy_binding (s : State) (token : Token) (failure : RemountFailure) (old : CopyCurrentBinding s.core) :
    CopyCurrentBinding (firstRemountFailure s token failure).state.core := by
  have published := publish_copy_binding s (fault s.core) 0 old (copy_binding_fault s.core) (journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact published | split | dsimp only
theorem start_ack_copy_binding (s : State) (pub : Publication) (remount : Option Token) (old : CopyCurrentBinding s.core) : CopyCurrentBinding (startAck s pub remount).state.core := by
  have safe := publish_copy_binding s (ackCore s.core pub) 0 old (copy_binding_ack_core s.core _ old) (by apply journal_ack_core)
  simp only [startAck]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem retry_ack_copy_binding (s : State) (old : CopyCurrentBinding s.core) : CopyCurrentBinding (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact old
  | some previous =>
    have safe := publish_copy_binding s (ackCore s.core previous.publication) 0 old (copy_binding_ack_core s.core _ old) (by apply journal_ack_core)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact old | dsimp only | split

theorem drain_copy_binding (s : State) (old : CopyCurrentBinding s.core) (health : ActivationSafety.LocalPausedInv s.core) : CopyCurrentBinding (startDrain s).state.core := by
  have safe := publish_copy_binding s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (copy_binding_prepare s.core _ old health) (by apply prepare_journal)
  simp only [startDrain]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem delivery_copy_binding (s : State) (id : OriginId) (old : CopyCurrentBinding s.core) : CopyCurrentBinding (startDelivery s id).state.core := by
  have safe := publish_copy_binding s (deliveryCore s.core id) 0 old (copy_binding_delivery_core s.core _ old) (by apply journal_delivery_core)
  simp only [startDelivery]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem copy_copy_binding (s : State) (id : OriginId) (old : CopyCurrentBinding s.core) : CopyCurrentBinding (startCopy s id).state.core := by
  have safe := publish_copy_binding s (requestCopy s.core id) 0 old (copy_binding_request s.core _ old) (by apply journal_request_copy)
  simp only [startCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem reject_copy_binding (s : State) (token : Token) (old : CopyCurrentBinding s.core) (health : ActivationSafety.LocalPausedInv s.core) : CopyCurrentBinding (rejectCall s token).state.core := by
  have safe := publish_copy_binding s (Supervisor.prepare s.core (.rejected token)) 0 old (copy_binding_prepare s.core _ old health) (by apply prepare_journal)
  simp only [rejectCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem fail_copy_copy_binding (s : State) (token : Token) (old : CopyCurrentBinding s.core) (health : ActivationSafety.LocalPausedInv s.core) : CopyCurrentBinding (failCopy s token).state.core := by
  have safe := publish_copy_binding s (Supervisor.prepare s.core (.copyFailed token)) 0 old (copy_binding_prepare s.core _ old health) (by apply prepare_journal)
  simp only [failCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem accept_copy_binding (s : State) (reply : Accepted) (old : CopyCurrentBinding s.core) : CopyCurrentBinding (acceptCall s reply).state.core := by
  have safe := publish_copy_binding s (acceptCore s.core reply) 0 old (copy_binding_accept_core s.core _ old) (by apply journal_accept_core)
  simp only [acceptCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem receive_copy_binding (s : State) (message : External) (old : CopyCurrentBinding s.core) (health : ActivationSafety.LocalPausedInv s.core) : CopyCurrentBinding (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_copy_binding s token old health
  | accepted reply =>
    exact accept_copy_binding s reply old
  | trapped token failure =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.trapped token failure)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_copy_binding s (presentationFailedCore s.core pub) 0 old (by apply copy_binding_presentation_failure_core; exact old) (by apply journal_presentation_failure_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_copy_binding s pub none old
  | presented token commit count empty =>
    have safe := publish_copy_binding s (presentedReply s.core token commit count empty) 0 old (by apply copy_binding_presented; exact old) (by apply journal_presented)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_copy_binding s (copied s.core copy) copy.token.nonce old (by apply copy_binding_copied; exact old) (by apply journal_copied)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_copy_binding s token old health
  | completion binding origin principal payload =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_copy_binding s _ _ old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_copy_binding s token failure old
  | resume key =>
    exact resume_copy_binding s key old
  | typedPlan bytes =>
    have safe := publish_copy_binding s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old (by apply copy_binding_prepare <;> assumption) (by apply prepare_journal)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_copy_binding s (reloadStep s.core (.abortCandidate id)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_copy_binding s (offerCore s.core candidate) 0 old (by apply copy_binding_offer_core; exact old) (by apply journal_offer_core)
    simp only [receive]
    repeat' first | exact old | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_copy_binding s (reloadStep s.core (.loaded token effects)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_copy_binding s (checkpointCore s.core token checkpoint) 0 old (by apply copy_binding_checkpoint_core; exact old) (by apply journal_checkpoint_core)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_copy_binding s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
      simp only [receive,hr]
      repeat' first | exact old | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_copy_binding s (reloadStep s.core (.activationAck token)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_copy_binding (s : State) (intent : Internal) (old : CopyCurrentBinding s.core) (health : ActivationSafety.LocalPausedInv s.core) : CopyCurrentBinding (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_copy_binding s old
  | drain => exact drain_copy_binding s old health
  | delivery origin => exact delivery_copy_binding s origin old
  | copy origin => exact copy_copy_binding s origin old
  | cut id =>
    have safe := publish_copy_binding s (cutCore s.core) 0 old (by apply copy_binding_cut_core; exact old) (by apply journal_cut_core)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_copy_binding s (reloadStep s.core (.activate id buffer)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_copy_binding s (reloadStep s.core (.revert id)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_copy_binding s (reloadStep s.core (.abortCandidate id)) 0 old (by apply copy_binding_reload <;> assumption) (by apply journal_reload)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split


theorem event_copy_binding (s : State) (event : Event) (old : CopyCurrentBinding s.core) (health : ActivationSafety.LocalPausedInv s.core) :
    CopyCurrentBinding (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_copy_binding s message old health
  | internal intent => exact internal_copy_binding s intent old health

theorem trace_copy_binding (s : State) (events : List Event) (old : CopyCurrentBinding s.core)
    (identity : ActivationSafety.CutIdentity s.core) (health : ActivationSafety.LocalPausedInv s.core) :
    CopyCurrentBinding (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_copy_binding s event old health) (event_cut_identity s event identity) (event_local_paused s event identity health)

theorem boot_trace_copy_binding (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    CopyCurrentBinding (trace initial events).core := by
  have seed : CopyCurrentBinding initial.core := by
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      intro copy stored
      cases stored
    · simp at booted
  exact trace_copy_binding initial events seed
    (boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted)
    (boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial [] booted)
end LakeportSession.Supervisor.Driver
