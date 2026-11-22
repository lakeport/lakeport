import LakeportHost.Renderer.Admission
import LakeportHost.Renderer.Presentation
import LakeportHost.Renderer.CompleteDiff

namespace Lakeport.Host.Renderer

def TextRecord.ConsistentWith (committed : String) (record : TextRecord) : Prop :=
  record.composing = true → record.diverge.getD committed = record.lastReported

theorem TextRecord.acceptCapture_consistent (record : TextRecord)
    (epoch : Lakeport.Epoch) (committed captured : String) :
    (record.acceptCapture epoch committed captured).ConsistentWith committed := by
  intro _
  simp [TextRecord.acceptCapture]
  split <;> simp_all

theorem TextRecord.startCapture_consistent (record : TextRecord)
    (epoch : Lakeport.Epoch) (committed captured : String) :
    (record.startCapture epoch committed captured).2.ConsistentWith committed := by
  intro _
  exact (start_capture_invariant epoch committed captured record).2

theorem TextRecord.endComposition_not_composing (record : TextRecord)
    (committed captured : String) (epoch : Lakeport.Epoch) :
    (record.endComposition committed captured epoch).composing = false := by
  simp [TextRecord.endComposition]
  split <;> rfl

theorem TextRecord.endComposition_consistent (record : TextRecord)
    (committed captured : String) (epoch : Lakeport.Epoch) :
    (record.endComposition committed captured epoch).ConsistentWith committed := by
  intro hc
  rw [TextRecord.endComposition_not_composing] at hc
  cases hc

theorem TextRecord.rebase_consistent (record : TextRecord)
    (oldCommitted newCommitted : String)
    (h : record.ConsistentWith oldCommitted) :
    (record.rebase oldCommitted newCommitted).ConsistentWith newCommitted := by
  intro hc
  have hOld : record.composing = true := by
    simpa [TextRecord.rebase] using hc
  rw [rebase_preserves_observed_value, rebase_preserves_reported_value]
  exact h hOld

theorem TextRecord.valueWritten_consistent_if_not_composing (record : TextRecord)
    (committed : String) (h : record.composing = false) :
    record.valueWritten.ConsistentWith committed := by
  intro hc
  simp [TextRecord.valueWritten, h] at hc

theorem TextRecord.replace_ids (records : List TextRecord) (id : NodeId)
    (candidate : TextRecord) (h : candidate.nodeId = id) :
    (TextRecord.replace records id candidate).map TextRecord.nodeId =
      records.map TextRecord.nodeId := by
  simp only [TextRecord.replace, List.map_map]
  apply List.map_congr_left
  intro record _
  by_cases heq : record.nodeId = id <;> simp [heq, h]

theorem TextConsistent_replace (mounted : Mounted E F)
    (records : List TextRecord) (id : NodeId) (candidate : TextRecord)
    (committed : String) (hOld : TextConsistent mounted records)
    (hId : candidate.nodeId = id)
    (hBaseline : mountedInputValue? mounted id = some committed)
    (hCandidate : candidate.ConsistentWith committed) :
    TextConsistent mounted (TextRecord.replace records id candidate) := by
  intro record hmem hcomposing
  obtain ⟨original, hOriginal, hEq⟩ := List.mem_map.mp
    (show record ∈ records.map (fun r => if r.nodeId == id then candidate else r) from
      (by simpa [TextRecord.replace] using hmem))
  by_cases hMatch : original.nodeId = id
  · simp [hMatch] at hEq
    cases hEq
    exact ⟨committed, by simpa [hId] using hBaseline, hCandidate hcomposing⟩
  · simp [hMatch] at hEq
    cases hEq
    exact hOld record hOriginal hcomposing

theorem TextRecordsExact_replace (mounted : Mounted E F)
    (records : List TextRecord) (id : NodeId) (candidate : TextRecord)
    (hExact : TextRecordsExact mounted records)
    (hId : candidate.nodeId = id) :
    TextRecordsExact mounted (TextRecord.replace records id candidate) := by
  rw [TextRecordsExact, TextRecord.replace_ids records id candidate hId]
  exact hExact

theorem findMounted_input_inputLabels (mounted : Mounted E F) (id actual : NodeId)
    (seg : Segment) (metadata : InputMetadata) (committed : String) (field : F)
    (node : TargetNode E F) (hi : node.input? = some (metadata, committed, field))
    (h : findMounted? mounted id = some (actual, seg, node)) :
    actual = id ∧ (id, committed) ∈ inputLabels mounted := by
  obtain ⟨hmem, hid⟩ := findMounted?_sound mounted id (actual, seg, node) h
  have hid' : actual = id := hid
  subst actual
  refine ⟨rfl, List.mem_filterMap.mpr ⟨(id, seg, node), hmem, ?_⟩⟩
  simp [inputLabel?, hi]

theorem findMounted_input_baseline (mounted : Mounted E F) (id actual : NodeId)
    (seg : Segment) (metadata : InputMetadata) (committed : String) (field : F)
    (node : TargetNode E F) (hi : node.input? = some (metadata, committed, field))
    (h : findMounted? mounted id = some (actual, seg, node)) :
    mountedInputValue? mounted id = some committed := by
  simp [mountedInputValue?, h, hi]

private theorem findLabel_of_mem_nodup
    (labels : List (NodeId × Segment × TargetNode E F))
    (id : NodeId) (seg : Segment) (node : TargetNode E F)
    (hNodup : (labels.map Prod.fst).Nodup)
    (hMem : (id, seg, node) ∈ labels) :
    labels.find? (fun a => a.1 == id) = some (id, seg, node) := by
  induction labels with
  | nil => simp at hMem
  | cons head tail ih =>
      obtain ⟨hFresh, hTailNodup⟩ := List.nodup_cons.mp hNodup
      rcases List.mem_cons.mp hMem with hHead | hTail
      · subst head
        simp [List.find?_cons]
      · have hNe : head.1 ≠ id := by
          intro heq
          apply hFresh
          have : id ∈ tail.map Prod.fst := List.mem_map.mpr
            ⟨(id, seg, node), hTail, rfl⟩
          simpa [heq] using this
        simpa [List.find?_cons, hNe] using ih hTailNodup hTail

theorem inputLabels_mem_source (mounted : Mounted E F) (id : NodeId)
    (value : String) (hMem : (id, value) ∈ inputLabels mounted) :
    ∃ seg node metadata field,
      (id, seg, node) ∈ mounted.labels ∧ node.input? = some (metadata, value, field) := by
  obtain ⟨⟨actual, seg, node⟩, hLabel, hImage⟩ := List.mem_filterMap.mp hMem
  simp only [inputLabel?, Option.map_eq_some_iff] at hImage
  obtain ⟨⟨metadata, committed, field⟩, hp, he⟩ := hImage
  cases he
  exact ⟨seg, node, metadata, field, hLabel, hp⟩

theorem inputLabels_lookup (allocation : Allocation) (mounted : Mounted E F)
    (hValid : ValidMounted allocation mounted) (id : NodeId) (value : String)
    (hMem : (id, value) ∈ inputLabels mounted) :
    mountedInputValue? mounted id = some value := by
  obtain ⟨seg, node, metadata, field, hLabel, hp⟩ :=
    inputLabels_mem_source mounted id value hMem
  have hFind := findLabel_of_mem_nodup mounted.labels id seg node hValid.2.1 hLabel
  simp [mountedInputValue?, findMounted?, hFind, hp]

theorem mountedInputValue?_source (mounted : Mounted E F) (id : NodeId)
    (value : String) (h : mountedInputValue? mounted id = some value) :
    ∃ seg node metadata field,
      (id, seg, node) ∈ mounted.labels ∧ node.input? = some (metadata, value, field) := by
  cases hf : findMounted? mounted id with
  | none => simp [mountedInputValue?, hf] at h
  | some label =>
      rcases label with ⟨actual, seg, node⟩
      simp only [mountedInputValue?, hf, Option.bind_some, Option.map_eq_some_iff] at h
      obtain ⟨⟨metadata, committed, field⟩, hp, he⟩ := h
      cases he
      obtain ⟨hMem, hId⟩ := findMounted?_sound mounted id (actual, seg, node) hf
      have hid : actual = id := hId
      subst actual
      exact ⟨seg, node, metadata, field, hMem, hp⟩

theorem findText?_mem (records : List TextRecord) (id : NodeId)
    (record : TextRecord) (h : findText? records id = some record) :
    record ∈ records := by
  exact List.mem_of_find?_eq_some h

theorem TextRecord.acceptCapture_nodeId (record : TextRecord)
    (epoch : Lakeport.Epoch) (committed captured : String) :
    (record.acceptCapture epoch committed captured).nodeId = record.nodeId := rfl

theorem TextRecord.startCapture_nodeId (record : TextRecord)
    (epoch : Lakeport.Epoch) (committed captured : String) :
    (record.startCapture epoch committed captured).2.nodeId = record.nodeId := rfl

theorem TextRecord.endComposition_nodeId (record : TextRecord)
    (committed captured : String) (epoch : Lakeport.Epoch) :
    (record.endComposition committed captured epoch).nodeId = record.nodeId := by
  simp [TextRecord.endComposition, TextRecord.acceptCapture]
  split <;> rfl

theorem admittedText_preserves (mounted : Mounted E F)
    (records : List TextRecord) (id : NodeId) (record : TextRecord)
    (candidate : TextRecord) (dispatch : Bool) (field : F) (payload committed : String)
    (hExact : TextRecordsExact mounted records)
    (hConsistent : TextConsistent mounted records)
    (hRecord : findText? records id = some record)
    (hBaseline : mountedInputValue? mounted id = some committed)
    (hCandidateId : candidate.nodeId = id)
    (hCandidateConsistent : candidate.ConsistentWith committed) :
    TextRecordsExact mounted
        (@admittedText F E records id candidate dispatch field payload).records ∧
      TextConsistent mounted
        (@admittedText F E records id candidate dispatch field payload).records := by
  simp only [admittedText]
  exact ⟨TextRecordsExact_replace mounted records id candidate hExact hCandidateId,
    TextConsistent_replace mounted records id candidate committed hConsistent
      hCandidateId hBaseline hCandidateConsistent⟩

theorem admitCurrent_preserves (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (records : List TextRecord) (envelope : Protocol.Envelope)
    (result : Admitted E F) (hExact : TextRecordsExact mounted records)
    (hConsistent : TextConsistent mounted records)
    (h : admitCurrent mounted epoch records envelope = .ok result) :
    TextRecordsExact mounted result.records ∧
      TextConsistent mounted result.records := by
  unfold admitCurrent at h
  split at h <;> try contradiction
  cases hm : findMounted? mounted envelope.nodeId with
  | none =>
      simp [hm] at h
      split at h <;> try contradiction
      cases h
      exact ⟨hExact, hConsistent⟩
  | some a =>
      rcases a with ⟨actual, seg, node⟩
      cases node <;> cases hk : envelope.kind <;>
        simp [hm, hk, admittedText, TargetNode.input?] at h ⊢
      all_goals try (rename_i p; cases hc : p.content <;> simp [TargetNode.input?, hc] at h ⊢)
      all_goals repeat' split at h
      all_goals cases h
      all_goals simp_all
      all_goals
        have hId : ∀ r, findText? records envelope.nodeId = some r →
            r.nodeId = envelope.nodeId := by
          intro r hr
          exact findText?_nodeId records envelope.nodeId r hr
        constructor
        · apply TextRecordsExact_replace
          · exact hExact
          · simp only [TextRecord.acceptCapture_nodeId, TextRecord.startCapture_nodeId,
              TextRecord.endComposition_nodeId]
            apply hId
            assumption
        · apply TextConsistent_replace (committed := ?_)
          · exact hConsistent
          · simp only [TextRecord.acceptCapture_nodeId, TextRecord.startCapture_nodeId,
              TextRecord.endComposition_nodeId]
            apply hId
            assumption
          · simp [mountedInputValue?, hm, TargetNode.input?]
            try (rw [hc]; simp)
            rfl
          · first
            | exact TextRecord.acceptCapture_consistent _ _ _ _
            | exact TextRecord.startCapture_consistent _ _ _ _
            | exact TextRecord.endComposition_consistent _ _ _ _

/-- Every successful exported capture preserves the live inventory and
    composing physical-value invariant; failures stage no state. -/
theorem admitCapture_preserves_text (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (phase : Protocol.Phase) (lastValueWriteGen currentGeneration : Nat)
    (records : List TextRecord) (envelope : Protocol.Envelope)
    (result : Admitted E F) (hExact : TextRecordsExact mounted records)
    (hConsistent : TextConsistent mounted records)
    (h : admitCapture mounted epoch phase lastValueWriteGen currentGeneration
      records envelope = .ok result) :
    TextRecordsExact mounted result.records ∧
      TextConsistent mounted result.records := by
  unfold admitCapture admitIdle at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  exact admitCurrent_preserves mounted epoch records envelope result
    hExact hConsistent h

theorem reconcileTextRecord_consistent (old : Mounted E F)
    (staged : List TextRecord) (id : NodeId) (newValue : String)
    (hOld : TextConsistent old staged) :
    (reconcileTextRecord old staged id newValue).ConsistentWith newValue := by
  unfold reconcileTextRecord
  cases ho : mountedInputValue? old id with
  | none =>
      simp [freshTextRecord, TextRecord.ConsistentWith]
  | some oldValue =>
      cases hr : findText? staged id with
      | none => simp [freshTextRecord, TextRecord.ConsistentWith]
      | some record =>
          have hRecord : record ∈ staged := findText?_mem staged id record hr
          have hSource : record.ConsistentWith oldValue := by
            intro hc
            obtain ⟨committed, hLookup, hEq⟩ := hOld record hRecord hc
            have hid := findText?_nodeId staged id record hr
            rw [hid, ho] at hLookup
            cases Option.some.inj hLookup
            exact hEq
          exact TextRecord.rebase_consistent record oldValue newValue hSource

theorem rebuiltTextRecords_consistent (allocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (hNew : ValidMounted allocation new) (hOld : TextConsistent old staged) :
    TextConsistent new (rebuiltTextRecords old new staged) := by
  intro record hMem hComposing
  obtain ⟨pair, hPair, hEq⟩ := List.mem_map.mp
    (show record ∈ (inputLabels new).map
      (fun entry => reconcileTextRecord old staged entry.1 entry.2) from
      (by simpa [rebuiltTextRecords] using hMem))
  rcases pair with ⟨id, value⟩
  subst record
  have hId := reconcileTextRecord_nodeId old staged id value
  refine ⟨value, ?_, ?_⟩
  · rw [hId]
    exact inputLabels_lookup allocation new hNew id value hPair
  · exact reconcileTextRecord_consistent old staged id value hOld hComposing

theorem hostState_map_propsOf_label (allocation : Allocation) (m : Mounted E F)
    (hValid : ValidMounted allocation m)
    (transform : (NodeId × Segment × TargetNode E F) →
      (NodeId × Segment × TargetNode E F))
    (hShape : SameMountedShape transform)
    (label : NodeId × Segment × TargetNode E F) (hLabel : label ∈ m.labels) :
    (hostState allocation (m.map transform)).forest.propsOf (transform label).1 =
      some (transform label).2.2.props := by
  have hMappedValid := ValidMounted_map_sameShape transform hShape allocation m hValid
  have hHostValid := hostState_valid allocation (m.map transform) hMappedValid
  have hMap : transform label ∈ (m.map transform).labels := by
    simp only [Forest.labels_map]
    exact List.mem_map.mpr ⟨label, hLabel, rfl⟩
  have hErased : ((transform label).1, (transform label).2.2.props) ∈
      (eraseMounted (m.map transform)).labels := by
    simp only [eraseMounted, Forest.labels_map]
    exact List.mem_map.mpr ⟨transform label,
      (by simpa only [Forest.labels_map] using hMap), rfl⟩
  exact HostForest.propsOf_of_mem (eraseMounted (m.map transform))
    (transform label).1 (transform label).2.2.props hHostValid.2.1 hErased

theorem observed_propsOf_input (allocation : Allocation) (m : Mounted E F)
    (hValid : ValidMounted allocation m) (records : List TextRecord)
    (id : NodeId) (seg : Segment) (node : TargetNode E F)
    (hLabel : (id, seg, node) ∈ m.labels) :
    (hostState allocation (observedOld records m)).forest.propsOf id =
      some (node.mapInputValue (observedInputValue records id)).props := by
  exact hostState_map_propsOf_label allocation m hValid
    (observedNode records) (observedNode_sameShape records) (id, seg, node) hLabel

theorem effective_propsOf_input (allocation : Allocation) (m : Mounted E F)
    (hValid : ValidMounted allocation m) (records : List TextRecord)
    (id : NodeId) (seg : Segment) (node : TargetNode E F)
    (hLabel : (id, seg, node) ∈ m.labels) :
    (hostState allocation (effectiveNew records m)).forest.propsOf id =
      some (node.mapInputValue (effectiveInputValue records id)).props := by
  exact hostState_map_propsOf_label allocation m hValid
    (effectiveNode records) (effectiveNode_sameShape records) (id, seg, node) hLabel

theorem composing_rebuilt_source (old new : Mounted E F)
    (staged : List TextRecord) (rebuilt : TextRecord)
    (hConsistent : TextConsistent old staged)
    (hMem : rebuilt ∈ rebuiltTextRecords old new staged)
    (hComposing : rebuilt.composing = true) :
    ∃ id oldValue newValue original,
      rebuilt = reconcileTextRecord old staged id newValue ∧
      (id, newValue) ∈ inputLabels new ∧
      mountedInputValue? old id = some oldValue ∧
      findText? staged id = some original ∧
      original.composing = true ∧
      original.diverge.getD oldValue = original.lastReported := by
  obtain ⟨pair, hPair, hEq⟩ := List.mem_map.mp
    (show rebuilt ∈ (inputLabels new).map
      (fun entry => reconcileTextRecord old staged entry.1 entry.2) from
      (by simpa [rebuiltTextRecords] using hMem))
  rcases pair with ⟨id, newValue⟩
  subst rebuilt
  cases ho : mountedInputValue? old id with
  | none => simp [reconcileTextRecord, ho, freshTextRecord] at hComposing
  | some oldValue =>
      cases hr : findText? staged id with
      | none => simp [reconcileTextRecord, ho, hr, freshTextRecord] at hComposing
      | some original =>
          have hOriginalComposing : original.composing = true := by
            simpa [reconcileTextRecord, ho, hr, TextRecord.rebase] using hComposing
          refine ⟨id, oldValue, newValue, original, rfl, hPair, ho, hr,
            hOriginalComposing, ?_⟩
          obtain ⟨baseline, hLookup, hPhysical⟩ := hConsistent original
            (findText?_mem staged id original hr) hOriginalComposing
          have hId := findText?_nodeId staged id original hr
          rw [hId, ho] at hLookup
          cases Option.some.inj hLookup
          exact hPhysical

theorem observed_input_source (allocation : Allocation) (old : Mounted E F)
    (records : List TextRecord) (hv : ValidMounted allocation old)
    (id : NodeId) (value : String)
    (h : ((hostState allocation (observedOld records old)).forest.propsOf id).bind propsInputValue? = some value) :
    ∃ committed, mountedInputValue? old id = some committed ∧
      observedInputValue records id committed = value := by
  cases hp : (hostState allocation (observedOld records old)).forest.propsOf id with
  | none => simp [hp] at h
  | some props =>
    simp only [hp, Option.bind_some] at h
    have hm := HostForest.mem_of_propsOf_eq_some _ id props hp
    change (id, props) ∈ (eraseMounted (observedOld records old)).labels at hm
    simp only [eraseMounted, observedOld, Forest.labels_map, List.map_map] at hm
    obtain ⟨⟨key, seg, node⟩, hlabel, heq⟩ := List.mem_map.mp hm
    have hid : key = id := congrArg Prod.fst heq
    subst key
    have hnode : (node.mapInputValue (observedInputValue records id)).props = props := congrArg Prod.snd heq
    have hin : node.input?.map (fun input => observedInputValue records id input.2.1) = some value := by
      rw [← propsInputValue_mapInputValue, hnode]
      exact h
    cases hi : node.input? with
    | none => simp [hi] at hin
    | some input =>
      obtain ⟨metadata, committed, field⟩ := input
      refine ⟨committed, inputLabels_lookup allocation old hv id committed ?_, ?_⟩
      · exact List.mem_filterMap.mpr ⟨_, hlabel, by simp [inputLabel?, hi]⟩
      · simpa [hi] using hin

theorem committed_generic_input_effective (allocation : Allocation) (mounted : Mounted E F)
    (records : List TextRecord) (hv : ValidMounted allocation mounted)
    (id : NodeId) (full : ViewApi.ElementProps Unit Unit) (input : ViewApi.ElementInput Unit)
    (h : (hostState allocation (committedNew records mounted)).forest.propsOf id = some (.element full))
    (hi : full.input? = some input) :
    ((hostState allocation (effectiveNew records mounted)).forest.propsOf id).bind propsInputValue? =
      some (effectiveInputValue records id input.value) := by
  have hm := HostForest.mem_of_propsOf_eq_some _ id _ h
  change (id, Props.element full) ∈ (eraseMounted (committedNew records mounted)).labels at hm
  simp only [eraseMounted, committedNew, Forest.labels_map, List.map_map] at hm
  obtain ⟨⟨key, seg, node⟩, hlabel, heq⟩ := List.mem_map.mp hm
  cases node <;> simp [committedNode, effectiveNode, TargetNode.mapInputValue, TargetNode.props] at heq
  rename_i props
  obtain ⟨rfl, rfl⟩ := heq
  have hp := hostState_map_propsOf_label allocation mounted hv (effectiveNode records)
    (effectiveNode_sameShape records) (key, seg, .element props) hlabel
  change (hostState allocation (effectiveNew records mounted)).forest.propsOf key =
    some ((TargetNode.element props).mapInputValue (effectiveInputValue records key)).props at hp
  rw [hp]
  simp only [Option.bind_some, propsInputValue_mapInputValue]
  cases hc : props.content <;> simp [ViewApi.ElementProps.input?, ViewApi.ElementProps.map,
    ViewApi.ElementContent.map, hc] at hi
  cases hi
  simp [TargetNode.input?, hc]

/-- Reconciliation earns the redundant write witness: whenever a kept input
needs a physical write, the effective target is the committed target value. -/
theorem effectiveInputValue_eq_committed_of_different (old : Mounted E F)
    (records : List TextRecord) (hConsistent : TextConsistent old records)
    (id : NodeId) (oldValue newValue : String)
    (hOld : mountedInputValue? old id = some oldValue)
    (hDifferent : observedInputValue records id oldValue ≠ effectiveInputValue records id newValue) :
    effectiveInputValue records id newValue = newValue := by
  cases hr : findText? records id with
  | none => simp [effectiveInputValue, hr]
  | some record =>
    by_cases hc : record.composing = true
    · obtain ⟨committed, hlookup, hphysical⟩ :=
        hConsistent record (findText?_mem records id record hr) hc
      have hid := findText?_nodeId records id record hr
      rw [hid, hOld] at hlookup
      cases Option.some.inj hlookup
      have heq : observedInputValue records id oldValue = effectiveInputValue records id newValue := by
        simp [observedInputValue, effectiveInputValue, hr, hc, hphysical]
      exact False.elim (hDifferent heq)
    · simp [effectiveInputValue, hr, hc]

/-- Every emitted setter writes exactly the reconciled physical target value;
the checked witness is earned from text consistency, including composition. -/
theorem emitted_physical_write_effective (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (records : List TextRecord) (ops : List Op)
    (hOld : ValidMounted oldAllocation old) (hNew : ValidMounted newAllocation new)
    (hConsistent : TextConsistent old records)
    (hc : Compatible (hostState oldAllocation (observedOld records old))
      (hostState newAllocation (effectiveNew records new)))
    (he : emitPresented oldAllocation newAllocation old new records = .ok ops)
    (id : NodeId) (value : String) (hm : (id, value) ∈ ops.flatMap physicalWrites) :
    ((hostState newAllocation (effectiveNew records new)).forest.propsOf id).bind propsInputValue? = some value := by
  rw [Complete.emit_writes _ _ _ _ _ he] at hm
  unfold Complete.expectedWrites at hm
  obtain ⟨⟨key, after⟩, hlabel, hop⟩ := List.mem_flatMap.mp hm
  cases hp : (hostState oldAllocation (observedOld records old)).forest.propsOf key with
  | none => simp [hp] at hop
  | some before =>
    simp only [hp] at hop
    have hvalid := hostState_valid newAllocation (committedNew records new)
      (ValidMounted_map_sameShape (committedNode records) (committedNode_sameShape records)
        newAllocation new hNew)
    have ht := HostForest.propsOf_of_mem _ key after hvalid.2.1 hlabel
    cases before <;> cases after <;> simp only at hop <;> try cases hop
    · rename_i a b
      cases hi : b.input? with
      | none => simp [hi] at hop
      | some input =>
        simp only [hi] at hop
        split at hop
        · cases hop
        · rename_i hdiff
          simp only [List.mem_singleton, Prod.mk.injEq] at hop
          obtain ⟨rfl, rfl⟩ := hop
          have hphysical := committed_generic_input_effective newAllocation new records hNew id b input ht hi
          have hsemantic := compatible_committed oldAllocation newAllocation old new records hNew hc
          have holdContains : (hostState oldAllocation (observedOld records old)).forest.contains id = true := by
            have hm := HostForest.mem_of_propsOf_eq_some _ id _ hp
            have hid : id ∈ (hostState oldAllocation (observedOld records old)).forest.ids :=
              List.mem_map.mpr ⟨_, hm, rfl⟩
            simpa [HostForest.contains] using hid
          have hnewContains : (hostState newAllocation (committedNew records new)).forest.contains id = true := by
            have hid : id ∈ (hostState newAllocation (committedNew records new)).forest.ids :=
              List.mem_map.mpr ⟨_, hlabel, rfl⟩
            simpa [HostForest.contains] using hid
          have hk := (hsemantic.2.2.2.2.2.1 id holdContains hnewContains).2
          simp only [HostForest.kindOf, hp, ht, Option.map_some, Option.some.injEq,
            Host.Props.kind, Kind.element.injEq] at hk
          cases ha : a.content <;> cases hb : b.content <;>
            simp [elementCategory, ViewApi.ElementContent.mountKey, ha, hb] at hk <;>
            simp [ViewApi.ElementProps.input?, hb] at hi
          rename_i ai bi
          have hobs : ((hostState oldAllocation (observedOld records old)).forest.propsOf id).bind propsInputValue? =
              some ai.value := by simp [hp, propsInputValue?, ViewApi.ElementProps.input?, ha]
          obtain ⟨baseline, hlookup, hobserved⟩ := observed_input_source oldAllocation old records hOld id ai.value hobs
          have hd : observedInputValue records id baseline ≠ effectiveInputValue records id input.value := by
            intro heq
            apply hdiff
            apply beq_iff_eq.mpr
            change propsInputValue? (.element a) =
              ((hostState newAllocation (effectiveNew records new)).forest.propsOf id).bind propsInputValue?
            rw [hphysical]
            simp [propsInputValue?, ViewApi.ElementProps.input?, ha, ← hobserved, heq]
          have hw := effectiveInputValue_eq_committed_of_different old records hConsistent id baseline input.value hlookup hd
          simpa [hw] using hphysical

theorem no_physical_write_composing_rebuilt (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (ops : List Host.Op) (rebuilt : TextRecord)
    (hOldValid : ValidMounted oldAllocation old)
    (hNewValid : ValidMounted newAllocation new)
    (hConsistent : TextConsistent old staged)
    (hCompatible : Compatible
      (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new)))
    (hEmit : emitPresented oldAllocation newAllocation old new staged = .ok ops)
    (hMem : rebuilt ∈ rebuiltTextRecords old new staged)
    (hComposing : rebuilt.composing = true) (value : String) :
    (rebuilt.nodeId, value) ∉ ops.flatMap physicalWrites := by
  obtain ⟨id, oldValue, newValue, original, hRebuilt, hNewInput,
    hOldLookup, hRecord, hOriginalComposing, hPhysical⟩ :=
    composing_rebuilt_source old new staged rebuilt hConsistent hMem hComposing
  subst rebuilt
  rw [reconcileTextRecord_nodeId]
  obtain ⟨oldSeg, oldNode, oldMeta, oldField, hOldLabel, hOldInput⟩ :=
    mountedInputValue?_source old id oldValue hOldLookup
  obtain ⟨newSeg, newNode, newMeta, newField, hNewLabel, hNewInput⟩ :=
    inputLabels_mem_source new id newValue hNewInput
  have hOldProps := hostState_map_propsOf_label oldAllocation old hOldValid
    (observedNode staged) (observedNode_sameShape staged) (id, oldSeg, oldNode) hOldLabel
  have hNewProps := hostState_map_propsOf_label newAllocation new hNewValid
    (effectiveNode staged) (effectiveNode_sameShape staged) (id, newSeg, newNode) hNewLabel
  change (hostState oldAllocation (observedOld staged old)).forest.propsOf id =
    some (oldNode.mapInputValue (observedInputValue staged id)).props at hOldProps
  change (hostState newAllocation (effectiveNew staged new)).forest.propsOf id =
    some (newNode.mapInputValue (effectiveInputValue staged id)).props at hNewProps
  have hObserved : observedInputValue staged id oldValue = original.lastReported := by
    simp [observedInputValue, hRecord, hPhysical]
  have hEffective : effectiveInputValue staged id newValue = original.lastReported := by
    simp [effectiveInputValue, hRecord, hOriginalComposing]
  have hOldPhysical : ((hostState oldAllocation (observedOld staged old)).forest.propsOf id).bind
      propsInputValue? = some original.lastReported := by
    rw [hOldProps]
    simpa only [Option.bind_some, observedNode, propsInputValue_mapInputValue, hOldInput,
      Option.map_some, hObserved]
  have hNewPhysical : ((hostState newAllocation (effectiveNew staged new)).forest.propsOf id).bind
      propsInputValue? = some original.lastReported := by
    rw [hNewProps]
    simpa only [Option.bind_some, effectiveNode, propsInputValue_mapInputValue, hNewInput,
      Option.map_some, hEffective]
  rw [Complete.emit_writes _ _ _ _ _ hEmit]
  apply Complete.expectedWrites_no_id _ _ _ _ id (hOldPhysical.trans hNewPhysical.symm)
    (hostState_valid newAllocation (committedNew staged new)
      (ValidMounted_map_sameShape (committedNode staged) (committedNode_sameShape staged)
        newAllocation new hNewValid)).2.1

theorem no_setElement_write_composing_rebuilt_presented (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (ops : List Host.Op) (rebuilt : TextRecord)
    (hOldValid : ValidMounted oldAllocation old)
    (hNewValid : ValidMounted newAllocation new)
    (hConsistent : TextConsistent old staged)
    (hCompatible : Compatible
      (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new)))
    (hEmit : emitPresented oldAllocation newAllocation old new staged = .ok ops)
    (hMem : rebuilt ∈ rebuiltTextRecords old new staged)
    (hComposing : rebuilt.composing = true) (props : ViewApi.ElementProps Unit Unit) (value : String) :
    Op.setElement rebuilt.nodeId props (.write value) ∉ ops := by
  intro hm
  apply no_physical_write_composing_rebuilt oldAllocation newAllocation old new staged ops rebuilt
    hOldValid hNewValid hConsistent hCompatible hEmit hMem hComposing value
  exact List.mem_flatMap.mpr ⟨.setElement rebuilt.nodeId props (.write value), hm, by simp [physicalWrites]⟩

theorem no_physical_mutations_composing_rebuilt (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (ops : List Host.Op) (rebuilt : TextRecord)
    (hOldValid : ValidMounted oldAllocation old)
    (hNewValid : ValidMounted newAllocation new)
    (hConsistent : TextConsistent old staged)
    (hCompatible : Compatible
      (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new)))
    (hEmit : emitPresented oldAllocation newAllocation old new staged = .ok ops)
    (hMem : rebuilt ∈ rebuiltTextRecords old new staged)
    (hComposing : rebuilt.composing = true) (value : String) :
    (rebuilt.nodeId, value) ∉ ops.flatMap physicalMutations := by
  have hwrite := no_physical_write_composing_rebuilt oldAllocation newAllocation old new staged
    ops rebuilt hOldValid hNewValid hConsistent hCompatible hEmit hMem hComposing value
  obtain ⟨id, oldValue, newValue, original, hRebuilt, hNewInput,
    hOldLookup, hRecord, hOriginalComposing, hPhysical⟩ :=
    composing_rebuilt_source old new staged rebuilt hConsistent hMem hComposing
  subst rebuilt
  have hid := reconcileTextRecord_nodeId old staged id newValue
  rw [hid] at hwrite ⊢
  obtain ⟨seg, node, metadata, field, hlabel, _⟩ :=
    mountedInputValue?_source old id oldValue hOldLookup
  have hkeep : (hostState oldAllocation (observedOld staged old)).forest.contains id = true := by
    have hm : id ∈ old.labels.map (fun label => label.1) := List.mem_map.mpr ⟨_, hlabel, rfl⟩
    simpa [HostForest.contains, hostState_ids, observedOld_preserves_ids] using hm
  have hinit := Complete.no_initialization_kept (eraseMounted old)
    (hostState newAllocation (effectiveNew staged new))
    (hostState oldAllocation (observedOld staged old))
    (hostState newAllocation (committedNew staged new)) ops hEmit id hkeep value
  intro hm
  obtain ⟨op, hop, hmutation⟩ := List.mem_flatMap.mp hm
  rcases List.mem_append.mp hmutation with hi | hw
  · exact hinit (List.mem_flatMap.mpr ⟨op, hop, hi⟩)
  · exact hwrite (List.mem_flatMap.mpr ⟨op, hop, hw⟩)

theorem composing_physical_preserved (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (ops : List Host.Op) (rebuilt : TextRecord)
    (hOldValid : ValidMounted oldAllocation old)
    (hNewValid : ValidMounted newAllocation new)
    (hConsistent : TextConsistent old staged)
    (hCompatible : Compatible
      (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new)))
    (hEmit : emitPresented oldAllocation newAllocation old new staged = .ok ops)
    (hMem : rebuilt ∈ rebuiltTextRecords old new staged)
    (hComposing : rebuilt.composing = true) (physical : PhysicalInputs) :
    applyPhysicalWrites physical (physicalTrace ops) rebuilt.nodeId = physical rebuilt.nodeId := by
  apply applyPhysicalWrites_at_unwritten
  intro value
  exact no_physical_mutations_composing_rebuilt oldAllocation newAllocation old new staged
    ops rebuilt hOldValid hNewValid hConsistent hCompatible hEmit hMem hComposing value

def composingIds (records : List TextRecord) : List NodeId :=
  (records.filter (fun r => r.composing)).map TextRecord.nodeId

theorem applyValueWrite_composingIds (records : List TextRecord) (id : NodeId) :
    composingIds (applyValueWrite records id) = composingIds records := by
  unfold composingIds applyValueWrite
  induction records with
  | nil => rfl
  | cons record rest ih =>
      by_cases hId : record.nodeId = id
      · by_cases hComposing : record.composing = true <;>
          simp [List.map_cons, List.filter_cons, hId, hComposing,
            TextRecord.valueWritten] <;> simpa [TextRecord.valueWritten] using ih
      · by_cases hComposing : record.composing = true <;>
          simp [List.map_cons, List.filter_cons, hId, hComposing] <;>
          simpa [TextRecord.valueWritten] using ih

theorem applyValueWrite_consistent (mounted : Mounted E F)
    (records : List TextRecord) (id : NodeId)
    (hOld : TextConsistent mounted records)
    (hNo : id ∉ composingIds records) :
    TextConsistent mounted (applyValueWrite records id) := by
  intro record hMem hComposing
  obtain ⟨original, hOriginal, hEq⟩ := List.mem_map.mp
    (show record ∈ records.map (fun r => if r.nodeId == id then r.valueWritten else r)
      from (by simpa [applyValueWrite] using hMem))
  by_cases hId : original.nodeId = id
  · simp [hId] at hEq
    subst record
    have hOriginalComposing : original.composing = true := by
      simpa [TextRecord.valueWritten] using hComposing
    have hMember : id ∈ composingIds records := by
      unfold composingIds
      apply List.mem_map.mpr
      exact ⟨original, List.mem_filter.mpr ⟨hOriginal, by simpa [hOriginalComposing]⟩,
        hId⟩
    exact (hNo hMember).elim
  · simp [hId] at hEq
    subst record
    exact hOld original hOriginal hComposing

theorem applyElementValueWrite_consistent (mounted : Mounted E F)
    (records : List TextRecord) (id : NodeId) (h : TextConsistent mounted records) :
    TextConsistent mounted (applyElementValueWrite records id) := by
  intro r hr hc
  obtain ⟨original, hm, he⟩ := List.mem_map.mp hr
  split at he
  · rename_i condition
    simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_true] at condition
    subst r
    simp only [TextRecord.valueWritten] at hc
    simp [hc] at condition
  · subst r
    exact h original hm hc

theorem applyElementValueWrite_composingIds (records : List TextRecord) (id : NodeId) :
    composingIds (applyElementValueWrite records id) = composingIds records := by
  induction records with
  | nil => rfl
  | cons r rest ih =>
    by_cases hc : r.composing = true <;> by_cases hi : r.nodeId = id <;>
      simp_all [composingIds, applyElementValueWrite, TextRecord.valueWritten]

theorem applyValueWrites_consistent (mounted : Mounted E F)
    (records : List TextRecord) (ops : List Host.Op)
    (hOld : TextConsistent mounted records)
    (hNo : ∀ id value, (id, value) ∈ ops.flatMap physicalWrites →
      id ∉ composingIds records) :
    TextConsistent mounted (applyValueWrites records ops) := by
  induction ops generalizing records with
  | nil => simpa [applyValueWrites] using hOld
  | cons op rest ih =>
    have htail : ∀ id value, (id, value) ∈ rest.flatMap physicalWrites →
        id ∉ composingIds records := by
      intro id value hm
      exact hNo id value (by simp only [List.flatMap_cons, List.mem_append]; exact Or.inr hm)
    cases op <;> try
      (change TextConsistent mounted (applyValueWrites records rest)
       exact ih records hOld htail)
    case setElement id props policy =>
      cases policy with
      | preserve => exact ih records hOld htail
      | write value =>
        change TextConsistent mounted (applyValueWrites (applyValueWrite records id) rest)
        apply ih _ (applyValueWrite_consistent mounted records id hOld (hNo id value (by simp [physicalWrites])))
        simpa only [applyValueWrite_composingIds] using htail

theorem rebuilt_after_emitted_writes_consistent
    (oldAllocation newAllocation : Allocation) (old new : Mounted E F)
    (staged : List TextRecord) (ops : List Host.Op)
    (hOldValid : ValidMounted oldAllocation old)
    (hNewValid : ValidMounted newAllocation new)
    (hStagedConsistent : TextConsistent old staged)
    (hCompatible : Compatible
      (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new)))
    (hEmit : emitPresented oldAllocation newAllocation old new staged = .ok ops) :
    TextConsistent new (applyValueWrites (rebuiltTextRecords old new staged) ops) := by
  apply applyValueWrites_consistent new (rebuiltTextRecords old new staged) ops
    (rebuiltTextRecords_consistent newAllocation old new staged hNewValid hStagedConsistent)
  intro id value hWrite hId
  obtain ⟨record, hRecord, hEq⟩ := List.mem_map.mp hId
  have hMember : record ∈ rebuiltTextRecords old new staged :=
    (List.mem_filter.mp hRecord).1
  have hComposing : record.composing = true := by
    exact (List.mem_filter.mp hRecord).2
  have hRecordId : record.nodeId = id := hEq
  subst id
  exact no_physical_write_composing_rebuilt oldAllocation newAllocation old new staged
    ops record hOldValid hNewValid hStagedConsistent hCompatible hEmit
    hMember hComposing value hWrite

theorem prepareView_output_consistent (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (candidate : Replica E F)
    (ops : List Host.Op)
    (h : prepareView old next staged stagedExact stagedConsistent generation =
      .ok (candidate, ops)) :
    TextConsistent candidate.mounted candidate.textRecords := by
  unfold prepareView at h
  split at h <;> try simp at h
  split at h <;> try simp at h
  rename_i newMounted newAllocation hReconcile emitted hEmit
  rcases h with ⟨rfl, rfl⟩
  have hNewValid := reconcile_valid_mounted old.allocation old.mounted
    (lowerChecked next) newMounted newAllocation old.validMounted
    (lowerChecked_valid next) hReconcile
  have hCompatible := reconcile_text_compatible staged staged
    old.allocation old.mounted (lowerChecked next) newMounted newAllocation
    old.validMounted (lowerChecked_valid next) hReconcile
  exact rebuilt_after_emitted_writes_consistent old.allocation newAllocation
    old.mounted newMounted staged emitted old.validMounted hNewValid
    stagedConsistent hCompatible hEmit

/-- The installation-facing pure presenter returns the actual proposal with
    its full text invariant proof. It preserves the original HostErr. -/
def prepareViewChecked (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.replica.mounted staged)
    (stagedConsistent : TextConsistent old.replica.mounted staged)
    (generation : Protocol.Generation) :
    Except HostErr (ConsistentReplica E F × List Host.Op) :=
  match h : prepareView old.replica next staged stagedExact stagedConsistent generation with
  | .error error => .error error
  | .ok (candidate, ops) =>
      .ok (⟨candidate, prepareView_output_consistent old.replica next staged
        stagedExact stagedConsistent generation candidate ops h⟩, ops)

theorem remount_seed_not_composing (m : Mounted E F)
    (record : TextRecord)
    (hMem : record ∈ rebuiltTextRecords (.nil : Mounted E F) m []) :
    record.composing = false := by
  obtain ⟨pair, _, hEq⟩ := List.mem_map.mp
    (show record ∈ (inputLabels m).map
      (fun entry => reconcileTextRecord (.nil : Mounted E F) [] entry.1 entry.2) from
      (by simpa [rebuiltTextRecords] using hMem))
  rcases pair with ⟨id, value⟩
  subst record
  simp [reconcileTextRecord, mountedInputValue?, findMounted?, Forest.labels,
    findText?, freshTextRecord]

theorem prepareRemount_output_consistent (old : Replica E F)
    (next : ViewApi.CheckedView E F) (generation : Protocol.Generation)
    (candidate : Replica E F) (ops : List Host.Op)
    (h : prepareRemount old next generation = .ok (candidate, ops)) :
    TextConsistent candidate.mounted candidate.textRecords := by
  unfold prepareRemount at h
  split at h <;> try simp at h
  split at h <;> try simp at h
  rename_i newMounted newAllocation hReconcile emitted hEmit
  rcases h with ⟨rfl, rfl⟩
  have hNewValid := reconcile_valid_mounted old.allocation
    (.nil : Mounted E F) (lowerChecked next) newMounted newAllocation
    (by simpa [ValidMounted, legalMountedChildren, uniqueMountedSegments,
      Forest.labels] using old.validMounted.1)
    (lowerChecked_valid next) hReconcile
  have hSeed := rebuiltTextRecords_consistent newAllocation
    (.nil : Mounted E F) newMounted [] hNewValid
    (by simp [TextConsistent])
  apply applyValueWrites_consistent newMounted _ emitted hSeed
  intro id value _ hId
  obtain ⟨record, hFiltered, hRecordId⟩ := List.mem_map.mp hId
  have hMem := (List.mem_filter.mp hFiltered).1
  have hComposing := (List.mem_filter.mp hFiltered).2
  rw [remount_seed_not_composing newMounted record hMem] at hComposing
  cases hComposing

def prepareRemountChecked (old : ConsistentReplica E F)
    (next : ViewApi.CheckedView E F) (generation : Protocol.Generation) :
    Except HostErr (ConsistentReplica E F × List Host.Op) :=
  match h : prepareRemount old.replica next generation with
  | .error error => .error error
  | .ok (candidate, ops) =>
      .ok (⟨candidate, prepareRemount_output_consistent old.replica next
        generation candidate ops h⟩, ops)

end Lakeport.Host.Renderer
