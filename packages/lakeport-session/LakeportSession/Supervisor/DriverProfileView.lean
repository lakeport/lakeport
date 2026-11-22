import LakeportSession.Supervisor.DriverPublication
import LakeportSession.Supervisor.DriverProfileInvariant
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
structure ProfileCoreView where
  binding : Binding
  grants : List Grant
  phase : Phase
  reload : Option Reload
  deriving DecidableEq

def profileView (s : Supervisor.State) : ProfileCoreView := ⟨s.binding,s.grants,s.phase,s.reload⟩

theorem admitted_profile_view (s : Supervisor.State) (r : Supervisor.Result) :
    profileView (admitProposal s r).state = profileView r.state ∨
    (profileView (admitProposal s r).state = profileView (fault s).state ∧
      (admitProposal s r).error = some .appContractFault) := by
  unfold admitProposal
  dsimp only
  split
  · exact Or.inl rfl
  · refine Or.inr ⟨rfl,?_⟩
    unfold withRetirements targetAdmissionFault fault
    dsimp only
    split <;> rfl

theorem finish_success_profile_view (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (success : (finishCore s r nonce).error = none) :
    profileView (finishCore s r nonce).state = profileView r.state := by
  by_cases rejected : (r.error.isSome && r.error != some .appContractFault) = true
  · simp only [finishCore,ite_eq_left rejected] at success
    rw [success] at rejected
    cases rejected
  · simp only [finishCore,ite_eq_right rejected] at success ⊢
    rcases admitted_profile_view s r with same | failed
    · exact same
    · rw [failed.2] at success
      cases success

theorem publish_success_profile_view (s : State) (r : Supervisor.Result) (nonce : Nat)
    (success : (publish s r nonce).error = none) :
    profileView (publish s r nonce).state.core = profileView r.state := by
  rw [publish_core]
  exact finish_success_profile_view s.core r nonce success

theorem publish_ordinary_exact_old (s : State) (r : Supervisor.Result) (nonce : Nat)
    (ordinary : ((publish s r nonce).error.isSome && (publish s r nonce).error != some .appContractFault) = true) :
    (publish s r nonce).state = s := by
  dsimp only [publish] at ordinary ⊢
  unfold adoptCore
  exact ite_eq_left ordinary
end LakeportSession.Supervisor.Driver
