import LakeportSession.Supervisor.DriverPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
structure CoreHealth (old : Supervisor.State) (r : Supervisor.Result) : Prop where
  pending : Calls.Progress old r.state
  calls : Calls.Shape old r
  frontier : old.nextNonce ≤ r.state.nextNonce
  exclusive : Calls.Exclusive old → Calls.Exclusive r.state

theorem health_reject (s : Supervisor.State) (e : Error) : CoreHealth s (reject s e) :=
  ⟨Calls.preserved s s rfl,Calls.empty_shape s _ rfl,Nat.le_refl _,fun h => h⟩
theorem health_prepare (s : Supervisor.State) (m : Message) : CoreHealth s (Supervisor.prepare s m) :=
  ⟨Calls.prepare_progress s m,Calls.prepare_shape s m,prepare_nonce_monotone s m,Calls.exclusive_prepare s m⟩
theorem health_fault (s : Supervisor.State) : CoreHealth s (fault s) := by
  refine ⟨Calls.fault_progress s,Calls.empty_shape s _ (Calls.fault_no_calls s),?_,fun _ => Calls.exclusive_fault s⟩
  rw [fault_nonce]
  exact Nat.le_refl _

theorem health_candidate_fault (s : Supervisor.State) (id : Nat) : CoreHealth s (candidateFault s id) :=
  ⟨Calls.no_flight s _ rfl,Calls.empty_shape s _ rfl,Nat.le_refl _,fun _ => Or.inl rfl⟩

theorem health_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    CoreHealth s (beginCall s purpose bytes grant) := by
  refine ⟨Calls.begin_progress s purpose bytes grant,Calls.begin_shape s purpose bytes grant,?_,Calls.exclusive_begin s purpose bytes grant⟩
  unfold beginCall
  repeat' first | exact Nat.le_refl _ | exact Nat.le_add_right _ _ | split | dsimp only

theorem health_mint (s next : Supervisor.State) (flight : Flight) (token : Token)
    (pending : next.flight = some flight) (tokenEq : flight.token = token) (nonce : token.nonce = s.nextNonce)
    (frontier : next.nextNonce = s.nextNonce + 1)
    (copy : Calls.Exclusive s → next.copying = none) :
    CoreHealth s (ok next [.call token]) := by
  refine ⟨Calls.minted s next flight pending (tokenEq ▸ nonce) frontier,
    Calls.single_shape s _ token flight rfl pending tokenEq nonce frontier,?_,?_⟩
  · dsimp only [ok]; rw [frontier]; exact Nat.le_add_right _ _
  · intro old; exact Or.inr (copy old)

theorem health_control_mint (s next : Supervisor.State) (token : Token) (bytes : ByteArray)
    (pending : next.flight = some ⟨token,controlGrant,⟨0,0,0⟩,bytes,none⟩)
    (nonce : token.nonce = s.nextNonce) (frontier : next.nextNonce = s.nextNonce + 1)
    (copy : Calls.Exclusive s → next.copying = none) : CoreHealth s (ok next [.call token]) :=
  health_mint s next ⟨token,controlGrant,⟨0,0,0⟩,bytes,none⟩ token pending rfl nonce frontier copy

theorem health_offer (s : Supervisor.State) (candidate : Candidate) : CoreHealth s (offerCore s candidate) := by
  simp only [offerCore]
  repeat' first | exact health_reject s _ | split
  refine health_control_mint s _ _ ByteArray.empty ?_ ?_ ?_ ?_
  · rfl
  · rfl
  · rfl
  · intro _
    simp_all [idle]

theorem health_cut (s : Supervisor.State) : CoreHealth s (cutCore s) := by
  simp only [cutCore]
  repeat' first | exact health_reject s _ | split
  refine health_control_mint s _ _ ByteArray.empty ?_ ?_ ?_ ?_
  · rfl
  · rfl
  · rfl
  · intro _
    simp_all [idle]

theorem health_checkpoint (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) :
    CoreHealth s (checkpointCore s token checkpoint) := by
  simp only [checkpointCore]
  repeat' first | exact health_reject s _ | exact health_candidate_fault s _ | split
  refine health_control_mint s _ _ checkpoint.bytes ?_ ?_ ?_ ?_
  · rfl
  · rfl
  · rfl
  · intro exclusive
    rcases exclusive with empty | empty
    · simp_all [matching]
    · exact empty

theorem health_ack (s : Supervisor.State) (pub : Publication) : CoreHealth s (ackCore s pub) := by
  simp only [ackCore]
  split
  · exact health_reject s _
  · exact health_begin s _ _ _

theorem health_presentation_failure (s : Supervisor.State) (pub : Publication) :
    CoreHealth s (presentationFailedCore s pub) := by
  simp only [presentationFailedCore]
  repeat' first | exact health_reject s _ | exact health_fault s | exact health_begin s _ _ _ | split

theorem health_delivery_map (s : Supervisor.State) (r : Supervisor.Result) (id : OriginId) (h : CoreHealth s r) :
    CoreHealth s {r with state := invalidateCut {r.state with flight := r.state.flight.map (fun f => {f with delivery := some id})}} := by
  constructor
  · exact Calls.invalidate_progress s _ (Calls.mapped_delivery s r.state id h.pending)
  · unfold invalidateCut
    split <;>
      exact Calls.delivery_shape_map s r id h.calls
  · unfold invalidateCut
    split <;> exact h.frontier
  · intro exclusive
    exact Calls.exclusive_invalidate _ (Calls.exclusive_delivery_map r.state id (h.exclusive exclusive))

theorem health_delivery (s : Supervisor.State) (id : OriginId) : CoreHealth s (deliveryCore s id) := by
  simp only [deliveryCore]
  repeat' first | exact health_reject s _ | exact health_begin s _ _ _ | split | dsimp only
  all_goals exact health_delivery_map s _ id (health_begin s _ _ _)

theorem health_accept_core (s : Supervisor.State) (reply : Accepted) : CoreHealth s (acceptCore s reply) := by
  simp only [acceptCore]
  split
  · exact health_candidate_fault s _
  · exact health_prepare s (.accepted reply)
end LakeportSession.Supervisor.Driver
