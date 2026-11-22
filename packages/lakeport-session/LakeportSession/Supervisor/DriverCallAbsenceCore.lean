import LakeportSession.Supervisor.DriverRequestAuthority
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def CallFree (result : Supervisor.Result) : Prop := ∀ token, .call token ∉ result.directives

theorem no_call_from_empty (result : Supervisor.Result) (empty : Calls.emittedCalls result.directives = []) : CallFree result := by
  intro token member
  have included : token ∈ Calls.emittedCalls result.directives :=
    List.mem_filterMap.mpr ⟨.call token,member,rfl⟩
  rw [empty] at included
  cases included

theorem call_free_fault (s : Supervisor.State) : CallFree (fault s) :=
  no_call_from_empty _ (Calls.fault_no_calls s)

theorem call_free_reload (s : Supervisor.State) (message : Message)
    (notOffer : ∀ candidate, message ≠ .offer candidate)
    (notCut : message ≠ .turnEnd)
    (notCheckpoint : ∀ token checkpoint, message ≠ .checkpoint token checkpoint) : CallFree (reloadStep s message) := by
  cases message
  case offer candidate => exact False.elim (notOffer candidate rfl)
  case turnEnd => exact False.elim (notCut rfl)
  case checkpoint token checkpoint => exact False.elim (notCheckpoint token checkpoint rfl)
  all_goals simp only [reloadStep]
  all_goals repeat' first
    | (solve | intro token member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem call_free_accept_core (s : Supervisor.State) (reply : Accepted) : CallFree (acceptCore s reply) := by
  unfold acceptCore
  split
  · intro token member; simp only [candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member
  · exact no_call_from_empty _ (Calls.accepted_no_calls s reply)

theorem publish_call_free (s : State) (result : Supervisor.Result) (nonce : Nat) (free : CallFree result) :
    ∀ token, .call token ∉ (publish s result nonce).directives := by
  intro token member
  exact free token (finish_authority_source s.core result nonce (.call token) token.binding member rfl)

theorem call_free_rejected (s : Supervisor.State) (token : Token) : CallFree (Supervisor.prepare s (.rejected token)) :=
  no_call_from_empty _ (Calls.rejected_no_calls s token)

theorem call_free_trapped (s : Supervisor.State) (token : Token) (failure : CallFailure) : CallFree (Supervisor.prepare s (.trapped token failure)) :=
  no_call_from_empty _ (Calls.trapped_no_calls s token failure)

theorem call_free_remount_prepared (s : Supervisor.State) (token : Token) (generation buffer : Nat) : CallFree (Supervisor.prepare s (.remountPrepared token generation buffer)) :=
  no_call_from_empty _ (Calls.remount_prepared_no_calls s token generation buffer)

theorem call_free_unknown (s : Supervisor.State) (binding : Binding) (id : OriginId) : CallFree (Supervisor.prepare s (.dispatchUnknown binding id)) :=
  no_call_from_empty _ (Calls.unknown_no_calls s binding id)

theorem call_free_composition (s : Supervisor.State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) : CallFree (Supervisor.prepare s (.composition binding node incarnation sequence started)) :=
  no_call_from_empty _ (Calls.composition_no_calls s binding node incarnation sequence started)

theorem call_free_copy_failed (s : Supervisor.State) (token : Token) : CallFree (Supervisor.prepare s (.copyFailed token)) := by
  simp only [Supervisor.prepare]
  repeat' first
    | (solve | intro token member; simp only [ok,reject,List.not_mem_nil] at member)
    | split
    | dsimp only

theorem call_free_observe_host (s : Supervisor.State) (binding : Binding) (idle transient : Bool) : CallFree (Supervisor.prepare s (.observeHost binding idle transient)) := by
  simp only [Supervisor.prepare]
  repeat' first
    | (solve | intro token member; simp only [ok,reject,List.not_mem_nil] at member)
    | split
    | dsimp only

theorem call_free_completion_input (s : Supervisor.State) (binding : Binding) (id : OriginId) (principal : Nat) (payload : Payload) : CallFree (Supervisor.prepare s (.completion binding id principal payload)) := by
  simp only [Supervisor.prepare]
  repeat' first
    | exact no_call_from_empty _ (Calls.completion_no_calls s id principal payload)
    | (solve | intro token member; simp only [ok,reject,List.not_mem_nil] at member)
    | split
    | dsimp only

end LakeportSession.Supervisor.Driver
