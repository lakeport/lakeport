import LakeportSession.Supervisor.DriverRequestPublication
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem finalized_all_contexts (old : Supervisor.State) (result : Supervisor.Result)
    (allowed : ∀ context, targetsAllowed context result.directives = true) :
    ∀ context, targetsAllowed context (withRetirements old result).directives = true := by
  intro context
  unfold withRetirements
  dsimp only
  rw [TargetPolicy.targets_append,Bool.and_eq_true]
  exact ⟨allowed context,TargetPolicy.retirement_allowed old result.state context⟩

theorem all_contexts_no_authority (old : Supervisor.State) (directives : List Directive)
    (allowed : ∀ context, targetsAllowed context directives = true)
    (directive : Directive) (binding : Binding) (member : directive ∈ directives)
    (authority : directive.admissionAuthority = some binding) : False := by
  let context := {old with quarantined := [binding.instanceId]}
  have single := List.all_eq_true.mp (allowed context) directive member
  have absent := (TargetPolicy.allowed_authority context directive binding authority single).1
  exact absent (by simp [context])

/-- Every operational/copy authority output comes from the admitted proposal;
quarantine/retirement and journal outputs cannot masquerade as such a request. -/
theorem finish_authority_normal (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat)
    (directive : Directive) (binding : Binding)
    (emitted : directive ∈ (finishCore s proposal nonce).directives)
    (authority : directive.admissionAuthority = some binding) :
    (proposal.error.isSome && proposal.error != some .appContractFault) ≠ true ∧
      admitProposal s proposal = withRetirements s proposal := by
  unfold finishCore at emitted
  dsimp only at emitted
  split at emitted
  · cases emitted
  · rename_i ordinary
    refine ⟨ordinary,?_⟩
    unfold admitProposal at emitted ⊢
    dsimp only at emitted ⊢
    split
    · rfl
    · rename_i denied
      simp only [ite_eq_right denied] at emitted
      apply False.elim
      apply all_contexts_no_authority s _ _ directive binding emitted authority
      intro context
      rw [TargetPolicy.targets_append,Bool.and_eq_true]
      refine ⟨TargetPolicy.ordinary_allowed context _ ?_,TargetPolicy.journal_allowed context _ _ _⟩
      exact finalized_all_contexts s _ (fun context => TargetPolicy.target_fault_allowed s context _) context

theorem finish_authority_state (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat)
    (directive : Directive) (binding : Binding)
    (emitted : directive ∈ (finishCore s proposal nonce).directives)
    (authority : directive.admissionAuthority = some binding) :
    (finishCore s proposal nonce).state =
      {(withRetirements s proposal).state with broker := LakeportSession.run s.broker proposal.actions} := by
  have normal := finish_authority_normal s proposal nonce directive binding emitted authority
  simp only [finishCore,ite_eq_right normal.1,normal.2]
  rfl

theorem ordinary_mem_source (directives : List Directive) (directive : Directive)
    (member : directive ∈ ordinaryDirectives directives) : directive ∈ directives := by
  induction directives with
  | nil => cases member
  | cons head rest ih =>
    cases head <;> simp only [ordinaryDirectives,List.mem_cons] at member ⊢
    all_goals first
      | exact Or.inr (ih member)
      | rcases member with equal | tail
        · exact Or.inl equal
        · exact Or.inr (ih tail)

theorem finish_authority_source (s : Supervisor.State) (proposal : Supervisor.Result) (nonce : Nat)
    (directive : Directive) (binding : Binding)
    (emitted : directive ∈ (finishCore s proposal nonce).directives)
    (authority : directive.admissionAuthority = some binding) : directive ∈ proposal.directives := by
  have normal := finish_authority_normal s proposal nonce directive binding emitted authority
  simp only [finishCore,ite_eq_right normal.1,normal.2] at emitted
  rcases List.mem_append.mp emitted with ordinary | journal
  · have member := ordinary_mem_source _ directive ordinary
    change directive ∈ proposal.directives ++ candidateRetirement s proposal.state at member
    rcases List.mem_append.mp member with source | retirement
    · exact source
    · exact False.elim (all_contexts_no_authority s _ (TargetPolicy.retirement_allowed s proposal.state) directive binding retirement authority)
  · exact False.elim (all_contexts_no_authority s _ (fun context => TargetPolicy.journal_allowed context _ _ _) directive binding journal authority)

end LakeportSession.Supervisor.Driver
