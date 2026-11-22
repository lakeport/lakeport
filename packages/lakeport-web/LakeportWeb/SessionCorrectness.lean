import LakeportHost.Renderer.Candidate
import LakeportWeb.Session2.RendererGuarantees

namespace Lakeport.Web.SessionCorrectness
open Lakeport.Host Lakeport.Host.Renderer Lakeport.Signals
/-- The checked renderer can fail only at its real allocation resource gate. -/
theorem prepareViewChecked_error_only_exhaustion (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (error : HostErr)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .error error) :
    error = .allocationExhausted :=
  Lakeport.Host.Renderer.prepareViewChecked_error_only_exhaustion old next staged hExact hConsistent generation error h

theorem view_error_resource_exact_old (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (prior : Session2.State spec) (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (error : HostErr) (verdict : Session2.EncodeVerdict)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .error error) :
    Session2.deliver spec prior (Session2.rendererFailure error) verdict =
      .rejected prior (.resource .allocationExhausted) :=
  Session2.view_error_resource_exact_old spec prior old next staged hExact hConsistent generation error verdict h

/-- Whole actual-old batch execution, with the original caller hypotheses. -/
theorem prepared_view_exact_host (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .ok (candidate,ops)) :
    runBatch (hostState old.replica.allocation old.replica.mounted) ops =
      .ok (hostState candidate.replica.allocation (committedNew staged candidate.replica.mounted)) :=
  Lakeport.Host.Renderer.prepareViewChecked_exact_actual_host old next staged hExact hConsistent generation candidate ops h

private theorem findText?_map_ids (records : List TextRecord) (id : NodeId)
    (f : TextRecord → TextRecord)
    (hIds : ∀ record, (f record).nodeId = record.nodeId) :
    findText? (records.map f) id = (findText? records id).map f := by
  induction records with
  | nil => rfl
  | cons record rest ih =>
      simp only [List.map_cons, findText?, List.find?_cons]
      by_cases h : record.nodeId = id
      · simp [h, hIds]
      · have hFalse : (record.nodeId == id) = false := by simpa using h
        simp only [hIds, hFalse, Option.map] at *
        simpa [findText?] using ih

theorem findText?_applyValueWrite_other (records : List TextRecord) (writeId id : NodeId)
    (hne : id ≠ writeId) : findText? (applyValueWrite records writeId) id = findText? records id := by
  let f : TextRecord → TextRecord := fun r => if r.nodeId == writeId then r.valueWritten else r
  have hf := findText?_map_ids records id f (by
    intro record
    by_cases h : record.nodeId = writeId <;> simp [f, h, TextRecord.valueWritten])
  change findText? (records.map f) id = _
  rw [hf]
  cases hr : findText? records id with
  | none => rfl
  | some record =>
    have hid := findText?_nodeId records id record hr
    simp [f, hid, hne]

theorem findText?_applyValueWrites_unwritten (records : List TextRecord) (ops : List Op) (id : NodeId)
    (hNo : ∀ value, (id, value) ∉ ops.flatMap physicalWrites) :
    findText? (applyValueWrites records ops) id = findText? records id := by
  induction ops generalizing records with
  | nil => rfl
  | cons op rest ih =>
    have htail : ∀ value, (id, value) ∉ rest.flatMap physicalWrites := by
      intro value hm
      exact hNo value (by simp only [List.flatMap_cons, List.mem_append]; exact Or.inr hm)
    cases op <;> try exact ih records htail
    case setElement key props policy =>
      cases policy with
      | preserve => exact ih records htail
      | write value =>
        have hn : id ≠ key := by intro heq; subst key; exact hNo value (by simp [physicalWrites])
        exact (ih (applyValueWrite records key) htail).trans (findText?_applyValueWrite_other records key id hn)

private theorem effectiveInputValue_applyValueWrite (records : List TextRecord)
    (writeId id : NodeId) (committed : String) :
    effectiveInputValue (applyValueWrite records writeId) id committed =
      effectiveInputValue records id committed := by
  let f : TextRecord → TextRecord :=
    fun record => if record.nodeId == writeId then record.valueWritten else record
  have hIds : ∀ record, (f record).nodeId = record.nodeId := by
    intro record
    by_cases h : record.nodeId = writeId <;>
      simp [f, h, TextRecord.valueWritten]
  have hf := findText?_map_ids records id f hIds
  simp only [effectiveInputValue, applyValueWrite]
  change (match findText? (records.map f) id with
    | some r => if r.composing then r.lastReported else committed
    | none => committed) = _
  rw [hf]
  cases hRecord : findText? records id with
  | none => simp
  | some record =>
      by_cases hw : record.nodeId = writeId <;>
        simp [f, hw, TextRecord.valueWritten]

private theorem effectiveInputValue_applyValueWrites (records : List TextRecord)
    (ops : List Host.Op) (id : NodeId) (committed : String) :
    effectiveInputValue (applyValueWrites records ops) id committed =
      effectiveInputValue records id committed := by
  induction ops generalizing records with
  | nil => rfl
  | cons op rest ih =>
    cases op <;> try exact ih records
    case setElement key props policy =>
      cases policy with
      | preserve => exact ih records
      | write value =>
          simpa [applyValueWrites, physicalWrites] using (ih (applyValueWrite records key)).trans
            (effectiveInputValue_applyValueWrite records key id committed)
private theorem findText?_of_mem_nodup (records : List TextRecord)
    (record : TextRecord)
    (hNodup : (records.map TextRecord.nodeId).Nodup)
    (hMem : record ∈ records) :
    findText? records record.nodeId = some record := by
  induction records with
  | nil => cases hMem
  | cons head tail ih =>
      obtain ⟨hFresh, hTail⟩ := List.nodup_cons.mp hNodup
      rcases List.mem_cons.mp hMem with hHead | hRest
      · subst head
        simp [findText?]
      · have hNe : head.nodeId ≠ record.nodeId := by
          intro hEq
          apply hFresh
          rw [hEq]
          exact List.mem_map.mpr ⟨record, hRest, rfl⟩
        have hFalse : (head.nodeId == record.nodeId) = false := by
          simpa using hNe
        simpa [findText?, List.find?_cons, hFalse] using ih hTail hRest

private theorem rebuilt_find_input (old new : Mounted E F)
    (staged : List TextRecord) (allocation : Allocation)
    (hNew : ValidMounted allocation new) (id : NodeId) (value : String)
    (hMem : (id, value) ∈ inputLabels new) :
    findText? (rebuiltTextRecords old new staged) id =
      some (reconcileTextRecord old staged id value) := by
  have hRecord : reconcileTextRecord old staged id value ∈
      rebuiltTextRecords old new staged := by
    exact List.mem_map.mpr ⟨(id, value), hMem, rfl⟩
  have hNodup : ((rebuiltTextRecords old new staged).map
      TextRecord.nodeId).Nodup := by
    rw [rebuiltTextRecords_exact]
    exact inputLabels_ids_nodup allocation new hNew
  simpa [reconcileTextRecord_nodeId] using
    findText?_of_mem_nodup (rebuiltTextRecords old new staged)
      (reconcileTextRecord old staged id value) hNodup hRecord

private theorem staged_none_of_old_noninput (old : ConsistentReplica E F)
    (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (id : NodeId)
    (hOld : mountedInputValue? old.replica.mounted id = none) :
    findText? staged id = none := by
  cases hf : findText? staged id with
  | none => rfl
  | some record =>
      have hMem := findText?_mem staged id record hf
      have hId := findText?_nodeId staged id record hf
      have hIn : id ∈ (inputLabels old.replica.mounted).map Prod.fst := by
        rw [← hExact, ← hId]
        exact List.mem_map.mpr ⟨record, hMem, rfl⟩
      obtain ⟨pair, hPair, hPairId⟩ := List.mem_map.mp hIn
      rcases pair with ⟨foundId, value⟩
      dsimp at hPairId
      subst foundId
      have hLookup := inputLabels_lookup old.replica.allocation
        old.replica.mounted old.replica.validMounted id value hPair
      rw [hOld] at hLookup
      cases hLookup

private theorem reconcile_record_effective (old : ConsistentReplica E F)
    (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (id : NodeId) (newValue : String) :
    (if (reconcileTextRecord old.replica.mounted staged id newValue).composing
      then (reconcileTextRecord old.replica.mounted staged id newValue).lastReported
      else newValue) = effectiveInputValue staged id newValue := by
  cases hOld : mountedInputValue? old.replica.mounted id with
  | none =>
      have hNone := staged_none_of_old_noninput old staged hExact id hOld
      simp [reconcileTextRecord, hOld, hNone, freshTextRecord,
        effectiveInputValue]
  | some oldValue =>
      cases hRecord : findText? staged id with
      | none =>
          simp [reconcileTextRecord, hOld, hRecord, freshTextRecord,
            effectiveInputValue]
      | some record =>
          simp [reconcileTextRecord, hOld, hRecord, TextRecord.rebase,
            effectiveInputValue]

private theorem effectiveInputValue_rebuilt (old : ConsistentReplica E F)
    (new : Mounted E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (newAllocation : Allocation) (hNew : ValidMounted newAllocation new)
    (id : NodeId) (value : String)
    (hMem : (id, value) ∈ inputLabels new) :
    effectiveInputValue (rebuiltTextRecords old.replica.mounted new staged)
      id value = effectiveInputValue staged id value := by
  have hf := rebuilt_find_input old.replica.mounted new staged
    newAllocation hNew id value hMem
  simp only [effectiveInputValue, hf]
  exact reconcile_record_effective old staged hExact id value

private theorem forest_map_congr (forest : Forest α) (f g : α → β)
    (h : ∀ label ∈ forest.labels, f label = g label) :
    forest.map f = forest.map g := by
  induction forest with
  | nil => rfl
  | node label kids rest ihKids ihRest =>
      have hHead : f label = g label := h label (by simp [Forest.labels])
      have hKids : ∀ child ∈ kids.labels, f child = g child := by
        intro child hMem
        exact h child (by simp [Forest.labels, hMem])
      have hRest : ∀ sibling ∈ rest.labels, f sibling = g sibling := by
        intro sibling hMem
        exact h sibling (by simp [Forest.labels, hMem])
      simp [Forest.map, hHead, ihKids hKids, ihRest hRest]

private theorem effectiveNew_rebuilt (old : ConsistentReplica E F)
    (new : Mounted E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (newAllocation : Allocation) (hNew : ValidMounted newAllocation new) :
    effectiveNew (rebuiltTextRecords old.replica.mounted new staged) new =
      effectiveNew staged new := by
  unfold effectiveNew
  apply forest_map_congr
  intro label hLabel
  obtain ⟨id, seg, node⟩ := label
  have heq : ∀ metadata value field, node.input? = some (metadata, value, field) →
      effectiveInputValue (rebuiltTextRecords old.replica.mounted new staged) id value =
      effectiveInputValue staged id value := by
    intro metadata value field hi
    exact effectiveInputValue_rebuilt old new staged hExact newAllocation hNew id value
      (List.mem_filterMap.mpr ⟨_, hLabel, by simp [inputLabel?, hi]⟩)
  cases node <;> try rfl
  case element props =>
    cases hc : props.content <;> simp only [effectiveNode, TargetNode.mapInputValue, hc]
    rename_i input
    have hv := heq ⟨props.label, props.enabled, input.error⟩ input.value input.field
      (by simp [TargetNode.input?, hc])
    simp [effectiveNode, TargetNode.mapInputValue, hc, hv]

private theorem prepareViewChecked_records (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F)
    (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation =
      .ok (candidate, ops)) :
    candidate.replica.textRecords =
      applyValueWrites
        (rebuiltTextRecords old.replica.mounted candidate.replica.mounted staged)
        ops := by
  have hp := Lakeport.Host.Renderer.prepareViewChecked_source old next staged
    hExact hConsistent generation candidate ops h
  unfold prepareView at hp
  split at hp <;> try simp at hp
  split at hp <;> try simp at hp
  rename_i newMounted newAllocation hReconcile emitted hEmit
  rcases hp with ⟨hCandidate, rfl⟩
  have hMounted := congrArg Replica.mounted hCandidate
  have hRecords := congrArg Replica.textRecords hCandidate
  simpa [← hMounted] using hRecords.symm

theorem prepareViewChecked_effective_candidate (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .ok (candidate, ops)) :
    effectiveNew candidate.replica.textRecords candidate.replica.mounted =
      effectiveNew staged candidate.replica.mounted := by
  rw [prepareViewChecked_records old next staged hExact hConsistent generation candidate ops h]
  unfold effectiveNew
  apply forest_map_congr
  intro label hLabel
  obtain ⟨id, seg, node⟩ := label
  have heq : ∀ metadata value field, node.input? = some (metadata, value, field) →
      effectiveInputValue (applyValueWrites
        (rebuiltTextRecords old.replica.mounted candidate.replica.mounted staged) ops) id value =
      effectiveInputValue staged id value := by
    intro metadata value field hi
    rw [effectiveInputValue_applyValueWrites]
    exact effectiveInputValue_rebuilt old candidate.replica.mounted staged hExact
      candidate.replica.allocation candidate.replica.validMounted id value
      (List.mem_filterMap.mpr ⟨_, hLabel, by simp [inputLabel?, hi]⟩)
  cases node <;> try rfl
  case element props =>
    cases hc : props.content <;> simp only [effectiveNode, TargetNode.mapInputValue, hc]
    rename_i input
    have hv := heq ⟨props.label, props.enabled, input.error⟩ input.value input.field
      (by simp [TargetNode.input?, hc])
    simp [effectiveNode, TargetNode.mapInputValue, hc, hv]

theorem prepareViewChecked_committed_candidate (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .ok (candidate, ops)) :
    committedNew candidate.replica.textRecords candidate.replica.mounted =
      committedNew staged candidate.replica.mounted := by
  rw [prepareViewChecked_records old next staged hExact hConsistent generation candidate ops h]
  unfold committedNew
  apply forest_map_congr
  intro label hLabel
  obtain ⟨id, seg, node⟩ := label
  have heq : ∀ metadata value field, node.input? = some (metadata, value, field) →
      effectiveInputValue (applyValueWrites
        (rebuiltTextRecords old.replica.mounted candidate.replica.mounted staged) ops) id value =
      effectiveInputValue staged id value := by
    intro metadata value field hi
    rw [effectiveInputValue_applyValueWrites]
    exact effectiveInputValue_rebuilt old candidate.replica.mounted staged hExact
      candidate.replica.allocation candidate.replica.validMounted id value
      (List.mem_filterMap.mpr ⟨_, hLabel, by simp [inputLabel?, hi]⟩)
  cases node <;> try rfl
/-- The semantic host result uses the returned candidate's own text records. -/
theorem prepareViewChecked_exact_candidate_host (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .ok (candidate, ops)) :
    runBatch (hostState old.replica.allocation (observedOld staged old.replica.mounted)) ops =
      .ok (hostState candidate.replica.allocation
        (committedNew candidate.replica.textRecords candidate.replica.mounted)) := by
  rw [prepareViewChecked_committed_candidate old next staged hExact hConsistent generation candidate ops h]
  exact prepareViewChecked_exact_host old next staged hExact hConsistent generation candidate ops h

theorem prepareViewChecked_exact_actual_candidate_host (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (hExact : TextRecordsExact old.replica.mounted staged)
    (hConsistent : TextConsistent old.replica.mounted staged)
    (generation : Nat) (candidate : ConsistentReplica E F) (ops : List Host.Op)
    (h : prepareViewChecked old next staged hExact hConsistent generation = .ok (candidate, ops)) :
    runBatch (hostState old.replica.allocation old.replica.mounted) ops =
      .ok (hostState candidate.replica.allocation
        (committedNew candidate.replica.textRecords candidate.replica.mounted)) := by
  rw [prepareViewChecked_committed_candidate old next staged hExact hConsistent generation candidate ops h]
  exact prepareViewChecked_exact_actual_host old next staged hExact hConsistent generation candidate ops h

end Lakeport.Web.SessionCorrectness
