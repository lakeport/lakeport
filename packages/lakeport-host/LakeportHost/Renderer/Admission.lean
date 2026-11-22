import LakeportHost.Renderer.Routing
import LakeportHost.Renderer.Text
import LakeportHost.Protocol

namespace Lakeport.Host.Renderer

/-- A proposed capture is installed only after the enclosing machine and capacity gates. -/
structure Admitted (E F : Type) where
  route : Option (Routed E F)
  records : List TextRecord
  deriving DecidableEq

def TextRecord.replace (records : List TextRecord) (id : NodeId)
    (candidate : TextRecord) : List TextRecord :=
  records.map (fun r => if r.nodeId == id then candidate else r)

theorem TextRecord.replace_length (records : List TextRecord) (id : NodeId)
    (candidate : TextRecord) :
    (TextRecord.replace records id candidate).length = records.length := by
  simp [TextRecord.replace]

theorem TextRecord.replace_unique (records : List TextRecord) (id : NodeId)
    (candidate : TextRecord) (hunique : (records.map TextRecord.nodeId).Nodup)
    (hid : candidate.nodeId = id) :
    ((TextRecord.replace records id candidate).map TextRecord.nodeId).Nodup := by
  have hids : (TextRecord.replace records id candidate).map TextRecord.nodeId =
      records.map TextRecord.nodeId := by
    simp only [TextRecord.replace, List.map_map]
    apply List.map_congr_left
    intro r _
    by_cases hr : r.nodeId = id
    · simp [hr, hid]
    · simp [hr]
  simpa [hids] using hunique

def admittedText (records : List TextRecord) (id : NodeId)
    (r : TextRecord) (dispatch : Bool) (field : F) (payload : String) :
    Admitted E F :=
  ⟨if dispatch then some (.edit field payload) else none,
    TextRecord.replace records id r⟩

/-- Pure capture admission. Text authority comes from the same live mounted node
    as the typed field route. A missing live record is an invariant failure. -/
def admitCurrent (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (textRecords : List TextRecord) (envelope : Protocol.Envelope) :
    Except Protocol.TransportReason (Admitted E F) :=
  if envelope.origin == .resync && envelope.kind != .input then .error .malformed
  else
    match findMounted? mounted envelope.nodeId with
    | none =>
        if envelope.origin == .resync then .ok ⟨none, textRecords⟩
        else .error .deadTarget
    | some (_, _, node) =>
        if envelope.kind == .click then
          match routeNode node .click envelope.payload with
          | .ok result => .ok ⟨some result, textRecords⟩
          | .error reason => .error reason
        else
          match node.input? with
          | some (metadata, committed, field) =>
              let kind := envelope.kind
              if kind == .click then .error .wrongKind
              else if !metadata.enabled then .error .disabled
              else match findText? textRecords envelope.nodeId with
                | none => .error .desync
                | some record =>
                    if envelope.origin == .resync then
                      if record.composing || envelope.compSeq != record.compSeq then
                        .error .compositionSequence
                      else .ok ⟨none, TextRecord.replace textRecords envelope.nodeId
                        (record.acceptCapture epoch committed envelope.payload)⟩
                    else match kind with
                      | .input =>
                          if envelope.compSeq != record.compSeq then
                            .error .compositionSequence
                          else .ok (admittedText textRecords envelope.nodeId
                            (record.acceptCapture epoch committed envelope.payload)
                            (record.shouldDispatch epoch envelope.payload)
                            field envelope.payload)
                      | .compositionStart =>
                          if record.composing || envelope.compSeq != record.compSeq + 1 then
                            .error .compositionSequence
                          else
                            let (dispatch, accepted) :=
                              record.startCapture epoch committed envelope.payload
                            .ok (admittedText textRecords envelope.nodeId accepted dispatch
                              field envelope.payload)
                      | .compositionUpdate =>
                          if !record.composing || envelope.compSeq != record.compSeq then
                            .error .compositionSequence
                          else .ok (admittedText textRecords envelope.nodeId
                            (record.acceptCapture epoch committed envelope.payload)
                            (record.shouldDispatch epoch envelope.payload)
                            field envelope.payload)
                      | .compositionEnd =>
                          if !record.composing || envelope.compSeq != record.compSeq then
                            .error .compositionSequence
                          else .ok (admittedText textRecords envelope.nodeId
                            (record.endComposition committed envelope.payload epoch)
                            (envelope.payload != record.lastReported)
                            field envelope.payload)
                      | .click => .error .wrongKind
          | none =>
            match routeNode node envelope.kind envelope.payload with
            | .ok result => .ok ⟨some result, textRecords⟩
            | .error reason => .error reason

def admitIdle (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Protocol.Generation)
    (textRecords : List TextRecord) (envelope : Protocol.Envelope) :
    Except Protocol.TransportReason (Admitted E F) :=
  if envelope.epoch = epoch then
    if currentGeneration < envelope.capturedGen then .error .desync
    else if envelope.kind != .click && envelope.capturedGen < lastValueWriteGen then
      .error .oldValueGeneration
    else admitCurrent mounted epoch textRecords envelope
  else .error .epoch

def admitCapture (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (phase : Protocol.Phase) (lastValueWriteGen currentGeneration : Protocol.Generation)
    (textRecords : List TextRecord) (envelope : Protocol.Envelope) :
    Except Protocol.TransportReason (Admitted E F) :=
  if phase = .idle then
    admitIdle mounted epoch lastValueWriteGen currentGeneration textRecords envelope
  else .error .busy

/-- The wrapper is exactly state-free on any rejected admission. -/
theorem admitCapture_rejected_preserves (s : S) (mounted : Mounted E F)
    (epoch : Lakeport.Epoch) (phase : Protocol.Phase)
    (lastValueWriteGen currentGeneration : Protocol.Generation) (records : List TextRecord)
    (envelope : Protocol.Envelope) (reason : Protocol.TransportReason)
    (h : admitCapture mounted epoch phase lastValueWriteGen currentGeneration records envelope =
      .error reason) :
    (s, admitCapture mounted epoch phase lastValueWriteGen currentGeneration records envelope) =
      (s, .error reason) := by simp [h]

theorem admitCapture_busy (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (phase : Protocol.Phase) (lastValueWriteGen currentGeneration : Protocol.Generation)
    (records : List TextRecord) (envelope : Protocol.Envelope)
    (h : phase ≠ .idle) :
    admitCapture mounted epoch phase lastValueWriteGen currentGeneration records envelope =
      .error .busy := by
  simp [admitCapture, h]

theorem admitCapture_epoch (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Protocol.Generation) (records : List TextRecord)
    (envelope : Protocol.Envelope) (h : envelope.epoch ≠ epoch) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .error .epoch := by
  simp [admitCapture, admitIdle, h]

theorem admitCapture_future_generation (mounted : Mounted E F)
    (epoch : Lakeport.Epoch) (lastValueWriteGen currentGeneration : Nat)
    (records : List TextRecord) (envelope : Protocol.Envelope)
    (hepoch : envelope.epoch = epoch)
    (hfuture : currentGeneration < envelope.capturedGen) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .error .desync := by
  simp [admitCapture, admitIdle, hepoch, hfuture]

theorem admitCapture_stale_text_generation (mounted : Mounted E F)
    (epoch : Lakeport.Epoch) (lastValueWriteGen currentGeneration : Nat)
    (records : List TextRecord) (envelope : Protocol.Envelope)
    (hepoch : envelope.epoch = epoch)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (hkind : envelope.kind ≠ .click)
    (hstale : envelope.capturedGen < lastValueWriteGen) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .error .oldValueGeneration := by
  simp [admitCapture, admitIdle, hepoch, Nat.not_lt.mpr hfuture, hkind, hstale]

theorem admitCapture_click (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Protocol.Generation) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment) (props : ViewApi.ElementProps E F)
    (binding : ViewApi.ElementBinding E)
    (hlive : findMounted? mounted envelope.nodeId = some (envelope.nodeId, seg, .element props))
    (hbinding : props.bindings.find? (fun b => b.kind == .click) = some binding)
    (henabled : props.enabled = true)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .click)
    (horigin : envelope.origin = .captured)
    (hfuture : envelope.capturedGen ≤ currentGeneration) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok ⟨some (.press binding.handler), records⟩ := by
  simp [admitCapture, admitIdle, admitCurrent, hepoch, hkind, horigin, hlive,
    routeNode, hbinding, henabled, Nat.not_lt.mpr hfuture]

theorem admitCapture_dead_resync (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Protocol.Generation) (records : List TextRecord)
    (envelope : Protocol.Envelope) (hepoch : envelope.epoch = epoch)
    (horigin : envelope.origin = .resync) (hkind : envelope.kind = .input)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (hdead : findMounted? mounted envelope.nodeId = none) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok ⟨none, records⟩ := by
  simp [admitCapture, admitIdle, admitCurrent, TargetNode.input?, hepoch, horigin, hkind,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hdead] <;> rfl

theorem admitCapture_input (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Protocol.Generation) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment)
    (metadata : Host.InputMetadata) (committed : String) (field : F)
    (node : TargetNode E F) (hinput : node.input? = some (metadata, committed, field))
    (record : TextRecord)
    (hlive : findMounted? mounted envelope.nodeId =
      some (envelope.nodeId, seg, node))
    (hrecord : findText? records envelope.nodeId = some record)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .input)
    (horigin : envelope.origin = .captured)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (henabled : metadata.enabled = true)
    (hseq : envelope.compSeq = record.compSeq) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok (admittedText records envelope.nodeId
        (record.acceptCapture epoch committed envelope.payload)
        (record.shouldDispatch epoch envelope.payload) field envelope.payload) := by
  simp [admitCapture, admitIdle, admitCurrent, hinput, hepoch, hkind, horigin,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hlive, henabled, hrecord,
    hseq] <;> rfl

theorem admitCapture_start (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Nat) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment)
    (metadata : Host.InputMetadata) (committed : String) (field : F)
    (node : TargetNode E F) (hinput : node.input? = some (metadata, committed, field))
    (record : TextRecord)
    (hlive : findMounted? mounted envelope.nodeId =
      some (envelope.nodeId, seg, node))
    (hrecord : findText? records envelope.nodeId = some record)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .compositionStart)
    (horigin : envelope.origin = .captured)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (henabled : metadata.enabled = true)
    (hnot : record.composing = false)
    (hseq : envelope.compSeq = record.compSeq + 1) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok (admittedText records envelope.nodeId
        (record.startCapture epoch committed envelope.payload).2
        (record.startCapture epoch committed envelope.payload).1 field envelope.payload) := by
  simp [admitCapture, admitIdle, admitCurrent, hinput, hepoch, hkind, horigin,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hlive, henabled, hrecord,
    hnot, hseq] <;> rfl

theorem admitCapture_end (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Nat) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment)
    (metadata : Host.InputMetadata) (committed : String) (field : F)
    (node : TargetNode E F) (hinput : node.input? = some (metadata, committed, field))
    (record : TextRecord)
    (hlive : findMounted? mounted envelope.nodeId =
      some (envelope.nodeId, seg, node))
    (hrecord : findText? records envelope.nodeId = some record)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .compositionEnd)
    (horigin : envelope.origin = .captured)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (henabled : metadata.enabled = true)
    (hcomposing : record.composing = true)
    (hseq : envelope.compSeq = record.compSeq) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok (admittedText records envelope.nodeId
        (record.endComposition committed envelope.payload epoch)
        (envelope.payload != record.lastReported) field envelope.payload) := by
  simp [admitCapture, admitIdle, admitCurrent, hinput, hepoch, hkind, horigin,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hlive, henabled, hrecord,
    hcomposing, hseq] <;> rfl

/-- Every admitted domain route is the route on the current mounted node. -/
theorem admitCapture_route_sound (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (phase : Protocol.Phase) (lastValueWriteGen currentGeneration : Nat)
    (records : List TextRecord) (envelope : Protocol.Envelope)
    (result : Admitted E F) (routed : Routed E F)
    (h : admitCapture mounted epoch phase lastValueWriteGen currentGeneration
      records envelope = .ok result)
    (hr : result.route = some routed) :
    route mounted envelope.nodeId envelope.kind envelope.payload = .ok routed := by
  unfold admitCapture admitIdle at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h <;> try contradiction
  unfold admitCurrent at h
  split at h <;> try contradiction
  cases hm : findMounted? mounted envelope.nodeId with
  | none =>
      simp [hm] at h
      split at h <;> simp_all
      cases h
      simp at hr
  | some a =>
      rcases a with ⟨actual, seg, node⟩
      cases node <;> cases hk : envelope.kind <;>
        simp [hm, hk, route, routeNode, admittedText, TargetNode.input?] at h hr ⊢
      all_goals try (rename_i p; cases hc : p.content <;> simp [TargetNode.input?, hc] at h ⊢)
      all_goals
        repeat' split at h
      all_goals cases h
      all_goals simp_all

theorem admitCapture_generic_input (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Protocol.Generation) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment)
    (props : ViewApi.ElementProps E F) (committed : String) (field : F)
    (error : Option String) (placeholder : String) (mode : ViewApi.InputMode)
    (hcontent : props.content = .input { value := committed, field := field, error := error, placeholder := placeholder, mode := mode })
    (record : TextRecord)
    (hlive : findMounted? mounted envelope.nodeId =
      some (envelope.nodeId, seg, .element props))
    (hrecord : findText? records envelope.nodeId = some record)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .input)
    (horigin : envelope.origin = .captured)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (henabled : props.enabled = true)
    (hseq : envelope.compSeq = record.compSeq) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok (admittedText records envelope.nodeId
        (record.acceptCapture epoch committed envelope.payload)
        (record.shouldDispatch epoch envelope.payload) field envelope.payload) := by
  simp [admitCapture, admitIdle, admitCurrent, TargetNode.input?, hcontent, hepoch, hkind, horigin,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hlive, henabled, hrecord,
    hseq] <;> rfl

theorem admitCapture_generic_start (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Nat) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment)
    (props : ViewApi.ElementProps E F) (committed : String) (field : F)
    (error : Option String) (placeholder : String) (mode : ViewApi.InputMode)
    (hcontent : props.content = .input { value := committed, field := field, error := error, placeholder := placeholder, mode := mode })
    (record : TextRecord)
    (hlive : findMounted? mounted envelope.nodeId =
      some (envelope.nodeId, seg, .element props))
    (hrecord : findText? records envelope.nodeId = some record)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .compositionStart)
    (horigin : envelope.origin = .captured)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (henabled : props.enabled = true)
    (hnot : record.composing = false)
    (hseq : envelope.compSeq = record.compSeq + 1) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok (admittedText records envelope.nodeId
        (record.startCapture epoch committed envelope.payload).2
        (record.startCapture epoch committed envelope.payload).1 field envelope.payload) := by
  simp [admitCapture, admitIdle, admitCurrent, TargetNode.input?, hcontent, hepoch, hkind, horigin,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hlive, henabled, hrecord,
    hnot, hseq] <;> rfl

theorem admitCapture_generic_end (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (lastValueWriteGen currentGeneration : Nat) (records : List TextRecord)
    (envelope : Protocol.Envelope) (seg : Segment)
    (props : ViewApi.ElementProps E F) (committed : String) (field : F)
    (error : Option String) (placeholder : String) (mode : ViewApi.InputMode)
    (hcontent : props.content = .input { value := committed, field := field, error := error, placeholder := placeholder, mode := mode })
    (record : TextRecord)
    (hlive : findMounted? mounted envelope.nodeId =
      some (envelope.nodeId, seg, .element props))
    (hrecord : findText? records envelope.nodeId = some record)
    (hepoch : envelope.epoch = epoch) (hkind : envelope.kind = .compositionEnd)
    (horigin : envelope.origin = .captured)
    (hgen : lastValueWriteGen ≤ envelope.capturedGen)
    (hfuture : envelope.capturedGen ≤ currentGeneration)
    (henabled : props.enabled = true)
    (hcomposing : record.composing = true)
    (hseq : envelope.compSeq = record.compSeq) :
    admitCapture mounted epoch .idle lastValueWriteGen currentGeneration records envelope =
      .ok (admittedText records envelope.nodeId
        (record.endComposition committed envelope.payload epoch)
        (envelope.payload != record.lastReported) field envelope.payload) := by
  simp [admitCapture, admitIdle, admitCurrent, TargetNode.input?, hcontent, hepoch, hkind, horigin,
    Nat.not_lt.mpr hgen, Nat.not_lt.mpr hfuture, hlive, henabled, hrecord,
    hcomposing, hseq] <;> rfl


end Lakeport.Host.Renderer
