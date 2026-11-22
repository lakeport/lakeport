import LakeportSession.Supervisor.DriverGrantReload
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem admitted_grant_certificate (s : Supervisor.State) (result : Supervisor.Result)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (proposed : GrantCertificate result.state) : GrantCertificate (admitProposal s result).state := by
  unfold admitProposal
  dsimp only
  split
  · exact proposed
  · exact fault_grant_certificate s old registered

theorem finish_grant_certificate (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (proposed : GrantCertificate result.state) (journal : Journal s result) :
    GrantCertificate (finishCore s result nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · have consistent := admitted_journal s result journal
    unfold Journal at consistent
    rw [←consistent]
    exact admitted_grant_certificate s result old registered proposed

theorem publish_grant_certificate (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : GrantCertificate s.core) (registered : ownerIds s.core.owned ⊆ tableIds s.core.broker)
    (proposed : GrantCertificate result.state) (journal : Journal s.core result) :
    GrantCertificate (publish s result nonce).state.core := by
  rw [publish_core]
  exact finish_grant_certificate s.core result nonce old registered proposed journal
end LakeportSession.Supervisor.Driver
