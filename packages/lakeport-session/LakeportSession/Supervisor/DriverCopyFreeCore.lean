import LakeportSession.Supervisor.DriverCopyOriginsEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def CopyFree (result : Supervisor.Result) : Prop := ∀ copy, .copyPayload copy ∉ result.directives

theorem copy_free_fault (s : Supervisor.State) : CopyFree (fault s) := by
  intro copy member
  exact all_contexts_no_authority s _ (TargetPolicy.fault_allowed s) (.copyPayload copy) copy.token.binding member rfl

theorem copy_free_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) : CopyFree (beginCall s purpose bytes grant) := by
  unfold beginCall
  repeat' first
    | exact copy_free_fault s
    | (solve | intro value member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool) : CopyFree (presentedReply s token commit count empty) := by
  unfold presentedReply
  repeat' first
    | exact copy_free_fault s
    | (solve | intro value member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_copied (s : Supervisor.State) (copy : Copy) : CopyFree (copied s copy) := by
  unfold copied
  repeat' first
    | exact copy_free_fault s
    | (solve | intro value member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_completion (s : Supervisor.State) (origin : OriginId) (principal : Nat) (payload : Payload) : CopyFree (completion s origin principal payload) := by
  unfold completion
  repeat' first
    | exact copy_free_fault s
    | (solve | intro value member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_accepted (s : Supervisor.State) (reply : Accepted) : CopyFree (acceptReply s reply) := by
  unfold acceptReply
  repeat' first
    | exact copy_free_fault s
    | (solve | intro value member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only

theorem copy_free_reload (s : Supervisor.State) (message : Message) : CopyFree (reloadStep s message) := by
  cases message <;> simp only [reloadStep]
  all_goals repeat' first
    | exact copy_free_fault s
    | (solve | intro value member; dsimp only [ok,reject,candidateFault] at member; simp at member)
    | split
    | dsimp only
end LakeportSession.Supervisor.Driver
