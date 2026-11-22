import LakeportSession.Supervisor.DriverOpenOrigins
import LakeportSession.Supervisor.DriverCurrentDispositions
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation ActivationSafety

/-- Journal-open, permanently nonorphan ownership only. Closed historical owners
need not retain authority in a replacement app's grant set. -/
def OpenGrantDomain (s : Supervisor.State) (grants : List Grant) : Prop :=
  ∀ owner, owner ∈ s.owned → owner.origin ∈ openOrigins s →
    Disposition.orphan owner.origin ∉ s.dispositions → owner.grant ∈ grants

/-- Paused candidate authority is deliberately excluded from ordinary serving;
the retained old grant certificate remains available for a correlated revert. -/
structure GrantAuthority (s : Supervisor.State) : Prop where
  serving : paused s = false → OpenGrantDomain s s.grants
  rollback : ∀ reload, s.reload = some reload → OpenGrantDomain s reload.oldGrants

theorem open_grant_domain_transport (before after : Supervisor.State) (grants : List Grant)
    (old : OpenGrantDomain before grants) (owners : after.owned ⊆ before.owned)
    (registered : ownerIds before.owned ⊆ tableIds before.broker)
    (growth : TerminalGrowth before.broker after.broker)
    (orphans : before.dispositions ⊆ after.dispositions) : OpenGrantDomain after grants := by
  intro owner member opened notOrphan
  have retained := owners member
  have inTable := registered (List.mem_map.mpr ⟨owner,retained,rfl⟩)
  exact old owner retained (open_origin_backward before after owner.origin growth inTable opened)
    (fun orphan => notOrphan (orphans orphan))

theorem checked_batch_owner_grants (s : Supervisor.State) (presentation : PresentationCommitId)
    (commands : List Command) (flight : Flight) (checked : commandsOK s flight commands = true) :
    ∀ owner, owner ∈ batchOwners s presentation commands → owner.grant ∈ s.grants := by
  intro owner member
  obtain ⟨⟨id,command⟩,paired,rfl⟩ := List.mem_map.mp member
  have stored := (List.of_mem_zip paired).2
  simp only [commandsOK,Bool.and_eq_true,List.all_eq_true] at checked
  exact List.contains_iff_mem.mp (checked.2 command stored).1.1.1

/-- Exact mathematical seal transport: the candidate grant set comes from the
current checked domain; terminal publication can only remove old open origins. -/
theorem seal_open_grant_domain (before after : Supervisor.State) (reload : Reload)
    (checked : dispositionsOK before reload.candidate reload.dispositions = true)
    (unique : (ownerIds before.owned).Nodup)
    (registered : ownerIds before.owned ⊆ tableIds before.broker)
    (owners : after.owned = before.owned) (growth : TerminalGrowth before.broker after.broker)
    (sealedDecisions : reload.dispositions ⊆ after.dispositions) :
    OpenGrantDomain after reload.candidate.grants := by
  intro owner member opened notOrphan
  rw [owners] at member
  have table := registered (List.mem_map.mpr ⟨owner,member,rfl⟩)
  exact disposition_grant_member before reload.candidate reload.dispositions owner checked unique member
    (open_origin_backward before after owner.origin growth table opened)
    (fun orphan => notOrphan (sealedDecisions orphan))

end LakeportSession.Supervisor.Driver
