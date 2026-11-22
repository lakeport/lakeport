import LakeportSession.Supervisor.DriverDeliveryIntent
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Proof-only full retained-copy or actual immutable-copy directive provenance. -/
def CopyEmissionOrigin (before : Supervisor.State) (result : Supervisor.Result) : Prop :=
  ∀ copy, result.state.copying = some copy → before.copying = some copy ∨ .copyPayload copy ∈ result.directives

theorem copy_origin_frame (s : Supervisor.State) (result : Supervisor.Result)
    (frame : result.state.copying = s.copying) : CopyEmissionOrigin s result := by
  intro copy pending
  exact Or.inl (frame.symm.trans pending)

theorem copy_origin_delta_quiet (s : Supervisor.State) (result : Supervisor.Result)
    (delta : CopySafety.CopyDelta s (.typedPlan ByteArray.empty) result.state) : CopyEmissionOrigin s result := by
  intro copy pending
  rcases delta copy pending with inherited | fresh
  · exact Or.inl inherited
  · cases fresh.1

theorem ordinary_copy_member (directives : List Directive) (copy : Copy) :
    .copyPayload copy ∈ ordinaryDirectives directives ↔ .copyPayload copy ∈ directives := by
  induction directives with
  | nil => rfl
  | cons head rest ih => cases head <;> simp_all [ordinaryDirectives]

theorem finish_copy_origin (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat)
    (old : CopyEmissionOrigin s result) : CopyEmissionOrigin s (finishCore s result nonce) := by
  intro copy pending
  unfold finishCore at pending ⊢
  dsimp only at pending ⊢
  split at pending
  · exact Or.inl pending
  · rename_i ordinary
    simp only [ite_eq_right ordinary]
    have admittedPending : (admitProposal s result).state.copying = some copy := pending
    have normal : admitProposal s result = withRetirements s result := by
      unfold admitProposal at admittedPending ⊢
      dsimp only at admittedPending ⊢
      split
      · rfl
      · rename_i denied
        rw [ite_eq_right denied] at admittedPending
        change (fault s).state.copying = some copy at admittedPending
        have empty : (fault s).state.copying = none := by unfold fault; dsimp only; split <;> rfl
        rw [empty] at admittedPending
        cases admittedPending
    have rawPending : result.state.copying = some copy := by rw [normal] at pending; exact pending
    rcases old copy rawPending with inherited | emitted
    · exact Or.inl inherited
    · apply Or.inr
      apply List.mem_append_left
      apply (ordinary_copy_member _ copy).mpr
      rw [normal]
      exact List.mem_append_left _ emitted

def CopyResultOrigin (s : State) (result : Result) : Prop := CopyEmissionOrigin s.core (erase result)

theorem publish_copy_origin (s : State) (result : Supervisor.Result) (nonce : Nat)
    (old : CopyEmissionOrigin s.core result) : CopyResultOrigin s (publish s result nonce) := by
  unfold CopyResultOrigin
  change CopyEmissionOrigin s.core ⟨(publish s result nonce).state.core,(publish s result nonce).error,(publish s result nonce).directives,(publish s result nonce).actions⟩
  rw [publish_core]
  exact finish_copy_origin s.core result nonce old

theorem denied_copy_origin (s : State) (error : Error) : CopyResultOrigin s (denied s error) := copy_origin_frame s.core _ rfl

theorem unchanged_copy_origin (s : State) : CopyResultOrigin s (unchanged s) := copy_origin_frame s.core _ rfl
end LakeportSession.Supervisor.Driver
