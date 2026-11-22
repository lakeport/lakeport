import LakeportSession.Supervisor.DriverRequestAuthority
import LakeportSession.Supervisor.DriverPausedStates
import LakeportSession.Supervisor.DriverAwaitBindings
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

def PublicationPatchShape (result : Supervisor.Result) : Prop :=
  ∀ key : PatchKey, .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ result.directives →
    ∃ pub, result.state.awaiting = some pub ∧ publicationKey pub = key ∧ paused result.state = false

theorem publication_shape_empty (result : Supervisor.Result) (empty : result.directives = []) : PublicationPatchShape result := by
  intro key member
  rw [empty] at member
  cases member

theorem publication_shape_fault (s : Supervisor.State) : PublicationPatchShape (fault s) := by
  intro key member
  exact False.elim (all_contexts_no_authority s _ (TargetPolicy.fault_allowed s)
    (.patch key.binding key.presentation key.generation key.buffer key.nonce) key.binding member rfl)

theorem publication_shape_one (result : Supervisor.Result) (pub : Publication)
    (awaiting : result.state.awaiting = some pub) (phase : paused result.state = false)
    (directives : result.directives = [.patch pub.binding pub.presentation pub.generation pub.buffer pub.callNonce]) :
    PublicationPatchShape result := by
  intro key member
  rw [directives] at member
  have equal := List.mem_singleton.mp member
  simp only [Directive.patch.injEq] at equal
  have keyEqual : publicationKey pub = key := by
    cases key
    simp_all [publicationKey]
  exact ⟨pub,awaiting,keyEqual,phase⟩

theorem accepted_publication_shape (s : Supervisor.State) (reply : Accepted) :
    PublicationPatchShape (acceptReply s reply) := by
  unfold acceptReply
  repeat' first
    | exact publication_shape_empty _ rfl
    | exact publication_shape_fault s
    | (solve | refine publication_shape_one _ _ rfl ?_ rfl; exact accepted_phase_inactive s)
    | (solve | exact publication_shape_one _ _ rfl rfl rfl)
    | (solve | refine publication_shape_one _ _ rfl ?_ rfl; exact retained_phase_inactive s (by assumption))
    | split
    | dsimp only

theorem accept_core_publication_shape (s : Supervisor.State) (reply : Accepted) :
    PublicationPatchShape (acceptCore s reply) := by
  unfold acceptCore
  split
  · intro key member
    simp only [candidateFault,List.mem_singleton,reduceCtorEq] at member
  · exact accepted_publication_shape s reply

theorem remount_prepared_publication_shape (s : Supervisor.State) (token : Token) (generation buffer : Nat)
    (owner : AwaitBinding s) (pausedInv : LocalPausedInv s) :
    PublicationPatchShape (Supervisor.prepare s (.remountPrepared token generation buffer)) := by
  cases phase : paused s with
  | true =>
    obtain ⟨reload,cut,patch,present,found,patchFound,candidate,old,binding,artifact,grants,copying,awaiting,barrier,flight⟩ := pausedInv phase
    simp only [Supervisor.prepare,awaiting]
    repeat' first | exact publication_shape_empty _ rfl | exact publication_shape_fault s | split | dsimp only
  | false =>
    simp only [Supervisor.prepare]
    repeat' first | exact publication_shape_empty _ rfl | exact publication_shape_fault s | split | dsimp only
    rename_i pub stored admitted
    refine publication_shape_one _ _ rfl phase ?_
    simp only [owner pub stored]
    rfl

theorem publish_publication_patch_request (s : State) (result : Supervisor.Result) (key : PatchKey)
    (owner : AwaitBinding s.core) (proposed : AwaitBinding result.state) (shape : PublicationPatchShape result)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (publish s result).directives) :
    ∃ pub, peekPatch (publish s result).state key = some (.publication pub) ∧ publicationKey pub = key := by
  let directive := Directive.patch key.binding key.presentation key.generation key.buffer key.nonce
  have source := finish_authority_source s.core result 0 directive key.binding emitted rfl
  obtain ⟨pub,awaiting,keyEqual,phase⟩ := shape key source
  have finalState := finish_authority_state s.core result 0 directive key.binding emitted rfl
  have postAwaiting : (publish s result).state.core.awaiting = some pub := by
    rw [publish_core,finalState]
    exact awaiting
  have postPhase : paused (publish s result).state.core = false := by
    rw [publish_core,finalState]
    exact phase
  have postOwner := publish_await_binding s result 0 owner proposed
  have pubBinding : pub.binding = key.binding := congrArg PatchKey.binding keyEqual
  have binding : key.binding = (publish s result).state.core.binding := pubBinding.symm.trans (postOwner pub postAwaiting)
  have unbarred := finish_no_barred_target s.core result 0 directive key.binding emitted rfl
  have live : barredInstance (publish s result).state.core key.binding.instanceId = false := by
    rw [publish_core]
    simpa only [barredInstance,List.contains_eq_mem,decide_eq_false_iff_not,Bool.or_eq_false_iff] using unbarred
  have bindingCheck : (key.binding != (publish s result).state.core.binding) = false := by rw [binding]; simp
  refine ⟨pub,?_,keyEqual⟩
  simp only [peekPatch,bindingCheck,live,Bool.false_or,Bool.false_eq_true,ite_false,postPhase,postAwaiting,keyEqual,beq_self_eq_true,ite_true]

end LakeportSession.Supervisor.Driver
