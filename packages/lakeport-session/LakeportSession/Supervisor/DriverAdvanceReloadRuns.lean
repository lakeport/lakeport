import LakeportSession.Supervisor.DriverAdvanceRuns
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-! Reload-family intents under selector conditions: cut and activation issue one
control call; revert issues exactly one remount request and leaves the driver
waiting on its reply; abandon clears the dead reload without any call. -/

theorem record_live (old next : Supervisor.State) (ds : List Directive)
    (noq : quarantineIds ds = []) (nor : retirementIds ds = [])
    (live : barredInstance old next.binding.instanceId = false) :
    barredInstance (recordTargetHistories old next (ds ++ candidateRetirement old next)) next.binding.instanceId = false := by
  have shape := retirement_shape old next
  simp only [barredInstance,recordTargetHistories,quarantine_ids_append,retirement_ids_append,noq,nor,List.nil_append] at live ⊢
  simp only [Bool.or_eq_false_iff] at live
  rcases shape with empty | ⟨id,equal,differs⟩
  · simp only [empty,quarantineIds,retirementIds,List.filterMap_nil,List.append_nil,live.1,live.2,Bool.or_false]
  · simp only [equal,quarantineIds,retirementIds,List.filterMap_cons,List.filterMap_nil,Directive.targetClass,
      List.append_nil,List.contains_append,live.1,live.2,Bool.false_or,List.contains_cons,List.contains_nil,Bool.or_false]
    simp only [beq_eq_false_iff_ne,ne_eq]
    intro same
    exact differs same.symm

theorem adopt_clean_leg (s : State) (r : Supervisor.Result) (clean : r.error = none)
    (changed : r.state.binding ≠ s.core.binding) (barrier : r.state.remountBarrier = true)
    (token : r.state.remountToken.isSome = true) : (adoptCore s r).remountLeg = .issued := by
  unfold adoptCore
  simp only [clean,Option.isSome_none,Bool.false_and,Bool.false_eq_true,ite_false,bne_iff_ne,ne_eq,changed,
    not_false_eq_true,ite_true,barrier,token,Bool.and_self]

theorem run_cut (s : State) (r : Reload) (snapshot : ProfileSnapshot)
    (stored : s.core.reload = some r) (snap : s.profileSnapshot = some snapshot) (hmatch : snapshotMatches s snapshot = true)
    (nb : barredInstance s.core s.core.binding.instanceId = false) (nbc : barredInstance s.core r.candidate.instanceId = false)
    (phase : s.core.phase = .loaded) (nf : s.core.flight = none) (nc : s.core.copying = none) (aw : s.core.awaiting = none)
    (nbar : s.core.remountBarrier = false) (queue : s.core.observerQueueEmpty = true) (host : s.core.hostIdle = true)
    (comp : s.core.composing = false) (tr : s.core.transient = false) :
    Issued s (executeInternal s (.cut r.candidate.id)) := by
  have kernel := cut_core_ok s.core r stored nb nbc phase nf nc aw nbar queue host comp tr
  have issued : Issued s (publish s (cutCore s.core) 0) := by
    rw [kernel]
    exact publish_ok_issued s _ _ s.core.binding 0 rfl rfl rfl nb rfl (fun _ => rfl) rfl (by simp)
  have same : executeInternal s (.cut r.candidate.id) = publish s (cutCore s.core) := by
    simp only [executeInternal,stored,snap,hmatch,bne_self_eq_false,Bool.not_true,Bool.or_false,Bool.false_eq_true,ite_false]
  rw [same]
  exact issued

theorem run_activate (s : State) (r : Reload) (snapshot : ProfileSnapshot) (cut : Cut) (buffer : Nat)
    (stored : s.core.reload = some r) (snap : s.profileSnapshot = some snapshot) (hcut : r.cut = some cut)
    (hbuf : r.patchBuffer = some buffer) (hmatch : snapshotMatches s snapshot = true)
    (offered : snapshot.offeredFrom = s.core.binding) (oldProfile : snapshot.oldProfile = s.profile)
    (valid : snapshot.candidateProfile.valid r.candidate.grants = true)
    (nb : barredInstance s.core s.core.binding.instanceId = false) (nbc : barredInstance s.core r.candidate.instanceId = false)
    (phase : s.core.phase = .validated) (cb : cut.binding = s.core.binding) (wm : cut.watermark = watermark s.core)
    (oo : cut.openOrigins = openOrigins s.core)
    (fresh : s.core.activations.contains (s.core.binding.session,cut.nonce,r.candidate.id) = false)
    (nf : s.core.flight = none) (nc : s.core.copying = none) (aw : s.core.awaiting = none) (nbar : s.core.remountBarrier = false)
    (comp : s.core.composing = false) (host : s.core.hostIdle = true) (tr : s.core.transient = false)
    (queue : s.core.observerQueueEmpty = true) :
    Issued s (executeInternal s (.activate r.candidate.id buffer)) ∧
    paused (executeInternal s (.activate r.candidate.id buffer)).state.core = true := by
  have kernel := activate_ok s.core r cut buffer stored hcut hbuf nb nbc phase cb wm oo fresh nf nc aw nbar comp host tr queue
  have issued : Issued s (publish s (reloadStep s.core (.activate r.candidate.id buffer)) 0) := by
    rw [kernel]
    exact publish_ok_issued s _ _ {s.core.binding with instanceId := r.candidate.instanceId, route := ⟨s.core.binding.route.value + 1⟩}
      0 rfl rfl rfl nbc rfl (fun _ => rfl) rfl (by simp)
  have same : executeInternal s (.activate r.candidate.id buffer) = publish s (reloadStep s.core (.activate r.candidate.id buffer)) := by
    simp only [executeInternal,stored,snap,hmatch,offered,oldProfile,valid,bne_self_eq_false,Bool.not_true,Bool.or_false,
      Bool.false_eq_true,ite_false]
  rw [same]
  refine ⟨issued,?_⟩
  have allowed := allowed_of_live s.core (reloadStep s.core (.activate r.candidate.id buffer)) (by rw [kernel]; rfl) (by rw [kernel]; rfl) (by
    rw [kernel]
    intro e member c hc
    simp only [ok,List.mem_singleton] at member
    subst e
    simp only [Directive.admissionAuthority,Directive.targetClass,Option.some.injEq] at hc
    subst c
    exact ⟨nbc,rfl⟩)
  rw [kernel] at allowed
  obtain ⟨_,_,core,_⟩ := publish_ok_state s _ _ 0 allowed
  rw [kernel,core]
  rfl

/-- Exact revert outcome: one remount request, waiting on its first leg. -/
structure Reverted (s : State) (r : Result) (token : Token) : Prop where
  error : r.error = none
  progress : r.progress = .continue
  frontier : r.state.core.nextNonce = s.core.nextNonce + 1
  flight : r.state.core.flight = none
  copying : r.state.core.copying = none
  phase : r.state.core.phase = .serving
  barrier : r.state.core.remountBarrier = true
  remount : r.state.core.remountToken = some token
  leg : r.state.remountLeg = .issued
  live : barredInstance r.state.core r.state.core.binding.instanceId = false
  directive : .remount token [] ∈ r.directives
  authority : (r.directives.filterMap Directive.admissionAuthority).length = 1

theorem run_revert (s : State) (r : Reload) (snapshot : ProfileSnapshot)
    (stored : s.core.reload = some r) (snap : s.profileSnapshot = some snapshot) (hmatch : snapshotMatches s snapshot = true)
    (phase : s.core.phase = .activePendingPatch) (nbo : barredInstance s.core r.oldBinding.instanceId = false)
    (nc : s.core.copying = none) :
    Reverted s (executeInternal s (.revertPending r.candidate.id))
      ⟨{r.oldBinding with route := ⟨s.core.binding.route.value + 1⟩},s.core.nextNonce,.remount⟩ := by
  have kernel := revert_ok s.core r stored phase nbo
  have allowed := allowed_of_live s.core (reloadStep s.core (.revert r.candidate.id)) (by rw [kernel]; rfl) (by rw [kernel]; rfl) (by
    rw [kernel]
    intro e member c hc
    simp only [ok,List.mem_singleton] at member
    subst e
    simp only [Directive.admissionAuthority,Directive.targetClass,Option.some.injEq] at hc
    subst c
    exact ⟨nbo,rfl⟩)
  rw [kernel] at allowed
  obtain ⟨error,progress,core,directives⟩ := publish_ok_state s _ _ 0 allowed
  have same : executeInternal s (.revertPending r.candidate.id) = publish s (reloadStep s.core (.revert r.candidate.id)) := by
    simp only [executeInternal,snap,hmatch,Bool.not_true,Bool.false_eq_true,ite_false]
  have differs : ({r.oldBinding with route := ⟨s.core.binding.route.value + 1⟩} : Binding) ≠ s.core.binding := by
    intro equal
    have := congrArg (fun b : Binding => b.route.value) equal
    simp only at this
    omega
  rw [same,kernel]
  constructor
  · exact error
  · exact progress
  · rw [core]; rfl
  · rw [core]; rfl
  · rw [core]; exact nc
  · rw [core]; rfl
  · rw [core]; rfl
  · rw [core]; rfl
  · rw [publish_clean s _ 0 rfl allowed]
    exact adopt_clean_leg s _ rfl differs rfl rfl
  · rw [core]; exact record_live s.core _ _ rfl rfl nbo
  · rw [directives,List.singleton_append]
    simp only [ordinaryDirectives,List.mem_cons,true_or]
  · rw [directives,List.singleton_append]
    simp only [ordinaryDirectives,ordinary_retirement,List.filterMap_cons,Directive.admissionAuthority,Directive.targetClass,
      retirement_authority,List.length_singleton]

/-- Exact abandon outcome: the dead reload is cleared; no call and no authority. -/
structure Abandoned (s : State) (r : Result) : Prop where
  error : r.error = none
  progress : r.progress = .continue
  reload : r.state.core.reload = none
  flight : r.state.core.flight = none
  copying : r.state.core.copying = none
  phase : r.state.core.phase = .serving
  authority : r.directives.filterMap Directive.admissionAuthority = []

theorem run_abandon (s : State) (r : Reload) (stored : s.core.reload = some r) (phase : s.core.phase = .cut)
    (nf : s.core.flight = none) (nc : s.core.copying = none) :
    Abandoned s (executeInternal s (.abandonCut r.candidate.id)) := by
  have np : paused s.core = false := by simp [paused,phase]
  have kernel := abort_ok s.core r stored np
  have allowed := allowed_of_live s.core (reloadStep s.core (.abortCandidate r.candidate.id)) (by rw [kernel]; rfl) (by rw [kernel]; rfl) (by
    rw [kernel]
    intro e member
    simp only [ok,List.not_mem_nil] at member)
  rw [kernel] at allowed
  obtain ⟨error,progress,core,directives⟩ := publish_ok_state s _ _ 0 allowed
  have same : executeInternal s (.abandonCut r.candidate.id) = publish s (reloadStep s.core (.abortCandidate r.candidate.id)) := by
    simp only [executeInternal,phase,nf,bne_self_eq_false,Option.isSome_none,Bool.or_false,Bool.false_eq_true,ite_false]
  rw [same,kernel]
  constructor
  · exact error
  · exact progress
  · rw [core]; rfl
  · rw [core]; show s.core.flight.filter _ = none; rw [nf]; rfl
  · rw [core]; exact nc
  · rw [core]; rfl
  · rw [directives,List.nil_append,ordinary_retirement,retirement_authority]

end LakeportSession.Supervisor.Driver
