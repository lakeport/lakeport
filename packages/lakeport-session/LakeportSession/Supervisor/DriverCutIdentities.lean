import LakeportSession.Supervisor.DriverCutIdentityCore
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety
theorem resume_cut_identity (s : State) (key : RetryKey) (old : CutIdentity s.core) :
    CutIdentity (resume s key).state.core := by
  unfold resume
  split
  · exact old
  · cases key <;> exact old

theorem remount_failure_cut_identity (s : State) (token : Token) (failure : RemountFailure) (old : CutIdentity s.core) :
    CutIdentity (firstRemountFailure s token failure).state.core := by
  have published := publish_cut_identity s (fault s.core) 0 old (cut_identity_fault s.core old)
  simp only [firstRemountFailure]
  repeat' first | exact old | exact published | split | dsimp only
theorem start_ack_cut_identity (s : State) (pub : Publication) (remount : Option Token) (old : CutIdentity s.core) : CutIdentity (startAck s pub remount).state.core := by
  have safe := publish_cut_identity s (ackCore s.core pub) 0 old (identity_ack_core s.core _ old)
  simp only [startAck]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem retry_ack_cut_identity (s : State) (old : CutIdentity s.core) : CutIdentity (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact old
  | some previous =>
    have safe := publish_cut_identity s (ackCore s.core previous.publication) 0 old (identity_ack_core s.core _ old)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact old | dsimp only | split

theorem drain_cut_identity (s : State) (old : CutIdentity s.core) : CutIdentity (startDrain s).state.core := by
  have safe := publish_cut_identity s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (cut_identity_prepare s.core _ old)
  simp only [startDrain]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem delivery_cut_identity (s : State) (id : OriginId) (old : CutIdentity s.core) : CutIdentity (startDelivery s id).state.core := by
  have safe := publish_cut_identity s (deliveryCore s.core id) 0 old (identity_delivery_core s.core _ old)
  simp only [startDelivery]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem copy_cut_identity (s : State) (id : OriginId) (old : CutIdentity s.core) : CutIdentity (startCopy s id).state.core := by
  have safe := publish_cut_identity s (requestCopy s.core id) 0 old (cut_identity_copy s.core _ old)
  simp only [startCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem reject_cut_identity (s : State) (token : Token) (old : CutIdentity s.core) : CutIdentity (rejectCall s token).state.core := by
  have safe := publish_cut_identity s (Supervisor.prepare s.core (.rejected token)) 0 old (cut_identity_prepare s.core _ old)
  simp only [rejectCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem fail_copy_cut_identity (s : State) (token : Token) (old : CutIdentity s.core) : CutIdentity (failCopy s token).state.core := by
  have safe := publish_cut_identity s (Supervisor.prepare s.core (.copyFailed token)) 0 old (cut_identity_prepare s.core _ old)
  simp only [failCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem accept_cut_identity (s : State) (reply : Accepted) (old : CutIdentity s.core) : CutIdentity (acceptCall s reply).state.core := by
  have safe := publish_cut_identity s (acceptCore s.core reply) 0 old (identity_accept_core s.core _ old)
  simp only [acceptCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem receive_cut_identity (s : State) (message : External) (old : CutIdentity s.core) : CutIdentity (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_cut_identity s token old
  | accepted reply =>
    exact accept_cut_identity s reply old
  | trapped token failure =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.trapped token failure)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_cut_identity s (presentationFailedCore s.core pub) 0 old (by apply identity_presentation_failure_core; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_cut_identity s pub none old
  | presented token commit count empty =>
    have safe := publish_cut_identity s (presentedReply s.core token commit count empty) 0 old (by apply cut_identity_presented; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_cut_identity s (copied s.core copy) copy.token.nonce old (by apply cut_identity_copied; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_cut_identity s token old
  | completion binding origin principal payload =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact old | exact start_ack_cut_identity s _ _ old | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_cut_identity s token failure old
  | resume key =>
    exact resume_cut_identity s key old
  | typedPlan bytes =>
    have safe := publish_cut_identity s (Supervisor.prepare s.core (.typedPlan bytes)) 0 old (by apply cut_identity_prepare; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_cut_identity s (reloadStep s.core (.abortCandidate id)) 0 old (by apply cut_identity_reload; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_cut_identity s (offerCore s.core candidate) 0 old (by apply identity_offer_core; exact old)
    simp only [receive]
    repeat' first | exact old | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_cut_identity s (reloadStep s.core (.loaded token effects)) 0 old (by apply cut_identity_reload; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_cut_identity s (checkpointCore s.core token checkpoint) 0 old (by apply identity_checkpoint_core; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact old
    | some reload =>
      have safe := publish_cut_identity s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 old (by apply cut_identity_reload; exact old)
      simp only [receive,hr]
      repeat' first | exact old | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_cut_identity s (reloadStep s.core (.activationAck token)) 0 old (by apply cut_identity_reload; exact old)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_cut_identity (s : State) (intent : Internal) (old : CutIdentity s.core) : CutIdentity (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_cut_identity s old
  | drain => exact drain_cut_identity s old
  | delivery origin => exact delivery_cut_identity s origin old
  | copy origin => exact copy_cut_identity s origin old
  | cut id =>
    have safe := publish_cut_identity s (cutCore s.core) 0 old (by apply identity_cut_core; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | activate id buffer =>
    have safe := publish_cut_identity s (reloadStep s.core (.activate id buffer)) 0 old (by apply cut_identity_reload; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | revertPending id =>
    have safe := publish_cut_identity s (reloadStep s.core (.revert id)) 0 old (by apply cut_identity_reload; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split
  | abandonCut id =>
    have safe := publish_cut_identity s (reloadStep s.core (.abortCandidate id)) 0 old (by apply cut_identity_reload; exact old)
    simp only [executeInternal]
    repeat' first | exact safe | exact old | dsimp only | split

theorem event_cut_identity (s : State) (event : Event) (old : CutIdentity s.core) :
    CutIdentity (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_cut_identity s message old
  | internal intent => exact internal_cut_identity s intent old

theorem trace_cut_identity (s : State) (events : List Event) (old : CutIdentity s.core) :
    CutIdentity (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_cut_identity s event old)

theorem boot_trace_cut_identity (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    CutIdentity (trace s events).core := by
  apply trace_cut_identity
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst s
    exact cut_identity_empty _ rfl
  · simp at booted
end LakeportSession.Supervisor.Driver
