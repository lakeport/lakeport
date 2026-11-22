import LakeportSession.Supervisor.DriverState
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem waiting_key_sources (s : State) (key : RetryKey) : key ∈ waitingKeys s ↔
    (∃ r, s.retries.ack = some r ∧ r.status = .waiting ∧ r.key = key) ∨
    (∃ r, s.retries.drain = some r ∧ r.status = .waiting ∧ r.key = key) ∨
    (∃ r, s.retries.delivery = some r ∧ r.status = .waiting ∧ r.deliveryKey = key) ∨
    (∃ r, s.retries.copy = some r ∧ r.status = .waiting ∧ r.copyKey = key) := by
  simp [waitingKeys,and_assoc]

theorem waiting_ack (s : State) (b : Binding) (n : Nat) (pub : Publication)
    (member : RetryKey.ack b n pub ∈ waitingKeys s) :
    ∃ r, s.retries.ack = some r ∧ r.status = .waiting ∧ r.key = .ack b n pub := by
  rcases (waiting_key_sources s _).mp member with h | h | h | h
  · exact h
  all_goals rcases h with ⟨r,_,_,bad⟩
  all_goals simp [DrainRetry.key,OriginRetry.deliveryKey,OriginRetry.copyKey] at bad

theorem waiting_drain (s : State) (b : Binding) (n : Nat)
    (member : RetryKey.drain b n ∈ waitingKeys s) :
    ∃ r, s.retries.drain = some r ∧ r.status = .waiting ∧ r.key = .drain b n := by
  rcases (waiting_key_sources s _).mp member with h | h | h | h
  · rcases h with ⟨r,_,_,bad⟩; simp [AckRetry.key] at bad
  · exact h
  all_goals rcases h with ⟨r,_,_,bad⟩
  all_goals simp [OriginRetry.deliveryKey,OriginRetry.copyKey] at bad

theorem waiting_delivery (s : State) (b : Binding) (n : Nat) (id : OriginId)
    (member : RetryKey.delivery b n id ∈ waitingKeys s) :
    ∃ r, s.retries.delivery = some r ∧ r.status = .waiting ∧ r.deliveryKey = .delivery b n id := by
  rcases (waiting_key_sources s _).mp member with h | h | h | h
  · rcases h with ⟨r,_,_,bad⟩; simp [AckRetry.key] at bad
  · rcases h with ⟨r,_,_,bad⟩; simp [DrainRetry.key] at bad
  · exact h
  · rcases h with ⟨r,_,_,bad⟩; simp [OriginRetry.copyKey] at bad

theorem waiting_copy (s : State) (b : Binding) (n : Nat) (id : OriginId)
    (member : RetryKey.copy b n id ∈ waitingKeys s) :
    ∃ r, s.retries.copy = some r ∧ r.status = .waiting ∧ r.copyKey = .copy b n id := by
  rcases (waiting_key_sources s _).mp member with h | h | h | h
  · rcases h with ⟨r,_,_,bad⟩; simp [AckRetry.key] at bad
  · rcases h with ⟨r,_,_,bad⟩; simp [DrainRetry.key] at bad
  · rcases h with ⟨r,_,_,bad⟩; simp [OriginRetry.deliveryKey] at bad
  · exact h

theorem resume_no_work (s : State) (key : RetryKey) :
    (resume s key).state.core = s.core ∧ (resume s key).directives = [] ∧ (resume s key).actions = [] := by
  simp only [resume]
  repeat' first | exact ⟨rfl,rfl,rfl⟩ | split | dsimp only

theorem resume_wrong_exact (s : State) (key : RetryKey) (absent : (pendingRetryKeys s).contains key = false) :
    resume s key = denied s .stale := by
  simp only [resume,absent,Bool.not_false,ite_true]

def issuedCounts (s : State) : Option Nat × Option Nat × Option Nat × Option Nat :=
  (s.retries.ack.map AckRetry.attemptsIssued,s.retries.drain.map DrainRetry.attemptsIssued,
   s.retries.delivery.map OriginRetry.attemptsIssued,s.retries.copy.map OriginRetry.attemptsIssued)

theorem resume_counts (s : State) (key : RetryKey) : issuedCounts (resume s key).state = issuedCounts s := by
  cases key <;> simp only [resume]
  all_goals split
  all_goals simp [issuedCounts,denied,Option.map_map]
  all_goals rfl

theorem resume_once (s : State) (key : RetryKey) (admitted : (pendingRetryKeys s).contains key = true) :
    key ∉ pendingRetryKeys (resume s key).state := by
  have member : key ∈ pendingRetryKeys s := by simpa using admitted
  have waiting := ((pending_key_exact s key).mp member).1
  intro again
  have later := ((pending_key_exact (resume s key).state key).mp again).1
  cases key with
  | ack b n pub =>
    obtain ⟨before,present,oldStatus,oldKey⟩ := waiting_ack s b n pub waiting
    obtain ⟨after,presentAfter,newStatus,_⟩ := waiting_ack (resume s (.ack b n pub)).state b n pub later
    simp only [resume,admitted,Bool.not_true,unchanged,present,Option.map_some] at presentAfter
    cases Option.some.inj presentAfter
    cases newStatus
  | drain b n =>
    obtain ⟨before,present,oldStatus,oldKey⟩ := waiting_drain s b n waiting
    obtain ⟨after,presentAfter,newStatus,_⟩ := waiting_drain (resume s (.drain b n)).state b n later
    simp only [resume,admitted,Bool.not_true,unchanged,present,Option.map_some] at presentAfter
    cases Option.some.inj presentAfter
    cases newStatus
  | delivery b n id =>
    obtain ⟨before,present,oldStatus,oldKey⟩ := waiting_delivery s b n id waiting
    obtain ⟨after,presentAfter,newStatus,_⟩ := waiting_delivery (resume s (.delivery b n id)).state b n id later
    simp only [resume,admitted,Bool.not_true,unchanged,present,Option.map_some] at presentAfter
    cases Option.some.inj presentAfter
    cases newStatus
  | copy b n id =>
    obtain ⟨before,present,oldStatus,oldKey⟩ := waiting_copy s b n id waiting
    obtain ⟨after,presentAfter,newStatus,_⟩ := waiting_copy (resume s (.copy b n id)).state b n id later
    simp only [resume,admitted,Bool.not_true,unchanged,present,Option.map_some] at presentAfter
    cases Option.some.inj presentAfter
    cases newStatus
end LakeportSession.Supervisor.Driver
