import LakeportSession.Supervisor.DriverPatchFreeCore
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem patch_free_revert (s : Supervisor.State) (id : Nat) : PatchFree (reloadStep s (.revert id)) :=
  patch_free_reload s _ (by intro other buffer equal; cases equal)

theorem patch_free_ack_core (s : Supervisor.State) (pub : Publication) : PatchFree (ackCore s pub) := by
  unfold ackCore
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_presentation_failure_core (s : Supervisor.State) (pub : Publication) : PatchFree (presentationFailedCore s pub) := by
  unfold presentationFailedCore
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_offer_core (s : Supervisor.State) (candidate : Candidate) : PatchFree (offerCore s candidate) := by
  unfold offerCore
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_cut_core (s : Supervisor.State)  : PatchFree (cutCore s) := by
  unfold cutCore
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_checkpoint_core (s : Supervisor.State) (token : Token) (checkpoint : Checkpoint) : PatchFree (checkpointCore s token checkpoint) := by
  unfold checkpointCore
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_delivery_core (s : Supervisor.State) (id : OriginId) : PatchFree (deliveryCore s id) := by
  unfold deliveryCore
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_ack (s : Supervisor.State) (pub : Publication) : PatchFree (ack s pub) := by
  unfold ack
  repeat' first
    | exact patch_free_fault s
    | exact patch_free_begin s _ _ _
    | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
    | split
    | dsimp only

theorem patch_free_prepare (s : Supervisor.State) (message : Message)
    (notAccepted : ∀ reply, message ≠ .accepted reply)
    (notRemount : ∀ token generation buffer, message ≠ .remountPrepared token generation buffer)
    (notActivate : ∀ id buffer, message ≠ .activate id buffer) : PatchFree (Supervisor.prepare s message) := by
  cases message with
  | accepted reply => exact False.elim (notAccepted reply rfl)
  | remountPrepared token generation buffer => exact False.elim (notRemount token generation buffer rfl)
  | activate id buffer => exact False.elim (notActivate id buffer rfl)
  | drainObserver binding grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_begin s _ _ _
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | input binding bytes grant =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_begin s _ _ _
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | rejected token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_revert s _
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | trapped token failure =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_revert s _
      | exact patch_free_fault s
      | exact patch_free_quarantine_append _ _ (patch_free_revert s _)
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | presentationFailed pub =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_begin s _ _ _
      | exact patch_free_fault s
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | hostAck pub =>
    exact patch_free_ack s pub
  | presented token commit count empty =>
    exact patch_free_presented s token commit count empty
  | requestCopy origin =>
    exact patch_free_request_copy s origin
  | copied copy =>
    exact patch_free_copied s copy
  | copyFailed token =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | completion binding origin principal payload =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_completion s _ _ _
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | requestDelivery origin =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_begin s _ _ _
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | delivered token origin commit =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | observeHost binding idle transient =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | composition binding node incarnation sequence started =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | dispatchUnknown binding origin =>
    simp only [Supervisor.prepare]
    repeat' first
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | remounted token =>
    simp only [Supervisor.prepare]
    repeat' first
      | exact patch_free_begin s _ _ _
      | (solve | intro key member; simp only [ok,reject,candidateFault,List.mem_cons,List.not_mem_nil,reduceCtorEq,false_or] at member)
      | split
      | dsimp only
  | typedPlan bytes => exact patch_free_reload s _ notActivate
  | abortCandidate id => exact patch_free_reload s _ notActivate
  | offer candidate => exact patch_free_reload s _ notActivate
  | loaded token effects => exact patch_free_reload s _ notActivate
  | turnEnd => exact patch_free_reload s _ notActivate
  | checkpoint token checkpoint => exact patch_free_reload s _ notActivate
  | validate token receipts dispositions commands buffer claim => exact patch_free_reload s _ notActivate
  | activationAck token => exact patch_free_reload s _ notActivate
  | revert id => exact patch_free_reload s _ notActivate

end LakeportSession.Supervisor.Driver
