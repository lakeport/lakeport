import LakeportSession.Supervisor.DriverForeignPrepare
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem foreign_finish (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat)
    (old : ForeignPurpose s) (proposed : ForeignPurpose proposal.state) :
    ForeignPurpose (finishCore s proposal nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · have selected : ForeignPurpose (admitProposal s proposal).state := by
      rcases TargetPolicy.admitted_fields s proposal with good | bad
      · exact foreign_frame proposal.state _ proposed good.2.1 good.2.2.2.1
      · exact foreign_empty _ bad.2.2.2.1
    exact foreign_frame _ _ selected rfl rfl

theorem foreign_publish (s : State) (proposal : Supervisor.Result) (nonce : Nat)
    (old : ForeignPurpose s.core) (proposed : ForeignPurpose proposal.state) :
    ForeignPurpose (publish s proposal nonce).state.core := by
  rw [publish_core]
  exact foreign_finish s.core proposal nonce old proposed

theorem foreign_denied (s : State) (error : Error) (old : ForeignPurpose s.core) :
    ForeignPurpose (denied s error).state.core := old

theorem foreign_unchanged (s : State) (old : ForeignPurpose s.core) :
    ForeignPurpose (unchanged s).state.core := old
end LakeportSession.Supervisor.Driver
