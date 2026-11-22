import LakeportWeb.Session2.Types
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals
/-- Empty-forest initialization uses the independent structural emitter.
Fresh controls initialize their physical values; kept controls use explicit policy. -/
def initialAllocation (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) : Allocation :=
  ⟨pending.epoch.toCore, 0, pending.capacity⟩

private theorem emptyValid (allocation : Allocation) (h : allocation.nextId ≤ allocation.capacity) :
    ValidMounted allocation (.nil : Mounted E F) := by
  simp [ValidMounted, legalMountedChildren, uniqueMountedSegments, Forest.labels, h]

/-- Actual first mount from an empty host forest at the chosen frontier. -/
def prepareInitial (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) :
    Except HostErr (ConsistentReplica E F × List Host.Op) :=
  let allocation := initialAllocation spec pending
  match hrec : reconcile allocation (.nil : Mounted E F)
      (lowerChecked (spec.producer.view pending.genesis)) with
  | .error error => .error error
  | .ok (mounted, nextAllocation) =>
      let records := rebuiltTextRecords (.nil : Mounted E F) mounted []
      let empty := hostState allocation (.nil : Mounted E F)
      let target := hostState nextAllocation (effectiveNew records mounted)
      match hem : emit empty target with
      | .error error => .error error
      | .ok ops =>
          let written := applyValueWrites records ops
          let valid := reconcile_valid_mounted allocation (.nil : Mounted E F)
            (lowerChecked (spec.producer.view pending.genesis)) mounted nextAllocation
            (emptyValid allocation (by exact Nat.zero_le _))
            (lowerChecked_valid (spec.producer.view pending.genesis)) hrec
          let replica : Replica E F :=
            ⟨nextAllocation, (spec.producer.view pending.genesis), mounted, valid,
             reconcile_target_erasure allocation (.nil : Mounted E F)
               (lowerChecked (spec.producer.view pending.genesis)) mounted nextAllocation hrec,
             written, textExact_after_writes (.nil : Mounted E F) mounted [] ops,
             if hasValueWrite ops then 1 else 0⟩
          .ok (⟨replica, by
            apply applyValueWrites_consistent mounted records ops
            · exact rebuiltTextRecords_consistent nextAllocation
                (.nil : Mounted E F) mounted [] valid (by simp [TextConsistent])
            · intro id value _ hId
              obtain ⟨record, hFiltered, _⟩ := List.mem_map.mp hId
              have hMem := (List.mem_filter.mp hFiltered).1
              have hComposing := (List.mem_filter.mp hFiltered).2
              rw [remount_seed_not_composing mounted record hMem] at hComposing
              cases hComposing⟩, ops)

theorem prepareInitial_source (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareInitial spec pending = .ok (candidate, ops)) :
    candidate.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      candidate.replica.allocation.epoch = pending.epoch.toCore ∧
      candidate.replica.lastValueWriteGen ≤ 1 := by
  unfold prepareInitial at h
  dsimp only at h
  split at h <;> try simp at h
  split at h <;> try simp at h
  rename_i mounted nextAllocation hReconcile emitted hEmit
  rcases h with ⟨rfl, rfl⟩
  constructor
  · exact rfl
  constructor
  · exact (reconcile_allocation (initialAllocation spec pending)
      (.nil : Mounted E F) (lowerChecked (spec.producer.view pending.genesis))
      mounted nextAllocation hReconcile).1
  · change (if hasValueWrite emitted then 1 else 0) ≤ 1
    split <;> decide

def bootSeed (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec)
    (replica : ConsistentReplica E F) :
    Machine.State D C (ConsistentReplica E F) :=
  ⟨pending.genesis, replica, pending.epoch.toCore, 0, 0, .idle, none,
   0, 0, false, none⟩

theorem bootSeed_invariant (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec)
    (replica : ConsistentReplica E F) :
    Machine.Invariant (bootSeed spec pending replica) := by
  simp [bootSeed, Machine.Invariant]

/-- The first positive presentation is a machine remount from the private
    genesis seed. It carries no held commands and waits for ack 1/1/0. -/
def mountReady (spec : Spec D Msg Meta Ref CE IE E F C)
    (pending : Pending spec) (replica : ConsistentReplica E F)
    (ops : List Host.Op)
    (hSource : replica.replica.committed.tree = (spec.producer.view pending.genesis).tree ∧
      replica.replica.allocation.epoch = pending.epoch.toCore ∧
      replica.replica.lastValueWriteGen ≤ 1) : Ready spec :=
  let seed := bootSeed spec pending replica
  let proposed := Machine.stageRemount seed replica ops
  ⟨proposed.state,
   Machine.stageRemount_invariant seed replica ops
     (bootSeed_invariant spec pending replica),
   hSource.1, hSource.2.1, hSource.2.2, (by
     intro held impossible
     cases impossible), spec.appCommit pending.genesis⟩

theorem prepareViewChecked_source (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation =
      .ok (candidate, ops)) :
    prepareView old.replica next staged hExact hConsistent generation =
      .ok (candidate.replica, ops) := by
  unfold prepareViewChecked at h
  split at h <;> try simp at h
  rename_i structural emitted hPrepare
  rcases h with ⟨rfl, rfl⟩
  exact hPrepare

theorem prepareRemountChecked_source (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (generation : Nat)
    (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareRemountChecked old next generation = .ok (candidate, ops)) :
    prepareRemount old.replica next generation = .ok (candidate.replica, ops) := by
  unfold prepareRemountChecked at h
  split at h <;> try simp at h
  rename_i structural emitted hPrepare
  rcases h with ⟨rfl, rfl⟩
  exact hPrepare

theorem prepareRemountChecked_coherent (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (generation : Nat)
    (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (hOldBound : old.replica.lastValueWriteGen ≤ generation)
    (h : prepareRemountChecked old next generation = .ok (candidate, ops)) :
    candidate.replica.committed.tree = next.tree ∧
      candidate.replica.allocation.epoch = old.replica.allocation.epoch ∧
      candidate.replica.lastValueWriteGen ≤ generation := by
  have hp := prepareRemountChecked_source old next generation candidate ops h
  obtain ⟨_, _, _, _, _, _, hView⟩ :=
    prepareRemount_success_source old.replica next generation
      candidate.replica ops hp
  have hEpoch := (prepareRemount_retains_allocation old.replica next
    generation candidate.replica ops hp).1
  have hGen : candidate.replica.lastValueWriteGen =
      (if hasValueWrite ops then generation
       else old.replica.lastValueWriteGen) := by
    unfold prepareRemount at hp
    split at hp <;> try simp at hp
    split at hp <;> try simp at hp
    rcases hp with ⟨hCandidate, rfl⟩
    simpa using (congrArg Replica.lastValueWriteGen hCandidate).symm
  refine ⟨?_, hEpoch, ?_⟩
  · exact congrArg ViewApi.CheckedView.tree hView
  · rw [hGen]
    split
    · exact Nat.le_refl _
    · exact hOldBound

theorem prepareViewChecked_coherent (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (hOldBound : old.replica.lastValueWriteGen ≤ generation)
    (h : prepareViewChecked old next staged hExact hConsistent generation =
      .ok (candidate, ops)) :
    candidate.replica.committed.tree = next.tree ∧
      candidate.replica.allocation.epoch = old.replica.allocation.epoch ∧
      candidate.replica.lastValueWriteGen ≤ generation := by
  have hp := prepareViewChecked_source old next staged hExact hConsistent
    generation candidate ops h
  obtain ⟨mounted, allocation, hRec, _, hMounted, hAllocation, hView⟩ :=
    prepareView_success_source old.replica next staged hExact hConsistent
      generation candidate.replica ops hp
  have hEpoch := (reconcile_allocation old.replica.allocation
    old.replica.mounted (lowerChecked next) mounted allocation hRec).1
  have hGen := prepareView_generation_exact old.replica next staged
    hExact hConsistent generation candidate.replica ops hp
  refine ⟨?_, ?_, ?_⟩
  · exact congrArg ViewApi.CheckedView.tree hView
  · simpa [hAllocation] using hEpoch
  · rw [hGen]
    split
    · exact Nat.le_refl _
    · exact hOldBound

theorem prepareViewChecked_frontier_mono (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation =
      .ok (candidate, ops)) :
    old.replica.allocation.nextId ≤ candidate.replica.allocation.nextId := by
  have hp := prepareViewChecked_source old next staged hExact hConsistent
    generation candidate ops h
  obtain ⟨mounted, allocation, hRec, _, _, hAllocation, _⟩ :=
    prepareView_success_source old.replica next staged hExact hConsistent
      generation candidate.replica ops hp
  have hMono := (reconcile_allocation old.replica.allocation
    old.replica.mounted (lowerChecked next) mounted allocation hRec).2.2
  simpa [hAllocation] using hMono


end Lakeport.Web.Session2
