import LakeportSession.Supervisor.DriverPendingOriginCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem pending_origin_patch_exact (s next : Supervisor.State) (flight : Flight) (binding : Binding)
    (commit : PresentationCommitId) (generation buffer nonce : Nat) (pending : next.flight = some flight)
    (bindingEq : flight.token.binding = binding) (nonceEq : flight.token.nonce = nonce)
    (purpose : flight.token.purpose = .rebuild) : PendingOrigin s (ok next [.patch binding commit generation buffer nonce]) := by
  intro actual stored
  cases Option.some.inj (pending.symm.trans stored)
  apply Or.inr
  apply Or.inr
  refine ⟨purpose,commit,generation,buffer,?_⟩
  rw [bindingEq,nonceEq]
  exact List.mem_cons_self

theorem pending_origin_append (s : Supervisor.State) (result : Supervisor.Result) (directives : List Directive)
    (old : PendingOrigin s result) : PendingOrigin s {result with directives := result.directives ++ directives} := by
  intro flight pending
  rcases old flight pending with inherited | called | patched
  · exact Or.inl inherited
  · exact Or.inr (Or.inl (List.mem_append_left _ called))
  · obtain ⟨purpose,commit,generation,buffer,member⟩ := patched
    exact Or.inr (Or.inr ⟨purpose,commit,generation,buffer,List.mem_append_left _ member⟩)

theorem pending_origin_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    PendingOrigin s (beginCall s purpose bytes grant) := by
  unfold beginCall
  repeat' first
    | (solve | exact pending_origin_frame s _ rfl)
    | (solve | exact pending_origin_call s _ _ _ rfl rfl)
    | split
    | dsimp only

theorem pending_origin_fault (s : Supervisor.State) : PendingOrigin s (fault s) := by
  unfold fault
  dsimp only
  split <;> exact pending_origin_empty s _ rfl

theorem pending_origin_candidate_fault (s : Supervisor.State) (target : Nat) :
    PendingOrigin s (candidateFault s target) := pending_origin_empty s _ rfl

theorem pending_origin_accepted (s : Supervisor.State) (reply : Accepted) : PendingOrigin s (acceptReply s reply) := by
  unfold acceptReply
  repeat' first
    | (solve | exact pending_origin_frame s _ rfl)
    | (solve | exact pending_origin_empty s _ rfl)
    | exact pending_origin_fault s
    | split
    | dsimp only

theorem pending_origin_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (ready : Bool) :
    PendingOrigin s (presentedReply s token commit count ready) := by
  unfold presentedReply
  repeat' first
    | (solve | exact pending_origin_frame s _ rfl)
    | (solve | exact pending_origin_empty s _ rfl)
    | exact pending_origin_fault s
    | split
    | dsimp only

theorem pending_origin_completion (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload) :
    PendingOrigin s (completion s id principal payload) := by
  unfold completion
  repeat' first | (solve | exact pending_origin_frame s _ rfl) | split | dsimp only
  all_goals exact pending_origin_frame s _ (Calls.published_fields s _ _ (by assumption)).1

theorem pending_origin_copy_request (s : Supervisor.State) (id : OriginId) : PendingOrigin s (requestCopy s id) := by
  unfold requestCopy
  repeat' first | (solve | exact pending_origin_frame s _ rfl) | split | dsimp only

theorem pending_origin_copied (s : Supervisor.State) (copy : Copy) : PendingOrigin s (copied s copy) := by
  unfold copied
  repeat' first | (solve | exact pending_origin_frame s _ rfl) | split | dsimp only

theorem pending_origin_reload (s : Supervisor.State) (message : Message) : PendingOrigin s (reloadStep s message) := by
  cases message <;> simp only [reloadStep]
  all_goals
    repeat' first
      | (solve | exact pending_origin_frame s _ rfl)
      | (solve | exact pending_origin_empty s _ rfl)
      | (solve | exact pending_origin_candidate_fault s _)
      | (solve | exact pending_origin_call s _ _ _ rfl rfl)
      | (solve | exact pending_origin_patch_exact s _ _ _ _ _ _ _ rfl rfl rfl rfl)
      | (solve | exact pending_origin_filtered s _ _ rfl _ rfl)
      | split
      | dsimp only
end LakeportSession.Supervisor.Driver
