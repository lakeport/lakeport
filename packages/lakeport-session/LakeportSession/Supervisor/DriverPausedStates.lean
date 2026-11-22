import LakeportSession.Supervisor.DriverPausedCore
import LakeportSession.Supervisor.DriverCutIdentities
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety
theorem resume_local_paused (s : State) (key : RetryKey) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) :
    LocalPausedInv (resume s key).state.core := by
  unfold resume
  split
  · exact old
  · cases key <;> exact old

theorem remount_failure_local_paused (s : State) (token : Token) (failure : RemountFailure) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) :
    LocalPausedInv (firstRemountFailure s token failure).state.core := by
  have published := publish_local_paused s (fault s.core) 0 old (local_paused_fault s.core old)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact published | split | dsimp only
theorem start_ack_local_paused (s : State) (pub : Publication) (remount : Option Token) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (startAck s pub remount).state.core := by
  have safe := publish_local_paused s (ackCore s.core pub) 0 old (paused_ack_core s.core _ old)
  simp only [startAck]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem retry_ack_local_paused (s : State) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact old
  | some previous =>
    have safe := publish_local_paused s (ackCore s.core previous.publication) 0 old (paused_ack_core s.core _ old)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact old | dsimp only | split

theorem drain_local_paused (s : State) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (startDrain s).state.core := by
  have safe := publish_local_paused s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (local_paused_prepare s.core _ _identity old)
  simp only [startDrain]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem delivery_local_paused (s : State) (id : OriginId) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (startDelivery s id).state.core := by
  have safe := publish_local_paused s (deliveryCore s.core id) 0 old (paused_delivery_core s.core _ old)
  simp only [startDelivery]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem copy_local_paused (s : State) (id : OriginId) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (startCopy s id).state.core := by
  have safe := publish_local_paused s (requestCopy s.core id) 0 old (local_paused_requestCopy s.core _ old)
  simp only [startCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem reject_local_paused (s : State) (token : Token) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (rejectCall s token).state.core := by
  have safe := publish_local_paused s (Supervisor.prepare s.core (.rejected token)) 0 old (local_paused_prepare s.core _ _identity old)
  simp only [rejectCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem fail_copy_local_paused (s : State) (token : Token) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (failCopy s token).state.core := by
  have safe := publish_local_paused s (Supervisor.prepare s.core (.copyFailed token)) 0 old (local_paused_prepare s.core _ _identity old)
  simp only [failCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem accept_local_paused (s : State) (reply : Accepted) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (acceptCall s reply).state.core := by
  have safe := publish_local_paused s (acceptCore s.core reply) 0 old (paused_accept_core s.core _ old)
  simp only [acceptCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem receive_local_paused (s : State) (message : External) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_local_paused s token _identity old
  | accepted reply =>
    exact accept_local_paused s reply _identity old
  | trapped token failure =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.trapped token failure)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_local_paused s (presentationFailedCore s.core pub) 0 old (by apply paused_presentation_failure_core; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_local_paused s pub none _identity old
  | presented token commit count empty =>
    have safe := publish_local_paused s (presentedReply s.core token commit count empty) 0 old (by apply local_paused_presented; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_local_paused s (copied s.core copy) copy.token.nonce old (by apply local_paused_copied; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_local_paused s token _identity old
  | completion binding origin principal payload =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_local_paused s _ _ _identity old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_local_paused s token failure _identity old
  | resume key =>
    exact resume_local_paused s key _identity old
  | typedPlan bytes =>
    have safe := publish_local_paused s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old (by apply local_paused_prepare; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_local_paused s (reloadStep s.core (.abortCandidate id)) 0 old (by apply local_paused_reload; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_local_paused s (offerCore s.core candidate) 0 old (by apply paused_offer_core; exact old)
    simp only [receive]
    repeat' first | exact old | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_local_paused s (reloadStep s.core (.loaded token effects)) 0 old (by apply local_paused_reload; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_local_paused s (checkpointCore s.core token checkpoint) 0 old (by apply paused_checkpoint_core; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_local_paused s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old (by apply local_paused_reload; exact _identity; exact old)
      simp only [receive,hr]
      repeat' first | exact old | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_local_paused s (reloadStep s.core (.activationAck token)) 0 old (by apply local_paused_reload; exact _identity; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_local_paused (s : State) (intent : Internal) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) : LocalPausedInv (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_local_paused s _identity old
  | drain => exact drain_local_paused s _identity old
  | delivery origin => exact delivery_local_paused s origin _identity old
  | copy origin => exact copy_local_paused s origin _identity old
  | cut id =>
    have safe := publish_local_paused s (cutCore s.core) 0 old (by apply paused_cut_core; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_local_paused s (reloadStep s.core (.activate id buffer)) 0 old (by apply local_paused_reload; exact _identity; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_local_paused s (reloadStep s.core (.revert id)) 0 old (by apply local_paused_reload; exact _identity; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_local_paused s (reloadStep s.core (.abortCandidate id)) 0 old (by apply local_paused_reload; exact _identity; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split


theorem event_local_paused (s : State) (event : Event) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) :
    LocalPausedInv (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_local_paused s message _identity old
  | internal intent => exact internal_local_paused s intent _identity old

theorem trace_local_paused (s : State) (events : List Event) (_identity : CutIdentity s.core) (old : LocalPausedInv s.core) :
    LocalPausedInv (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_cut_identity s event _identity) (event_local_paused s event _identity old)

theorem boot_trace_local_paused (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    LocalPausedInv (trace s events).core := by
  have _identity := boot_trace_cut_identity binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile s [] booted
  apply trace_local_paused s events _identity
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst s
    exact local_paused_inactive _ rfl
  · simp at booted
end LakeportSession.Supervisor.Driver
