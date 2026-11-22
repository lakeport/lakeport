import LakeportHost.Renderer.TextInvariant

namespace Lakeport.Host.Renderer

/-- The checked presenter carries its exact underlying proposal. -/
theorem prepareViewChecked_source (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.replica.mounted staged)
    (stagedConsistent : TextConsistent old.replica.mounted staged)
    (generation : Protocol.Generation) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareViewChecked old next staged stagedExact stagedConsistent
      generation = .ok (candidate, ops)) :
    prepareView old.replica next staged stagedExact stagedConsistent
      generation = .ok (candidate.replica, ops) := by
  unfold prepareViewChecked at h
  split at h <;> try simp at h
  rename_i raw emitted hp
  rcases h with ⟨rfl, rfl⟩
  exact hp

/-- Actual checked presenter operations transform the captured physical old
    host state into the effective new host state, including scalar fields. -/
theorem prepareViewChecked_exact_host (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.replica.mounted staged)
    (stagedConsistent : TextConsistent old.replica.mounted staged)
    (generation : Protocol.Generation) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareViewChecked old next staged stagedExact stagedConsistent
      generation = .ok (candidate, ops)) :
    runBatch (hostState old.replica.allocation
      (observedOld staged old.replica.mounted)) ops =
      .ok (hostState candidate.replica.allocation
        (committedNew staged candidate.replica.mounted)) := by
  have hraw := prepareViewChecked_source old next staged stagedExact
    stagedConsistent generation candidate ops h
  obtain ⟨m, a', hr, hem, hm, ha, _⟩ :=
    prepareView_success_source old.replica next staged stagedExact
      stagedConsistent generation candidate.replica ops hraw
  have hc := reconcile_text_compatible staged staged old.replica.allocation
    old.replica.mounted (lowerChecked next) m a' old.replica.validMounted
    (lowerChecked_valid next) hr
  have hNew := reconcile_valid_mounted old.replica.allocation old.replica.mounted
    (lowerChecked next) m a' old.replica.validMounted (lowerChecked_valid next) hr
  obtain ⟨emitted, hEmit, hRun⟩ := emitPresented_correct old.replica.allocation a'
    old.replica.mounted m staged hNew hc
  rw [hem] at hEmit
  cases hEmit
  simpa [hm, ha] using hRun

/-- Actual checked presenter operations transform the full committed old
    host state into the effective new host state, including scalar fields. -/
theorem prepareViewChecked_exact_actual_host (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.replica.mounted staged)
    (stagedConsistent : TextConsistent old.replica.mounted staged)
    (generation : Protocol.Generation) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareViewChecked old next staged stagedExact stagedConsistent
      generation = .ok (candidate, ops)) :
    runBatch (hostState old.replica.allocation
      old.replica.mounted) ops =
      .ok (hostState candidate.replica.allocation
        (committedNew staged candidate.replica.mounted)) := by
  have hraw := prepareViewChecked_source old next staged stagedExact
    stagedConsistent generation candidate ops h
  obtain ⟨m, a', hr, hem, hm, ha, _⟩ :=
    prepareView_success_source old.replica next staged stagedExact
      stagedConsistent generation candidate.replica ops hraw
  have hc := reconcile_text_compatible staged staged old.replica.allocation
    old.replica.mounted (lowerChecked next) m a' old.replica.validMounted
    (lowerChecked_valid next) hr
  have hNew := reconcile_valid_mounted old.replica.allocation old.replica.mounted
    (lowerChecked next) m a' old.replica.validMounted (lowerChecked_valid next) hr
  obtain ⟨emitted, hEmit, hRun⟩ := emitPresented_actual_correct old.replica.allocation a'
    old.replica.mounted m staged old.replica.validMounted hNew hc
  rw [hem] at hEmit
  cases hEmit
  simpa [hm, ha] using hRun

/-- Once reconciliation has succeeded, the checked presenter cannot fail in
    its emitter. Reconciliation remains the source of allocation failures. -/
theorem prepareViewChecked_success_of_reconcile (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.replica.mounted staged)
    (stagedConsistent : TextConsistent old.replica.mounted staged)
    (generation : Protocol.Generation) (m : Mounted E F)
    (a' : Allocation)
    (hr : reconcile old.replica.allocation old.replica.mounted
      (lowerChecked next) = .ok (m, a')) :
    ∃ candidate ops,
      prepareViewChecked old next staged stagedExact stagedConsistent
        generation = .ok (candidate, ops) := by
  have hc := reconcile_text_compatible staged staged old.replica.allocation
    old.replica.mounted (lowerChecked next) m a' old.replica.validMounted
    (lowerChecked_valid next) hr
  have hNew := reconcile_valid_mounted old.replica.allocation old.replica.mounted
    (lowerChecked next) m a' old.replica.validMounted (lowerChecked_valid next) hr
  obtain ⟨ops, hem, _⟩ := emitPresented_correct old.replica.allocation a'
    old.replica.mounted m staged hNew hc
  have hraw : ∃ candidate,
      prepareView old.replica next staged stagedExact stagedConsistent
        generation = .ok (candidate, ops) := by
    unfold prepareView
    split <;> simp_all
    split <;> simp_all
  obtain ⟨raw, hraw⟩ := hraw
  refine ⟨⟨raw, prepareView_output_consistent old.replica next staged
    stagedExact stagedConsistent generation raw ops hraw⟩, ops, ?_⟩
  unfold prepareViewChecked
  split
  · rename_i error hsource
    rw [hraw] at hsource
    cases hsource
  · rename_i candidate emitted hsource
    rw [hraw] at hsource
    cases hsource
    rfl

/-- Reachable checked renderer errors are exactly allocation exhaustion in kind;
internal emitter failures are unreachable under the existing replica invariants. -/
theorem prepareViewChecked_error_only_exhaustion (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.replica.mounted staged)
    (stagedConsistent : TextConsistent old.replica.mounted staged)
    (generation : Protocol.Generation) (error : HostErr)
    (h : prepareViewChecked old next staged stagedExact stagedConsistent
      generation = .error error) : error = .allocationExhausted := by
  cases hr : reconcile old.replica.allocation old.replica.mounted (lowerChecked next) with
  | error failure =>
    have he := reconcile_error_only_exhaustion old.replica.allocation old.replica.mounted
      (lowerChecked next) failure hr
    have hf := prepareView_reconcile_error old.replica next staged stagedExact
      stagedConsistent generation failure hr
    unfold prepareViewChecked at h
    split at h <;> simp_all
  | ok result =>
    obtain ⟨mounted, allocation⟩ := result
    obtain ⟨candidate, ops, hs⟩ := prepareViewChecked_success_of_reconcile old next staged
      stagedExact stagedConsistent generation mounted allocation hr
    rw [hs] at h
    cases h

end Lakeport.Host.Renderer
