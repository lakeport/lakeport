import LakeportSession.Supervisor.DriverAckInheritance
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem ack_inherited_map (before after : State) (transform : AckRetry → AckRetry)
    (same : after.retries.ack = before.retries.ack.map transform)
    (identity : ∀ retry, (transform retry).source = retry.source ∧ (transform retry).publication = retry.publication) :
    AckInherited before after := by
  intro retry present
  cases stored : before.retries.ack with
  | none => rw [same,stored] at present; cases present
  | some previous =>
    rw [same,stored] at present
    have equal : transform previous = retry := Option.some.inj present
    subst retry
    exact ⟨previous,rfl,identity previous⟩

theorem ack_inherited_replace (before after : State) (previous fresh : AckRetry)
    (stored : before.retries.ack = some previous) (replaced : after.retries.ack = some fresh)
    (source : fresh.source = previous.source) (pub : fresh.publication = previous.publication) :
    AckInherited before after := by
  intro retry present
  have equal : fresh = retry := Option.some.inj (replaced.symm.trans present)
  subst retry
  exact ⟨previous,stored,source,pub⟩

theorem retry_ack_inherited (s : State) : AckInherited s (retryAck s).state := by
  cases stored : s.retries.ack with
  | none => simp only [retryAck,stored]; exact ack_inherited_frame s _ rfl
  | some previous =>
    have published := publish_ack_inherited s (ackCore s.core previous.publication) 0
    simp only [retryAck,stored]
    repeat' first
      | exact published
      | (solve | exact ack_inherited_frame s _ rfl)
      | split
      | dsimp only
    rename_i flight found
    refine ack_inherited_replace s _ previous {previous with attempt := flight.token,attemptsIssued := previous.attemptsIssued + 1,status := .flying} stored ?_ ?_ ?_
    all_goals rfl

theorem reject_ack_inherited (s : State) (token : Token) : AckInherited s (rejectCall s token).state := by
  have published := publish_ack_inherited s (Supervisor.prepare s.core (.rejected token)) 0
  simp only [rejectCall]
  split
  · exact published
  · refine ack_inherited_map s _ (fun retry => if retry.status == .flying && retry.attempt == token then
        {retry with status := afterRejection retry.attemptsIssued s.profile.maxAckAttempts} else retry) ?_ ?_
    · rfl
    · intro retry
      split <;> exact ⟨rfl,rfl⟩

theorem resume_ack_inherited (s : State) (key : RetryKey) : AckInherited s (resume s key).state := by
  simp only [resume]
  split
  · exact ack_inherited_frame s _ rfl
  · cases key
    all_goals first
      | exact ack_inherited_frame s _ rfl
      | (solve | refine ack_inherited_map s _ (fun retry => {retry with status := .ready}) ?_ ?_; rfl; intro retry; exact ⟨rfl,rfl⟩)
end LakeportSession.Supervisor.Driver
