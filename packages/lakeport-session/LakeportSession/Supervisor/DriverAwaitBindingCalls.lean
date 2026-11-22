import LakeportSession.Supervisor.DriverAwaitBindingPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
theorem start_ack_await_binding (s : State) (pub : Publication) (remount : Option Token) (old : AwaitBinding s.core) : AwaitBinding (startAck s pub remount).state.core := by
  have safe := publish_await_binding s (ackCore s.core pub) 0 old (await_binding_ack_core s.core _ old)
  simp only [startAck]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem retry_ack_await_binding (s : State) (old : AwaitBinding s.core) : AwaitBinding (retryAck s).state.core := by
  cases hp : s.retries.ack with
  | none => simp only [retryAck, hp]; exact old
  | some previous =>
    have safe := publish_await_binding s (ackCore s.core previous.publication) 0 old (await_binding_ack_core s.core _ old)
    simp only [retryAck, hp]
    repeat' first | exact safe | exact old | dsimp only | split

theorem drain_await_binding (s : State) (old : AwaitBinding s.core) : AwaitBinding (startDrain s).state.core := by
  have safe := publish_await_binding s (Supervisor.prepare s.core (.drainObserver s.core.binding s.profile.observerGrant)) 0 old (await_binding_prepare s.core _ old)
  simp only [startDrain]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem delivery_await_binding (s : State) (id : OriginId) (old : AwaitBinding s.core) : AwaitBinding (startDelivery s id).state.core := by
  have safe := publish_await_binding s (deliveryCore s.core id) 0 old (await_binding_delivery_core s.core _ old)
  simp only [startDelivery]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem copy_await_binding (s : State) (id : OriginId) (old : AwaitBinding s.core) : AwaitBinding (startCopy s id).state.core := by
  have safe := publish_await_binding s (requestCopy s.core id) 0 old (await_binding_request_copy s.core _ old)
  simp only [startCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem reject_await_binding (s : State) (token : Token) (old : AwaitBinding s.core) : AwaitBinding (rejectCall s token).state.core := by
  have safe := publish_await_binding s (Supervisor.prepare s.core (.rejected token)) 0 old (await_binding_prepare s.core _ old)
  simp only [rejectCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem fail_copy_await_binding (s : State) (token : Token) (old : AwaitBinding s.core) : AwaitBinding (failCopy s token).state.core := by
  have safe := publish_await_binding s (Supervisor.prepare s.core (.copyFailed token)) 0 old (await_binding_prepare s.core _ old)
  simp only [failCopy]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

theorem accept_await_binding (s : State) (reply : Accepted) (old : AwaitBinding s.core) : AwaitBinding (acceptCall s reply).state.core := by
  have safe := publish_await_binding s (acceptCore s.core reply) 0 old (await_binding_accept_core s.core _ old)
  simp only [acceptCall]
  repeat' first | exact safe | exact old | exact old | dsimp only | split

end LakeportSession.Supervisor.Driver
