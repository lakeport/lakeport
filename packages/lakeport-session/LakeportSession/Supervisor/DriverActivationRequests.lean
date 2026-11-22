import LakeportSession.Supervisor.DriverRequestAuthority
import LakeportSession.Supervisor.DriverRequestProfiles
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def activationBinding (s : Supervisor.State) (reload : Reload) : Binding :=
  {s.binding with instanceId := reload.candidate.instanceId,route := ⟨s.binding.route.value + 1⟩}
def activationToken (s : Supervisor.State) (reload : Reload) : Token :=
  ⟨activationBinding s reload,s.nextNonce,.rebuild⟩
def activationImage (s : Supervisor.State) (reload : Reload) (cut : Cut) (id : Nat) : Supervisor.State :=
  {s with binding := activationBinding s reload,artifact := reload.candidate.artifact,grants := reload.candidate.grants,phase := .activePendingPatch,reload := some reload,activations := s.activations ++ [(s.binding.session,cut.nonce,id)],flight := some ⟨activationToken s reload,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := s.nextNonce + 1}

theorem activate_request_source (s : Supervisor.State) (id buffer : Nat) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (reloadStep s (.activate id buffer)).directives) :
    ∃ reload cut, s.reload = some reload ∧ reload.cut = some cut ∧ reload.patchBuffer = some buffer ∧
      reloadStep s (.activate id buffer) = ok (activationImage s reload cut id)
        [.patch (activationBinding s reload) s.presentation s.generation buffer s.nextNonce] ∧
      key = ⟨activationBinding s reload,s.presentation,s.generation,buffer,s.nextNonce⟩ := by
  cases retained : s.reload with
  | none => simp only [reloadStep,retained] at emitted; cases emitted
  | some reload =>
    cases cutStored : reload.cut with
    | none => simp only [reloadStep,retained,cutStored] at emitted; cases emitted
    | some cut =>
      simp only [reloadStep,retained,cutStored] at emitted
      try dsimp only at emitted
      split at emitted
      · cases emitted
      · rename_i admitted
        change Directive.patch key.binding key.presentation key.generation key.buffer key.nonce ∈
          [Directive.patch (activationBinding s reload) s.presentation s.generation buffer s.nextNonce] at emitted
        have equal := List.mem_singleton.mp emitted
        simp only [Directive.patch.injEq] at equal
        have keyEqual : key = ⟨activationBinding s reload,s.presentation,s.generation,buffer,s.nextNonce⟩ := by
          cases key
          simp_all
        have patchBuffer : reload.patchBuffer = some buffer := by simp_all
        refine ⟨reload,cut,rfl,cutStored,patchBuffer,?_,keyEqual⟩
        simp only [reloadStep,retained,cutStored]
        try dsimp only
        rw [ite_eq_right admitted]
        rfl

theorem publish_activate_patch_request (s : State) (id buffer : Nat) (key : PatchKey)
    (healthy : ProfileHealthy (publish s (reloadStep s.core (.activate id buffer))).state)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈
      (publish s (reloadStep s.core (.activate id buffer))).directives) :
    ∃ token, peekPatch (publish s (reloadStep s.core (.activate id buffer))).state key = some (.activation token) ∧
      token = ⟨key.binding,key.nonce,.rebuild⟩ := by
  let raw := reloadStep s.core (.activate id buffer)
  let directive := Directive.patch key.binding key.presentation key.generation key.buffer key.nonce
  have source := finish_authority_source s.core raw 0 directive key.binding emitted rfl
  obtain ⟨reload,cut,retained,cutStored,patchBuffer,rawEqual,keyEqual⟩ := activate_request_source s.core id buffer key source
  change raw = ok (activationImage s.core reload cut id)
    [.patch (activationBinding s.core reload) s.core.presentation s.core.generation buffer s.core.nextNonce] at rawEqual
  have finalState := finish_authority_state s.core raw 0 directive key.binding emitted rfl
  have reloadPresent : (publish s raw).state.core.reload = some reload := by
    rw [publish_core,finalState,rawEqual]
    rfl
  have snapshot := healthy_request_snapshot (publish s raw).state healthy reload reloadPresent
  have binding : (publish s raw).state.core.binding = key.binding := by
    rw [publish_core,finalState,rawEqual,keyEqual]
    rfl
  have phase : paused (publish s raw).state.core = true := by
    rw [publish_core,finalState,rawEqual]
    rfl
  have flight : (publish s raw).state.core.flight =
      some ⟨⟨key.binding,key.nonce,.rebuild⟩,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ := by
    rw [publish_core,finalState,rawEqual,keyEqual]
    rfl
  have presentation : key.presentation = (publish s raw).state.core.presentation := by
    rw [publish_core,finalState,rawEqual,keyEqual]
    rfl
  have generation : key.generation = (publish s raw).state.core.generation := by
    rw [publish_core,finalState,rawEqual,keyEqual]
    rfl
  have bufferEqual : reload.patchBuffer = some key.buffer := by rw [keyEqual]; exact patchBuffer
  have unbarred := finish_no_barred_target s.core raw 0 directive key.binding emitted rfl
  have live : barredInstance (publish s raw).state.core key.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have bindingCheck : (key.binding != (publish s raw).state.core.binding) = false := by rw [binding]; simp
  have presentationCheck : (key.presentation == (publish s raw).state.core.presentation) = true := beq_iff_eq.mpr presentation
  have generationCheck : (key.generation == (publish s raw).state.core.generation) = true := beq_iff_eq.mpr generation
  refine ⟨⟨key.binding,key.nonce,.rebuild⟩,?_,rfl⟩
  change peekPatch (publish s raw).state key = _
  simp only [peekPatch,bindingCheck,live,Bool.false_or,Bool.false_eq_true,ite_false,phase,ite_true,flight,reloadPresent]
  simp only [snapshot,beq_self_eq_true,bufferEqual,presentationCheck,generationCheck,Bool.true_and,ite_true]

theorem internal_activate_patch_request (s : State) (id buffer : Nat) (key : PatchKey)
    (healthy : ProfileHealthy s)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈
      (executeInternal s (.activate id buffer)).directives) :
    ∃ token, peekPatch (executeInternal s (.activate id buffer)).state key = some (.activation token) ∧
      token = ⟨key.binding,key.nonce,.rebuild⟩ := by
  have nextHealthy := internal_profile s (.activate id buffer) healthy
  cases retained : s.core.reload with
  | none => simp only [executeInternal,retained] at emitted; cases emitted
  | some reload =>
    cases snapshotStored : s.profileSnapshot with
    | none => simp only [executeInternal,retained,snapshotStored] at emitted; cases emitted
    | some snapshot =>
      simp only [executeInternal,retained,snapshotStored] at emitted nextHealthy ⊢
      split at emitted
      · cases emitted
      · rename_i admitted
        simp only [ite_eq_right admitted] at nextHealthy ⊢
        exact publish_activate_patch_request s id buffer key nextHealthy emitted

theorem boot_trace_activation_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (id buffer : Nat) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈
      (executeInternal (trace initial events) (.activate id buffer)).directives) :
    ∃ token, peekPatch (executeInternal (trace initial events) (.activate id buffer)).state key = some (.activation token) ∧
      token = ⟨key.binding,key.nonce,.rebuild⟩ :=
  internal_activate_patch_request _ id buffer key
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

end LakeportSession.Supervisor.Driver
