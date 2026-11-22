import LakeportSession.Supervisor.DriverRequestAuthority
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def PatchFree (result : Supervisor.Result) : Prop :=
  ∀ key : PatchKey, .patch key.binding key.presentation key.generation key.buffer key.nonce ∉ result.directives

theorem patch_free_fault (s : Supervisor.State) : PatchFree (fault s) := by
  intro key member
  exact all_contexts_no_authority s _ (TargetPolicy.fault_allowed s)
    (.patch key.binding key.presentation key.generation key.buffer key.nonce) key.binding member rfl

theorem patch_free_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    PatchFree (beginCall s purpose bytes grant) := by
  unfold beginCall
  repeat' first
    | (solve | intro key member; simp only [ok,reject,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool) :
    PatchFree (presentedReply s token commit count empty) := by
  unfold presentedReply
  repeat' first
    | exact patch_free_fault s
    | (solve | intro key member; simp only [ok,reject,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_request_copy (s : Supervisor.State) (id : OriginId) : PatchFree (requestCopy s id) := by
  unfold requestCopy
  repeat' first
    | (solve | intro key member; simp only [ok,reject,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_copied (s : Supervisor.State) (copy : Copy) : PatchFree (copied s copy) := by
  unfold copied
  repeat' first
    | (solve | intro key member; simp only [ok,reject,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_completion (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload) :
    PatchFree (completion s id principal payload) := by
  unfold completion
  repeat' first
    | (solve | intro key member; simp only [ok,reject,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_reload (s : Supervisor.State) (message : Message)
    (notActivate : ∀ id buffer, message ≠ .activate id buffer) : PatchFree (reloadStep s message) := by
  cases message with
  | activate id buffer => exact False.elim (notActivate id buffer rfl)
  | _ =>
    simp only [reloadStep]
    repeat' first
      | exact patch_free_fault s
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only

theorem patch_free_quarantine_append (result : Supervisor.Result) (targetId : Nat) (old : PatchFree result) :
    PatchFree {result with error := some .appContractFault,directives := result.directives ++ [.quarantine targetId]} := by
  intro key member
  rcases List.mem_append.mp member with previous | teardown
  · exact old key previous
  · simp only [List.mem_singleton,reduceCtorEq] at teardown

theorem publish_patch_free (s : State) (result : Supervisor.Result) (nonce : Nat) (free : PatchFree result) :
    ∀ key : PatchKey, .patch key.binding key.presentation key.generation key.buffer key.nonce ∉ (publish s result nonce).directives := by
  intro key member
  exact free key (finish_authority_source s.core result nonce
    (.patch key.binding key.presentation key.generation key.buffer key.nonce) key.binding member rfl)

end LakeportSession.Supervisor.Driver
