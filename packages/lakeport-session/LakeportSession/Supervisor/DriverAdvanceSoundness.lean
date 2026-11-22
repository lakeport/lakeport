import LakeportSession.Supervisor.DriverAdvanceSelection
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! All-state selection soundness: every selected intent is admitted by the
actual kernel and target admission (no `targetAdmissionFault`), with exactly
one fresh admission-authority directive, or is the abandon cleanup. No boot or
trace premise is used. Model proofs only. -/

theorem selected_outcome (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    s.core.flight = none ∧ s.core.copying = none ∧
    ((Issued s (executeInternal s intent) ∧ intent.cleanup = false) ∨
     (∃ r : Reload, intent = .revertPending r.candidate.id ∧ paused s.core = true ∧
        Reverted s (executeInternal s intent) ⟨{r.oldBinding with route := ⟨s.core.binding.route.value + 1⟩},s.core.nextNonce,.remount⟩) ∨
     (∃ r : Reload, intent = .abandonCut r.candidate.id ∧ s.core.phase = .cut ∧ s.core.reload = some r ∧
        Abandoned s (executeInternal s intent))) := by
  obtain ⟨nf,nc,selected⟩ := selected_of_next s intent h
  refine ⟨nf,nc,?_⟩
  cases selected with
  | revert r snapshot stored snap hmatch phase nbo =>
    exact Or.inr (Or.inl ⟨r,rfl,by simp [paused,phase],run_revert s r snapshot stored snap hmatch phase nbo nc⟩)
  | abandon r stored phase =>
    exact Or.inr (Or.inr ⟨r,rfl,phase,stored,run_abandon s r stored phase nf nc⟩)
  | ack retry stored ready within live cap =>
    exact Or.inl ⟨run_ack s retry stored ready within live cap nf nc,rfl⟩
  | activate r snapshot cut buffer stored snap hcut hbuf hmatch offered oldProfile valid nb nbc phase cb wm oo fresh aw nbar comp
      host tr queue =>
    exact Or.inl ⟨(run_activate s r snapshot cut buffer stored snap hcut hbuf hmatch offered oldProfile valid nb nbc phase cb wm oo
      fresh nf nc aw nbar comp host tr queue).1,rfl⟩
  | cut r snapshot stored snap hmatch nb nbc phase aw nbar queue host comp tr ordinary =>
    exact Or.inl ⟨run_cut s r snapshot stored snap hmatch nb nbc phase nf nc aw nbar queue host comp tr,rfl⟩
  | drain slot budget member aw queue nbar np nb cap =>
    exact Or.inl ⟨run_drain s slot budget member aw queue nf nc nbar np nb cap,rfl⟩
  | delivery id o slot live aw queue owner nbar np nb cap =>
    exact Or.inl ⟨run_delivery s id o slot live aw queue owner nf nc nbar np nb cap,rfl⟩
  | copy id slot head np nb aw nbar =>
    exact Or.inl ⟨run_copy s id slot head np nb nf nc aw nbar,rfl⟩

/-- Every selected intent is admitted: no kernel rejection and no target-admission fault. -/
theorem selection_sound (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    (executeInternal s intent).error = none := by
  obtain ⟨_,_,outcome⟩ := selected_outcome s intent h
  rcases outcome with ⟨issued,_⟩ | ⟨r,_,_,reverted⟩ | ⟨r,_,_,_,abandoned⟩
  · exact issued.error
  · exact reverted.error
  · exact abandoned.error

theorem selection_continue (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    (executeInternal s intent).progress = .continue := by
  obtain ⟨_,_,outcome⟩ := selected_outcome s intent h
  rcases outcome with ⟨issued,_⟩ | ⟨r,_,_,reverted⟩ | ⟨r,_,_,_,abandoned⟩
  · exact issued.progress
  · exact reverted.progress
  · exact abandoned.progress

theorem advance_selected (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    advance s = executeInternal s intent := by
  simp only [advance,h]

theorem advance_wait (s : State) (reason : Wait) (h : nextInternal s = .wait reason) :
    advance s = ⟨s,none,[],[],.wait reason⟩ := by
  simp only [advance,h]
  rfl

theorem advance_park (s : State) (reason : Park) (h : nextInternal s = .park reason) :
    advance s = ⟨s,none,[],[],.park reason⟩ := by
  simp only [advance,h]
  rfl

/-- `advance` never reports an error on any state. -/
theorem advance_error_none (s : State) : (advance s).error = none := by
  cases h : nextInternal s with
  | run intent => rw [advance_selected s intent h]; exact selection_sound s intent h
  | wait reason => rw [advance_wait s reason h]
  | park reason => rw [advance_park s reason h]

/-- The reported progress is exactly the selection class. -/
theorem advance_progress (s : State) :
    (advance s).progress = match nextInternal s with
      | .run _ => .continue
      | .wait reason => .wait reason
      | .park reason => .park reason := by
  cases h : nextInternal s with
  | run intent => rw [advance_selected s intent h]; exact selection_continue s intent h
  | wait reason => rw [advance_wait s reason h]
  | park reason => rw [advance_park s reason h]

theorem advance_continue_iff (s : State) :
    (advance s).progress = .continue ↔ ∃ intent, nextInternal s = .run intent := by
  rw [advance_progress]
  cases h : nextInternal s with
  | run intent => exact ⟨fun _ => ⟨intent,rfl⟩,fun _ => rfl⟩
  | wait reason =>
    constructor
    · intro e; cases e
    · rintro ⟨_,e⟩; cases e
  | park reason =>
    constructor
    · intro e; cases e
    · rintro ⟨_,e⟩; cases e

/-- Productive step: one fresh nonce and one admission-authority directive, or
the abandon cleanup clearing the dead reload with no authority at all. -/
theorem advance_productive (s : State) (intent : Internal) (h : nextInternal s = .run intent) :
    ((advance s).state.core.nextNonce = s.core.nextNonce + 1 ∧
      ((advance s).directives.filterMap Directive.admissionAuthority).length = 1) ∨
    (∃ id, intent = .abandonCut id ∧ (advance s).state.core.reload = none ∧
      (advance s).directives.filterMap Directive.admissionAuthority = []) := by
  rw [advance_selected s intent h]
  obtain ⟨_,_,outcome⟩ := selected_outcome s intent h
  rcases outcome with ⟨issued,_⟩ | ⟨r,_,_,reverted⟩ | ⟨r,hi,_,_,abandoned⟩
  · exact Or.inl ⟨issued.frontier,issued.authority⟩
  · exact Or.inl ⟨reverted.frontier,reverted.authority⟩
  · exact Or.inr ⟨r.candidate.id,hi,abandoned.reload,abandoned.authority⟩

/-! ## Reserved wait reason and revert scope -/

theorem paused_select_not_wait (s : State) (reason : Wait) : pausedSelect s ≠ .wait reason := by
  unfold pausedSelect
  split
  · split <;> (intro e; cases e)
  · intro e; cases e

theorem rollback_select_not_observer (s : State) : rollbackSelect s ≠ .wait .observer := by
  unfold rollbackSelect
  split
  · split <;> (intro e; cases e)
  all_goals (intro e; cases e)

theorem ack_select_not_observer (s : State) : ackSelect s ≠ .wait .observer := by
  unfold ackSelect
  split
  · split <;> (intro e; cases e)
  · split
    · intro e; cases e
    · intro e; cases e
    · split <;> (intro e; cases e)
    · intro e; cases e

theorem seam_stop_not_observer (s : State) : seamStop s ≠ .wait .observer := by
  unfold seamStop
  split
  · intro e; cases e
  · split
    · split
      · intro e; cases e
      · split <;> (intro e; cases e)
    · intro e; cases e

theorem idle_select_not_observer (s : State) : idleSelect s ≠ .wait .observer := by
  unfold idleSelect
  split
  · intro e; cases e
  · split
    · intro e; cases e
    · split
      · intro e; cases e
      · split
        · intro e; cases e
        · exact seam_stop_not_observer s

/-- `Wait.observer` stays reserved (D3): the selector never produces it. -/
theorem never_wait_observer (s : State) : nextInternal s ≠ .wait .observer := by
  unfold nextInternal
  split
  · intro e; cases e
  · split
    · exact paused_select_not_wait s .observer
    · split
      · intro e; cases e
      · split
        · intro e; cases e
        · split
          · exact rollback_select_not_observer s
          · split
            · exact ack_select_not_observer s
            · exact idle_select_not_observer s

/-- Revert is selected only for a dead activation patch: paused, no pending call or copy. -/
theorem revert_only_when_dead (s : State) (id : Nat) (h : nextInternal s = .run (.revertPending id)) :
    paused s.core = true ∧ s.core.flight = none ∧ s.core.copying = none := by
  obtain ⟨nf,nc,outcome⟩ := selected_outcome s _ h
  rcases outcome with ⟨_,cleanup⟩ | ⟨r,_,hp,_⟩ | ⟨r,hi,_,_,_⟩
  · cases cleanup
  · exact ⟨hp,nf,nc⟩
  · cases hi

end LakeportSession.Supervisor.Driver
