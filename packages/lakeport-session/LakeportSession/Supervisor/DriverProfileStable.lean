import LakeportSession.Supervisor.DriverProfileAlgebra
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def StableProfileFields (old next : Supervisor.State) : Prop :=
  next.binding = old.binding ∧ next.grants = old.grants ∧
    (next.reload = none ∨ (next.reload = old.reload ∧ paused next = paused old))

theorem stable_same (s next : Supervisor.State) (binding : next.binding = s.binding) (grants : next.grants = s.grants)
    (reload : next.reload = s.reload) (phase : paused next = paused s) : StableProfileFields s next :=
  ⟨binding,grants,Or.inr ⟨reload,phase⟩⟩
theorem stable_empty (s next : Supervisor.State) (binding : next.binding = s.binding) (grants : next.grants = s.grants)
    (reload : next.reload = none) : StableProfileFields s next := ⟨binding,grants,Or.inl reload⟩

theorem stable_compatible (s : State) (next : Supervisor.State) (old : ProfileHealthy s)
    (stable : StableProfileFields s.core next) : ProfileCompatible s next := by
  rcases stable with ⟨binding,grants,empty | same⟩
  · exact compatible_clear s next old binding grants empty
  · exact compatible_frame s next old binding grants same.1 same.2

theorem stable_publication (s next : Supervisor.State) (actions : List Action)
    (published : publishActions s actions = some next) : StableProfileFields s next := by
  have view := published_profile_view s next actions published
  exact stable_same s next (congrArg ProfileCoreView.binding view) (congrArg ProfileCoreView.grants view)
    (congrArg ProfileCoreView.reload view) (congrArg (fun v => v.phase == .activePendingPatch) view)

theorem stable_begin (s : Supervisor.State) (purpose : Purpose) (bytes : ByteArray) (grant : Grant) :
    StableProfileFields s (beginCall s purpose bytes grant).state := by
  simp only [beginCall]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | split | dsimp only

theorem stable_fault (s : Supervisor.State) : StableProfileFields s (fault s).state := by
  have view := fault_profile_view s
  refine ⟨congrArg ProfileCoreView.binding view,congrArg ProfileCoreView.grants view,?_⟩
  cases hp : paused s with
  | false =>
    apply Or.inl
    simpa only [profileView,hp,Bool.false_eq_true,ite_false] using congrArg ProfileCoreView.reload view
  | true =>
    apply Or.inr
    have same : profileView (fault s).state = profileView s := by simpa only [hp,ite_true,profileView] using view
    exact ⟨congrArg ProfileCoreView.reload same,(show paused (fault s).state = paused s from congrArg (fun v => v.phase == .activePendingPatch) same).trans hp⟩

theorem stable_invalidate (s next : Supervisor.State) (h : StableProfileFields s next) :
    StableProfileFields s (invalidateCut next) := by
  unfold invalidateCut
  split
  · exact h
  · exact stable_empty s _ h.1 h.2.1 rfl

theorem stable_phi (s next : Supervisor.State) (condition : Bool)
    (binding : next.binding = s.binding) (grants : next.grants = s.grants)
    (reload : next.reload = if condition then s.reload else none)
    (phase : paused next = if condition then paused s else false) : StableProfileFields s next := by
  cases hc : condition
  · exact stable_empty s next binding grants (by simpa only [hc,Bool.false_eq_true,ite_false] using reload)
  · exact stable_same s next binding grants (by simpa only [hc,ite_true] using reload) (by simpa only [hc,ite_true] using phase)

theorem stable_accepted (s : Supervisor.State) (reply : Accepted) : StableProfileFields s (acceptReply s reply).state := by
  simp only [acceptReply]
  repeat' first
    | exact stable_same s _ rfl rfl rfl rfl
    | exact stable_fault s
    | split
    | dsimp only
  all_goals
    rename_i produced published condition
    have view := published_profile_view s produced _ published
    refine stable_phi s _ (s.phase == .offered || s.phase == .loaded) ?_ ?_ ?_ ?_
    · exact congrArg ProfileCoreView.binding view
    · exact congrArg ProfileCoreView.grants view
    · simp_all [ok]
    · simp_all [ok,paused]

theorem stable_accept_core (s : Supervisor.State) (reply : Accepted) : StableProfileFields s (acceptCore s reply).state := by
  simp only [acceptCore]
  split
  · exact stable_empty s _ rfl rfl rfl
  · exact stable_accepted s reply

theorem stable_presented (s : Supervisor.State) (token : Token) (commit : PresentationCommitId) (count : Nat) (empty : Bool) :
    StableProfileFields s (presentedReply s token commit count empty).state := by
  simp only [presentedReply]
  repeat' first
    | exact stable_same s _ rfl rfl rfl rfl
    | exact stable_fault s
    | exact stable_publication s _ _ (by assumption)
    | split | dsimp only
  all_goals
    rename_i produced published
    exact stable_publication s produced _ published

theorem stable_completion (s : Supervisor.State) (id : OriginId) (principal : Nat) (payload : Payload) :
    StableProfileFields s (completion s id principal payload).state := by
  simp only [completion]
  repeat' first
    | exact stable_same s _ rfl rfl rfl rfl
    | exact stable_publication s _ _ (by assumption)
    | split | dsimp only

theorem stable_copy_request (s : Supervisor.State) (id : OriginId) : StableProfileFields s (requestCopy s id).state := by
  simp only [requestCopy]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | split | dsimp only

theorem stable_copied (s : Supervisor.State) (copy : Copy) : StableProfileFields s (copied s copy).state := by
  simp only [copied]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | split | dsimp only

theorem stable_ack (s : Supervisor.State) (pub : Publication) : StableProfileFields s (ackCore s pub).state := by
  simp only [ackCore]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact stable_begin s _ _ _ | split | dsimp only

theorem stable_presentation_failure (s : Supervisor.State) (pub : Publication) :
    StableProfileFields s (presentationFailedCore s pub).state := by
  simp only [presentationFailedCore]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact stable_begin s _ _ _ | exact stable_fault s | split | dsimp only

theorem stable_delivery (s : Supervisor.State) (id : OriginId) : StableProfileFields s (deliveryCore s id).state := by
  have begin : ∀ bytes grant, StableProfileFields s (beginCall s .delivery bytes grant).state := fun bytes grant => stable_begin s .delivery bytes grant
  simp only [deliveryCore]
  repeat' first
    | exact stable_same s _ rfl rfl rfl rfl
    | exact begin _ _
    | exact stable_invalidate s _ (begin _ _)
    | split | dsimp only

theorem stable_input (s : Supervisor.State) (binding : Binding) (bytes : ByteArray) (grant : Grant) :
    StableProfileFields s (Supervisor.prepare s (.input binding bytes grant)).state := by
  have begin := stable_begin s .input bytes grant
  simp only [Supervisor.prepare]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact begin | exact stable_invalidate s _ begin | split | dsimp only

theorem stable_drain (s : Supervisor.State) (binding : Binding) (grant : Grant) :
    StableProfileFields s (Supervisor.prepare s (.drainObserver binding grant)).state := by
  have begin := stable_begin s .drainObserver ByteArray.empty grant
  simp only [Supervisor.prepare]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact begin | exact stable_invalidate s _ begin | split | dsimp only

theorem stable_copy_failure (s : Supervisor.State) (token : Token) :
    StableProfileFields s (Supervisor.prepare s (.copyFailed token)).state := by
  simp only [Supervisor.prepare]
  split <;> exact stable_same s _ rfl rfl rfl rfl

theorem stable_remount_prepared (s : Supervisor.State) (token : Token) (generation buffer : Nat) :
    StableProfileFields s (Supervisor.prepare s (.remountPrepared token generation buffer)).state := by
  simp only [Supervisor.prepare]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact stable_fault s | split | dsimp only

theorem stable_completion_message (s : Supervisor.State) (binding : Binding) (id : OriginId) (principal : Nat) (payload : Payload) :
    StableProfileFields s (Supervisor.prepare s (.completion binding id principal payload)).state := by
  simp only [Supervisor.prepare]
  split
  · exact stable_same s _ rfl rfl rfl rfl
  · exact stable_completion s id principal payload

theorem stable_observe_host (s : Supervisor.State) (binding : Binding) (idle transient : Bool) :
    StableProfileFields s (Supervisor.prepare s (.observeHost binding idle transient)).state := by
  simp only [Supervisor.prepare]
  split <;> exact stable_same s _ rfl rfl rfl rfl

theorem stable_composition (s : Supervisor.State) (binding : Binding) (node incarnation sequence : Nat) (started : Bool) :
    StableProfileFields s (Supervisor.prepare s (.composition binding node incarnation sequence started)).state := by
  simp only [Supervisor.prepare]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | split | dsimp only

theorem stable_unknown (s : Supervisor.State) (binding : Binding) (id : OriginId) :
    StableProfileFields s (Supervisor.prepare s (.dispatchUnknown binding id)).state := by
  simp only [Supervisor.prepare]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact stable_publication s _ _ (by assumption) | split | dsimp only

theorem stable_abort (s : Supervisor.State) (id : Nat) : StableProfileFields s (reloadStep s (.abortCandidate id)).state := by
  simp only [reloadStep]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact stable_empty s _ rfl rfl rfl | split | dsimp only

theorem stable_loaded (s : Supervisor.State) (token : Token) (effects : List Command) :
    StableProfileFields s (reloadStep s (.loaded token effects)).state := by
  simp only [reloadStep]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | exact stable_empty s _ rfl rfl rfl | split | dsimp only
  exact stable_same s _ rfl rfl rfl (by simp_all [ok,paused] <;> rfl)

theorem stable_seal (s : Supervisor.State) (token : Token) : StableProfileFields s (reloadStep s (.activationAck token)).state := by
  simp only [reloadStep]
  repeat' first | exact stable_same s _ rfl rfl rfl rfl | split | dsimp only
  rename_i produced published
  have view := published_profile_view s produced _ published
  exact stable_empty s _ (congrArg ProfileCoreView.binding view) (congrArg ProfileCoreView.grants view) rfl
end LakeportSession.Supervisor.Driver
