import LakeportSession.Supervisor.ActivationAdequacy
import LakeportSession.Supervisor.OwnerBatch
import LakeportSession.Supervisor.ValidationOrigin
namespace LakeportSession.Supervisor.ActivationSafety
set_option autoImplicit false

/-- Exact seal preparation: only filtered orphan withdrawals are journaled. -/
theorem seal_actions (s : State) (token : Token)
    (success : (reloadStep s (.activationAck token)).error = none) :
    ∃ r next, s.reload = some r ∧ s.phase = .activePendingPatch ∧
      matching s token = true ∧ token.purpose = .rebuild ∧
      publishActions s (Reservation.orphanActions s.broker r.dispositions) = some next ∧
      (reloadStep s (.activationAck token)).actions = Reservation.orphanActions s.broker r.dispositions ∧
      (reloadStep s (.activationAck token)).state.phase = .sealed := by
  simp only [reloadStep] at success ⊢
  repeat' first
    | split at success
    | (solve | simp [reject] at success)
    | dsimp only at success
  rename_i r present allowed xpub next published
  refine ⟨r, next, present, ?_, ?_, ?_, published, ?_, ?_⟩
  all_goals simp_all [Reservation.orphanActions, ok]
  all_goals rfl

theorem orphan_action_provenance (b : Broker) (ds : List Disposition) (a : Action)
    (member : a ∈ Reservation.orphanActions b ds) :
    ∃ id, a = .withdraw id ∧ .orphan id ∈ ds ∧ b.handedOut.contains id = false := by
  obtain ⟨d, known, found⟩ := List.mem_filterMap.mp member
  cases d with
  | rebind id g => simp at found
  | orphan id =>
    by_cases handed : id ∈ b.handedOut
    · simp [handed] at found
    · simp [handed] at found
      refine ⟨id, found.symm, known, ?_⟩
      cases present : b.handedOut.contains id with
      | false => rfl
      | true => exact False.elim (handed (List.contains_iff_mem.mp present))


theorem successful_seal_actions (s : State) (token : Token)
    (success : (step s (.activationAck token)).error = none) :
    ∃ r next, s.reload = some r ∧ s.phase = .activePendingPatch ∧
      matching s token = true ∧ token.purpose = .rebuild ∧
      publishActions s (Reservation.orphanActions s.broker r.dispositions) = some next ∧
      (step s (.activationAck token)).actions = Reservation.orphanActions s.broker r.dispositions := by
  obtain ⟨r, next, present, phase, matched, purpose, published, actions, sealed⟩ :=
    seal_actions s token (step_success_flight s (.activationAck token) success).2
  exact ⟨r, next, present, phase, matched, purpose, published,
    (successful_actions s (.activationAck token) success).trans actions⟩

/-- Every actual successful seal action is an unhanded explicit orphan withdrawal;
there is no enrollment, release, Go or delivery action hidden in the batch. -/
theorem successful_seal_action_provenance (s : State) (token : Token) (a : Action)
    (success : (step s (.activationAck token)).error = none)
    (member : a ∈ (step s (.activationAck token)).actions) :
    ∃ r id, s.reload = some r ∧ a = .withdraw id ∧ .orphan id ∈ r.dispositions ∧
      s.broker.handedOut.contains id = false := by
  obtain ⟨r, next, present, phase, matched, purpose, published, actions⟩ := successful_seal_actions s token success
  rw [actions] at member
  obtain ⟨id, same, orphan, unhanded⟩ := orphan_action_provenance s.broker r.dispositions a member
  exact ⟨r, id, present, same, orphan, unhanded⟩

structure WithdrawalFrame (before after : Broker) : Prop where
  budget : after.budget = before.budget
  table : after.table = before.table
  released : after.released = before.released
  handedOut : after.handedOut = before.handedOut
  unknown : after.unknown = before.unknown
  completions : after.completions = before.completions
  deliveries : after.deliveries = before.deliveries
  withdrawn : ∃ suffix, after.withdrawn = before.withdrawn ++ suffix

theorem withdrawal_frame_refl (b : Broker) : WithdrawalFrame b b :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, ⟨[], by simp⟩⟩

theorem withdrawal_frame_trans (a b c : Broker) (first : WithdrawalFrame a b) (second : WithdrawalFrame b c) :
    WithdrawalFrame a c := by
  obtain ⟨xs, hx⟩ := first.withdrawn
  obtain ⟨ys, hy⟩ := second.withdrawn
  exact ⟨second.budget.trans first.budget, second.table.trans first.table,
    second.released.trans first.released, second.handedOut.trans first.handedOut,
    second.unknown.trans first.unknown, second.completions.trans first.completions,
    second.deliveries.trans first.deliveries, ⟨xs ++ ys, by rw [hy, hx, List.append_assoc]⟩⟩

theorem withdrawal_step_frame (b : Broker) (id : OriginId) : WithdrawalFrame b (withdraw b id).state := by
  unfold withdraw
  repeat' first
    | (solve | exact withdrawal_frame_refl b)
    | (solve | exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, ⟨_, rfl⟩⟩)
    | split
    | dsimp only

theorem withdrawal_run_frame (b : Broker) (actions : List Action)
    (only : ∀ a, a ∈ actions → ∃ id, a = .withdraw id) : WithdrawalFrame b (LakeportSession.run b actions) := by
  induction actions generalizing b with
  | nil => exact withdrawal_frame_refl b
  | cons a rest ih =>
    obtain ⟨id, rfl⟩ := only a (by simp)
    exact withdrawal_frame_trans b _ _ (withdrawal_step_frame b id)
      (ih _ (by intro a member; exact only a (List.mem_cons_of_mem _ member)))

theorem successful_seal_broker_frame (s : State) (token : Token)
    (success : (step s (.activationAck token)).error = none) : WithdrawalFrame s.broker (step s (.activationAck token)).state.broker := by
  rw [step_broker_embedding]
  apply withdrawal_run_frame
  intro a member
  obtain ⟨r, id, present, same, orphan, unhanded⟩ := successful_seal_action_provenance s token a success member
  exact ⟨id, same⟩

theorem seal_metadata (s : State) (token : Token)
    (success : (reloadStep s (.activationAck token)).error = none) :
    ∃ r, s.reload = some r ∧
      (reloadStep s (.activationAck token)).state.dispositions = s.dispositions ++ r.dispositions ∧
      (reloadStep s (.activationAck token)).state.owned = s.owned ∧
      (reloadStep s (.activationAck token)).state.lastRebuildClaim = r.rebuildClaim ∧
      (reloadStep s (.activationAck token)).state.phase = .sealed ∧
      (reloadStep s (.activationAck token)).state.reload = none := by
  simp only [reloadStep] at success ⊢
  repeat' first | split at success | (solve | simp [reject] at success) | dsimp only at success
  rename_i r present allowed xpub next published
  obtain ⟨b, rfl⟩ := publication_frame s next _ published
  refine ⟨r, present, ?_, ?_, ?_, ?_, ?_⟩
  all_goals simp_all [ok]
  all_goals rfl

theorem successful_seal_fields (s : State) (m : Message) (success : (step s m).error = none) :
    (step s m).state.dispositions = (prepare s m).state.dispositions ∧
    (step s m).state.owned = (prepare s m).state.owned ∧
    (step s m).state.lastRebuildClaim = (prepare s m).state.lastRebuildClaim ∧
    (step s m).state.phase = (prepare s m).state.phase ∧
    (step s m).state.reload = (prepare s m).state.reload := by
  unfold step at success ⊢
  dsimp only at success ⊢
  split at success
  · rename_i guard
    change (prepare s m).error = none at success
    simp [success] at guard
  · rename_i guard
    simp only [guard]
    unfold admitProposal at success ⊢
    dsimp only at success ⊢
    split at success
    · rename_i allowed
      simp only [allowed]
      exact ⟨rfl, rfl, rfl, rfl, rfl⟩
    · change (fault s).error = none at success
      rw [fault_error] at success
      cases success

theorem successful_seal_metadata (s : State) (token : Token)
    (success : (step s (.activationAck token)).error = none) :
    ∃ r, s.reload = some r ∧
      (step s (.activationAck token)).state.dispositions = s.dispositions ++ r.dispositions ∧
      (step s (.activationAck token)).state.owned = s.owned ∧
      (step s (.activationAck token)).state.lastRebuildClaim = r.rebuildClaim ∧
      (step s (.activationAck token)).state.phase = .sealed ∧
      (step s (.activationAck token)).state.reload = none := by
  obtain ⟨r, present, dispositions, owned, claim, phase, reload⟩ :=
    seal_metadata s token (step_success_flight s (.activationAck token) success).2
  obtain ⟨hd, ho, hc, hp, hr⟩ := successful_seal_fields s (.activationAck token) success
  exact ⟨r, present, hd.trans dispositions, ho.trans owned, hc.trans claim, hp.trans phase, hr.trans reload⟩

theorem withdrawal_accepted_records (b : Broker) (id : OriginId) (accepted : (withdraw b id).error = none) :
    id ∈ (withdraw b id).state.withdrawn := by
  unfold withdraw at accepted ⊢
  repeat' first
    | (solve | simp [LakeportSession.reject] at accepted)
    | (solve | simp [LakeportSession.accept])
    | split at accepted
    | dsimp only at accepted
  all_goals simp_all [LakeportSession.accept]

theorem withdrawn_run_retained (b : Broker) (actions : List Action) (id : OriginId)
    (known : id ∈ b.withdrawn) : id ∈ (LakeportSession.run b actions).withdrawn := by
  induction actions generalizing b with
  | nil => exact known
  | cons a rest ih => exact ih _ (withdrawn_monotone b a id known)

theorem accepted_withdraw_records (b : Broker) (actions : List Action) (id : OriginId)
    (accepted : Reservation.AcceptedTrace b actions) (member : Action.withdraw id ∈ actions) :
    id ∈ (LakeportSession.run b actions).withdrawn := by
  induction actions generalizing b with
  | nil => cases member
  | cons a rest ih =>
    rcases List.mem_cons.mp member with head | tail
    · subst a
      exact withdrawn_run_retained _ rest id (withdrawal_accepted_records b id accepted.1)
    · exact ih _ accepted.2 tail

theorem orphan_unhanded_action (b : Broker) (ds : List Disposition) (id : OriginId)
    (orphan : .orphan id ∈ ds) (unhanded : b.handedOut.contains id = false) :
    Action.withdraw id ∈ Reservation.orphanActions b ds := by
  have absent : id ∉ b.handedOut := by
    intro handed
    have contradictory := List.contains_iff_mem.mpr handed
    rw [unhanded] at contradictory
    cases contradictory
  apply List.mem_filterMap.mpr
  exact ⟨.orphan id, orphan, by simp [absent]⟩

/-- Every selected unhanded orphan is actually withdrawn by a successful seal. -/
theorem successful_seal_withdraws (s : State) (token : Token) (r : Reload) (id : OriginId)
    (success : (step s (.activationAck token)).error = none) (present : s.reload = some r)
    (orphan : .orphan id ∈ r.dispositions) (unhanded : s.broker.handedOut.contains id = false) :
    id ∈ (step s (.activationAck token)).state.broker.withdrawn := by
  obtain ⟨actual, next, previous, phase, matched, purpose, published, actions⟩ := successful_seal_actions s token success
  have same : r = actual := Option.some.inj (present.symm.trans previous)
  subst actual
  have batch := Reservation.published_batch s next _ published
  have recorded := accepted_withdraw_records s.broker _ id (Reservation.batch_accepted_trace _ _ _ batch)
    (orphan_unhanded_action s.broker r.dispositions id orphan unhanded)
  rw [step_broker_embedding, actions]
  exact recorded

theorem successful_seal_lookup (s : State) (token : Token) (id : OriginId)
    (success : (step s (.activationAck token)).error = none) :
    lookup (step s (.activationAck token)).state.broker id = lookup s.broker id := by
  have same := (successful_seal_broker_frame s token success).table
  simp only [lookup, same]

/-- Handed orphan ownership stays explicitly visible. No unknown outcome is
manufactured by sealing; existing completion/unknown records remain untouched. -/
theorem successful_seal_handed_orphan (s : State) (token : Token) (r : Reload) (id : OriginId)
    (success : (step s (.activationAck token)).error = none) (present : s.reload = some r)
    (orphan : .orphan id ∈ r.dispositions) (handed : id ∈ s.broker.handedOut) :
    .orphan id ∈ (step s (.activationAck token)).state.dispositions ∧
      id ∈ (step s (.activationAck token)).state.broker.handedOut ∧
      (step s (.activationAck token)).state.broker.unknown = s.broker.unknown ∧
      (step s (.activationAck token)).state.broker.completions = s.broker.completions := by
  obtain ⟨actual, previous, dispositions, owned, claim, phase, reload⟩ := successful_seal_metadata s token success
  have same : r = actual := Option.some.inj (present.symm.trans previous)
  subst actual
  have frame := successful_seal_broker_frame s token success
  refine ⟨?_, ?_, frame.unknown, frame.completions⟩
  · rw [dispositions]
    exact List.mem_append.mpr (Or.inr orphan)
  · rw [frame.handedOut]
    exact handed

end LakeportSession.Supervisor.ActivationSafety
