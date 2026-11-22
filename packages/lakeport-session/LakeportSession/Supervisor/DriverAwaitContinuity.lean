import LakeportSession.Supervisor.DriverAwaitContinuityCore
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Calls
theorem resume_await_continuity (s : State) (key : RetryKey)  :
    AwaitProgress s.core (resume s key).state.core := by
  unfold resume
  split
  · exact Or.inl rfl
  · cases key <;> exact Or.inl rfl

theorem remount_failure_await_continuity (s : State) (token : Token) (failure : RemountFailure)  :
    AwaitProgress s.core (firstRemountFailure s token failure).state.core := by
  have published := publish_await_progress s (fault s.core) 0 (await_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact Or.inl rfl | exact published | split | dsimp only
theorem start_ack_await_continuity (s : State) (pub : Publication) (remount : Option Token)  : AwaitProgress s.core (startAck s pub remount).state.core := by
  have safe := publish_await_progress s (ackCore s.core pub) 0 (ack_core_await_progress s.core _)
  simp only [startAck]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem retry_ack_await_continuity (s : State)  : AwaitProgress s.core (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact Or.inl rfl
  | some previous =>
    have safe := publish_await_progress s (ackCore s.core previous.publication) 0 (ack_core_await_progress s.core _)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact Or.inl rfl | dsimp only | split

theorem drain_await_continuity (s : State)  : AwaitProgress s.core (startDrain s).state.core := by
  have safe := publish_await_progress s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (prepare_await_progress s.core _)
  simp only [startDrain]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem delivery_await_continuity (s : State) (id : OriginId)  : AwaitProgress s.core (startDelivery s id).state.core := by
  have safe := publish_await_progress s (deliveryCore s.core id) 0 (delivery_core_await_progress s.core _)
  simp only [startDelivery]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem copy_await_continuity (s : State) (id : OriginId)  : AwaitProgress s.core (startCopy s id).state.core := by
  have safe := publish_await_progress s (requestCopy s.core id) 0 (await_request_copy s.core _)
  simp only [startCopy]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem reject_await_continuity (s : State) (token : Token)  : AwaitProgress s.core (rejectCall s token).state.core := by
  have safe := publish_await_progress s (Supervisor.prepare s.core (.rejected token)) 0 (prepare_await_progress s.core _)
  simp only [rejectCall]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem fail_copy_await_continuity (s : State) (token : Token)  : AwaitProgress s.core (failCopy s token).state.core := by
  have safe := publish_await_progress s (Supervisor.prepare s.core (.copyFailed token)) 0 (prepare_await_progress s.core _)
  simp only [failCopy]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem accept_await_continuity (s : State) (reply : Accepted)  : AwaitProgress s.core (acceptCall s reply).state.core := by
  have safe := publish_await_progress s (acceptCore s.core reply) 0 (accept_core_await_progress s.core _)
  simp only [acceptCall]
  repeat' first | exact safe | exact Or.inl rfl | exact Or.inl rfl | dsimp only | split

theorem receive_await_continuity (s : State) (message : External)  : AwaitProgress s.core (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_await_continuity s token
  | accepted reply =>
    exact accept_await_continuity s reply
  | trapped token failure =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.trapped token failure)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_await_progress s (presentationFailedCore s.core pub) 0 (presentation_failure_core_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub =>
    exact start_ack_await_continuity s pub none
  | presented token commit count empty =>
    have safe := publish_await_progress s (presentedReply s.core token commit count empty) 0 (await_presented s.core _ _ _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_await_progress s (copied s.core copy) copy.token.nonce (await_copied s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_await_continuity s token
  | completion binding origin principal payload =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token =>
    simp only [receive]
    repeat' first | exact Or.inl rfl | exact start_ack_await_continuity s _ _ | dsimp only | split
  | remountFailed token failure =>
    exact remount_failure_await_continuity s token failure
  | resume key =>
    exact resume_await_continuity s key
  | typedPlan bytes =>
    have safe := publish_await_progress s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (prepare_await_progress s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_await_progress s (reloadStep s.core (.abortCandidate id)) 0 (await_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_await_progress s (offerCore s.core candidate) 0 (offer_core_await_progress s.core _)
    simp only [receive]
    repeat' first | exact Or.inl rfl | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_await_progress s (reloadStep s.core (.loaded token effects)) 0 (await_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_await_progress s (checkpointCore s.core token checkpoint) 0 (checkpoint_core_await_progress s.core _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact Or.inl rfl
    | some reload =>
      have safe := publish_await_progress s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (await_reload s.core _)
      simp only [receive,hr]
      repeat' first | exact Or.inl rfl | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_await_progress s (reloadStep s.core (.activationAck token)) 0 (await_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_await_continuity (s : State) (intent : Internal)  : AwaitProgress s.core (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact retry_ack_await_continuity s
  | drain => exact drain_await_continuity s
  | delivery origin => exact delivery_await_continuity s origin
  | copy origin => exact copy_await_continuity s origin
  | cut id =>
    have safe := publish_await_progress s (cutCore s.core) 0 (cut_core_await_progress s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl rfl | dsimp only | split
  | activate id buffer =>
    have safe := publish_await_progress s (reloadStep s.core (.activate id buffer)) 0 (await_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl rfl | dsimp only | split
  | revertPending id =>
    have safe := publish_await_progress s (reloadStep s.core (.revert id)) 0 (await_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl rfl | dsimp only | split
  | abandonCut id =>
    have safe := publish_await_progress s (reloadStep s.core (.abortCandidate id)) 0 (await_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact Or.inl rfl | dsimp only | split

theorem event_await_continuity (s : State) (event : Event) : AwaitProgress s.core (eventStep s event).state.core := by
  cases event with
  | external message => exact receive_await_continuity s message
  | internal intent => exact internal_await_continuity s intent

theorem pending_await_continuity (s : State) (event : Event) (flight : Flight)
    (pending : (eventStep s event).state.core.flight = some flight) :
    (eventStep s event).state.core.awaiting = s.core.awaiting := by
  rcases event_await_continuity s event with same | empty
  · exact same
  · rw [empty] at pending; cases pending
end LakeportSession.Supervisor.Driver
