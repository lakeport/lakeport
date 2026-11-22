import LakeportSession.Supervisor.DriverRetainedAckCore
import LakeportSession.Supervisor.DriverTraces
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Calls
theorem resume_retained_ack (s : State) (key : RetryKey)  :
    RetainedAck s.core (resume s key).state.core := by
  unfold resume
  split
  · exact retained_frame s.core _ rfl
  · cases key <;> exact retained_frame s.core _ rfl

theorem remount_failure_retained_ack (s : State) (token : Token) (failure : RemountFailure)  :
    RetainedAck s.core (firstRemountFailure s token failure).state.core := by
  have published := publish_retained_ack s (fault s.core) 0 (retained_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact retained_frame s.core _ rfl | exact published | split | dsimp only
theorem drain_retained_ack (s : State)  : RetainedAck s.core (startDrain s).state.core := by
  have safe := publish_retained_ack s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
  simp only [startDrain]
  repeat' first | exact safe | exact retained_frame s.core _ rfl | exact retained_frame s.core _ rfl | dsimp only | split

theorem delivery_retained_ack (s : State) (id : OriginId)  : RetainedAck s.core (startDelivery s id).state.core := by
  have safe := publish_retained_ack s (deliveryCore s.core id) 0 (delivery_core_retained_ack s.core _)
  simp only [startDelivery]
  repeat' first | exact safe | exact retained_frame s.core _ rfl | exact retained_frame s.core _ rfl | dsimp only | split

theorem copy_retained_ack (s : State) (id : OriginId)  : RetainedAck s.core (startCopy s id).state.core := by
  have safe := publish_retained_ack s (requestCopy s.core id) 0 (retained_copy_request s.core _)
  simp only [startCopy]
  repeat' first | exact safe | exact retained_frame s.core _ rfl | exact retained_frame s.core _ rfl | dsimp only | split

theorem reject_retained_ack (s : State) (token : Token)  : RetainedAck s.core (rejectCall s token).state.core := by
  have safe := publish_retained_ack s (Supervisor.prepare s.core (.rejected token)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
  simp only [rejectCall]
  repeat' first | exact safe | exact retained_frame s.core _ rfl | exact retained_frame s.core _ rfl | dsimp only | split

theorem fail_copy_retained_ack (s : State) (token : Token)  : RetainedAck s.core (failCopy s token).state.core := by
  have safe := publish_retained_ack s (Supervisor.prepare s.core (.copyFailed token)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
  simp only [failCopy]
  repeat' first | exact safe | exact retained_frame s.core _ rfl | exact retained_frame s.core _ rfl | dsimp only | split

theorem accept_retained_ack (s : State) (reply : Accepted)  : RetainedAck s.core (acceptCall s reply).state.core := by
  have safe := publish_retained_ack s (acceptCore s.core reply) 0 (accept_core_retained_ack s.core _)
  simp only [acceptCall]
  repeat' first | exact safe | exact retained_frame s.core _ rfl | exact retained_frame s.core _ rfl | dsimp only | split

theorem receive_retained_ack (s : State) (message : External)
    (notHost : ∀ pub, message ≠ .hostAck pub) (notRemounted : ∀ token, message ≠ .remounted token) : RetainedAck s.core (receive s message).state.core := by
  cases message with
  | input binding bytes =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.input binding bytes s.profile.inputGrant)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | rejected token =>
    exact reject_retained_ack s token
  | accepted reply =>
    exact accept_retained_ack s reply
  | trapped token failure =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.trapped token failure)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | presentationFailed pub =>
    have safe := publish_retained_ack s (presentationFailedCore s.core pub) 0 (presentation_failure_core_retained_ack s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remountPrepared token generation buffer =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | hostAck pub => exact False.elim (notHost pub rfl)
  | presented token commit count empty =>
    have safe := publish_retained_ack s (presentedReply s.core token commit count empty) 0 (retained_presented s.core _ _ _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copied copy =>
    have safe := publish_retained_ack s (copied s.core copy) copy.token.nonce (retained_copied s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | copyFailed token =>
    exact fail_copy_retained_ack s token
  | completion binding origin principal payload =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.completion binding origin principal payload)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | observeHost binding idle transient =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.observeHost binding idle transient)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | composition binding node incarnation sequence started =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.composition binding node incarnation sequence started)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | dispatchUnknown binding origin =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.dispatchUnknown binding origin)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | remounted token => exact False.elim (notRemounted token rfl)
  | remountFailed token failure =>
    exact remount_failure_retained_ack s token failure
  | resume key =>
    exact resume_retained_ack s key
  | typedPlan bytes =>
    have safe := publish_retained_ack s (Supervisor.prepare s.core (.typedPlan bytes)) 0 (by apply prepare_nonhost_retained_ack <;> intros <;> simp)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | abortCandidate id =>
    have safe := publish_retained_ack s (reloadStep s.core (.abortCandidate id)) 0 (retained_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | offer candidate profile =>
    have safe := publish_retained_ack s (offerCore s.core candidate) 0 (offer_core_retained_ack s.core _)
    simp only [receive]
    repeat' first | exact retained_frame s.core _ rfl | exact safe | dsimp only | split
  | loaded token effects =>
    have safe := publish_retained_ack s (reloadStep s.core (.loaded token effects)) 0 (retained_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | checkpoint token checkpoint =>
    have safe := publish_retained_ack s (checkpointCore s.core token checkpoint) 0 (checkpoint_core_retained_ack s.core _ _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split
  | validate token receipts dispositions commands buffer claim =>
    cases hr : s.core.reload with
    | none => simp only [receive,hr]; exact retained_frame s.core _ rfl
    | some reload =>
      have safe := publish_retained_ack s (reloadStep s.core (.validate token receipts dispositions commands buffer claim)) 0 (retained_reload s.core _)
      simp only [receive,hr]
      repeat' first | exact retained_frame s.core _ rfl | exact safe | dsimp only | split
  | activationAck token =>
    have safe := publish_retained_ack s (reloadStep s.core (.activationAck token)) 0 (retained_reload s.core _)
    simp only [receive]
    repeat' first | exact safe | dsimp only | split

theorem internal_retained_ack (s : State) (intent : Internal) (notAck : intent ≠ .ack) : RetainedAck s.core (executeInternal s intent).state.core := by
  cases intent with
  | ack => exact False.elim (notAck rfl)
  | drain => exact drain_retained_ack s
  | delivery origin => exact delivery_retained_ack s origin
  | copy origin => exact copy_retained_ack s origin
  | cut id =>
    have safe := publish_retained_ack s (cutCore s.core) 0 (cut_core_retained_ack s.core)
    simp only [executeInternal]
    repeat' first | exact safe | exact retained_frame s.core _ rfl | dsimp only | split
  | activate id buffer =>
    have safe := publish_retained_ack s (reloadStep s.core (.activate id buffer)) 0 (retained_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact retained_frame s.core _ rfl | dsimp only | split
  | revertPending id =>
    have safe := publish_retained_ack s (reloadStep s.core (.revert id)) 0 (retained_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact retained_frame s.core _ rfl | dsimp only | split
  | abandonCut id =>
    have safe := publish_retained_ack s (reloadStep s.core (.abortCandidate id)) 0 (retained_reload s.core _)
    simp only [executeInternal]
    repeat' first | exact safe | exact retained_frame s.core _ rfl | dsimp only | split

end LakeportSession.Supervisor.Driver
