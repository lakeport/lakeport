import LakeportSession.Supervisor.DriverForeignPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem foreign_start_ack_call (s : State) (pub : Publication) (remount : Option Token) (old : ForeignPurpose s.core) :
    ForeignPurpose (startAck s pub remount).state.core := by
  have safe := foreign_publish s (ackCore s.core pub) 0 old (foreign_ack s.core pub old)
  simp only [startAck]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_drain_call (s : State)  (old : ForeignPurpose s.core) :
    ForeignPurpose (startDrain s).state.core := by
  have safe := foreign_publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (foreign_prepare s.core _ old)
  simp only [startDrain]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_delivery_call (s : State) (id : OriginId) (old : ForeignPurpose s.core) :
    ForeignPurpose (startDelivery s id).state.core := by
  have safe := foreign_publish s (deliveryCore s.core id) 0 old (foreign_delivery s.core id old)
  simp only [startDelivery]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_copy_call (s : State) (id : OriginId) (old : ForeignPurpose s.core) :
    ForeignPurpose (startCopy s id).state.core := by
  have safe := foreign_publish s (requestCopy s.core id) 0 old (foreign_copy_request s.core id old)
  simp only [startCopy]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_reject_call (s : State) (token : Token) (old : ForeignPurpose s.core) :
    ForeignPurpose (rejectCall s token).state.core := by
  have safe := foreign_publish s (Supervisor.prepare s.core (.rejected token)) 0 old (foreign_prepare s.core _ old)
  simp only [rejectCall]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_fail_copy_call (s : State) (token : Token) (old : ForeignPurpose s.core) :
    ForeignPurpose (failCopy s token).state.core := by
  have safe := foreign_publish s (Supervisor.prepare s.core (.copyFailed token)) 0 old (foreign_prepare s.core _ old)
  simp only [failCopy]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_accept_call (s : State) (reply : Accepted) (old : ForeignPurpose s.core) :
    ForeignPurpose (acceptCall s reply).state.core := by
  have safe := foreign_publish s (acceptCore s.core reply) 0 old (foreign_accept_core s.core reply old)
  simp only [acceptCall]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_remount_failure_call (s : State) (token : Token) (failure : RemountFailure) (old : ForeignPurpose s.core) :
    ForeignPurpose (firstRemountFailure s token failure).state.core := by
  have safe := foreign_publish s (fault s.core) 0 old (foreign_fault s.core)
  simp only [firstRemountFailure]
  repeat' first
    | exact safe
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only

theorem foreign_retry_ack_call (s : State) (old : ForeignPurpose s.core) :
    ForeignPurpose (retryAck s).state.core := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact old
  | some previous =>
    have safe := foreign_publish s (ackCore s.core previous.publication) 0 old (foreign_ack s.core _ old)
    simp only [retryAck,stored]
    repeat' first
      | exact safe
      | exact foreign_denied s .stale old
      | split
      | dsimp only

theorem foreign_resume_call (s : State) (key : RetryKey) (old : ForeignPurpose s.core) :
    ForeignPurpose (resume s key).state.core := by
  simp only [resume]
  repeat' first
    | exact foreign_denied s .stale old
    | exact foreign_unchanged s old
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
