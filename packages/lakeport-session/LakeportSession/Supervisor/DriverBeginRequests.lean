import LakeportSession.Supervisor.DriverAckRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def flightToken (s : Supervisor.State) (purpose : Purpose) : Token := ⟨s.binding,s.nextNonce,purpose⟩
def callReservation (purpose : Purpose) (grant : Grant) : Reservation :=
  if purpose == .input || purpose == .delivery || purpose == .drainObserver then grantReservation grant else ⟨0,0,0⟩
def callImage (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) : Supervisor.State :=
  {s with flight := some ⟨flightToken s purpose,grant,callReservation purpose grant,bytes,none⟩,nextNonce := s.nextNonce + 1}

theorem begin_call_source (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) (token : Token)
    (emitted : .call token ∈ (beginCall s purpose bytes grant).directives) :
    token = flightToken s purpose ∧ beginCall s purpose bytes grant = ok (callImage s purpose bytes grant) [.call (flightToken s purpose)] ∧ paused s = false := by
  change Directive.call token ∈
    (if s.flight.isSome || s.copying.isSome || (s.remountBarrier && purpose != .presentationAck) || paused s || barredInstance s s.binding.instanceId then reject s .busy
     else if !capacity s (callReservation purpose grant) then reject s .restartNeeded
     else ok (callImage s purpose bytes grant) [.call (flightToken s purpose)]).directives at emitted
  split at emitted
  · cases emitted
  · rename_i busy
    split at emitted
    · cases emitted
    · rename_i room
      have equal := Directive.call.inj (List.mem_singleton.mp emitted)
      have phase : paused s = false := by cases h : paused s <;> simp_all
      refine ⟨equal,?_,phase⟩
      change (if s.flight.isSome || s.copying.isSome || (s.remountBarrier && purpose != .presentationAck) || paused s || barredInstance s s.binding.instanceId then reject s .busy
        else if !capacity s (callReservation purpose grant) then reject s .restartNeeded
        else ok (callImage s purpose bytes grant) [.call (flightToken s purpose)]) = _
      rw [ite_eq_right busy,ite_eq_right room]

theorem input_call_source (s : Supervisor.State) (binding : Binding) (bytes : ByteArray) (grant : Grant) (token : Token)
    (emitted : .call token ∈ (Supervisor.prepare s (.input binding bytes grant)).directives) :
    token = flightToken s .input ∧
      Supervisor.prepare s (.input binding bytes grant) = ok (invalidateCut (callImage s .input bytes grant)) [.call (flightToken s .input)] ∧
      s.grants.contains grant = true ∧ paused s = false := by
  simp only [Supervisor.prepare] at emitted
  split at emitted
  · cases emitted
  · rename_i routed
    split at emitted
    · cases emitted
    · rename_i admitted
      have beginEmitted : .call token ∈ (beginCall s .input bytes grant).directives := by
        try dsimp only at emitted
        split at emitted <;> exact emitted
      obtain ⟨tokenEqual,beginEqual,phase⟩ := begin_call_source s .input bytes grant token beginEmitted
      refine ⟨tokenEqual,?_,?_,phase⟩
      · simp only [Supervisor.prepare,ite_eq_right routed,ite_eq_right admitted,beginEqual,ok,Option.isSome_none,Bool.false_eq_true,ite_false]
      · cases included : s.grants.contains grant <;> simp_all

theorem observer_call_source (s : Supervisor.State) (binding : Binding) (grant : Grant) (token : Token)
    (emitted : .call token ∈ (Supervisor.prepare s (.drainObserver binding grant)).directives) :
    token = flightToken s .drainObserver ∧
      Supervisor.prepare s (.drainObserver binding grant) = ok (invalidateCut (callImage s .drainObserver ByteArray.empty grant)) [.call (flightToken s .drainObserver)] ∧
      s.grants.contains grant = true ∧ paused s = false := by
  simp only [Supervisor.prepare] at emitted
  split at emitted
  · cases emitted
  · rename_i routed
    split at emitted
    · cases emitted
    · rename_i admitted
      have beginEmitted : .call token ∈ (beginCall s .drainObserver ByteArray.empty grant).directives := by
        try dsimp only at emitted
        split at emitted <;> exact emitted
      obtain ⟨tokenEqual,beginEqual,phase⟩ := begin_call_source s .drainObserver ByteArray.empty grant token beginEmitted
      refine ⟨tokenEqual,?_,?_,phase⟩
      · simp only [Supervisor.prepare,ite_eq_right routed,ite_eq_right admitted,beginEqual,ok,Option.isSome_none,Bool.false_eq_true,ite_false]
      · cases included : s.grants.contains grant <;> simp_all

end LakeportSession.Supervisor.Driver
