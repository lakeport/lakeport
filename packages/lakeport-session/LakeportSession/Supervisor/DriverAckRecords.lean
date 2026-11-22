import LakeportSession.Supervisor.DriverAckCallSources
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckRecordInherited (before after : State) : Prop :=
  ∀ retry, after.retries.ack = some retry → before.retries.ack = some retry

theorem ack_record_frame (before after : State) (same : after.retries.ack = before.retries.ack) :
    AckRecordInherited before after := by intro retry present; exact same.symm.trans present

theorem ack_record_empty (before after : State) (empty : after.retries.ack = none) :
    AckRecordInherited before after := by intro retry present; rw [empty] at present; cases present

theorem ack_record_filter (before after : State) (predicate : AckRetry → Bool)
    (same : after.retries.ack = before.retries.ack.filter predicate) : AckRecordInherited before after := by
  intro retry present
  rw [same] at present
  exact (Option.filter_eq_some_iff.mp present).1

theorem ack_record_trans (a b c : State) (first : AckRecordInherited a b) (second : AckRecordInherited b c) :
    AckRecordInherited a c := fun retry present => first retry (second retry present)

theorem adopt_ack_record (s : State) (result : Supervisor.Result) : AckRecordInherited s (adoptCore s result) := by
  unfold adoptCore
  repeat' first
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | exact ack_record_empty s _ rfl)
    | (solve | refine ack_record_filter s _ (fun retry => result.state.awaiting == some retry.publication) ?_; rfl)
    | split
    | dsimp only

theorem publish_ack_record (s : State) (result : Supervisor.Result) (nonce : Nat) :
    AckRecordInherited s (publish s result nonce).state := adopt_ack_record s _

theorem ack_record_after_frame (before middle after : State) (old : AckRecordInherited before middle)
    (same : after.retries.ack = middle.retries.ack) : AckRecordInherited before after :=
  ack_record_trans before middle after old (ack_record_frame middle after same)

theorem drain_ack_record (s : State)  : AckRecordInherited s (startDrain s).state := by
  have published := publish_ack_record s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0
  simp only [startDrain]
  repeat' first
    | exact published
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | refine ack_record_after_frame s (publish s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem delivery_ack_record (s : State) (id : OriginId) : AckRecordInherited s (startDelivery s id).state := by
  have published := publish_ack_record s (deliveryCore s.core id) 0
  simp only [startDelivery]
  repeat' first
    | exact published
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | refine ack_record_after_frame s (publish s (deliveryCore s.core id) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem copy_ack_record (s : State) (id : OriginId) : AckRecordInherited s (startCopy s id).state := by
  have published := publish_ack_record s (requestCopy s.core id) 0
  simp only [startCopy]
  repeat' first
    | exact published
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | refine ack_record_after_frame s (publish s (requestCopy s.core id) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem accept_ack_record (s : State) (reply : Accepted) : AckRecordInherited s (acceptCall s reply).state := by
  have published := publish_ack_record s (acceptCore s.core reply) 0
  simp only [acceptCall]
  repeat' first
    | exact published
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | refine ack_record_after_frame s (publish s (acceptCore s.core reply) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem fail_copy_ack_record (s : State) (token : Token) : AckRecordInherited s (failCopy s token).state := by
  have published := publish_ack_record s (Supervisor.prepare s.core (.copyFailed token)) 0
  simp only [failCopy]
  repeat' first
    | exact published
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | refine ack_record_after_frame s (publish s (Supervisor.prepare s.core (.copyFailed token)) 0).state _ published ?_; rfl)
    | split
    | dsimp only

theorem remount_failure_ack_record (s : State) (token : Token) (failure : RemountFailure) : AckRecordInherited s (firstRemountFailure s token failure).state := by
  have published := publish_ack_record s (fault s.core) 0
  simp only [firstRemountFailure]
  repeat' first
    | exact published
    | (solve | exact ack_record_frame s _ rfl)
    | (solve | refine ack_record_after_frame s (publish s (fault s.core) 0).state _ published ?_; rfl)
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
