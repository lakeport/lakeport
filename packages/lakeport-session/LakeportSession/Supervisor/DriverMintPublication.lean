import LakeportSession.Supervisor.DriverMintCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def erase (result : Result) : Supervisor.Result :=
  ⟨result.state.core,result.error,result.directives,result.actions⟩
def Healthy (old : State) (result : Result) : Prop := CoreHealth old.core (erase result)

theorem finish_shape (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat) (h : Calls.Shape s r) :
    Calls.Shape s (finishCore s r nonce) := by
  unfold finishCore
  dsimp only
  split
  · exact Calls.empty_shape s _ rfl
  · apply Calls.shape_transport s (admitProposal s r) _ (Calls.admitted_shape s r h)
    · simp only [Calls.calls_append,Calls.ordinary_calls,Calls.journal_no_calls,List.append_nil]
    · rfl
    · rfl

theorem finish_frontier (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (h : s.nextNonce ≤ r.state.nextNonce) : s.nextNonce ≤ (finishCore s r nonce).state.nextNonce := by
  unfold finishCore
  dsimp only
  split
  · exact Nat.le_refl _
  · rcases TargetPolicy.admitted_fields s r with kept | failed
    · rw [kept.2.2.1]; exact h
    · rw [failed.2.2.1]
      exact Nat.le_refl _

theorem finish_health (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat) (h : CoreHealth s r) :
    CoreHealth s (finishCore s r nonce) :=
  ⟨finish_progress s r nonce h.pending,finish_shape s r nonce h.calls,
    finish_frontier s r nonce h.frontier,fun old => finish_exclusive s r nonce old (h.exclusive old)⟩

theorem erase_publish (s : State) (r : Supervisor.Result) (nonce : Nat) :
    erase (publish s r nonce) = finishCore s.core r nonce := by
  change {finishCore s.core r nonce with state := (publish s r nonce).state.core} = finishCore s.core r nonce
  rw [publish_core]

theorem publish_health (s : State) (r : Supervisor.Result) (nonce : Nat) (h : CoreHealth s.core r) :
    Healthy s (publish s r nonce) := by
  unfold Healthy
  rw [erase_publish]
  exact finish_health s.core r nonce h

theorem denied_health (s : State) (error : Error) : Healthy s (denied s error) := health_reject s.core error

theorem unchanged_health (s : State) : Healthy s (unchanged s) :=
  ⟨Calls.preserved s.core s.core rfl,Calls.empty_shape s.core _ rfl,Nat.le_refl _,fun h => h⟩
end LakeportSession.Supervisor.Driver
