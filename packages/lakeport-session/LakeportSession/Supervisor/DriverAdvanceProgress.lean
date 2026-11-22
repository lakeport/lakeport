import LakeportSession.Supervisor.DriverAdvanceSoundness
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! B-02 finite cleanup on `advance` (all states): `internalMeasure` strictly
decreases on every continue (2 → 1 for revertPending/abandonCut, otherwise → 0),
stops are idempotent, so at most two consecutive internal steps continue.
Unconditional one-step `internal_settles` is not claimed (see the D-AD8 witness). -/

theorem measure_le_two (s : State) : internalMeasure s ≤ 2 := by
  unfold internalMeasure
  split
  · omega
  · split <;> omega

theorem measure_pending (s : State) (h : (s.core.flight.isSome || s.core.copying.isSome) = true) : internalMeasure s = 0 := by
  simp only [internalMeasure,h,ite_true]

theorem measure_idle_positive (s : State) (nf : s.core.flight = none) (nc : s.core.copying = none) : 0 < internalMeasure s := by
  simp only [internalMeasure,nf,nc,Option.isSome_none,Bool.or_self,Bool.false_eq_true,ite_false]
  split <;> omega

theorem measure_cleanup_before (s : State) (nf : s.core.flight = none) (nc : s.core.copying = none)
    (h : (paused s.core || s.core.phase == .cut) = true) : internalMeasure s = 2 := by
  simp only [internalMeasure,nf,nc,Option.isSome_none,Bool.or_self,Bool.false_eq_true,ite_false,h,ite_true]

theorem measure_serving (s : State) (nf : s.core.flight = none) (nc : s.core.copying = none) (phase : s.core.phase = .serving) :
    internalMeasure s = 1 := by
  simp only [internalMeasure,nf,nc,Option.isSome_none,Bool.or_self,Bool.false_eq_true,ite_false,paused,phase]
  rfl

theorem stop_state (s : State) (stop : (advance s).progress ≠ .continue) : (advance s).state = s := by
  cases h : nextInternal s with
  | run intent =>
    exact absurd ((advance_continue_iff s).mpr ⟨intent,h⟩) stop
  | wait reason => rw [advance_wait s reason h]
  | park reason => rw [advance_park s reason h]

/-- Every continuing `advance` strictly decreases the internal measure. -/
theorem advance_measure (s : State) (h : (advance s).progress = .continue) :
    internalMeasure (advance s).state < internalMeasure s := by
  obtain ⟨intent,selected⟩ := (advance_continue_iff s).mp h
  rw [advance_selected s intent selected]
  obtain ⟨nf,nc,outcome⟩ := selected_outcome s intent selected
  rcases outcome with ⟨issued,_⟩ | ⟨r,_,hp,reverted⟩ | ⟨r,_,phase,_,abandoned⟩
  · rw [measure_pending _ issued.pending]
    exact measure_idle_positive s nf nc
  · rw [measure_serving _ reverted.flight reverted.copying reverted.phase,
      measure_cleanup_before s nf nc (by simp only [hp,Bool.true_or])]
    omega
  · rw [measure_serving _ abandoned.flight abandoned.copying abandoned.phase,
      measure_cleanup_before s nf nc (by simp only [phase,beq_self_eq_true,Bool.or_true])]
    omega

/-- A stop leaves the state unchanged and is idempotent. -/
theorem advance_stop_idempotent (s : State) (stop : (advance s).progress ≠ .continue) :
    (advance s).state = s ∧ advance (advance s).state = advance s := by
  have same := stop_state s stop
  exact ⟨same,by rw [same]⟩

theorem next_pending (s : State) (h : (s.core.flight.isSome || s.core.copying.isSome) = true) :
    nextInternal s = .wait .pending := by
  simp only [nextInternal,h,ite_true]

/-- Ordinary and seam intents leave a pending call or copy: the next selection waits. -/
theorem ordinary_step_settles (s : State) (intent : Internal) (h : nextInternal s = .run intent)
    (ordinary : intent.cleanup = false) : nextInternal (advance s).state = .wait .pending := by
  rw [advance_selected s intent h]
  obtain ⟨_,_,outcome⟩ := selected_outcome s intent h
  rcases outcome with ⟨issued,_⟩ | ⟨r,hi,_,_⟩ | ⟨r,hi,_,_,_⟩
  · exact next_pending _ issued.pending
  · subst hi; cases ordinary
  · subst hi; cases ordinary

theorem next_after_revert (s : State) (r : Result) (token : Token) (reverted : Reverted s r token) :
    nextInternal r.state = .wait (.remountReply token) := by
  have np : paused r.state.core = false := by simp [paused,reverted.phase]
  have dead : deadCut r.state = none := by simp [deadCut,reverted.phase]
  simp only [nextInternal,reverted.flight,reverted.copying,Option.isSome_none,Bool.or_self,Bool.false_eq_true,
    ite_false,np,dead,reverted.live,reverted.barrier,reverted.leg,Bool.true_and,rollbackSelect,reverted.remount]
  rfl

/-- After the revert cleanup the driver waits on the remount reply it requested. -/
theorem revert_step_waits (s : State) (id : Nat) (h : nextInternal s = .run (.revertPending id)) :
    ∃ token, nextInternal (advance s).state = .wait (.remountReply token) ∧ .remount token [] ∈ (advance s).directives := by
  rw [advance_selected s _ h]
  obtain ⟨_,_,outcome⟩ := selected_outcome s _ h
  rcases outcome with ⟨_,cleanup⟩ | ⟨r,_,_,reverted⟩ | ⟨r,hi,_,_,_⟩
  · cases cleanup
  · exact ⟨_,next_after_revert s _ _ reverted,reverted.directive⟩
  · cases hi

/-- Two consecutive continues happen only through the abandon cleanup. -/
theorem second_continue_only_after_abandon (s : State) (first : (advance s).progress = .continue)
    (second : (advance (advance s).state).progress = .continue) : ∃ id, nextInternal s = .run (.abandonCut id) := by
  obtain ⟨intent,selected⟩ := (advance_continue_iff s).mp first
  have next := (advance_continue_iff _).mp second
  obtain ⟨_,_,outcome⟩ := selected_outcome s intent selected
  rcases outcome with ⟨issued,cleanup⟩ | ⟨r,hi,_,reverted⟩ | ⟨r,hi,_,_,_⟩
  · rw [ordinary_step_settles s intent selected cleanup] at next
    obtain ⟨_,e⟩ := next
    cases e
  · subst hi
    rw [advance_selected s _ selected,next_after_revert s _ _ reverted] at next
    obtain ⟨_,e⟩ := next
    cases e
  · subst hi
    exact ⟨r.candidate.id,selected⟩

/-- At most two consecutive internal steps continue; the third always stops. -/
theorem internal_run_bounded (s : State) : (advance (advance (advance s).state).state).progress ≠ .continue := by
  intro third
  by_cases second : (advance (advance s).state).progress = .continue
  · by_cases first : (advance s).progress = .continue
    · have m1 := advance_measure s first
      have m2 := advance_measure _ second
      have m3 := advance_measure _ third
      have bound := measure_le_two s
      omega
    · rw [stop_state s first] at second
      exact first second
  · rw [stop_state _ second] at third
    exact second third

end LakeportSession.Supervisor.Driver
