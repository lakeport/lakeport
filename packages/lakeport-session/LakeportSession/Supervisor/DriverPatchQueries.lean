import LakeportSession.Supervisor.DriverPatchSources
import LakeportSession.Supervisor.DriverNormalPatchRequests
import LakeportSession.Supervisor.DriverActivationRequests
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
open ActivationSafety

def ReceiptMatchesKey (receipt : PatchReceipt) (key : PatchKey) : Prop :=
  match receipt with
  | .publication pub => publicationKey pub = key
  | .activation token => token = ⟨key.binding,key.nonce,.rebuild⟩

theorem event_patch_request (s : State) (event : Event) (key : PatchKey)
    (owner : AwaitBinding s.core) (pausedInv : LocalPausedInv s.core) (healthy : ProfileHealthy s)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (eventStep s event).directives) :
    ∃ receipt, peekPatch (eventStep s event).state key = some receipt ∧ ReceiptMatchesKey receipt key := by
  cases event with
  | external message =>
    rcases receive_patch_source s message key emitted with ⟨reply,equal⟩ | ⟨token,generation,buffer,equal⟩
    · subst message
      obtain ⟨pub,query,exactKey⟩ := receive_accepted_patch_request s reply key owner emitted
      exact ⟨.publication pub,query,exactKey⟩
    · subst message
      obtain ⟨pub,query,exactKey⟩ := receive_remount_prepared_patch_request s token generation buffer key owner pausedInv emitted
      exact ⟨.publication pub,query,exactKey⟩
  | internal intent =>
    obtain ⟨id,buffer,equal⟩ := internal_patch_source s intent key emitted
    subst intent
    obtain ⟨token,query,exactKey⟩ := internal_activate_patch_request s id buffer key healthy emitted
    exact ⟨.activation token,query,exactKey⟩

theorem boot_trace_patch_request (binding : Binding) (artifact : Artifact) (grants : List Grant)
    (budget : Budget) (commit : AppCommitId) (presentation : PresentationCommitId)
    (generation : Nat) (queueEmpty hostIdle : Bool) (policy : Option Policy)
    (jobsLeft : Nat) (profile : Profile) (initial : State) (events : List Event)
    (booted : boot binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile = .ok initial)
    (event : Event) (key : PatchKey)
    (emitted : .patch key.binding key.presentation key.generation key.buffer key.nonce ∈ (eventStep (trace initial events) event).directives) :
    ∃ receipt, peekPatch (eventStep (trace initial events) event).state key = some receipt ∧ ReceiptMatchesKey receipt key :=
  event_patch_request _ event key
    (boot_trace_await_binding binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)
    (boot_trace_local_paused binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted)
    (boot_trace_profile binding artifact grants budget commit presentation generation queueEmpty hostIdle policy jobsLeft profile initial events booted) emitted

theorem activation_patch_response_only (s : State) (key : PatchKey) (token : Token)
    (reported : peekPatch s key = some (.activation token)) : peekRequest s token = none := by
  have source := patch_activation_paused s key token reported
  apply activation_response_not_call s token source.2
  rw [source.1]

end LakeportSession.Supervisor.Driver
