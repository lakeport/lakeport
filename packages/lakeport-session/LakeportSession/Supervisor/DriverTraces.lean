import LakeportSession.Supervisor.DriverMint
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof/model traces include arbitrary checked internal intents. The future
bridge receives External only; Lean's selector will be a subset of these traces. -/
inductive Event where
  | external (message : External)
  | internal (intent : Internal)
  deriving DecidableEq

def eventStep (s : State) : Event → Result
  | .external message => receive s message
  | .internal intent => executeInternal s intent

def trace (s : State) : List Event → State
  | [] => s
  | event :: rest => trace (eventStep s event).state rest

def callNonces (result : Result) : List Nat := Calls.callNonces (erase result)
def traceCallNonces (s : State) : List Event → List Nat
  | [] => []
  | event :: rest => callNonces (eventStep s event) ++ traceCallNonces (eventStep s event).state rest

theorem event_healthy (s : State) (event : Event) : Healthy s (eventStep s event) := by
  cases event with
  | external message => exact receive_healthy s message
  | internal intent => exact internal_healthy s intent

theorem event_frontier (s : State) (event : Event) : s.core.nextNonce ≤ (eventStep s event).state.core.nextNonce :=
  (event_healthy s event).frontier

theorem event_pending (s : State) (event : Event) : Calls.Progress s.core (eventStep s event).state.core :=
  (event_healthy s event).pending

theorem event_exclusive (s : State) (event : Event) (old : Calls.Exclusive s.core) :
    Calls.Exclusive (eventStep s event).state.core := (event_healthy s event).exclusive old

theorem event_nonce_shape (s : State) (event : Event) :
    callNonces (eventStep s event) = [] ∨
    callNonces (eventStep s event) = [s.core.nextNonce] ∧
      (eventStep s event).state.core.nextNonce = s.core.nextNonce + 1 := by
  rcases (event_healthy s event).calls with empty | ⟨token,flight,one,pending,equal,nonce,frontier⟩
  · exact Or.inl (by simp [callNonces,Calls.callNonces,empty])
  · exact Or.inr ⟨by simp [callNonces,Calls.callNonces,one,nonce],frontier⟩

theorem trace_call_lower_bound (s : State) (events : List Event) :
    ∀ nonce ∈ traceCallNonces s events, s.core.nextNonce ≤ nonce := by
  induction events generalizing s with
  | nil => simp [traceCallNonces]
  | cons event rest ih =>
    intro nonce member
    change nonce ∈ callNonces (eventStep s event) ++ traceCallNonces (eventStep s event).state rest at member
    rcases List.mem_append.mp member with head | tail
    · rcases event_nonce_shape s event with empty | ⟨one,_⟩
      · simp [empty] at head
      · have equal : nonce = s.core.nextNonce := by simpa [one] using head
        omega
    · exact Nat.le_trans (event_frontier s event) (ih _ nonce tail)

theorem trace_call_nonces_nodup (s : State) (events : List Event) : (traceCallNonces s events).Nodup := by
  induction events generalizing s with
  | nil => exact List.nodup_nil
  | cons event rest ih =>
    change (callNonces (eventStep s event) ++ traceCallNonces (eventStep s event).state rest).Nodup
    rcases event_nonce_shape s event with empty | ⟨one,frontier⟩
    · simpa [empty] using ih (eventStep s event).state
    · rw [one,List.singleton_append,List.nodup_cons]
      constructor
      · intro member
        have lower := trace_call_lower_bound (eventStep s event).state rest s.core.nextNonce member
        rw [frontier] at lower
        omega
      · exact ih _

theorem trace_exclusive (s : State) (events : List Event) (old : Calls.Exclusive s.core) :
    Calls.Exclusive (trace s events).core := by
  induction events generalizing s with
  | nil => exact old
  | cons event rest ih => exact ih _ (event_exclusive s event old)

theorem boot_trace_exclusive (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (s : State) (events : List Event)
    (admitted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok s) :
    Calls.Exclusive (trace s events).core := by
  apply trace_exclusive
  unfold boot at admitted
  split at admitted
  · simp only [Except.ok.injEq] at admitted
    subst s
    exact Or.inl rfl
  · simp at admitted
end LakeportSession.Supervisor.Driver
