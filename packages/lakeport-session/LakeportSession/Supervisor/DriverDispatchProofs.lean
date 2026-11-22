import LakeportSession.Supervisor.DriverGoCore
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem resume_go_matches (s : State) (key : RetryKey)  :
    GoMatches s (resume s key) := by
  unfold resume
  split
  · exact unchanged_go_matches s
  · cases key <;> exact unchanged_go_matches s

theorem remount_failure_go_matches (s : State) (token : Token) (failure : RemountFailure)  :
    GoMatches s (firstRemountFailure s token failure) := by
  have published := publish_go_matches s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first | exact unchanged_go_matches s | exact published | split | dsimp only
theorem start_ack_go_matches (s : State) (pub : Publication) (remount : Option Token)  : GoMatches s (startAck s pub remount) := by
  have safe := publish_go_matches s (ackCore s.core pub) 0
  simp only [startAck]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem retry_ack_go_matches (s : State)  : GoMatches s (retryAck s) := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact unchanged_go_matches s
  | some previous =>
    have safe := publish_go_matches s (ackCore s.core previous.publication) 0
    simp only [retryAck, hp]
    repeat' first | exact safe | exact unchanged_go_matches s | dsimp only | split

theorem drain_go_matches (s : State)  : GoMatches s (startDrain s) := by
  have safe := publish_go_matches s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem delivery_go_matches (s : State) (id : OriginId)  : GoMatches s (startDelivery s id) := by
  have safe := publish_go_matches s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem copy_go_matches (s : State) (id : OriginId)  : GoMatches s (startCopy s id) := by
  have safe := publish_go_matches s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem reject_go_matches (s : State) (token : Token)  : GoMatches s (rejectCall s token) := by
  have safe := publish_go_matches s (Supervisor.prepare s.core (.rejected token)) 0
  simp only [rejectCall]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem fail_copy_go_matches (s : State) (token : Token)  : GoMatches s (failCopy s token) := by
  have safe := publish_go_matches s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem accept_go_matches (s : State) (reply : Accepted)  : GoMatches s (acceptCall s reply) := by
  have safe := publish_go_matches s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first | exact safe | exact unchanged_go_matches s | exact unchanged_go_matches s | dsimp only | split

theorem receive_go_matches (s : State) (message : External)  : GoMatches s (receive s message) := by
  cases message with
  | input binding bytes =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_go_matches s token
  | accepted reply =>
    exact accept_go_matches s reply
  | trapped token failure =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.trapped token failure)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_go_matches s (presentationFailedCore s.core pub) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_go_matches s pub none
  | presented token commit count empty =>
    have safe := publish_go_matches s (presentedReply s.core token commit count empty) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_go_matches s (copied s.core copy) copy.token.nonce
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_go_matches s token
  | completion binding origin principal payload =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact unchanged_go_matches s | exact start_ack_go_matches s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_go_matches s token failure
  | resume key =>
    exact resume_go_matches s key
  | typedPlan bytes =>
    have safe := publish_go_matches s (Supervisor.prepare s.core (.typedPlan bytes)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_go_matches s (reloadStep s.core (.abortCandidate id)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_go_matches s (offerCore s.core candidate) 0
    simp only [receive]
    repeat' first | exact unchanged_go_matches s | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_go_matches s (reloadStep s.core (.loaded token effects)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_go_matches s (checkpointCore s.core token checkpoint) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact unchanged_go_matches s
    | some reload =>
      have safe := publish_go_matches s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0
      simp only [receive,hr]
      repeat' first | exact unchanged_go_matches s | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_go_matches s (reloadStep s.core (.activationAck token)) 0
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_go_matches (s : State) (intent : Internal)  : GoMatches s (executeInternal s intent) := by
  cases intent with
  | ack => exact retry_ack_go_matches s
  | drain => exact drain_go_matches s
  | delivery origin => exact delivery_go_matches s origin
  | copy origin => exact copy_go_matches s origin
  | cut id =>
    have safe := publish_go_matches s (cutCore s.core) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact unchanged_go_matches s | dsimp only | split
  | activate id buffer =>
    have safe := publish_go_matches s (reloadStep s.core (.activate id buffer)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact unchanged_go_matches s | dsimp only | split
  | revertPending id =>
    have safe := publish_go_matches s (reloadStep s.core (.revert id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact unchanged_go_matches s | dsimp only | split
  | abandonCut id =>
    have safe := publish_go_matches s (reloadStep s.core (.abortCandidate id)) 0
    simp only [executeInternal]
    repeat' first | exact safe | exact unchanged_go_matches s | dsimp only | split

theorem event_go_matches (s : State) (event : Event) : GoMatches s (eventStep s event) := by
  cases event with
  | external message => exact receive_go_matches s message
  | internal intent => exact internal_go_matches s intent

/-- Finite proof/extraction trace; no action history is retained in serving State. -/
def actionTrace (s : State) : List Event → List Action
  | [] => []
  | event :: rest => (eventStep s event).actions ++ actionTrace (eventStep s event).state rest

def dispatchTraceIds (s : State) : List Event → List OriginId
  | [] => []
  | event :: rest => dispatchIds (eventStep s event).directives ++ dispatchTraceIds (eventStep s event).state rest

theorem dispatch_trace_correspondence (s : State) (events : List Event) :
    dispatchTraceIds s events = goIds s.core.broker (actionTrace s events) := by
  induction events generalizing s with
  | nil => rfl
  | cons event rest ih =>
    have head : dispatchIds (eventStep s event).directives = goIds s.core.broker (eventStep s event).actions := event_go_matches s event
    simp only [dispatchTraceIds,actionTrace,goIds_append,ih,head,event_broker_embedding]

theorem dispatch_trace_nodup (s : State) (events : List Event) (old : s.core.broker.handedOut.Nodup) :
    (dispatchTraceIds s events).Nodup := by
  rw [dispatch_trace_correspondence]
  exact emitted_go_ids_nodup s.core.broker _ old

/-- Logical emitted DispatchGo origin uniqueness, not physical world exactly-once. -/
theorem boot_trace_dispatch_nodup (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial) :
    (dispatchTraceIds initial events).Nodup := by
  apply dispatch_trace_nodup
  unfold boot at booted
  split at booted
  · simp only [Except.ok.injEq] at booted
    subst initial
    exact List.nodup_nil
  · simp at booted
end LakeportSession.Supervisor.Driver
