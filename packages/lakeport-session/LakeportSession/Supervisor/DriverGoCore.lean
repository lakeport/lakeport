import LakeportSession.Supervisor.DriverBrokerLifecycle
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

def GoMatches (s : State) (result : Result) : Prop :=
  dispatchIds result.directives = goIds s.core.broker result.actions

theorem finish_go_matches (s : Supervisor.State) (result : Supervisor.Result) (nonce : Nat) :
    dispatchIds (finishCore s result nonce).directives = goIds s.broker (finishCore s result nonce).actions := by
  unfold finishCore
  dsimp only
  split
  · rfl
  · simp only [dispatchIds_append,ordinary_no_go,List.nil_append,journal_go_correspondence]

theorem publish_go_matches (s : State) (result : Supervisor.Result) (nonce : Nat) :
    GoMatches s (publish s result nonce) := finish_go_matches s.core result nonce

theorem denied_go_matches (s : State) (error : Error) : GoMatches s (denied s error) := rfl
theorem unchanged_go_matches (s : State) : GoMatches s (unchanged s) := rfl
end LakeportSession.Supervisor.Driver
