import LakeportSession.Supervisor.DriverExportRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem healthy_candidate_before (s : State) (healthy : ProfileHealthy s) (reload : Reload)
    (present : s.core.reload = some reload) (inactive : paused s.core = false) :
    reload.oldBinding = s.core.binding ∧ reload.candidate.instanceId ≠ s.core.binding.instanceId := by
  obtain ⟨snapshot,_,retained,stored,candidate,binding,cut,oldValid,newValid,sound,distinct,role⟩ := snapshot_for_reload s healthy reload present
  have same : retained = reload := Option.some.inj (stored.symm.trans present)
  subst retained
  rcases role with before | after
  · refine ⟨binding.trans before.2.1.symm,?_⟩
    rw [candidate,before.2.1]
    exact distinct
  · rw [inactive] at after
    cases after.1

theorem bytearray_beq_self (bytes : ByteArray) : (bytes == bytes) = true := by
  change (bytes.data == bytes.data) = true
  exact beq_self_eq_true _

def rebuildToken (s : Supervisor.State) (reload : Reload) : Token :=
  ⟨{s.binding with instanceId := reload.candidate.instanceId},s.nextNonce,.rebuild⟩
def rebuildImage (s : Supervisor.State) (reload : Reload) (checkpoint : Checkpoint) : Supervisor.State :=
  {s with phase := .checkpointed,flight := some ⟨rebuildToken s reload,controlGrant,⟨0,0,0⟩,checkpoint.bytes,none⟩,nextNonce := s.nextNonce + 1,reload := some {reload with checkpoint := some checkpoint}}

theorem checkpoint_call_source (s : Supervisor.State) (oldToken : Token) (checkpoint : Checkpoint) (token : Token)
    (emitted : .call token ∈ (checkpointCore s oldToken checkpoint).directives) :
    ∃ reload cut, s.reload = some reload ∧ reload.cut = some cut ∧
      checkpoint.session = s.binding.session ∧ checkpoint.cut = cut.nonce ∧ checkpoint.candidate = reload.candidate.id ∧
      checkpoint.artifact = reload.candidate.artifact ∧ checkpoint.bytes.size ≤ s.checkpointByteLimit ∧
      checkpointCore s oldToken checkpoint = ok (rebuildImage s reload checkpoint) [.call (rebuildToken s reload)] ∧ token = rebuildToken s reload := by
  simp only [checkpointCore] at emitted
  split at emitted
  · cases emitted
  · rename_i matched
    cases retained : s.reload with
    | none => simp only [retained] at emitted; cases emitted
    | some reload =>
      cases cutStored : reload.cut with
      | none => simp only [retained,cutStored] at emitted; cases emitted
      | some cut =>
        simp only [retained,cutStored] at emitted
        split at emitted
        · simp only [candidateFault,List.mem_singleton,reduceCtorEq] at emitted
        · rename_i live
          split at emitted
          · cases emitted
          · rename_i checked
            change Directive.call token ∈ [Directive.call (rebuildToken s reload)] at emitted
            have tokenEqual := Directive.call.inj (List.mem_singleton.mp emitted)
            refine ⟨reload,cut,rfl,cutStored,?_,?_,?_,?_,?_,?_,tokenEqual⟩
            all_goals first
              | (solve | simp_all)
              | (simp only [checkpointCore,ite_eq_right matched,retained,ite_eq_right live,ite_eq_right checked,rebuildImage,cutStored]; rfl)

theorem receive_checkpoint_call_request (s : State) (oldToken : Token) (checkpoint : Checkpoint) (token : Token)
    (healthy : ProfileHealthy s)
    (emitted : .call token ∈ (receive s (.checkpoint oldToken checkpoint)).directives) :
    ∃ reload, s.core.reload = some reload ∧ checkpoint.bytes.size ≤ s.core.checkpointByteLimit ∧
      peekRequest (receive s (.checkpoint oldToken checkpoint)).state token = some ⟨token,.effectsDenied,
        .rebuild reload.candidate checkpoint s.core.observerJobsLeft s.core.checkpointByteLimit⟩ := by
  let raw := checkpointCore s.core oldToken checkpoint
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨reload,cut,retained,cutStored,session,cutNonce,candidateId,artifact,bound,rawEqual,tokenEqual⟩ := checkpoint_call_source s.core oldToken checkpoint token source
  change raw = ok (rebuildImage s.core reload checkpoint) [.call (rebuildToken s.core reload)] at rawEqual
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have nextHealthy := receive_profile s (.checkpoint oldToken checkpoint) healthy
  have postReload : (publish s raw).state.core.reload = some {reload with checkpoint := some checkpoint} := by rw [publish_core,finalState,rawEqual]; rfl
  have snapshot := healthy_request_snapshot (publish s raw).state nextHealthy _ postReload
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; rfl
  have phase : (publish s raw).state.core.phase = .checkpointed := by rw [publish_core,finalState,rawEqual]; rfl
  have inactive : paused (publish s raw).state.core = false := by simp only [paused,phase]; rfl
  have candidate := healthy_candidate_before (publish s raw).state nextHealthy _ postReload inactive
  have oldBinding : reload.oldBinding = s.core.binding := candidate.1.trans binding
  have fresh : reload.candidate.instanceId ≠ s.core.binding.instanceId := by rw [←binding]; exact candidate.2
  have distinct : (reload.candidate.instanceId != s.core.binding.instanceId) = true := bne_iff_ne.mpr fresh
  have flight : (publish s raw).state.core.flight = some ⟨token,controlGrant,⟨0,0,0⟩,checkpoint.bytes,none⟩ := by rw [publish_core,finalState,rawEqual,tokenEqual]; rfl
  have jobs : (publish s raw).state.core.observerJobsLeft = s.core.observerJobsLeft := by rw [publish_core,finalState,rawEqual]; rfl
  have limit : (publish s raw).state.core.checkpointByteLimit = s.core.checkpointByteLimit := by rw [publish_core,finalState,rawEqual]; rfl
  have purpose : token.purpose = .rebuild := by rw [tokenEqual]; rfl
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have request : requestArgs (publish s raw).state ⟨token,controlGrant,⟨0,0,0⟩,checkpoint.bytes,none⟩ = some
      (.rebuild reload.candidate checkpoint s.core.observerJobsLeft s.core.checkpointByteLimit) := by
    simp only [requestArgs,postReload,snapshot,binding,phase,oldBinding,distinct,tokenEqual,rebuildToken,cutStored,session,cutNonce,candidateId,artifact,limit,jobs,beq_self_eq_true,Bool.true_and,bytearray_beq_self,Option.isNone_none]
    simp only [bound,decide_true,Bool.true_and,ite_true]
  refine ⟨reload,retained,bound,?_⟩
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,purpose,beq_self_eq_true,Bool.not_true,request,Option.map_some]

theorem boot_trace_rebuild_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (oldToken : Token) (checkpoint : Checkpoint) (token : Token)
    (emitted : .call token ∈ (receive (trace initial events) (.checkpoint oldToken checkpoint)).directives) :
    ∃ reload, (trace initial events).core.reload = some reload ∧ checkpoint.bytes.size ≤ (trace initial events).core.checkpointByteLimit ∧
      peekRequest (receive (trace initial events) (.checkpoint oldToken checkpoint)).state token = some ⟨token,.effectsDenied,
        .rebuild reload.candidate checkpoint (trace initial events).core.observerJobsLeft (trace initial events).core.checkpointByteLimit⟩ :=
  receive_checkpoint_call_request _ oldToken checkpoint token
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

end LakeportSession.Supervisor.Driver
