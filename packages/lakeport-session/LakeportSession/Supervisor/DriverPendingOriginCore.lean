import LakeportSession.Supervisor.DriverPendingTargetsEvents
import LakeportSession.Supervisor.DriverAckPendingCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact pending token provenance. Activation's rebuild token is response-only
and is tied to a patch, not incorrectly described as an emitted app call. -/
def PendingOrigin (s : Supervisor.State) (result : Supervisor.Result) : Prop :=
  ∀ flight, result.state.flight = some flight →
    (∃ previous, s.flight = some previous ∧ flight.token = previous.token) ∨
      Directive.call flight.token ∈ result.directives ∨
      (flight.token.purpose = .rebuild ∧ ∃ commit generation buffer,
        Directive.patch flight.token.binding commit generation buffer flight.token.nonce ∈ result.directives)

theorem pending_origin_frame (s : Supervisor.State) (result : Supervisor.Result)
    (same : result.state.flight = s.flight) : PendingOrigin s result := by
  intro flight stored
  exact Or.inl ⟨flight,same.symm.trans stored,rfl⟩

theorem pending_origin_empty (s : Supervisor.State) (result : Supervisor.Result)
    (empty : result.state.flight = none) : PendingOrigin s result := by
  intro flight stored
  rw [empty] at stored
  cases stored

theorem pending_origin_call (s next : Supervisor.State) (flight : Flight) (token : Token)
    (pending : next.flight = some flight) (same : flight.token = token) : PendingOrigin s (ok next [.call token]) := by
  intro actual stored
  cases Option.some.inj (pending.symm.trans stored)
  exact Or.inr (Or.inl (same ▸ List.mem_cons_self))

theorem pending_origin_patch (s next : Supervisor.State) (flight : Flight) (commit : PresentationCommitId)
    (generation buffer : Nat) (pending : next.flight = some flight) (purpose : flight.token.purpose = .rebuild) :
    PendingOrigin s (ok next [.patch flight.token.binding commit generation buffer flight.token.nonce]) := by
  intro actual stored
  cases Option.some.inj (pending.symm.trans stored)
  exact Or.inr (Or.inr ⟨purpose,commit,generation,buffer,List.mem_cons_self⟩)

theorem pending_origin_filtered (s next : Supervisor.State) (predicate : Flight → Bool)
    (same : next.flight = s.flight.filter predicate) (result : Supervisor.Result) (state : result.state = next) :
    PendingOrigin s result := by
  intro flight stored
  rw [state,same] at stored
  exact Or.inl ⟨flight,(Option.filter_eq_some_iff.mp stored).1,rfl⟩

theorem pending_origin_transport (s : Supervisor.State) (source target : Supervisor.Result) (old : PendingOrigin s source)
    (pending : target.state.flight = source.state.flight) (directives : target.directives = source.directives) : PendingOrigin s target := by
  intro flight stored
  rw [pending] at stored
  rw [directives]
  exact old flight stored

theorem pending_origin_delivery_map (s : Supervisor.State) (result : Supervisor.Result) (id : OriginId)
    (old : PendingOrigin s result) :
    PendingOrigin s {result with state := {result.state with flight := result.state.flight.map (fun f => {f with delivery := some id})}} := by
  intro flight stored
  cases pending : result.state.flight with
  | none => simp only [pending,Option.map_none] at stored; cases stored
  | some previous =>
    simp only [pending,Option.map_some,Option.some.injEq] at stored
    subst flight
    exact old previous pending

theorem pending_origin_invalidate (s : Supervisor.State) (result : Supervisor.Result) (old : PendingOrigin s result) :
    PendingOrigin s {result with state := invalidateCut result.state} := by
  apply pending_origin_transport s result _ old
  · unfold invalidateCut
    split <;> rfl
  · rfl

theorem ordinary_patch_member (directives : List Directive) (binding : Binding) (commit : PresentationCommitId)
    (generation buffer nonce : Nat) :
    .patch binding commit generation buffer nonce ∈ ordinaryDirectives directives ↔
      .patch binding commit generation buffer nonce ∈ directives := by
  induction directives with
  | nil => rfl
  | cons head rest ih => cases head <;> simp_all [ordinaryDirectives]

theorem finish_pending_origin (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat) (old : PendingOrigin s result) :
    PendingOrigin s (finishCore s result nonce) := by
  intro flight pending
  unfold finishCore at pending ⊢
  dsimp only at pending ⊢
  split at pending
  · exact Or.inl ⟨flight,pending,rfl⟩
  · rename_i ordinary
    simp only [ite_eq_right ordinary]
    have admittedPending : (admitProposal s result).state.flight = some flight := pending
    have normal : admitProposal s result = withRetirements s result := by
      unfold admitProposal at admittedPending ⊢
      dsimp only at admittedPending ⊢
      split
      · rfl
      · rename_i denied
        rw [ite_eq_right denied] at admittedPending
        change (fault s).state.flight = some flight at admittedPending
        have empty : (fault s).state.flight = none := by unfold fault; dsimp only; split <;> rfl
        rw [empty] at admittedPending
        cases admittedPending
    have rawPending : result.state.flight = some flight := by rw [normal] at pending; exact pending
    rcases old flight rawPending with inherited | called | patched
    · exact Or.inl inherited
    · apply Or.inr
      apply Or.inl
      apply List.mem_append_left
      apply (ordinary_call_member _ flight.token).mpr
      rw [normal]
      exact List.mem_append_left _ called
    · obtain ⟨purpose,commit,generation,buffer,emitted⟩ := patched
      refine Or.inr (Or.inr ⟨purpose,commit,generation,buffer,?_⟩)
      apply List.mem_append_left
      apply (ordinary_patch_member _ flight.token.binding commit generation buffer flight.token.nonce).mpr
      rw [normal]
      exact List.mem_append_left _ emitted

theorem publish_pending_origin (s : State) (result : Supervisor.Result) (nonce : Nat) (old : PendingOrigin s.core result) :
    PendingOrigin s.core ⟨(publish s result nonce).state.core,(publish s result nonce).error,(publish s result nonce).directives,(publish s result nonce).actions⟩ := by
  rw [publish_core]
  exact finish_pending_origin s.core result nonce old
end LakeportSession.Supervisor.Driver
