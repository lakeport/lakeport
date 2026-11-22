import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Coordinator publication correlation, not physical presenter state. -/
def AwaitBinding (s : Supervisor.State) : Prop :=
  ∀ pub, s.awaiting = some pub → pub.binding = s.binding

theorem await_binding_frame (s next : Supervisor.State) (old : AwaitBinding s)
    (binding : next.binding = s.binding) (awaiting : next.awaiting = s.awaiting) : AwaitBinding next := by
  intro pub present
  rw [awaiting] at present
  exact (old pub present).trans binding.symm

theorem await_binding_empty (next : Supervisor.State) (empty : next.awaiting = none) : AwaitBinding next := by
  intro pub present
  rw [empty] at present
  cases present

theorem await_binding_install (next : Supervisor.State) (pub : Publication)
    (present : next.awaiting = some pub) (binding : pub.binding = next.binding) : AwaitBinding next := by
  intro other stored
  have equal := Option.some.inj (present.symm.trans stored)
  subst other
  exact binding

theorem await_binding_published (s next : Supervisor.State) (actions : List Action)
    (published : publishActions s actions = some next) (old : AwaitBinding s) : AwaitBinding next := by
  unfold publishActions at published
  cases hb : batch s.broker actions with
  | none => simp only [hb] at published; cases published
  | some broker =>
    simp only [hb,Option.map_some,Option.some.injEq] at published
    subst next
    exact old

theorem await_binding_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (old : AwaitBinding s) : AwaitBinding (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first | exact await_binding_frame s _ old rfl rfl | split | dsimp only

theorem await_binding_fault (s : Supervisor.State) (old : AwaitBinding s) : AwaitBinding (fault s).state := by
  unfold fault
  dsimp only
  split
  · exact await_binding_frame s _ old rfl rfl
  · exact await_binding_empty _ rfl

theorem await_binding_candidate_fault (s : Supervisor.State) (targetId : Nat) (old : AwaitBinding s) :
    AwaitBinding (candidateFault s targetId).state := await_binding_frame s _ old rfl rfl

theorem await_binding_invalidate (s : Supervisor.State) (old : AwaitBinding s) : AwaitBinding (invalidateCut s) := by
  unfold invalidateCut
  split <;> exact await_binding_frame s _ old rfl rfl

theorem await_binding_accepted (s : Supervisor.State) (reply : Accepted) (old : AwaitBinding s) :
    AwaitBinding (acceptReply s reply).state := by
  simp only [acceptReply]
  repeat' first
    | exact await_binding_frame s _ old rfl rfl
    | exact await_binding_fault s old
    | exact await_binding_empty _ rfl
    | split
    | dsimp only
  all_goals
    rename_i next published condition
    exact await_binding_install _ _ rfl (publishActions_binding s next _ published).symm

theorem await_binding_accept_core (s : Supervisor.State) (reply : Accepted) (old : AwaitBinding s) :
    AwaitBinding (acceptCore s reply).state := by
  unfold acceptCore
  split
  · exact await_binding_candidate_fault s _ old
  · exact await_binding_accepted s reply old

theorem await_binding_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (empty : Bool) (old : AwaitBinding s) : AwaitBinding (presentedReply s token commit count empty).state := by
  simp only [presentedReply]
  repeat' first
    | exact await_binding_frame s _ old rfl rfl
    | exact await_binding_fault s old
    | exact await_binding_empty _ rfl
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
