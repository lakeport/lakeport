import LakeportSession.Supervisor.DriverTypes
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def AckRetry.key (r : AckRetry) : RetryKey :=
  .ack r.attempt.binding r.attempt.nonce r.publication
def DrainRetry.key (r : DrainRetry) : RetryKey :=
  .drain r.attempt.binding r.attempt.nonce
def OriginRetry.deliveryKey (r : OriginRetry) : RetryKey :=
  .delivery r.attempt.binding r.attempt.nonce r.origin
def OriginRetry.copyKey (r : OriginRetry) : RetryKey :=
  .copy r.attempt.binding r.attempt.nonce r.origin

/-- Exact waiting observations for the future readiness port. Querying does not
resume, select or issue work, and does not claim resources became available. -/
def waitingKeys (s : State) : List RetryKey :=
  (s.retries.ack.toList.filter (fun r => r.status == .waiting) |>.map AckRetry.key) ++
  (s.retries.drain.toList.filter (fun r => r.status == .waiting) |>.map DrainRetry.key) ++
  (s.retries.delivery.toList.filter (fun r => r.status == .waiting) |>.map OriginRetry.deliveryKey) ++
  (s.retries.copy.toList.filter (fun r => r.status == .waiting) |>.map OriginRetry.copyKey)


def RetryKey.binding : RetryKey → Binding
  | .ack b _ _ | .drain b _ | .delivery b _ _ | .copy b _ _ => b
def RetryKey.nonce : RetryKey → Nat
  | .ack _ n _ | .drain _ n | .delivery _ n _ | .copy _ n _ => n

def keyLive (s : State) (key : RetryKey) : Bool :=
  key.binding == s.core.binding && key.nonce < s.core.nextNonce &&
  !barredInstance s.core s.core.binding.instanceId && !paused s.core &&
  match key with
  | .ack _ _ pub => s.core.awaiting == some pub && pub.binding == s.core.binding &&
      (!s.core.remountBarrier || s.remountLeg == .evidenced)
  | .drain _ _ => !s.core.remountBarrier && !s.core.observerQueueEmpty
  | .delivery _ _ id => !s.core.remountBarrier &&
      s.core.owned.any (fun o => o.origin == id) &&
      (completionFor s.core.broker id).isSome &&
      !(s.core.dispositions.contains (.orphan id)) &&
      !(s.core.broker.deliveries.any fun d => d.origin == id)
  | .copy _ _ id => !s.core.remountBarrier && eligible s.core.broker id

def pendingRetryKeys (s : State) : List RetryKey :=
  (waitingKeys s).filter (keyLive s)

theorem pending_key_exact (s : State) (key : RetryKey) :
    key ∈ pendingRetryKeys s ↔ key ∈ waitingKeys s ∧ keyLive s key = true := by
  simp only [pendingRetryKeys, List.mem_filter]
end LakeportSession.Supervisor.Driver
