import LakeportSession.Supervisor.DriverSlotControls
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

theorem commit_go_handed (broker : Broker) (id : OriginId) (go : Go)
    (issued : (commitBegin broker id).go = some go) : id ∈ (commitBegin broker id).state.handedOut := by
  have delta := handout_delta broker (.commitBegin id)
  change (commitBegin broker id).state.handedOut = broker.handedOut ++ (commitBegin broker id).go.toList.map Go.origin at delta
  rw [issued] at delta
  rw [delta]
  have origin := (go_requires_eligible broker id go issued).1
  simp only [Option.toList_some,List.map_cons,List.map_nil,List.mem_append,List.mem_singleton]
  exact Or.inr origin.symm

theorem admit_go_directive (s : Supervisor.State) (raw : Supervisor.Result) (go : Go) (nonce : Nat)
    (directives : raw.directives = [.dispatchGo go nonce]) : admitProposal s raw = withRetirements s raw := by
  unfold admitProposal
  apply ite_eq_left
  apply TargetPolicy.finalized_allowed
  intro context
  rw [directives]
  rfl

theorem adopt_copy_eligible (s : State) (result : Supervisor.Result) (retry : OriginRetry)
    (ordinary : (result.error.isSome && result.error != some .appContractFault) = false)
    (stored : (adoptCore s result).retries.copy = some retry) : eligible result.state.broker retry.origin = true := by
  simp only [adoptCore,ordinary,Bool.false_eq_true,ite_false] at stored
  split at stored
  · cases stored
  · exact (Option.filter_eq_some_iff.mp stored).2
end LakeportSession.Supervisor.Driver
