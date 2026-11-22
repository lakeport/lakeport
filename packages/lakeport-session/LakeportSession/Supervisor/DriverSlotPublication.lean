import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

structure SlotCoreView where
  broker : Broker
  awaiting : Option Publication
  owned : List Owned
  dispositions : List Disposition

def slotView (s : Supervisor.State) : SlotCoreView :=
  ⟨s.broker,s.awaiting,s.owned,s.dispositions⟩

theorem admitted_slot_view (s : Supervisor.State) (r : Supervisor.Result)
    (success : (admitProposal s r).error = none) :
    slotView (admitProposal s r).state = slotView r.state ∧ r.error = none := by
  unfold admitProposal at success ⊢
  dsimp only at success ⊢
  by_cases allowed : targetsAllowed (withRetirements s r).state (withRetirements s r).directives = true
  · simp only [ite_eq_left allowed] at success ⊢
    exact ⟨rfl,success⟩
  · simp only [ite_eq_right allowed] at success ⊢
    have fault : (withRetirements s (targetAdmissionFault s (withRetirements s r).directives)).error = some .appContractFault := by
      unfold withRetirements targetAdmissionFault Supervisor.fault
      dsimp only
      split <;> rfl
    rw [fault] at success
    cases success

theorem finish_success_slot_view (s : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (success : (finishCore s r nonce).error = none) (noActions : r.actions = []) (brokerFrame : r.state.broker = s.broker) :
    slotView (finishCore s r nonce).state = slotView r.state ∧ r.error = none := by
  by_cases rejected : (r.error.isSome && r.error != some .appContractFault) = true
  · simp only [finishCore,ite_eq_left rejected] at success
    rw [success] at rejected
    cases rejected
  · simp only [finishCore,ite_eq_right rejected] at success ⊢
    have same := admitted_slot_view s r success
    have actions : (admitProposal s r).actions = [] := by
      rcases TargetPolicy.admitted_fields s r with kept | failed
      · exact kept.1.trans noActions
      · rw [failed.2.2.2.2.2] at success
        cases success
    rw [actions]
    have broker : (admitProposal s r).state.broker = r.state.broker := congrArg SlotCoreView.broker same.1
    refine ⟨?_,same.2⟩
    have awaiting := congrArg SlotCoreView.awaiting same.1
    have owned := congrArg SlotCoreView.owned same.1
    have dispositions := congrArg SlotCoreView.dispositions same.1
    simp only [slotView] at awaiting owned dispositions
    simp only [slotView,LakeportSession.run,brokerFrame,awaiting,owned,dispositions]

theorem publish_success_slot_view (s : State) (r : Supervisor.Result) (nonce : Nat)
    (success : (publish s r nonce).error = none) (noActions : r.actions = [])
    (brokerFrame : r.state.broker = s.core.broker) :
    slotView (publish s r nonce).state.core = slotView r.state ∧ r.error = none := by
  rw [publish_core]
  exact finish_success_slot_view s.core r nonce success noActions brokerFrame

end LakeportSession.Supervisor.Driver
