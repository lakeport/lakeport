import LakeportSession.Supervisor.DriverPublicationRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

theorem accept_call_patch_request (s : State) (reply : Accepted) (key : PatchKey) (owner : AwaitBinding s.core)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (acceptCall s reply).directives) :
    ∃ pub, peekPatch (acceptCall s reply).state key = some (.publication pub) ∧ publicationKey pub = key := by
  have published := publish_publication_patch_request s (acceptCore s.core reply) key owner
    (await_binding_accept_core s.core reply owner) (accept_core_publication_shape s.core reply)
  by_cases failed : (publish s (acceptCore s.core reply)).error.isSome = true
  · simp only [acceptCall,ite_eq_left failed] at emitted ⊢
    exact published emitted
  · simp only [acceptCall,ite_eq_right failed] at emitted ⊢
    change ∃ pub, peekPatch (publish s (acceptCore s.core reply)).state key = some (.publication pub) ∧ publicationKey pub = key
    exact published emitted

theorem receive_accepted_patch_request (s : State) (reply : Accepted) (key : PatchKey) (owner : AwaitBinding s.core)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (receive s (.accepted reply)).directives) :
    ∃ pub, peekPatch (receive s (.accepted reply)).state key = some (.publication pub) ∧ publicationKey pub = key :=
  accept_call_patch_request s reply key owner emitted

theorem receive_remount_prepared_patch_request (s : State) (token : Token) (generation buffer : Nat) (key : PatchKey)
    (owner : AwaitBinding s.core) (pausedInv : LocalPausedInv s.core)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈
      (receive s (.remountPrepared token generation buffer)).directives) :
    ∃ pub, peekPatch (receive s (.remountPrepared token generation buffer)).state key = some (.publication pub) ∧ publicationKey pub = key :=
  publish_publication_patch_request s (Supervisor.prepare s.core (.remountPrepared token generation buffer)) key owner
    (await_binding_remount_prepared s.core token generation buffer owner)
    (remount_prepared_publication_shape s.core token generation buffer owner pausedInv) emitted

theorem boot_trace_accepted_patch_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (reply : Accepted) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈
      (receive (trace initial events) (.accepted reply)).directives) :
    ∃ pub, peekPatch (receive (trace initial events) (.accepted reply)).state key = some (.publication pub) ∧ publicationKey pub = key :=
  receive_accepted_patch_request _ reply key
    (boot_trace_await_binding binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

theorem boot_trace_remount_prepared_patch_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (token : Token) (newGeneration buffer : Nat) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈
      (receive (trace initial events) (.remountPrepared token newGeneration buffer)).directives) :
    ∃ pub, peekPatch (receive (trace initial events) (.remountPrepared token newGeneration buffer)).state key = some (.publication pub) ∧ publicationKey pub = key :=
  receive_remount_prepared_patch_request _ token newGeneration buffer key
    (boot_trace_await_binding binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)
    (boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

end LakeportSession.Supervisor.Driver
