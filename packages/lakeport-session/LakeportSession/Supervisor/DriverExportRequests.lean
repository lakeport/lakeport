import LakeportSession.Supervisor.DriverLoadRequests
import LakeportSession.Supervisor.DriverBeginRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def exportCut (s : Supervisor.State) (reload : Reload) : Cut :=
  ⟨s.nextNonce,s.binding,reload.candidate.id,watermark s,openOrigins s⟩
def exportImage (s : Supervisor.State) (reload : Reload) : Supervisor.State :=
  {s with phase := .cut,reload := some {reload with cut := some (exportCut s reload)},flight := some ⟨flightToken s .checkpoint,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩,nextNonce := s.nextNonce + 1}

theorem cut_call_source (s : Supervisor.State) (token : Token)
    (emitted : .call token ∈ (cutCore s).directives) :
    ∃ reload, s.reload = some reload ∧
      cutCore s = ok (exportImage s reload) [.call (flightToken s .checkpoint)] ∧ token = flightToken s .checkpoint := by
  cases retained : s.reload with
  | none => simp only [cutCore,retained] at emitted; cases emitted
  | some reload =>
    simp only [cutCore,retained] at emitted
    split at emitted
    · cases emitted
    · rename_i admitted
      change Directive.call token ∈ [Directive.call (flightToken s .checkpoint)] at emitted
      refine ⟨reload,rfl,?_,Directive.call.inj (List.mem_singleton.mp emitted)⟩
      simp only [cutCore,retained,ite_eq_right admitted]
      rfl

theorem publish_export_call_request (s : State) (token : Token)
    (healthy : ProfileHealthy (publish s (cutCore s.core)).state)
    (emitted : .call token ∈ (publish s (cutCore s.core)).directives) :
    ∃ reload, s.core.reload = some reload ∧
      peekRequest (publish s (cutCore s.core)).state token = some ⟨token,.effectsDenied,
        .checkpointExport ⟨s.core.binding.session,s.core.nextNonce,reload.candidate.id,reload.candidate.artifact,s.core.checkpointByteLimit⟩⟩ := by
  let raw := cutCore s.core
  have source := finish_authority_source s.core raw 0 (.call token) token.binding emitted rfl
  obtain ⟨reload,retained,rawEqual,tokenEqual⟩ := cut_call_source s.core token source
  change raw = ok (exportImage s.core reload) [.call (flightToken s.core .checkpoint)] at rawEqual
  have finalState := finish_authority_state s.core raw 0 (.call token) token.binding emitted rfl
  have postReload : (publish s raw).state.core.reload = some {reload with cut := some (exportCut s.core reload)} := by
    rw [publish_core,finalState,rawEqual]
    rfl
  have snapshot := healthy_request_snapshot (publish s raw).state healthy _ postReload
  have flight : (publish s raw).state.core.flight = some ⟨token,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ := by
    rw [publish_core,finalState,rawEqual,tokenEqual]
    rfl
  have binding : (publish s raw).state.core.binding = s.core.binding := by rw [publish_core,finalState,rawEqual]; rfl
  have phase : (publish s raw).state.core.phase = .cut := by rw [publish_core,finalState,rawEqual]; rfl
  have limit : (publish s raw).state.core.checkpointByteLimit = s.core.checkpointByteLimit := by rw [publish_core,finalState,rawEqual]; rfl
  have purpose : token.purpose = .checkpoint := by rw [tokenEqual]; rfl
  have unbarred := finish_no_barred_target s.core raw 0 (.call token) token.binding emitted rfl
  have live : barredInstance (publish s raw).state.core token.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have request : requestArgs (publish s raw).state ⟨token,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ = some
      (.checkpointExport ⟨s.core.binding.session,s.core.nextNonce,reload.candidate.id,reload.candidate.artifact,s.core.checkpointByteLimit⟩) := by
    simp only [requestArgs,purpose,postReload,snapshot,binding,phase,exportCut,tokenEqual,flightToken,limit,paused,beq_self_eq_true,Bool.not_false,Bool.true_and,Option.isNone_none]
    rfl
  refine ⟨reload,retained,?_⟩
  change peekRequest (publish s raw).state token = _
  simp only [peekRequest,flight,bne_self_eq_false,live,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,purpose,beq_self_eq_true,Bool.not_true,request,Option.map_some]

theorem internal_export_call_request (s : State) (id : Nat) (token : Token) (healthy : ProfileHealthy s)
    (emitted : .call token ∈ (executeInternal s (.cut id)).directives) :
    ∃ reload, s.core.reload = some reload ∧ reload.candidate.id = id ∧
      peekRequest (executeInternal s (.cut id)).state token = some ⟨token,.effectsDenied,
        .checkpointExport ⟨s.core.binding.session,token.nonce,id,reload.candidate.artifact,s.core.checkpointByteLimit⟩⟩ := by
  have nextHealthy := internal_profile s (.cut id) healthy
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
        obtain ⟨sourceReload,sourceStored,query⟩ := publish_export_call_request s token nextHealthy emitted
        have same : sourceReload = reload := Option.some.inj (sourceStored.symm.trans retained)
        subst sourceReload
        have candidateId : reload.candidate.id = id := by simp_all
        have source := finish_authority_source s.core (cutCore s.core) 0 (.call token) token.binding emitted rfl
        obtain ⟨_,_,_,tokenEqual⟩ := cut_call_source s.core token source
        have nonce : token.nonce = s.core.nextNonce := by rw [tokenEqual]; rfl
        refine ⟨reload,rfl,candidateId,?_⟩
        simpa only [nonce,candidateId] using query

theorem boot_trace_export_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (id : Nat) (token : Token) (emitted : .call token ∈ (executeInternal (trace initial events) (.cut id)).directives) :
    ∃ reload, (trace initial events).core.reload = some reload ∧ reload.candidate.id = id ∧
      peekRequest (executeInternal (trace initial events) (.cut id)).state token = some ⟨token,.effectsDenied,
        .checkpointExport ⟨(trace initial events).core.binding.session,token.nonce,id,reload.candidate.artifact,(trace initial events).core.checkpointByteLimit⟩⟩ :=
  internal_export_call_request _ id token
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

end LakeportSession.Supervisor.Driver
