import LakeportHost.Renderer.Reconcile
import LakeportHost.Renderer.Compatibility
import LakeportHost.Renderer.Text
import LakeportHost.Renderer.Diff
import LakeportHost.Renderer.CompleteDiff
import LakeportHost.Renderer.Routing
import LakeportHost.Protocol

namespace Lakeport.Host.Renderer

def inputLabel? (label : NodeId × Segment × TargetNode E F) :
    Option (NodeId × String) :=
  label.2.2.input?.map (fun input => (label.1, input.2.1))

/-- Input nodes in mounted preorder, with their current committed baselines. -/
def inputLabels (m : Mounted E F) : List (NodeId × String) :=
  m.labels.filterMap inputLabel?

private theorem inputIds_sublist (xs : List (NodeId × Segment × TargetNode E F)) :
    ((xs.filterMap inputLabel?).map Prod.fst).Sublist (xs.map Prod.fst) := by
  induction xs with
  | nil => exact List.Sublist.refl []
  | cons a rest ih =>
      rcases a with ⟨id, seg, node⟩
      cases h : node.input? with
      | none => simpa [inputLabel?, h, List.filterMap] using List.Sublist.cons id ih
      | some input => simpa [inputLabel?, h, List.filterMap] using List.Sublist.cons_cons id ih

theorem inputLabels_ids_nodup (a : Allocation) (m : Mounted E F)
    (h : ValidMounted a m) : ((inputLabels m).map Prod.fst).Nodup := by
  exact (inputIds_sublist m.labels).nodup h.2.1

/-- An exact live input record inventory is part of the replica invariant. -/
def TextRecordsExact (m : Mounted E F) (records : List TextRecord) : Prop :=
  records.map TextRecord.nodeId = (inputLabels m).map Prod.fst

structure Replica (E F : Type) where
  allocation : Allocation
  committed : ViewApi.CheckedView E F
  mounted : Mounted E F
  validMounted : ValidMounted allocation mounted
  projection : mountedTarget mounted = lowerChecked committed
  textRecords : List TextRecord
  textExact : TextRecordsExact mounted textRecords
  lastValueWriteGen : Protocol.Generation

def freshTextRecord (id : NodeId) (value : String) : TextRecord :=
  ⟨id, value, none, false, 0, 0, none⟩

def mountedInputValue? (m : Mounted E F) (id : NodeId) : Option String :=
  (findMounted? m id).bind (fun label => label.2.2.input?.map (fun input => input.2.1))

/-- A composing record must describe the physical value against this same
    mounted input baseline. Inventory equality alone does not imply this. -/
def TextConsistent (m : Mounted E F) (records : List TextRecord) : Prop :=
  ∀ record ∈ records, record.composing = true →
    ∃ committed, mountedInputValue? m record.nodeId = some committed ∧
      record.diverge.getD committed = record.lastReported

/-- Installation requires the additional text invariant. `prepareView` returns
    a structural proposal until its composing-write corollary is discharged. -/
structure ConsistentReplica (E F : Type) where
  replica : Replica E F
  consistent : TextConsistent replica.mounted replica.textRecords

/-- A kept input starts from its accepted physical record, rebased against the
    new committed value. A new input starts with no accepted report stamp. -/
def reconcileTextRecord (old : Mounted E F) (staged : List TextRecord)
    (id : NodeId) (newValue : String) : TextRecord :=
  match mountedInputValue? old id, findText? staged id with
  | some oldValue, some record => record.rebase oldValue newValue
  | _, _ => freshTextRecord id newValue

theorem findText?_nodeId (staged : List TextRecord) (id : NodeId)
    (record : TextRecord) (h : findText? staged id = some record) :
    record.nodeId = id := by
  unfold findText? at h
  exact of_decide_eq_true (by simpa using List.find?_some h)

theorem reconcileTextRecord_nodeId (old : Mounted E F)
    (staged : List TextRecord) (id : NodeId) (newValue : String) :
    (reconcileTextRecord old staged id newValue).nodeId = id := by
  cases ho : mountedInputValue? old id with
  | none =>
      simp [reconcileTextRecord, ho, freshTextRecord]
  | some oldValue =>
      cases hr : findText? staged id with
      | none => simp [reconcileTextRecord, ho, hr, freshTextRecord]
      | some record =>
          simpa [reconcileTextRecord, ho, hr, TextRecord.rebase] using
            findText?_nodeId staged id record hr

theorem reconcileTextRecord_kept_physical (old : Mounted E F)
    (staged : List TextRecord) (id : NodeId) (oldValue newValue : String)
    (record : TextRecord) (hOld : mountedInputValue? old id = some oldValue)
    (hRecord : findText? staged id = some record) :
    (reconcileTextRecord old staged id newValue).diverge.getD newValue =
      record.diverge.getD oldValue := by
  simp [reconcileTextRecord, hOld, hRecord,
    rebase_preserves_observed_value]

theorem reconcileTextRecord_fresh (old : Mounted E F)
    (staged : List TextRecord) (id : NodeId) (newValue : String)
    (hOld : mountedInputValue? old id = none) :
    reconcileTextRecord old staged id newValue = freshTextRecord id newValue := by
  simp [reconcileTextRecord, hOld]

def rebuiltTextRecords (old new : Mounted E F)
    (staged : List TextRecord) : List TextRecord :=
  (inputLabels new).map fun (id, value) =>
    reconcileTextRecord old staged id value

theorem rebuiltTextRecords_exact (old new : Mounted E F)
    (staged : List TextRecord) :
    TextRecordsExact new (rebuiltTextRecords old new staged) := by
  unfold TextRecordsExact rebuiltTextRecords
  rw [List.map_map]
  apply List.map_congr_left
  intro entry _
  rcases entry with ⟨id, value⟩
  exact reconcileTextRecord_nodeId old staged id value

def applyValueWrite (records : List TextRecord) (id : NodeId) :
    List TextRecord :=
  records.map fun r => if r.nodeId == id then r.valueWritten else r

theorem applyValueWrite_ids (records : List TextRecord) (id : NodeId) :
    (applyValueWrite records id).map TextRecord.nodeId =
      records.map TextRecord.nodeId := by
  simp only [applyValueWrite, List.map_map]
  apply List.map_congr_left
  intro r _
  by_cases hr : r.nodeId = id <;> simp [hr, TextRecord.valueWritten]

theorem applyValueWrite_own (r : TextRecord) :
    applyValueWrite [r] r.nodeId = [r.valueWritten] := by
  simp [applyValueWrite]

theorem applyValueWrite_other (r : TextRecord) (id : NodeId)
    (h : r.nodeId ≠ id) : applyValueWrite [r] id = [r] := by
  simp [applyValueWrite, h]

theorem valueWritten_marker_and_report (r : TextRecord) :
    r.valueWritten.writeMarker = r.writeMarker + 1 ∧
      r.valueWritten.lastReported = r.lastReported := by
  simp [TextRecord.valueWritten]

def applyElementValueWrite (records : List TextRecord) (id : NodeId) : List TextRecord :=
  records.map (fun r => if r.nodeId == id && !r.composing then r.valueWritten else r)

theorem applyElementValueWrite_ids (records : List TextRecord) (id : NodeId) :
    (applyElementValueWrite records id).map TextRecord.nodeId = records.map TextRecord.nodeId := by
  simp only [applyElementValueWrite, List.map_map]
  apply List.map_congr_left
  intro r _
  dsimp only [Function.comp_apply]
  split <;> rfl

def applyValueWrites (records : List TextRecord) (ops : List Host.Op) :
    List TextRecord :=
  ops.foldl (fun rs op => (Host.physicalWrites op).foldl
    (fun current write => applyValueWrite current write.1) rs) records

theorem applyValueWrites_ids (records : List TextRecord) (ops : List Host.Op) :
    (applyValueWrites records ops).map TextRecord.nodeId =
      records.map TextRecord.nodeId := by
  induction ops generalizing records with
  | nil => rfl
  | cons op rest ih =>
      cases op <;> try (simpa [applyValueWrites, Host.physicalWrites] using ih records)
      case setElement id p policy =>
        cases policy <;> simp only [applyValueWrites, Host.physicalWrites, List.foldl_cons] <;>
          first | exact ih records | exact (ih _).trans (applyValueWrite_ids records id)

theorem textExact_after_writes (old new : Mounted E F)
    (staged : List TextRecord) (ops : List Host.Op) :
    TextRecordsExact new (applyValueWrites (rebuiltTextRecords old new staged) ops) := by
  rw [TextRecordsExact, applyValueWrites_ids]
  exact rebuiltTextRecords_exact old new staged

theorem textExact_record_live (m : Mounted E F) (records : List TextRecord)
    (h : TextRecordsExact m records) (record : TextRecord)
    (hm : record ∈ records) :
    ∃ value, (record.nodeId, value) ∈ inputLabels m := by
  have hid : record.nodeId ∈ records.map TextRecord.nodeId :=
    List.mem_map.mpr ⟨record, hm, rfl⟩
  rw [TextRecordsExact] at h
  rw [h] at hid
  obtain ⟨pair, hp, heq⟩ := List.mem_map.mp hid
  rcases pair with ⟨id, value⟩
  dsimp at heq
  subst id
  exact ⟨value, hp⟩

theorem textExact_unique (a : Allocation) (m : Mounted E F)
    (records : List TextRecord) (hm : ValidMounted a m)
    (h : TextRecordsExact m records) :
    (records.map TextRecord.nodeId).Nodup := by
  rw [h]
  exact inputLabels_ids_nodup a m hm

def hasValueWrite (ops : List Host.Op) : Bool :=
  ops.any (fun op => !(Host.physicalWrites op).isEmpty)

theorem hasValueWrite_iff (ops : List Host.Op) :
    hasValueWrite ops = true ↔ ops.flatMap Host.physicalWrites ≠ [] := by
  induction ops with
  | nil => simp [hasValueWrite]
  | cons op rest ih =>
    cases op <;> simp_all [hasValueWrite, Host.physicalWrites]
    rename_i id props policy
    cases policy <;> simp_all [hasValueWrite, Host.physicalWrites]

/-- The old side uses staged physical observations; the new side uses the
    committed target and composing-effective text. No result installs itself. -/
def prepareView (old : Replica E F) (next : ViewApi.CheckedView E F)
    (staged : List TextRecord) (_stagedExact : TextRecordsExact old.mounted staged)
    (_stagedConsistent : TextConsistent old.mounted staged)
    (resultingGeneration : Protocol.Generation) :
    Except HostErr (Replica E F × List Host.Op) :=
  match hrec : reconcile old.allocation old.mounted (lowerChecked next) with
  | .error e => .error e
  | .ok (newMounted, newAllocation) =>
      let observed := hostState old.allocation (observedOld staged old.mounted)
      let effective := hostState newAllocation (effectiveNew staged newMounted)
      match hem : emitPresented old.allocation newAllocation old.mounted newMounted staged with
      | .error e => .error e
      | .ok ops =>
          let records := applyValueWrites
            (rebuiltTextRecords old.mounted newMounted staged) ops
          .ok (⟨newAllocation, next, newMounted,
            reconcile_valid_mounted old.allocation old.mounted (lowerChecked next)
              newMounted newAllocation old.validMounted (lowerChecked_valid next) hrec,
            reconcile_target_erasure old.allocation old.mounted (lowerChecked next)
              newMounted newAllocation hrec,
            records, by
              -- The rebuild proof is independent of staged list validity.
              exact textExact_after_writes old.mounted newMounted staged ops,
            if hasValueWrite ops then resultingGeneration else old.lastValueWriteGen⟩, ops)

private theorem validEmpty (a : Allocation) (hcap : a.nextId ≤ a.capacity) :
    ValidMounted a (.nil : Mounted E F) := by
  simp [ValidMounted, hcap, legalMountedChildren, uniqueMountedSegments,
    Forest.labels]

/-- Recovery retains the epoch, frontier and capacity while creating all fresh
    mounted IDs from an empty host forest. It does not publish a reset action. -/
def prepareRemount (old : Replica E F) (next : ViewApi.CheckedView E F)
    (resultingGeneration : Protocol.Generation) :
    Except HostErr (Replica E F × List Host.Op) :=
  match hrec : reconcile old.allocation .nil (lowerChecked next) with
  | .error e => .error e
  | .ok (newMounted, newAllocation) =>
      let seed := rebuiltTextRecords (.nil : Mounted E F) newMounted []
      let empty := hostState old.allocation (.nil : Mounted E F)
      let target := hostState newAllocation (effectiveNew seed newMounted)
      match hem : emit empty target with
      | .error e => .error e
      | .ok ops =>
          let records := applyValueWrites seed ops
          .ok (⟨newAllocation, next, newMounted,
            reconcile_valid_mounted old.allocation .nil (lowerChecked next)
              newMounted newAllocation (validEmpty old.allocation old.validMounted.1)
              (lowerChecked_valid next) hrec,
            reconcile_target_erasure old.allocation .nil (lowerChecked next)
              newMounted newAllocation hrec,
            records, by
              exact textExact_after_writes (.nil : Mounted E F) newMounted [] ops,
            if hasValueWrite ops then resultingGeneration else old.lastValueWriteGen⟩, ops)

theorem prepareView_success_source (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (candidate : Replica E F)
    (ops : List Host.Op)
    (h : prepareView old next staged stagedExact stagedConsistent generation = .ok (candidate, ops)) :
    ∃ m a',
      reconcile old.allocation old.mounted (lowerChecked next) = .ok (m, a') ∧
      emitPresented old.allocation a' old.mounted m staged = .ok ops ∧
      candidate.mounted = m ∧ candidate.allocation = a' ∧
      candidate.committed = next := by
  unfold prepareView at h
  split at h <;> try simp at h
  split at h <;> try simp at h
  rename_i newMounted newAllocation hrec emitted hem
  rcases h with ⟨rfl, rfl⟩
  exact ⟨newMounted, newAllocation, hrec, hem, rfl, rfl, rfl⟩

theorem prepareView_reconcile_error (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (e : HostErr)
    (h : reconcile old.allocation old.mounted (lowerChecked next) = .error e) :
    prepareView old next staged stagedExact stagedConsistent generation = .error e := by
  unfold prepareView
  split <;> simp_all

theorem prepareView_emit_error (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (m : Mounted E F)
    (a' : Allocation) (e : HostErr)
    (hr : reconcile old.allocation old.mounted (lowerChecked next) = .ok (m, a'))
    (he : emitPresented old.allocation a' old.mounted m staged = .error e) :
    prepareView old next staged stagedExact stagedConsistent generation = .error e := by
  unfold prepareView
  split <;> simp_all
  split <;> simp_all

theorem prepareRemount_success_source (old : Replica E F)
    (next : ViewApi.CheckedView E F) (generation : Protocol.Generation)
    (candidate : Replica E F) (ops : List Host.Op)
    (h : prepareRemount old next generation = .ok (candidate, ops)) :
    ∃ m a',
      reconcile old.allocation .nil (lowerChecked next) = .ok (m, a') ∧
      emit (hostState old.allocation (.nil : Mounted E F))
        (hostState a' (effectiveNew
          (rebuiltTextRecords (.nil : Mounted E F) m []) m)) = .ok ops ∧
      candidate.mounted = m ∧ candidate.allocation = a' ∧
      candidate.committed = next := by
  unfold prepareRemount at h
  split at h <;> try simp at h
  split at h <;> try simp at h
  rename_i newMounted newAllocation hrec emitted hem
  rcases h with ⟨rfl, rfl⟩
  exact ⟨newMounted, newAllocation, hrec, hem, rfl, rfl, rfl⟩

theorem prepareRemount_retains_allocation (old : Replica E F)
    (next : ViewApi.CheckedView E F) (generation : Protocol.Generation)
    (candidate : Replica E F) (ops : List Host.Op)
    (h : prepareRemount old next generation = .ok (candidate, ops)) :
    candidate.allocation.epoch = old.allocation.epoch ∧
    candidate.allocation.capacity = old.allocation.capacity ∧
    old.allocation.nextId ≤ candidate.allocation.nextId := by
  obtain ⟨m, a', hr, _, _, ha, _⟩ :=
    prepareRemount_success_source old next generation candidate ops h
  simpa [ha] using reconcile_allocation old.allocation (.nil : Mounted E F)
    (lowerChecked next) m a' hr

theorem prepareRemount_exact_fresh_count (old : Replica E F)
    (next : ViewApi.CheckedView E F) (generation : Protocol.Generation)
    (candidate : Replica E F) (ops : List Host.Op)
    (h : prepareRemount old next generation = .ok (candidate, ops)) :
    candidate.allocation.nextId =
      old.allocation.nextId + (lowerChecked next).labels.length ∧
    freshSerials old.allocation.nextId candidate.mounted =
      List.range' old.allocation.nextId
        (candidate.allocation.nextId - old.allocation.nextId) := by
  obtain ⟨m, a', hr, _, hm, ha, _⟩ :=
    prepareRemount_success_source old next generation candidate ops h
  rw [hm, ha]
  constructor
  · exact reconcile_empty_exact_count old.allocation (lowerChecked next) m a' hr
  · exact reconcile_fresh_range old.allocation (.nil : Mounted E F)
      (lowerChecked next) m a' (by simp [Forest.labels]) hr

theorem prepareView_generation_exact (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (candidate : Replica E F)
    (ops : List Host.Op)
    (h : prepareView old next staged stagedExact stagedConsistent generation = .ok (candidate, ops)) :
    candidate.lastValueWriteGen =
      if hasValueWrite ops then generation else old.lastValueWriteGen := by
  unfold prepareView at h
  split at h <;> try simp at h
  split at h <;> try simp at h
  rcases h with ⟨rfl, rfl⟩
  rfl

theorem prepareView_records_exact (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (candidate : Replica E F)
    (ops : List Host.Op)
    (_h : prepareView old next staged stagedExact stagedConsistent generation = .ok (candidate, ops)) :
    (candidate.textRecords.map TextRecord.nodeId).Nodup ∧
    (∀ record ∈ candidate.textRecords,
      ∃ value, (record.nodeId, value) ∈ inputLabels candidate.mounted) := by
  refine ⟨textExact_unique candidate.allocation candidate.mounted
    candidate.textRecords candidate.validMounted candidate.textExact, ?_⟩
  intro record hrecord
  exact textExact_record_live candidate.mounted candidate.textRecords
    candidate.textExact record hrecord

/-- The text-shaped pair actually sent to `emit` meets Layer B's structural
    compatibility premise. This alone does not claim the open T1 equality. -/
theorem prepareView_compatible (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (candidate : Replica E F)
    (ops : List Host.Op)
    (h : prepareView old next staged stagedExact stagedConsistent generation = .ok (candidate, ops)) :
    Compatible
      (hostState old.allocation (observedOld staged old.mounted))
      (hostState candidate.allocation (effectiveNew staged candidate.mounted)) := by
  obtain ⟨m, a', hr, _, hm, ha, _⟩ :=
    prepareView_success_source old next staged stagedExact stagedConsistent generation candidate ops h
  rw [hm, ha]
  exact reconcile_text_compatible staged staged old.allocation old.mounted
    (lowerChecked next) m a' old.validMounted (lowerChecked_valid next) hr

theorem prepareView_emitted_ops_valid (old : Replica E F)
    (next : ViewApi.CheckedView E F) (staged : List TextRecord)
    (stagedExact : TextRecordsExact old.mounted staged)
    (stagedConsistent : TextConsistent old.mounted staged)
    (generation : Protocol.Generation) (candidate : Replica E F)
    (ops : List Host.Op)
    (h : prepareView old next staged stagedExact stagedConsistent generation = .ok (candidate, ops)) :
    ∃ done,
      runBatch (hostState old.allocation (observedOld staged old.mounted)) ops =
        .ok done ∧ HValid done := by
  obtain ⟨m, a', _, hem, _, _, _⟩ :=
    prepareView_success_source old next staged stagedExact stagedConsistent generation candidate ops h
  have hOld : ValidMounted old.allocation (observedOld staged old.mounted) := by
    exact ValidMounted_map_sameShape (observedNode staged)
      (observedNode_sameShape staged) old.allocation old.mounted old.validMounted
  exact Complete.emit_success_valid (eraseMounted old.mounted) (eraseMounted (effectiveNew staged m))
    (hostState old.allocation (observedOld staged old.mounted))
    (hostState a' (committedNew staged m)) ops
    (hostState_valid old.allocation (observedOld staged old.mounted) hOld) hem

end Lakeport.Host.Renderer
