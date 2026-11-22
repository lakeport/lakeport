import LakeportSession.Supervisor.DriverRetryRecordCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem start_ack_managed_record (s : State) (pub : Publication) (remount : Option Token) (kind : ManagedRetryClass) : ManagedRecordInherited kind s (startAck s pub remount).state := by
  have safe := publish_managed_record s (ackCore s.core pub) 0 kind
  cases kind <;> simp only [startAck]
  all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem remount_failure_managed_record (s : State) (token : Token) (failure : RemountFailure) (kind : ManagedRetryClass) : ManagedRecordInherited kind s (firstRemountFailure s token failure).state := by
  have safe := publish_managed_record s (fault s.core) 0 kind
  cases kind <;> simp only [firstRemountFailure]
  all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem retry_ack_managed_record (s : State) (kind : ManagedRetryClass) : ManagedRecordInherited kind s (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact managed_record_frame kind s _ rfl
  | some previous =>
    have safe := publish_managed_record s (ackCore s.core previous.publication) 0 kind
    cases kind <;> simp only [retryAck,stored]
    all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem drain_managed_record_other (s : State)  (kind : ManagedRetryClass) (different : kind ≠ .observer) :
    ManagedRecordInherited kind s (startDrain s).state := by
  have safe := publish_managed_record s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 kind
  cases kind
  case observer => exact False.elim (different rfl)
  all_goals simp only [startDrain]
  all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem delivery_managed_record_other (s : State) (origin : OriginId) (kind : ManagedRetryClass) (different : kind ≠ .delivery) :
    ManagedRecordInherited kind s (startDelivery s origin).state := by
  have safe := publish_managed_record s (deliveryCore s.core origin) 0 kind
  cases kind
  case delivery => exact False.elim (different rfl)
  all_goals simp only [startDelivery]
  all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem copy_managed_record_other (s : State) (origin : OriginId) (kind : ManagedRetryClass) (different : kind ≠ .copy) :
    ManagedRecordInherited kind s (startCopy s origin).state := by
  have safe := publish_managed_record s (requestCopy s.core origin) 0 kind
  cases kind
  case copy => exact False.elim (different rfl)
  all_goals simp only [startCopy]
  all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem fail_copy_managed_record_other (s : State) (token : Token) (kind : ManagedRetryClass) (different : kind ≠ .copy) :
    ManagedRecordInherited kind s (failCopy s token).state := by
  have safe := publish_managed_record s (Supervisor.prepare s.core (.copyFailed token)) 0 kind
  cases kind
  case copy => exact False.elim (different rfl)
  all_goals simp only [failCopy]
  all_goals repeat' first | exact safe | exact managed_record_frame _ s _ rfl | split | dsimp only

theorem reject_copy_managed_record (s : State) (token : Token) : ManagedRecordInherited .copy s (rejectCall s token).state := by
  have safe := publish_managed_record s (Supervisor.prepare s.core (.rejected token)) 0 .copy
  simp only [rejectCall]
  repeat' first | exact safe | exact managed_record_frame .copy s _ rfl | split | dsimp only
end LakeportSession.Supervisor.Driver
