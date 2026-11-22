import LakeportSession.Supervisor.DriverAdvance
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Publication algebra for selector proofs: a clean kernel proposal whose
admission authorities are live and live on the post-step binding passes target
admission unchanged; any proposal error survives publication. Model proofs only. -/

theorem retirement_shape (old next : Supervisor.State) :
    candidateRetirement old next = [] ∨
    ∃ id, candidateRetirement old next = [.retire id] ∧ id ≠ next.binding.instanceId := by
  unfold candidateRetirement
  split
  · exact Or.inl rfl
  · rename_i r _
    split
    · rename_i h
      refine Or.inr ⟨r.candidate.instanceId,rfl,?_⟩
      intro same
      simp only [Bool.and_eq_true,bne_iff_ne,ne_eq] at h
      exact h.2 same.symm
    · exact Or.inl rfl

theorem quarantine_ids_append (a b : List Directive) : quarantineIds (a ++ b) = quarantineIds a ++ quarantineIds b := by
  simp only [quarantineIds,List.filterMap_append]

theorem retirement_ids_append (a b : List Directive) : retirementIds (a ++ b) = retirementIds a ++ retirementIds b := by
  simp only [retirementIds,List.filterMap_append]

/-- Admission-authority directives on the proposal's own live binding are admitted. -/
theorem allowed_of_live (old : Supervisor.State) (r : Supervisor.Result)
    (noQuarantine : quarantineIds r.directives = []) (noRetire : retirementIds r.directives = [])
    (live : ∀ d ∈ r.directives, ∀ b, d.admissionAuthority = some b →
      barredInstance old b.instanceId = false ∧ b.instanceId = r.state.binding.instanceId) :
    targetsAllowed (withRetirements old r).state (withRetirements old r).directives = true := by
  have shape := retirement_shape old r.state
  unfold targetsAllowed withRetirements recordTargetHistories
  simp only [List.all_eq_true]
  intro d member
  rw [List.mem_append] at member
  rcases member with own | retired
  · unfold targetAllowed
    have authority := live d own
    cases hc : d.targetClass with
    | operational b =>
      have h := authority b (by simp only [Directive.admissionAuthority,hc])
      simp only [barredInstance,quarantine_ids_append,retirement_ids_append,noQuarantine,noRetire,List.nil_append] at h ⊢
      rcases shape with empty | ⟨id,equal,differs⟩
      · simp only [empty,quarantineIds,retirementIds,List.filterMap_nil,List.append_nil]
        simp only [Bool.or_eq_false_iff] at h
        simp only [h.1.1,h.1.2,Bool.or_false,Bool.not_false]
      · simp only [equal,quarantineIds,retirementIds,List.filterMap_cons,List.filterMap_nil,Directive.targetClass,List.append_nil]
        simp only [Bool.or_eq_false_iff] at h
        simp only [List.contains_append,h.1.1,h.1.2,Bool.false_or,Bool.or_false,Bool.not_eq_true',
          List.contains_cons,List.contains_nil]
        simp only [beq_eq_false_iff_ne,ne_eq]
        intro same
        exact differs (same.symm.trans h.2)
    | copyAuthority b =>
      have h := authority b (by simp only [Directive.admissionAuthority,hc])
      simp only [barredInstance,quarantine_ids_append,retirement_ids_append,noQuarantine,noRetire,List.nil_append] at h ⊢
      rcases shape with empty | ⟨id,equal,differs⟩
      · simp only [empty,quarantineIds,retirementIds,List.filterMap_nil,List.append_nil]
        simp only [Bool.or_eq_false_iff] at h
        simp only [h.1.1,h.1.2,Bool.or_false,Bool.not_false]
      · simp only [equal,quarantineIds,retirementIds,List.filterMap_cons,List.filterMap_nil,Directive.targetClass,List.append_nil]
        simp only [Bool.or_eq_false_iff] at h
        simp only [List.contains_append,h.1.1,h.1.2,Bool.false_or,Bool.or_false,Bool.not_eq_true',
          List.contains_cons,List.contains_nil]
        simp only [beq_eq_false_iff_ne,ne_eq]
        intro same
        exact differs (same.symm.trans h.2)
    | teardown _ _ => rfl
    | journalOnly => rfl
  · rcases shape with empty | ⟨id,equal,_⟩
    · rw [empty] at retired
      cases retired
    · rw [equal,List.mem_singleton] at retired
      subst d
      rfl

/-- The publication of a clean, admitted proposal. -/
def cleanFinish (old : Supervisor.State) (r : Supervisor.Result) (nonce : Nat) : Supervisor.Result :=
  {state := {(withRetirements old r).state with broker := LakeportSession.run old.broker r.actions},
   error := none,
   directives := ordinaryDirectives (withRetirements old r).directives ++ journalDirectives old.broker nonce r.actions,
   actions := r.actions}

/-- A clean proposal that passes admission is published as itself. -/
theorem finish_clean (old : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (clean : r.error = none)
    (allowed : targetsAllowed (withRetirements old r).state (withRetirements old r).directives = true) :
    finishCore old r nonce = cleanFinish old r nonce := by
  obtain ⟨st,err,ds,as⟩ := r
  simp only at clean
  subst clean
  unfold finishCore admitProposal cleanFinish
  simp only [Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,allowed,ite_true]
  rfl

/-- Any proposal error is visible after publication (ordinary errors are kept;
contract faults stay contract faults through admission). -/
theorem finish_error_of_proposal (old : Supervisor.State) (r : Supervisor.Result) (nonce : Nat)
    (failed : r.error.isSome = true) : (finishCore old r nonce).error.isSome = true := by
  unfold finishCore
  split
  · exact failed
  · dsimp only [admitProposal]
    split
    · exact failed
    · simp only [withRetirements,targetAdmissionFault,fault]
      split <;> rfl

theorem publish_error_of_proposal (s : State) (r : Supervisor.Result) (nonce : Nat)
    (failed : r.error.isSome = true) : (publish s r nonce).error.isSome = true :=
  finish_error_of_proposal s.core r nonce failed

theorem publish_error_none (s : State) (r : Supervisor.Result) (nonce : Nat)
    (ok : (publish s r nonce).error = none) : r.error = none := by
  cases h : r.error with
  | none => rfl
  | some e =>
    have := publish_error_of_proposal s r nonce (by simp only [h,Option.isSome_some])
    rw [ok] at this
    cases this

/-- Exact publication of a clean admitted proposal. -/
theorem publish_clean (s : State) (r : Supervisor.Result) (nonce : Nat)
    (clean : r.error = none)
    (allowed : targetsAllowed (withRetirements s.core r).state (withRetirements s.core r).directives = true) :
    publish s r nonce =
      ⟨adoptCore s (cleanFinish s.core r nonce),none,(cleanFinish s.core r nonce).directives,r.actions,.continue⟩ := by
  unfold publish
  rw [finish_clean s.core r nonce clean allowed]
  rfl

theorem adopt_clean_core (s : State) (r : Supervisor.Result) (clean : r.error = none) :
    (adoptCore s r).core = r.state := by
  unfold adoptCore
  simp only [clean,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false]

theorem journal_nil (b : Broker) (nonce : Nat) : journalDirectives b nonce [] = [] := rfl

theorem ordinary_retirement (old next : Supervisor.State) :
    ordinaryDirectives (candidateRetirement old next) = candidateRetirement old next := by
  rcases retirement_shape old next with empty | ⟨id,equal,_⟩
  · rw [empty]; rfl
  · rw [equal]; rfl

theorem retirement_authority (old next : Supervisor.State) :
    (candidateRetirement old next).filterMap Directive.admissionAuthority = [] := by
  rcases retirement_shape old next with empty | ⟨id,equal,_⟩
  · rw [empty]; rfl
  · rw [equal]; rfl

end LakeportSession.Supervisor.Driver
