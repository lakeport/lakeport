import LakeportSession.Supervisor.DriverIntentIntegration
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof-only finite index for the three non-ack intent slots. -/
inductive ManagedRetryClass where
  | observer | delivery | copy
  deriving DecidableEq, BEq, Repr

/-- Exact common representation of existing non-ack retry records. It is never
stored in executable State and carries no scheduling or host authority. -/
structure ManagedRetryRecord where
  origin : Option OriginId
  attempt : Token
  attemptsIssued : Nat
  status : RetryStatus

 def observerRetryRecord (retry : DrainRetry) : ManagedRetryRecord :=
  ⟨none,retry.attempt,retry.attemptsIssued,retry.status⟩
 def originRetryRecord (retry : OriginRetry) : ManagedRetryRecord :=
  ⟨some retry.origin,retry.attempt,retry.attemptsIssued,retry.status⟩

def managedRetry (s : State) : ManagedRetryClass → Option ManagedRetryRecord
  | .observer => s.retries.drain.map observerRetryRecord
  | .delivery => s.retries.delivery.map originRetryRecord
  | .copy => s.retries.copy.map originRetryRecord

def managedRetryLimit (profile : Profile) : ManagedRetryClass → Nat
  | .observer => profile.maxDrainAttempts
  | .delivery => profile.maxDeliveryAttempts
  | .copy => profile.maxCopyAttempts

def managedRetryKey (kind : ManagedRetryClass) (retry : ManagedRetryRecord) : Option RetryKey :=
  match kind with
  | .observer => some (.drain retry.attempt.binding retry.attempt.nonce)
  | .delivery => retry.origin.map (.delivery retry.attempt.binding retry.attempt.nonce)
  | .copy => retry.origin.map (.copy retry.attempt.binding retry.attempt.nonce)

def managedMintToken (s : Supervisor.State) : ManagedRetryClass → Token
  | .observer => flightToken s .drainObserver
  | .delivery => flightToken s .delivery
  | .copy => ⟨s.binding,s.nextNonce,.input⟩

/-- Describes an actual issued event; it never selects an event for a bridge. -/
def ManagedIssueSite (kind : ManagedRetryClass) (retry : ManagedRetryRecord) (event : Event) : Prop :=
  match kind with
  | .observer => event = .internal .drain
  | .delivery => ∃ origin, retry.origin = some origin ∧ event = .internal (.delivery origin)
  | .copy => ∃ origin, retry.origin = some origin ∧ event = .internal (.copy origin)

def ManagedIssuedDirective (kind : ManagedRetryClass) (retry : ManagedRetryRecord) (directives : List Directive) : Prop :=
  match kind with
  | .observer | .delivery => .call retry.attempt ∈ directives
  | .copy => ∃ copy, copy.token = retry.attempt ∧ some copy.origin = retry.origin ∧ .copyPayload copy ∈ directives

theorem observer_retry_record_injective (a b : DrainRetry) (same : observerRetryRecord a = observerRetryRecord b) : a = b := by
  cases a
  cases b
  simp_all [observerRetryRecord]

theorem origin_retry_record_injective (a b : OriginRetry) (same : originRetryRecord a = originRetryRecord b) : a = b := by
  cases a
  cases b
  simp_all [originRetryRecord]

theorem observer_retry_key_exact (retry : DrainRetry) : managedRetryKey .observer (observerRetryRecord retry) = some retry.key := rfl

theorem delivery_retry_key_exact (retry : OriginRetry) : managedRetryKey .delivery (originRetryRecord retry) = some retry.deliveryKey := rfl

theorem copy_retry_key_exact (retry : OriginRetry) : managedRetryKey .copy (originRetryRecord retry) = some retry.copyKey := rfl

theorem managed_observer_record (s : State) (record : ManagedRetryRecord) :
    managedRetry s .observer = some record ↔ ∃ retry, s.retries.drain = some retry ∧ observerRetryRecord retry = record := by
  simp only [managedRetry,Option.map_eq_some_iff]

theorem managed_delivery_record (s : State) (record : ManagedRetryRecord) :
    managedRetry s .delivery = some record ↔ ∃ retry, s.retries.delivery = some retry ∧ originRetryRecord retry = record := by
  simp only [managedRetry,Option.map_eq_some_iff]

theorem managed_copy_record (s : State) (record : ManagedRetryRecord) :
    managedRetry s .copy = some record ↔ ∃ retry, s.retries.copy = some retry ∧ originRetryRecord retry = record := by
  simp only [managedRetry,Option.map_eq_some_iff]
end LakeportSession.Supervisor.Driver
