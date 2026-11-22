import LakeportSession.Supervisor.DriverReceive
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Historical identity, deliberately distinct from the fresh retry attempt token. -/
def AckInherited (before after : State) : Prop :=
  ∀ retry, after.retries.ack = some retry → ∃ previous, before.retries.ack = some previous ∧
    retry.source = previous.source ∧ retry.publication = previous.publication

theorem ack_inherited_frame (before after : State) (same : after.retries.ack = before.retries.ack) :
    AckInherited before after := by
  intro retry present
  exact ⟨retry,same.symm.trans present,rfl,rfl⟩

theorem ack_inherited_empty (before after : State) (empty : after.retries.ack = none) : AckInherited before after := by
  intro retry present
  rw [empty] at present
  cases present

theorem ack_inherited_filter (before after : State) (predicate : AckRetry → Bool)
    (same : after.retries.ack = before.retries.ack.filter predicate) : AckInherited before after := by
  intro retry present
  rw [same] at present
  exact ⟨retry,(Option.filter_eq_some_iff.mp present).1,rfl,rfl⟩

theorem ack_inherited_trans (a b c : State) (first : AckInherited a b) (second : AckInherited b c) : AckInherited a c := by
  intro retry present
  obtain ⟨middle,stored,source,pub⟩ := second retry present
  obtain ⟨previous,old,original,publication⟩ := first middle stored
  exact ⟨previous,old,source.trans original,pub.trans publication⟩

theorem adopt_ack_inherited (s : State) (result : Supervisor.Result) : AckInherited s (adoptCore s result) := by
  unfold adoptCore
  repeat' first
    | (solve | exact ack_inherited_frame s _ rfl)
    | (solve | exact ack_inherited_empty s _ rfl)
    | (solve | refine ack_inherited_filter s _ (fun retry => result.state.awaiting == some retry.publication) ?_; rfl)
    | split
    | dsimp only

theorem publish_ack_inherited (s : State) (result : Supervisor.Result) (nonce : Nat) :
    AckInherited s (publish s result nonce).state := adopt_ack_inherited s _

end LakeportSession.Supervisor.Driver
