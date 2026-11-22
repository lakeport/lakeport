import LakeportSession.Supervisor.DriverRetainedGrants
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

theorem certificate_after_actions (s next : Supervisor.State) (actions : List Action)
    (old : GrantCertificate s) (registered : ownerIds s.owned ⊆ tableIds s.broker)
    (owners : next.owned = s.owned) (journal : next.broker = LakeportSession.run s.broker actions)
    (orphans : s.dispositions ⊆ next.dispositions) (authority : retainedGrants next = retainedGrants s) :
    GrantCertificate next := by
  apply certificate_transport s next old
  · rw [owners]; exact fun _ member => member
  · exact registered
  · rw [journal]; exact terminal_growth_run s.broker actions
  · exact orphans
  · exact authority

theorem certificate_frame (s next : Supervisor.State) (old : GrantCertificate s)
    (owners : next.owned = s.owned) (broker : next.broker = s.broker)
    (orphans : next.dispositions = s.dispositions) (authority : retainedGrants next = retainedGrants s) :
    GrantCertificate next := by
  unfold GrantCertificate
  rw [authority]
  intro owner member opened notOrphan
  apply old owner
  · rw [owners] at member; exact member
  · simpa only [openOrigins,broker] using opened
  · simpa only [orphans] using notOrphan
  -- The target grant set is transported explicitly, not supplied by a port.

theorem fault_retained_grants (s : Supervisor.State) : retainedGrants (fault s).state = retainedGrants s := by
  unfold fault
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none =>
    simp only [published]
    cases phase : s.phase <;> simp [retainedGrants,paused,phase]
  | some next =>
    simp only [published]
    obtain ⟨broker,accepted,rfl⟩ := published_state s next _ published
    cases phase : s.phase <;> simp [retainedGrants,paused,phase]

theorem fault_owner_frame (s : Supervisor.State) :
    (fault s).state.owned = s.owned ∧ (fault s).state.dispositions = s.dispositions := by
  unfold fault
  cases published : publishActions s (s.awaiting.toList.flatMap Publication.origins |>.filterMap
      (fun id => if s.broker.handedOut.contains id then none else some (.withdraw id))) with
  | none => simp only [published]; exact ⟨True.intro,True.intro⟩
  | some next =>
    simp only [published]
    obtain ⟨broker,accepted,rfl⟩ := published_state s next _ published
    exact ⟨rfl,rfl⟩

theorem fault_grant_certificate (s : Supervisor.State) (old : GrantCertificate s)
    (registered : ownerIds s.owned ⊆ tableIds s.broker) : GrantCertificate (fault s).state := by
  apply certificate_after_actions s (fault s).state (fault s).actions old registered
  · exact (fault_owner_frame s).1
  · exact journal_fault s
  · rw [(fault_owner_frame s).2]; exact fun _ member => member
  · exact fault_retained_grants s

theorem certificate_unpaused_frame (s next : Supervisor.State) (old : GrantCertificate s)
    (owners : next.owned = s.owned) (broker : next.broker = s.broker)
    (orphans : next.dispositions = s.dispositions) (grants : next.grants = s.grants)
    (before : paused s = false) (after : paused next = false) : GrantCertificate next := by
  apply certificate_frame s next old owners broker orphans
  rw [retained_grants_serving s before,retained_grants_serving next after,grants]

theorem begin_grant_certificate (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (old : GrantCertificate s) : GrantCertificate (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first
    | (solve | exact certificate_frame s _ old rfl rfl rfl (retained_grants_frame s _ rfl rfl rfl))
    | split
    | dsimp only

theorem invalidate_grant_certificate (s : Supervisor.State) (old : GrantCertificate s)
    (before : paused s = false) : GrantCertificate (invalidateCut s) := by
  unfold invalidateCut
  split
  · exact old
  · exact certificate_unpaused_frame s _ old rfl rfl rfl rfl before rfl

theorem candidate_fault_grant_certificate (s : Supervisor.State) (target : Nat)
    (old : GrantCertificate s) (before : paused s = false) :
    GrantCertificate (candidateFault s target).state :=
  certificate_unpaused_frame s _ old rfl rfl rfl rfl before rfl

end LakeportSession.Supervisor.Driver
