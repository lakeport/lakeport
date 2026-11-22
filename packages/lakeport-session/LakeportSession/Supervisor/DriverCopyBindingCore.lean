import LakeportSession.Supervisor.DriverCopyTargetsCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open Reservation CopySafety ActivationSafety

/-- Retained copy authority uses the current full app binding; retained bytes
remain supervisor-owned. This is a derived predicate, not a constructor seal. -/
def CopyCurrentBinding (s : Supervisor.State) : Prop :=
  ∀ copy, s.copying = some copy → copy.token.binding = s.binding

theorem copy_binding_frame (s next : Supervisor.State) (old : CopyCurrentBinding s)
    (binding : next.binding = s.binding) (copying : next.copying = s.copying) : CopyCurrentBinding next := by
  intro copy stored
  rw [copying] at stored
  exact (old copy stored).trans binding.symm

theorem copy_binding_empty (s : Supervisor.State) (empty : s.copying = none) : CopyCurrentBinding s := by
  intro copy stored
  rw [empty] at stored
  cases stored

theorem copy_binding_fault (s : Supervisor.State) : CopyCurrentBinding (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact copy_binding_empty _ rfl

theorem copying_unpaused (s : Supervisor.State) (copy : Copy) (health : LocalPausedInv s)
    (stored : s.copying = some copy) : paused s = false := by
  cases active : paused s with
  | false => rfl
  | true =>
    obtain ⟨reload,cut,buffer,presentation,held,patch,candidate,old,owner,artifact,grants,empty,awaited,barrier,pending⟩ := health active
    rw [empty] at stored
    cases stored

theorem finish_copy_binding (s : Supervisor.State) (raw : Supervisor.Result) (nonce : Nat)
    (old : CopyCurrentBinding s) (proposed : CopyCurrentBinding raw.state) (journal : Journal s raw) :
    CopyCurrentBinding (finishCore s raw nonce).state := by
  unfold finishCore
  dsimp only
  split
  · exact old
  · have consistent := admitted_journal s raw journal
    unfold Journal at consistent
    rw [←consistent]
    unfold admitProposal
    dsimp only
    split
    · exact proposed
    · exact copy_binding_fault s

theorem publish_copy_binding (s : State) (raw : Supervisor.Result) (nonce : Nat)
    (old : CopyCurrentBinding s.core) (proposed : CopyCurrentBinding raw.state) (journal : Journal s.core raw) :
    CopyCurrentBinding (publish s raw nonce).state.core := by
  rw [publish_core]
  exact finish_copy_binding s.core raw nonce old proposed journal
end LakeportSession.Supervisor.Driver
