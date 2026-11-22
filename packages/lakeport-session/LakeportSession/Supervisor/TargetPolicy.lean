import LakeportSession.Supervisor.Kernel
namespace LakeportSession.Supervisor
set_option autoImplicit false
namespace TargetPolicy

theorem targets_append (s : State) (xs ys : List Directive) :
    targetsAllowed s (xs ++ ys) = (targetsAllowed s xs && targetsAllowed s ys) := by
  simp [targetsAllowed,List.all_append]

theorem retirement_allowed (old next context : State) :
    targetsAllowed context (candidateRetirement old next) = true := by
  unfold candidateRetirement
  split
  · rfl
  · split <;> rfl

theorem fault_allowed (old context : State) :
    targetsAllowed context (fault old).directives = true := by
  unfold fault
  dsimp only
  split <;> rfl

theorem denial_allowed (context : State) (bs : List Binding) :
    targetsAllowed context (bs.flatMap fun b => [.quarantine b.instanceId,.targetRefused b.instanceId]) = true := by
  induction bs with
  | nil => rfl
  | cons b rest ih => simpa [targetsAllowed,targetAllowed,Directive.targetClass] using ih

theorem target_fault_allowed (old context : State) (ds : List Directive) :
    targetsAllowed context (targetAdmissionFault old ds).directives = true := by
  unfold targetAdmissionFault
  dsimp only
  rw [targets_append,Bool.and_eq_true]
  exact ⟨fault_allowed old context,denial_allowed context _⟩

theorem finalized_allowed (old : State) (r : Result)
    (h : ∀ context, targetsAllowed context r.directives = true) :
    targetsAllowed (withRetirements old r).state (withRetirements old r).directives = true := by
  unfold withRetirements
  dsimp only
  rw [targets_append,Bool.and_eq_true]
  exact ⟨h _,retirement_allowed old r.state _⟩

theorem admitted_allowed (old : State) (r : Result) :
    targetsAllowed (admitProposal old r).state (admitProposal old r).directives = true := by
  unfold admitProposal
  dsimp only
  split
  · assumption
  · exact finalized_allowed old _ (fun context => target_fault_allowed old context _)

theorem ordinary_allowed (context : State) (ds : List Directive)
    (h : targetsAllowed context ds = true) : targetsAllowed context (ordinaryDirectives ds) = true := by
  induction ds with
  | nil => rfl
  | cons d rest ih =>
    cases d <;> simp_all [ordinaryDirectives,targetsAllowed,targetAllowed,Directive.targetClass]

theorem journal_allowed (context : State) (b : Broker) (nonce : Nat) (as : List Action) :
    targetsAllowed context (journalDirectives b nonce as) = true := by
  induction as generalizing b with
  | nil => rfl
  | cons a rest ih =>
    simp only [journalDirectives]
    rw [targets_append,Bool.and_eq_true]
    refine ⟨?_,ih _⟩
    cases hg : (LakeportSession.step b a).go <;> rfl

theorem step_targets_allowed (s : State) (m : Message) :
    targetsAllowed (step s m).state (step s m).directives = true := by
  unfold step
  dsimp only
  split
  · rfl
  · rw [targets_append,Bool.and_eq_true]
    exact ⟨ordinary_allowed _ _ (admitted_allowed s _),journal_allowed _ _ _ _⟩

theorem allowed_authority (s : State) (d : Directive) (b : Binding)
    (ha : d.admissionAuthority = some b) (h : targetAllowed s d = true) :
    b.instanceId ∉ s.quarantined ∧ b.instanceId ∉ s.retiredInstances := by
  cases hc : d.targetClass with
  | operational target =>
    simp [Directive.admissionAuthority,hc] at ha
    subst b
    simpa [targetAllowed,hc,barredInstance] using h
  | copyAuthority target =>
    simp [Directive.admissionAuthority,hc] at ha
    subst b
    simpa [targetAllowed,hc,barredInstance] using h
  | teardown _ _ => simp [Directive.admissionAuthority,hc] at ha
  | journalOnly => simp [Directive.admissionAuthority,hc] at ha

theorem operational_admission (d : Directive) (b : Binding)
    (h : d.operationalTarget = some b ∨ d.copyAuthority = some b) :
    d.admissionAuthority = some b := by
  cases hc : d.targetClass <;>
    simp_all [Directive.operationalTarget,Directive.copyAuthority,Directive.admissionAuthority]

/-- Operational target is the actual token/patch binding. Copy authority is an
admission context; copied bytes remain coordinator-owned. Teardown and journal
outputs are distinct constructors, not permissions to call barred app code. -/
theorem step_no_barred_target (s : State) (m : Message) (d : Directive) (b : Binding)
    (hd : d ∈ (step s m).directives)
    (ht : d.operationalTarget = some b ∨ d.copyAuthority = some b) :
    b.instanceId ∉ (step s m).state.quarantined ∧
    b.instanceId ∉ (step s m).state.retiredInstances := by
  have all := List.all_eq_true.mp (step_targets_allowed s m)
  exact allowed_authority _ d b (operational_admission d b ht) (all d hd)

theorem finalized_quarantine_retained (old : State) (r : Result) (id : Nat)
    (h : id ∈ old.quarantined) : id ∈ (withRetirements old r).state.quarantined := by
  exact List.mem_append_left _ h

theorem finalized_retirement_retained (old : State) (r : Result) (id : Nat)
    (h : id ∈ old.retiredInstances) : id ∈ (withRetirements old r).state.retiredInstances := by
  exact List.mem_append_left _ h

theorem admitted_quarantine_retained (old : State) (r : Result) (id : Nat)
    (h : id ∈ old.quarantined) : id ∈ (admitProposal old r).state.quarantined := by
  unfold admitProposal
  dsimp only
  split <;> exact finalized_quarantine_retained old _ id h

theorem admitted_retirement_retained (old : State) (r : Result) (id : Nat)
    (h : id ∈ old.retiredInstances) : id ∈ (admitProposal old r).state.retiredInstances := by
  unfold admitProposal
  dsimp only
  split <;> exact finalized_retirement_retained old _ id h

theorem step_quarantine_retained (s : State) (m : Message) (id : Nat)
    (h : id ∈ s.quarantined) : id ∈ (step s m).state.quarantined := by
  unfold step
  dsimp only
  split
  · exact h
  · exact admitted_quarantine_retained s _ id h

theorem step_retirement_retained (s : State) (m : Message) (id : Nat)
    (h : id ∈ s.retiredInstances) : id ∈ (step s m).state.retiredInstances := by
  unfold step
  dsimp only
  split
  · exact h
  · exact admitted_retirement_retained s _ id h

/-- Binding/frontier/application metadata either comes from the complete admitted
proposal, or from the explicit fault branch. Histories are always finalized. -/
theorem published_binding (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.binding = s.binding := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; rfl

theorem fault_binding (s : State) : (fault s).state.binding = s.binding := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next hp
    exact published_binding s next _ hp

theorem published_nonce (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.nextNonce = s.nextNonce := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; rfl

theorem fault_nonce (s : State) : (fault s).state.nextNonce = s.nextNonce := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next hp
    exact published_nonce s next _ hp

theorem published_activations (s next : State) (as : List Action)
    (h : publishActions s as = some next) : next.activations = s.activations := by
  unfold publishActions at h
  cases hb : batch s.broker as with
  | none => simp [hb] at h
  | some b => simp [hb] at h; cases h; rfl

theorem fault_activations (s : State) : (fault s).state.activations = s.activations := by
  unfold fault
  dsimp only
  split
  · rfl
  · rename_i next hp
    exact published_activations s next _ hp

theorem admitted_fields (s : State) (r : Result) :
    ((admitProposal s r).actions = r.actions ∧
      (admitProposal s r).state.binding = r.state.binding ∧
      (admitProposal s r).state.nextNonce = r.state.nextNonce ∧
      (admitProposal s r).state.flight = r.state.flight ∧
      (admitProposal s r).state.activations = r.state.activations ∧
      (admitProposal s r).error = r.error) ∨
    ((admitProposal s r).actions = (fault s).actions ∧
      (admitProposal s r).state.binding = s.binding ∧
      (admitProposal s r).state.nextNonce = s.nextNonce ∧
      (admitProposal s r).state.flight = none ∧
      (admitProposal s r).state.activations = s.activations ∧
      (admitProposal s r).error = some .appContractFault) := by
  unfold admitProposal
  dsimp only
  split
  · exact Or.inl ⟨rfl,rfl,rfl,rfl,rfl,rfl⟩
  · apply Or.inr
    refine ⟨rfl,?_,?_,?_,?_,?_⟩
    · exact fault_binding s
    · exact fault_nonce s
    · unfold targetAdmissionFault fault withRetirements
      dsimp only
      split <;> rfl
    · exact fault_activations s
    · unfold targetAdmissionFault fault withRetirements
      dsimp only
      split <;> rfl
theorem quarantineIds_append (xs ys : List Directive) :
    quarantineIds (xs ++ ys) = quarantineIds xs ++ quarantineIds ys := by
  simp [quarantineIds,List.filterMap_append]

theorem retirementIds_append (xs ys : List Directive) :
    retirementIds (xs ++ ys) = retirementIds xs ++ retirementIds ys := by
  simp [retirementIds,List.filterMap_append]

theorem ordinary_quarantines (ds : List Directive) :
    quarantineIds (ordinaryDirectives ds) = quarantineIds ds := by
  induction ds with
  | nil => rfl
  | cons d rest ih => cases d <;> simpa [ordinaryDirectives,quarantineIds,Directive.targetClass] using ih

theorem ordinary_retirements (ds : List Directive) :
    retirementIds (ordinaryDirectives ds) = retirementIds ds := by
  induction ds with
  | nil => rfl
  | cons d rest ih => cases d <;> simpa [ordinaryDirectives,retirementIds,Directive.targetClass] using ih

theorem journal_quarantines (b : Broker) (nonce : Nat) (as : List Action) :
    quarantineIds (journalDirectives b nonce as) = [] := by
  induction as generalizing b with
  | nil => rfl
  | cons a rest ih =>
    simp only [journalDirectives,quarantineIds_append,ih]
    cases hg : (LakeportSession.step b a).go <;> rfl

theorem journal_retirements (b : Broker) (nonce : Nat) (as : List Action) :
    retirementIds (journalDirectives b nonce as) = [] := by
  induction as generalizing b with
  | nil => rfl
  | cons a rest ih =>
    simp only [journalDirectives,retirementIds_append,ih]
    cases hg : (LakeportSession.step b a).go <;> rfl

theorem admitted_history_delta (s : State) (r : Result) :
    (admitProposal s r).state.quarantined = s.quarantined ++ quarantineIds (admitProposal s r).directives ∧
    (admitProposal s r).state.retiredInstances = s.retiredInstances ++ retirementIds (admitProposal s r).directives := by
  unfold admitProposal
  dsimp only
  split <;> exact ⟨rfl,rfl⟩

/-- Exact histories use the actual exported directives, after journal projection. -/
theorem step_history_delta (s : State) (m : Message) :
    (step s m).state.quarantined = s.quarantined ++ quarantineIds (step s m).directives ∧
    (step s m).state.retiredInstances = s.retiredInstances ++ retirementIds (step s m).directives := by
  unfold step
  dsimp only
  split
  · simp [quarantineIds,retirementIds]
  · simpa only [quarantineIds_append,retirementIds_append,ordinary_quarantines,
      ordinary_retirements,journal_quarantines,journal_retirements,List.append_nil]
      using admitted_history_delta s (prepare s m)

def SafeTrace (s : State) : List Message → Prop
  | [] => True
  | m :: rest => targetsAllowed (step s m).state (step s m).directives = true ∧ SafeTrace (step s m).state rest

theorem all_traces_safe (s : State) (ms : List Message) : SafeTrace s ms := by
  induction ms generalizing s with
  | nil => trivial
  | cons m rest ih => exact ⟨step_targets_allowed s m,ih _⟩

theorem bootstrap_trace_safe (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (ready idle : Bool) (policy : Option Policy) (jobs : Nat) (ms : List Message) :
    SafeTrace (bootstrap binding artifact grants budget commit presentation generation ready idle policy jobs) ms :=
  all_traces_safe _ ms

theorem emitted_call_live (s : State) (m : Message) (t : Token)
    (h : Directive.call t ∈ (step s m).directives) :
    t.binding.instanceId ∉ (step s m).state.quarantined ∧
    t.binding.instanceId ∉ (step s m).state.retiredInstances :=
  step_no_barred_target s m (.call t) t.binding h (Or.inl rfl)

theorem emitted_copy_authority_live (s : State) (m : Message) (c : Copy)
    (h : Directive.copyPayload c ∈ (step s m).directives) :
    c.token.binding.instanceId ∉ (step s m).state.quarantined ∧
    c.token.binding.instanceId ∉ (step s m).state.retiredInstances :=
  step_no_barred_target s m (.copyPayload c) c.token.binding h (Or.inr rfl)

end TargetPolicy
end LakeportSession.Supervisor
