import LakeportWeb.Session2.Control
import LakeportHost.Element.Target
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

/-- Called only after the Machine Idle gate. Readiness rejection never invokes
    the static producer and returns no staged text records. -/
def prepareInput (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (records : List TextRecord)
    (recordsExact : TextRecordsExact old.machine.replica.replica.mounted records)
    (consistent : TextConsistent old.machine.replica.replica.mounted records)
    (idle : old.machine.phase = .idle) (seq : Nat)
    (input : ProducerNeutral.Input E F Msg) : Preparation spec :=
  match spec.producer.readiness old.machine.domain with
  | .acceptExternal =>
      prepareDecision spec old records recordsExact consistent idle seq .input
        (spec.producer.prepare old.machine.domain input spec.fuel)
  | readiness => .rejected (.refused (spec.unready readiness))

def prepareDrain (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (idle : old.machine.phase = .idle) (seq : Nat) : Preparation spec :=
  match spec.producer.readiness old.machine.domain with
  | .drainObserver => prepareDecision spec old old.machine.replica.replica.textRecords
      old.machine.replica.replica.textExact old.machine.replica.consistent idle seq .drain
      (spec.producer.drain old.machine.domain spec.fuel)
  | .halted => .rejected (.refused (spec.unready .halted))
  | .acceptExternal => .rejected (.refused spec.emptyDrain)

def prepareNamed (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (idle : old.machine.phase = .idle) (seq id : Nat) (bytes : Bytes) : Preparation spec :=
  match spec.producer.readiness old.machine.domain with
  | .acceptExternal =>
      match spec.decodeNamed id bytes with
      | .error error => .rejected (.inbound error)
      | .ok message => prepareInput spec old old.machine.replica.replica.textRecords
          old.machine.replica.replica.textExact old.machine.replica.consistent idle seq (.message message)
  | readiness => .rejected (.refused (spec.unready readiness))

def resolveSerial (mounted : Mounted E F) (serial : Nat) : Option NodeId :=
  (mounted.labels.find? fun label => label.1.serial == serial).map Prod.fst

theorem resolveSerial_live (mounted : Mounted E F) (serial : Nat)
    (id : NodeId) (h : resolveSerial mounted serial = some id) :
    ∃ seg node, (id, seg, node) ∈ mounted.labels ∧ id.serial = serial := by
  unfold resolveSerial at h
  cases hf : mounted.labels.find? (fun label => label.1.serial == serial) with
  | none => simp [hf] at h
  | some label =>
      rcases label with ⟨actual, seg, node⟩
      simp [hf] at h
      subst actual
      exact ⟨seg, node, List.mem_of_find?_eq_some hf,
        of_decide_eq_true (by simpa using List.find?_some hf)⟩

def routedInput : Routed E F → ProducerNeutral.Input E F Msg
  | .press event => .press event
  | .edit field text => .edit field text

/-- Resolve the current identity and subscription before delivering the typed
    payload. Element events cannot manufacture a route or bypass enabled state. -/
def prepareElementCapture (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
    (idle : old.machine.phase = .idle) : Preparation spec :=
  match resolveSerial old.machine.replica.replica.mounted serial with
  | none => .rejected (.transport (.legacy .deadTarget))
  | some nodeId =>
    match Host.Element.admit old.machine.replica.replica.mounted old.machine.epoch
        old.machine.generation old.machine.phase
        ⟨request.epoch.toCore, capturedGen, nodeId, event⟩ with
    | .error reason => .rejected (.transport (.legacy reason))
    | .ok delivery => prepareInput spec old old.machine.replica.replica.textRecords
        old.machine.replica.replica.textExact old.machine.replica.consistent idle
        request.transportSeq (.event delivery.handler delivery.event)

theorem admittedElement_payload (mounted : Mounted E F) (epoch : Lakeport.Epoch)
    (generation : Nat) (phase : Phase) (envelope : Host.Element.Envelope)
    (delivery : Host.Element.Delivery E)
    (done : Host.Element.admit mounted epoch generation phase envelope = .ok delivery) :
    delivery.event = envelope.event := by
  unfold Host.Element.admit at done
  repeat first | split at done | contradiction
  all_goals cases done
  all_goals rfl

/-- Every successful typed preparation retains the actual admitted handler and payload. -/
theorem prepareElementCapture_source (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (serial capturedGen : Nat) (event : ViewApi.ElementEvent)
    (idle : old.machine.phase = .idle) (candidate : Prepared spec)
    (done : prepareElementCapture spec old request serial capturedGen event idle = .prepared candidate) :
    ∃ nodeId delivery,
      resolveSerial old.machine.replica.replica.mounted serial = some nodeId ∧
      Host.Element.admit old.machine.replica.replica.mounted old.machine.epoch old.machine.generation
        old.machine.phase ⟨request.epoch.toCore, capturedGen, nodeId, event⟩ = .ok delivery ∧
      prepareInput spec old old.machine.replica.replica.textRecords
        old.machine.replica.replica.textExact old.machine.replica.consistent idle request.transportSeq
        (.event delivery.handler delivery.event) = .prepared candidate := by
  unfold prepareElementCapture at done
  split at done
  · contradiction
  · rename_i nodeId resolved
    split at done
    · contradiction
    · rename_i delivery admitted
      exact ⟨nodeId, delivery, resolved, admitted, done⟩

/-- The only capture routes come from current mounted admission. Observation-only
    admission calls prepareNoCommit directly, without a producer decision. -/
def prepareCapture (spec : Spec D Msg Meta Ref CE IE E F C) (old : Ready spec)
    (request : Request) (serial capturedGen : Nat) (kind : EventKind) (compSeq : Nat)
    (text : String) (origin : Origin) (idle : old.machine.phase = .idle) : Preparation spec :=
  match resolveSerial old.machine.replica.replica.mounted serial with
  | none =>
      if origin == .resync then
        if kind != .input then .rejected (.transport (.legacy .malformed))
        else if old.machine.generation < capturedGen then .rejected (.transport (.legacy .desync))
        else if capturedGen < old.machine.replica.replica.lastValueWriteGen then
          .rejected (.transport (.legacy .oldValueGeneration))
        else prepareNoCommit spec old old.machine.replica.replica.textRecords
          old.machine.replica.replica.textExact old.machine.replica.consistent idle
          request.transportSeq .observationOnly none false
      else .rejected (.transport (.legacy .deadTarget))
  | some nodeId =>
      let envelope : Protocol.Envelope :=
        ⟨request.epoch.toCore,request.transportSeq,capturedGen,nodeId,kind,compSeq,text,origin⟩
      match done : admitCapture old.machine.replica.replica.mounted old.machine.epoch old.machine.phase
          old.machine.replica.replica.lastValueWriteGen old.machine.generation
          old.machine.replica.replica.textRecords envelope with
      | .error reason => .rejected (.transport (.legacy reason))
      | .ok admitted =>
          let preserved := admitCapture_preserves_text old.machine.replica.replica.mounted
            old.machine.epoch old.machine.phase old.machine.replica.replica.lastValueWriteGen
            old.machine.generation old.machine.replica.replica.textRecords envelope admitted
            old.machine.replica.replica.textExact old.machine.replica.consistent done
          match admitted.route with
          | none => prepareNoCommit spec old admitted.records preserved.1 preserved.2 idle
              request.transportSeq .observationOnly none false
          | some route => prepareInput spec old admitted.records preserved.1 preserved.2 idle
              request.transportSeq (routedInput route)
end Lakeport.Web.Session2
