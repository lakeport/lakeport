import LakeportSession.Supervisor.DriverPendingDeliveryControls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation
theorem pending_delivery_start_ack (s : State) (pub : Publication) (remount : Option Token) :
    PendingDeliveryResultFrame s (startAck s pub remount) := by
  have safe := pending_delivery_published s (ackCore s.core pub) 0 (pending_delivery_ack_core s.core pub) (journal_ack_core s.core _)
  simp only [startAck]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_drain (s : State)  :
    PendingDeliveryResultFrame s (startDrain s) := by
  have safe := pending_delivery_published s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 (pending_delivery_prepare s.core _) (prepare_journal s.core _)
  simp only [startDrain]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_delivery (s : State) (id : OriginId) :
    PendingDeliveryResultFrame s (startDelivery s id) := by
  have safe := pending_delivery_published s (deliveryCore s.core id) 0 (pending_delivery_delivery_core s.core id) (journal_delivery_core s.core id)
  simp only [startDelivery]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_start_copy (s : State) (id : OriginId) :
    PendingDeliveryResultFrame s (startCopy s id) := by
  have safe := pending_delivery_published s (requestCopy s.core id) 0 (pending_delivery_copy s.core id) (prepare_journal s.core (.requestCopy id))
  simp only [startCopy]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_reject (s : State) (token : Token) :
    PendingDeliveryResultFrame s (rejectCall s token) := by
  have safe := pending_delivery_published s (Supervisor.prepare s.core (.rejected token)) 0 (pending_delivery_prepare s.core _) (prepare_journal s.core _)
  simp only [rejectCall]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_fail_copy (s : State) (token : Token) :
    PendingDeliveryResultFrame s (failCopy s token) := by
  have safe := pending_delivery_published s (Supervisor.prepare s.core (.copyFailed token)) 0 (pending_delivery_prepare s.core _) (prepare_journal s.core _)
  simp only [failCopy]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_accept (s : State) (reply : Accepted) :
    PendingDeliveryResultFrame s (acceptCall s reply) := by
  have safe := pending_delivery_published s (acceptCore s.core reply) 0 (pending_delivery_accept_core s.core reply) (journal_accept_core s.core reply)
  simp only [acceptCall]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_remount_failure (s : State) (token : Token) (failure : RemountFailure) :
    PendingDeliveryResultFrame s (firstRemountFailure s token failure) := by
  have safe := pending_delivery_published s (fault s.core) 0 (pending_delivery_fault s.core) (journal_fault s.core)
  simp only [firstRemountFailure]
  repeat' first | exact safe | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only

theorem pending_delivery_retry_ack (s : State) : PendingDeliveryResultFrame s (retryAck s) := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact pending_delivery_denied s .wrongPhase
  | some previous =>
    have safe := pending_delivery_published s (ackCore s.core previous.publication) 0 (pending_delivery_ack_core s.core _) (journal_ack_core s.core _)
    simp only [retryAck,stored]
    repeat' first | exact safe | exact pending_delivery_denied s _ | split | dsimp only

theorem pending_delivery_resume (s : State) (key : RetryKey) : PendingDeliveryResultFrame s (resume s key) := by
  simp only [resume]
  repeat' first | exact pending_delivery_denied s _ | exact pending_delivery_unchanged s | split | dsimp only
end LakeportSession.Supervisor.Driver
