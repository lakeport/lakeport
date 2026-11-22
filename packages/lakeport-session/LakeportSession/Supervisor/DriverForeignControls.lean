import LakeportSession.Supervisor.DriverForeignCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem foreign_filtered (s next : Supervisor.State) (test : Flight → Bool) (old : ForeignPurpose s)
    (binding : next.binding = s.binding) (pending : next.flight = s.flight.filter test) : ForeignPurpose next := by
  intro flight stored
  rw [pending] at stored
  exact (by simpa only [binding] using old flight (Option.filter_eq_some_iff.mp stored).1)

theorem foreign_reload (s : Supervisor.State) (message : Message) (old : ForeignPurpose s) :
    ForeignPurpose (reloadStep s message).state := by
  cases message <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact foreign_frame s _ old rfl rfl)
      | (solve | exact foreign_empty _ rfl)
      | (solve | exact foreign_mint _ _ rfl (Or.inl rfl))
      | (solve | exact foreign_mint _ _ rfl (Or.inr (Or.inl rfl)))
      | (solve | exact foreign_mint _ _ rfl (Or.inr (Or.inr rfl)))
      | (solve | exact foreign_filtered s _ _ old rfl rfl)
      | split
      | dsimp only

theorem foreign_offer (s : Supervisor.State) (candidate : Candidate) (old : ForeignPurpose s) :
    ForeignPurpose (offerCore s candidate).state := by
  simp only [offerCore]
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_mint _ _ rfl (Or.inr (Or.inl rfl)))
    | split

theorem foreign_cut (s : Supervisor.State) (old : ForeignPurpose s) : ForeignPurpose (cutCore s).state := by
  simp only [cutCore]
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_mint _ _ rfl (Or.inl rfl))
    | split

theorem foreign_checkpoint (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) (old : ForeignPurpose s) :
    ForeignPurpose (checkpointCore s token checkpoint).state := by
  simp only [checkpointCore]
  repeat' first
    | (solve | exact foreign_frame s _ old rfl rfl)
    | (solve | exact foreign_candidate_fault s _)
    | (solve | exact foreign_mint _ _ rfl (Or.inr (Or.inr rfl)))
    | split

theorem foreign_ack (s : Supervisor.State) (publication : Publication) (old : ForeignPurpose s) :
    ForeignPurpose (ackCore s publication).state := by
  simp only [ackCore]
  split
  · exact foreign_frame s _ old rfl rfl
  · exact foreign_begin s _ _ _ old

theorem foreign_accept_core (s : Supervisor.State) (reply : Accepted) (old : ForeignPurpose s) :
    ForeignPurpose (acceptCore s reply).state := by
  simp only [acceptCore]
  split
  · exact foreign_candidate_fault s _
  · exact foreign_accepted s reply old
end LakeportSession.Supervisor.Driver
