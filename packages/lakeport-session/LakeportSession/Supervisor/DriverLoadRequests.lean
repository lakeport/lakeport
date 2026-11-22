import LakeportSession.Supervisor.DriverRequestProfiles
import LakeportSession.Supervisor.DriverRequestAuthority
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem receive_offer_directives (s : State) (candidate : Candidate) (profile : Profile)
    (valid : profile.valid candidate.grants = true) :
    (receive s (.offer candidate profile)).directives = (publish s (offerCore s.core candidate)).directives := by
  simp only [receive,offerProfile,ite_eq_left valid]
  split <;> rfl

theorem receive_load_call_request (s : State) (candidate : Candidate) (profile : Profile) (token : Token)
    (healthy : ProfileHealthy s)
    (emitted : .call token ∈ (receive s (.offer candidate profile)).directives) :
    peekRequest (receive s (.offer candidate profile)).state token = some ⟨token,.effectsDenied,.load candidate⟩ := by
  by_cases valid : profile.valid candidate.grants = true
  · have published : .call token ∈ (publish s (offerCore s.core candidate)).directives := by
      rw [←receive_offer_directives s candidate profile valid]
      exact emitted
    have source := finish_authority_source s.core (offerCore s.core candidate) 0 (.call token) token.binding published rfl
    rcases offer_core_cases s.core candidate with rejected | accepted
    · obtain ⟨error,_,equal⟩ := rejected
      rw [equal] at source
      cases source
    · obtain ⟨equal,_,live,fresh⟩ := accepted
      rw [equal] at source
      have tokenEqual : token = ⟨{s.core.binding with instanceId := candidate.instanceId},s.core.nextNonce,.load⟩ :=
        Directive.call.inj (List.mem_singleton.mp source)
      have core : (receive s (.offer candidate profile)).state.core = offeredImage s.core candidate := by
        simp only [receive,offerProfile,ite_eq_left valid,publish,finish_offer]
        rw [equal]
        simp only [offeredResult,ok,Option.isSome_none,Bool.false_eq_true,ite_false]
        rfl
      have nextHealthy := receive_offer_profile s candidate profile healthy
      have reload : (receive s (.offer candidate profile)).state.core.reload =
          some ⟨candidate,none,none,[],s.core.binding,s.core.artifact,s.core.grants,none,none⟩ := by rw [core]; rfl
      have snapshot := healthy_request_snapshot _ nextHealthy _ reload
      have flight : (receive s (.offer candidate profile)).state.core.flight =
          some ⟨token,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ := by rw [core,tokenEqual]; rfl
      have purpose : token.purpose = .load := by rw [tokenEqual]
      have targetLive : barredInstance (receive s (.offer candidate profile)).state.core token.binding.instanceId = false := by
        rw [core,tokenEqual]
        exact live
      have distinct : (candidate.instanceId != s.core.binding.instanceId) = true := bne_iff_ne.mpr fresh
      have request : requestArgs (receive s (.offer candidate profile)).state ⟨token,controlGrant,⟨0,0,0⟩,ByteArray.empty,none⟩ = some (.load candidate) := by
        simp only [requestArgs,snapshot,core,offeredImage,distinct,tokenEqual,beq_self_eq_true,Bool.true_and,Option.isNone_none]
        rfl
      simp only [peekRequest,flight,bne_self_eq_false,targetLive,Bool.false_or,Bool.false_eq_true,ite_false,authorityFor,purpose,beq_self_eq_true,Bool.not_true,request,Option.map_some]
  · simp only [receive,offerProfile,ite_eq_right valid] at emitted
    cases emitted

theorem boot_trace_load_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (candidate : Candidate) (candidateProfile : Profile) (token : Token)
    (emitted : .call token ∈ (receive (trace initial events) (.offer candidate candidateProfile)).directives) :
    peekRequest (receive (trace initial events) (.offer candidate candidateProfile)).state token = some ⟨token,.effectsDenied,.load candidate⟩ :=
  receive_load_call_request _ candidate candidateProfile token
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

end LakeportSession.Supervisor.Driver
