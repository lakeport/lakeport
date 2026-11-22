import LakeportSession.Supervisor.DriverAdvanceKeyFrameCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! `KFrame` for every kernel proposal the driver publishes. -/

theorem pa_eq (c next : Supervisor.State) (actions : List Action) (h : publishActions c actions = some next) :
    ∃ b, next = {c with broker := b} := by
  unfold publishActions at h
  obtain ⟨b,_,equal⟩ := Option.map_eq_some_iff.mp h
  exact ⟨b,equal.symm⟩

theorem kf_via_pa (c next x : Supervisor.State) (actions : List Action) (tok : Option Token)
    (h : publishActions c actions = some next) (k : KFrame next x tok) : KFrame c x tok := by
  obtain ⟨b,rfl⟩ := pa_eq c next actions h
  exact ⟨k.phase,k.barrier,k.queue,k.await,k.fresh⟩

theorem flight_none_sub (c next : Supervisor.State) (h : next.flight = none) : ∀ f, next.flight = some f → c.flight = some f := by
  intro f hf
  rw [h] at hf
  cases hf

theorem flight_filter_sub (c next : Supervisor.State) (keep : Flight → Bool) (h : next.flight = c.flight.filter keep) :
    ∀ f, next.flight = some f → c.flight = some f := by
  intro f hf
  rw [h] at hf
  exact (Option.filter_eq_some_iff.mp hf).1

theorem freshok_load (c : Supervisor.State) : FreshOK c .load := by
  refine ⟨?_,?_,?_⟩ <;> intro e <;> cases e
theorem freshok_checkpoint (c : Supervisor.State) : FreshOK c .checkpoint := by
  refine ⟨?_,?_,?_⟩ <;> intro e <;> cases e
theorem freshok_rebuild (c : Supervisor.State) : FreshOK c .rebuild := by
  refine ⟨?_,?_,?_⟩ <;> intro e <;> cases e

theorem rebind_flight_none (next : Supervisor.State) (h : next.flight = none) : ∀ f, next.flight = some f → f.token.purpose = .rebuild := by
  intro f hf
  rw [h] at hf
  cases hf

theorem rebind_flight_rebuild (next : Supervisor.State) (f0 : Flight) (h : next.flight = some f0) (p : f0.token.purpose = .rebuild) :
    ∀ f, next.flight = some f → f.token.purpose = .rebuild := by
  intro f hf
  rw [h] at hf
  cases hf
  exact p

theorem queue_false (c next : Supervisor.State) (h : next.observerQueueEmpty = false) :
    next.observerQueueEmpty = true → c.observerQueueEmpty = true := by
  intro q
  rw [h] at q
  cases q

macro "kf_args" : tactic => `(tactic| first
  | exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inl rfl) (fun _ h => h)
  | exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inl rfl) (flight_none_sub _ _ rfl)
  | exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inl rfl) (flight_filter_sub _ _ _ rfl)
  | exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inr rfl) (fun _ h => h)
  | exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inr rfl) (flight_none_sub _ _ rfl)
  | exact kf_of _ _ _ (Or.inl rfl) rfl rfl (Or.inr rfl) (flight_filter_sub _ _ _ rfl)
  | exact kf_of _ _ _ (Or.inr rfl) rfl rfl (Or.inl rfl) (fun _ h => h)
  | exact kf_of _ _ _ (Or.inr rfl) rfl rfl (Or.inl rfl) (flight_none_sub _ _ rfl)
  | exact kf_of _ _ _ (Or.inr rfl) rfl rfl (Or.inl rfl) (flight_filter_sub _ _ _ rfl)
  | exact kf_of _ _ _ (Or.inr rfl) rfl rfl (Or.inr rfl) (fun _ h => h)
  | exact kf_of _ _ _ (Or.inr rfl) rfl rfl (Or.inr rfl) (flight_none_sub _ _ rfl)
  | exact kf_of _ _ _ (Or.inr rfl) rfl rfl (Or.inr rfl) (flight_filter_sub _ _ _ rfl))

macro "kf_leaf" : tactic => `(tactic| first
  | (apply kf_via_pa _ _ _ _ _ ‹publishActions _ _ = some _›; kf_args)
  | exact kf_fault _ _
  | exact kf_candidate_fault _ _ _
  | kf_args
  | exact kf_fresh _ _ _ _ (Or.inl rfl) rfl rfl rfl rfl (freshok_load _)
  | exact kf_fresh _ _ _ _ (Or.inl rfl) rfl rfl rfl rfl (freshok_checkpoint _)
  | exact kf_fresh _ _ _ _ (Or.inl rfl) rfl rfl rfl rfl (freshok_rebuild _)
  | exact kf_fresh _ _ _ _ (Or.inr rfl) rfl rfl rfl rfl (freshok_load _)
  | exact kf_fresh _ _ _ _ (Or.inr rfl) rfl rfl rfl rfl (freshok_checkpoint _)
  | exact kf_fresh _ _ _ _ (Or.inr rfl) rfl rfl rfl rfl (freshok_rebuild _)
  | exact kf_rebind _ _ _ (route_bump_ne _ _) (queue_false _ _ rfl) (rebind_flight_none _ rfl)
  | exact kf_rebind _ _ _ (route_bump_ne' _ _) (fun h => h) (rebind_flight_rebuild _ _ rfl rfl)
  )

theorem kf_await_some (c next : Supervisor.State) (tok : Option Token) (pub : Publication)
    (aw : c.awaiting = some pub)
    (barrier : next.remountBarrier = c.remountBarrier) (queue : next.observerQueueEmpty = c.observerQueueEmpty)
    (phase : paused next = paused c) (flight : next.flight = none) : KFrame c next tok := by
  refine ⟨fun h => Or.inl (phase ▸ h),fun h => Or.inl (barrier ▸ h),fun h => Or.inl (queue ▸ h),fun _ => Or.inl (by simp [aw]),?_⟩
  intro f hf
  rw [flight] at hf
  cases hf

macro "kf_step" : tactic => `(tactic| (repeat' first | kf_leaf | split | dsimp only))

theorem kf_prepare_drain (c : Supervisor.State) (b : Binding) (g : Grant) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.drainObserver b g)).state tok := by
  simp only [Supervisor.prepare]
  split
  · exact kf_refl _ _
  · split
    · exact kf_refl _ _
    · split
      · exact kf_begin c _ _ g tok (freshok_control _ _ (by intro e; cases e) (by intro e; cases e) (by intro e; cases e))
      · exact kf_trans_invalidate _ _ _
          (kf_begin c _ _ g tok (freshok_control _ _ (by intro e; cases e) (by intro e; cases e) (by intro e; cases e)))

theorem kf_prepare_input (c : Supervisor.State) (b : Binding) (bytes : ByteArray) (g : Grant) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.input b bytes g)).state tok := by
  simp only [Supervisor.prepare]
  split
  · exact kf_refl _ _
  · split
    · exact kf_refl _ _
    · rename_i guard
      have queue : c.observerQueueEmpty = true := by
        simp only [Bool.or_eq_true,not_or] at guard
        simpa using guard.2
      have ok : FreshOK c .input := by
        refine ⟨fun _ => queue,?_,?_⟩ <;> intro e <;> cases e
      split
      · exact kf_begin c _ _ g tok ok
      · exact kf_trans_invalidate _ _ _ (kf_begin c _ _ g tok ok)

theorem kf_prepare_rejected (c : Supervisor.State) (t : Token) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.rejected t)).state tok := by
  simp only [Supervisor.prepare,reloadStep]; kf_step

theorem kf_prepare_trapped (c : Supervisor.State) (t : Token) (failure : CallFailure) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.trapped t failure)).state tok := by
  simp only [Supervisor.prepare,reloadStep]; kf_step

theorem kf_prepare_remount_prepared (c : Supervisor.State) (t : Token) (generation buffer : Nat) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.remountPrepared t generation buffer)).state tok := by
  simp only [Supervisor.prepare]
  split
  · exact kf_refl _ _
  · split
    · exact kf_fault _ _
    · rename_i pub aw
      split
      · exact kf_fault _ _
      · exact kf_await_some _ _ _ pub aw rfl rfl rfl rfl

theorem kf_prepare_completion (c : Supervisor.State) (b : Binding) (id : OriginId) (principal : Nat) (p : Payload) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.completion b id principal p)).state tok := by
  simp only [Supervisor.prepare,Supervisor.completion]; kf_step

theorem kf_prepare_observe (c : Supervisor.State) (b : Binding) (h t : Bool) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.observeHost b h t)).state tok := by
  simp only [Supervisor.prepare]; kf_step

theorem kf_prepare_composition (c : Supervisor.State) (b : Binding) (node incarnation sequence : Nat) (started : Bool) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.composition b node incarnation sequence started)).state tok := by
  simp only [Supervisor.prepare]; kf_step

theorem kf_prepare_unknown (c : Supervisor.State) (b : Binding) (id : OriginId) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.dispatchUnknown b id)).state tok := by
  simp only [Supervisor.prepare]; kf_step

theorem kf_prepare_plan (c : Supervisor.State) (bytes : ByteArray) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.typedPlan bytes)).state tok := by
  simp only [Supervisor.prepare,reloadStep]; exact kf_refl _ _

theorem kf_prepare_copy_failed (c : Supervisor.State) (t : Token) (tok : Option Token) :
    KFrame c (Supervisor.prepare c (.copyFailed t)).state tok := by
  simp only [Supervisor.prepare]; kf_step

theorem kf_reload_abort (c : Supervisor.State) (id : Nat) (tok : Option Token) :
    KFrame c (reloadStep c (.abortCandidate id)).state tok := by
  simp only [reloadStep]; kf_step

theorem kf_reload_loaded (c : Supervisor.State) (t : Token) (effects : List Command) (tok : Option Token) :
    KFrame c (reloadStep c (.loaded t effects)).state tok := by
  simp only [reloadStep]; kf_step

theorem kf_reload_validate (c : Supervisor.State) (t : Token) (rs : List Receipt) (ds : List Disposition) (commands : List Command) (buffer : Nat) (claim : RebuildClaim) (tok : Option Token) :
    KFrame c (reloadStep c (.validate t rs ds commands buffer claim)).state tok := by
  simp only [reloadStep]; kf_step

theorem kf_reload_seal (c : Supervisor.State) (t : Token) (tok : Option Token) :
    KFrame c (reloadStep c (.activationAck t)).state tok := by
  simp only [reloadStep]; kf_step

theorem kf_reload_activate (c : Supervisor.State) (id buffer : Nat) (tok : Option Token) :
    KFrame c (reloadStep c (.activate id buffer)).state tok := by
  simp only [reloadStep]; kf_step

theorem kf_reload_revert (c : Supervisor.State) (id : Nat) (tok : Option Token) :
    KFrame c (reloadStep c (.revert id)).state tok := by
  simp only [reloadStep]; kf_step

theorem kf_offer (c : Supervisor.State) (candidate : Candidate) (tok : Option Token) : KFrame c (offerCore c candidate).state tok := by
  simp only [offerCore]; kf_step

theorem kf_cut (c : Supervisor.State) (tok : Option Token) : KFrame c (cutCore c).state tok := by
  simp only [cutCore]; kf_step

theorem kf_checkpoint (c : Supervisor.State) (t : Token) (cp : Checkpoint) (tok : Option Token) :
    KFrame c (checkpointCore c t cp).state tok := by
  simp only [checkpointCore]; kf_step

theorem kf_copied (c : Supervisor.State) (copy : Copy) (tok : Option Token) : KFrame c (copied c copy).state tok := by
  simp only [copied]; kf_step

theorem kf_request_copy (c : Supervisor.State) (id : OriginId) (tok : Option Token) : KFrame c (requestCopy c id).state tok := by
  simp only [requestCopy]; kf_step

end LakeportSession.Supervisor.Driver
