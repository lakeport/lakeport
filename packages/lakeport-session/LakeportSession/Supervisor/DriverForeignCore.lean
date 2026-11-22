import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- A pending token has the current binding or load/rebuild purpose. This
predicate alone establishes neither candidate identity nor effects-denied authority.
It is a proof predicate, never an admission oracle. -/
def ForeignPurpose (s : Supervisor.State) : Prop :=
  ∀ flight, s.flight = some flight → flight.token.binding = s.binding ∨
    flight.token.purpose = .load ∨ flight.token.purpose = .rebuild

theorem foreign_frame (s next : Supervisor.State) (old : ForeignPurpose s)
    (binding : next.binding = s.binding) (pending : next.flight = s.flight) : ForeignPurpose next := by
  intro flight stored
  rw [pending] at stored
  simpa only [binding] using old flight stored

theorem foreign_empty (s : Supervisor.State) (empty : s.flight = none) : ForeignPurpose s := by
  intro flight stored
  rw [empty] at stored
  cases stored

theorem foreign_mint (s : Supervisor.State) (flight : Flight) (pending : s.flight = some flight)
    (kind : flight.token.binding = s.binding ∨ flight.token.purpose = .load ∨ flight.token.purpose = .rebuild) :
    ForeignPurpose s := by
  intro actual stored
  rw [pending] at stored
  cases stored
  exact kind

theorem foreign_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant)
    (old : ForeignPurpose s) : ForeignPurpose (beginCall s purpose bytes grant).state := by
  unfold beginCall
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_mint _ _ rfl (Or.inl rfl))
    | split
    | dsimp only

theorem foreign_fault (s : Supervisor.State) : ForeignPurpose (fault s).state := by
  unfold fault
  dsimp only
  split <;> exact foreign_empty _ rfl

theorem foreign_candidate_fault (s : Supervisor.State) (target : Nat) :
    ForeignPurpose (candidateFault s target).state := foreign_empty _ rfl

theorem foreign_accepted (s : Supervisor.State) (reply : Accepted) (old : ForeignPurpose s) :
    ForeignPurpose (acceptReply s reply).state := by
  unfold acceptReply
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_empty _ rfl)
    | (solve | exact foreign_fault s)
    | split
    | dsimp only

theorem foreign_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId)
    (count : Nat) (ready : Bool) (old : ForeignPurpose s) :
    ForeignPurpose (presentedReply s token commit count ready).state := by
  unfold presentedReply
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_empty _ rfl)
    | (solve | exact foreign_fault s)
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
