import LakeportSession.Supervisor.DriverAdvanceKeyLiveReplies
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! M09 checked-boot equivalence: on every checked-boot trace every waiting retry
key is live, so `pendingRetryKeys = waitingKeys` and the liveness filter in the
readiness port never decides on a reachable state. Model proof only. -/

theorem state_or_pub (t s : State) (R : State) (h : t = s ∨ t = R) (old : RecordFrame s) (hR : RecordFrame R) : RecordFrame t := by
  rcases h with e | e <;> rw [e]
  · exact old
  · exact hR

theorem rf_receive (s : State) (message : External) (old : RecordFrame s) (slots : SlotFlight s)
    (idle : ∀ r, s.retries.drain = some r → r.status ≠ .flying → ∀ f, s.core.flight = some f → f.token.purpose ≠ .drainObserver)
    (ctx : PostCtx (receive s message).state) : RecordFrame (receive s message).state := by
  cases message with
  | input b bytes => exact rf_input s b bytes old ctx
  | rejected token => exact rf_reject s token old ctx
  | accepted reply => exact rf_accept s reply old slots idle ctx
  | trapped token failure => exact rf_pub s _ 0 old (kf_prepare_trapped _ _ _ _) ctx
  | presentationFailed pub => exact rf_pub s _ 0 old (kf_presentation_failed _ _ _) ctx
  | remountPrepared token g buf => exact rf_pub s _ 0 old (kf_prepare_remount_prepared _ _ _ _ _) ctx
  | hostAck pub => exact rf_start_ack_none s pub old ctx
  | presented token commit count empty => exact rf_pub s _ 0 old (kf_presented _ _ _ _ _ _) ctx
  | copied copy => exact rf_pub s _ _ old (kf_copied _ _ _) ctx
  | copyFailed token => exact rf_fail_copy s token old ctx
  | completion b origin principal payload => exact rf_pub s _ 0 old (kf_prepare_completion _ _ _ _ _ _) ctx
  | observeHost b idle' transient => exact rf_pub s _ 0 old (kf_prepare_observe _ _ _ _ _) ctx
  | composition b node incarnation sequence started => exact rf_pub s _ 0 old (kf_prepare_composition _ _ _ _ _ _ _) ctx
  | dispatchUnknown b origin => exact rf_pub s _ 0 old (kf_prepare_unknown _ _ _ _) ctx
  | remounted token =>
    have shape : (receive s (.remounted token)).state = s ∨ ∃ pub, (receive s (.remounted token)).state = (startAck s pub (some token)).state := by
      simp only [receive]
      split
      · exact Or.inl rfl
      · split
        · exact Or.inl rfl
        · exact Or.inr ⟨_,rfl⟩
    rcases shape with h | ⟨pub,h⟩
    · rw [h]; exact old
    · rw [h] at ctx ⊢
      exact rf_start_ack_some s pub token old ctx
  | remountFailed token failure => exact rf_remount_failure s token failure old ctx
  | resume key => exact rf_resume s key old
  | typedPlan bytes => exact rf_pub s _ 0 old (kf_prepare_plan _ _ _) ctx
  | abortCandidate id => exact rf_pub s _ 0 old (kf_reload_abort _ _ _) ctx
  | offer candidate profile => exact rf_offer s candidate profile old ctx
  | loaded token effects => exact rf_pub s _ 0 old (kf_reload_loaded _ _ _ _) ctx
  | checkpoint token checkpoint => exact rf_pub s _ 0 old (kf_checkpoint _ _ _ _) ctx
  | validate token receipts dispositions commands buffer claim => exact rf_validate s token receipts dispositions commands buffer claim old ctx
  | activationAck token => exact rf_pub s _ 0 old (kf_reload_seal _ _ _) ctx

theorem rf_internal (s : State) (intent : Internal) (old : RecordFrame s) (ctx : PostCtx (executeInternal s intent).state) :
    RecordFrame (executeInternal s intent).state := by
  cases intent with
  | ack => exact rf_retry_ack s old ctx
  | drain => exact rf_start_drain s old ctx
  | delivery origin => exact rf_start_delivery s origin old ctx
  | copy origin => exact rf_start_copy s origin old ctx
  | cut id =>
    have shape : (executeInternal s (.cut id)).state = s ∨ (executeInternal s (.cut id)).state = (publish s (cutCore s.core)).state := by
      simp only [executeInternal]
      repeat' (first | dsimp only | split)
      all_goals first | exact Or.inl rfl | exact Or.inr rfl
    rcases shape with h | h <;> rw [h] at ctx ⊢
    · exact old
    · exact rf_pub s _ 0 old (kf_cut _ _) ctx
  | activate id buffer =>
    have shape : (executeInternal s (.activate id buffer)).state = s ∨
        (executeInternal s (.activate id buffer)).state = (publish s (reloadStep s.core (.activate id buffer))).state := by
      simp only [executeInternal]
      repeat' (first | dsimp only | split)
      all_goals first | exact Or.inl rfl | exact Or.inr rfl
    rcases shape with h | h <;> rw [h] at ctx ⊢
    · exact old
    · exact rf_pub s _ 0 old (kf_reload_activate _ _ _ _) ctx
  | revertPending id =>
    have shape : (executeInternal s (.revertPending id)).state = s ∨
        (executeInternal s (.revertPending id)).state = (publish s (reloadStep s.core (.revert id))).state := by
      simp only [executeInternal]
      repeat' (first | dsimp only | split)
      all_goals first | exact Or.inl rfl | exact Or.inr rfl
    rcases shape with h | h <;> rw [h] at ctx ⊢
    · exact old
    · exact rf_pub s _ 0 old (kf_reload_revert _ _ _) ctx
  | abandonCut id =>
    have shape : (executeInternal s (.abandonCut id)).state = s ∨
        (executeInternal s (.abandonCut id)).state = (publish s (reloadStep s.core (.abortCandidate id))).state := by
      simp only [executeInternal]
      repeat' (first | dsimp only | split)
      all_goals first | exact Or.inl rfl | exact Or.inr rfl
    rcases shape with h | h <;> rw [h] at ctx ⊢
    · exact old
    · exact rf_pub s _ 0 old (kf_reload_abort _ _ _) ctx

theorem rf_trace_step (initial : State) (checked : CheckedBoot initial) (prior : List Event) (event : Event)
    (old : RecordFrame (trace initial prior)) : RecordFrame (trace initial (prior ++ [event])) := by
  have ctx := post_ctx initial (prior ++ [event]) checked
  obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
  have slots := boot_trace_slot_flight b a g bu c p ge q h po j pr initial prior booted
  have idle : ∀ r, (trace initial prior).retries.drain = some r → r.status ≠ .flying →
      ∀ f, (trace initial prior).core.flight = some f → f.token.purpose ≠ .drainObserver :=
    (public_idle_records_no_call initial prior ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩).2.1
  rw [trace_append_driver] at ctx ⊢
  change PostCtx (eventStep (trace initial prior) event).state at ctx
  change RecordFrame (eventStep (trace initial prior) event).state
  cases event with
  | external message => exact rf_receive _ message old slots idle ctx
  | internal intent => exact rf_internal _ intent old ctx

theorem rf_trace_append (initial : State) (checked : CheckedBoot initial) (prior later : List Event)
    (old : RecordFrame (trace initial prior)) : RecordFrame (trace initial (prior ++ later)) := by
  induction later generalizing prior with
  | nil => simpa only [List.append_nil] using old
  | cons event rest ih =>
    have advanced := ih (prior ++ [event]) (rf_trace_step initial checked prior event old)
    simpa only [List.append_assoc,List.singleton_append] using advanced

/-- The per-event record/binding/barrier/drain-liveness invariant on every checked-boot trace. -/
theorem boot_trace_record_frame (initial : State) (events : List Event) (checked : CheckedBoot initial) :
    RecordFrame (trace initial events) := by
  have start : RecordFrame (trace initial []) := by
    obtain ⟨b,a,g,bu,c,p,ge,q,h,po,j,pr,booted⟩ := checked
    unfold boot at booted
    split at booted
    · simp only [Except.ok.injEq] at booted
      subst initial
      exact rf_empty _ rfl
    · simp at booted
  simpa using rf_trace_append initial checked [] events start

end LakeportSession.Supervisor.Driver
