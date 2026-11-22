import LakeportWeb.Wire2.Request2
import LakeportWeb.Wire2.Reject
import LakeportWeb.Wire2.Snapshot
import LakeportWeb.Session2.Step
import LakeportWeb.Session2.App
import LakeportWeb.Session2.Legacy
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

inductive Error where
  | outOfRange | invalidOutcome | invalidSnapshot | invalidReply
  deriving Repr, DecidableEq

def narrow (value : Nat) : Except Error UInt32 :=
  if value < 2^32 then .ok value.toUInt32 else .error .outOfRange

def epoch (value : Wire.Request.HostEpoch Nat) : Except Error (Wire.Request.HostEpoch UInt32) := do
  let owner ← narrow value.owner
  let lifetime ← narrow value.lifetime
  let reload ← narrow value.reload
  pure ⟨owner,lifetime,reload⟩

def widenPayload : Request2.Payload → Session2.Payload
  | .capture serial gen kind compSeq text origin => .capture serial.toNat gen.toNat kind compSeq.toNat text origin
  | .elementCapture serial gen event => .elementCapture serial.toNat gen.toNat event
  | .ack generation commit => .ack generation.toNat commit.toNat
  | .presentationFailed generation => .presentationFailed generation.toNat
  | .recoverHostInvariant generation => .recoverHostInvariant generation.toNat
  | .named id bytes => .named id.toNat bytes
  | .drain => .drain | .retire => .retire | .initialize => .initialize

def request (value : Request2.Request) : Session2.Request :=
  ⟨value.fields.epoch.map UInt32.toNat,value.fields.transportSeq.toNat,widenPayload value.fields.payload⟩

def noCommit : NoCommitCause → Reply2.Structural.NoCommit
  | .denied => .denied | .noHandler => .noHandler | .observationOnly => .observationOnly

def normalOutcome (outcome : Machine.Outcome) (commit generation : Nat) (phase : Phase) : Prop :=
  match outcome with
  | .noCommit _ => True
  | .committed cid | .presented cid => cid = commit
  | .remounting gen => gen = generation
  | .retired => phase = .retired
  | _ => False

def outcome (value : Machine.Outcome) (commit generation : Nat) (phase : Phase) : Except Error Reply2.Structural.Outcome :=
  match value with
  | .noCommit cause => .ok (.noCommit (noCommit cause))
  | .committed cid => if cid = commit then .ok .committed else .error .invalidOutcome
  | .presented cid => if cid = commit then .ok .presented else .error .invalidOutcome
  | .remounting gen => if gen = generation then .ok .remounting else .error .invalidOutcome
  | .retired => if phase = .retired then .ok .retired else .error .invalidOutcome
  | _ => .error .invalidOutcome

theorem outcome_success_iff (value : Machine.Outcome) (commit generation : Nat) (phase : Phase) :
    (∃ projected, outcome value commit generation phase = .ok projected) ↔
      normalOutcome value commit generation phase := by
  cases value <;> simp [outcome,normalOutcome] <;> split <;> simp_all

def phase : Phase → Reply2.Structural.Phase
  | .idle => .idle | .awaitAck _ => .awaitAck | .awaitRemountAck _ => .awaitRemountAck | .retired => .retired

def readiness : ProducerNeutral.Readiness → Reply2.Structural.Readiness
  | .acceptExternal => .acceptExternal | .drainObserver => .drainObserver | .halted => .halted

def mode : Session2.Mode → Reply2.Structural.Mode
  | .publicOnly => .publicOnly | .coordinator => .coordinator

def summary (cid count : Nat) : Except Error Reply2.Structural.Summary := do
  let cid ← narrow cid
  let count ← narrow count
  pure ⟨cid,count⟩

def header (candidate : Session2.Prepared spec) : Except Error Reply2.Structural.Header := do
  let s := candidate.next.machine
  let outcome ← outcome candidate.outcome s.commitId s.generation s.phase
  let epoch ← epoch (Wire.Request.HostEpoch.ofCore s.epoch)
  let generation ← narrow s.generation
  let cid ← narrow s.commitId
  let seq ← narrow s.nextTransportSeq
  let released ← narrow s.releasedThrough
  let held ← match s.held with
    | none => pure none | some h => do pure (some (← summary h.commitId h.commands.length))
  let undispatched ← match s.undispatched with
    | none => pure none | some h => do pure (some (← summary h.commitId h.count))
  pure ⟨outcome,epoch,generation,cid,seq,phase s.phase,released,held,undispatched,
    candidate.inputConsumed,readiness candidate.readiness⟩

def op : Host.Op → Except Error Reply2.Structural.Op
  | .create id props => do
      let id ← narrow id.serial
      match props with
      | .text value => pure (.createText id value)
      | .element p => pure (.createElement id p)
  | .remove id => do pure (.remove (← narrow id.serial))
  | .place id parent index => do
      let id ← narrow id.serial
      let parent ← parent.mapM (fun id => narrow id.serial)
      let index ← narrow index
      pure (.place id parent index)
  | .setText id value => do pure (.setText (← narrow id.serial) value)
  | .setElement id props policy => do pure (.setElement (← narrow id.serial) props policy)

def presented (value : Session2.CommandImage) : Except Error Reply2.Structural.Presented := do
  let cid ← narrow value.id.commitId
  let index ← narrow value.id.index
  let _ ← narrow value.bytes.length
  pure ⟨cid,index,value.bytes⟩

def oldLive (value : Signals.RawHandle) : Except Error Reply2.Structural.OldLive := do
  let graph ← narrow value.graphEpoch
  let module ← narrow value.moduleEpoch
  let namespaceId ← narrow value.namespaceId
  let owner ← narrow value.owner
  let index ← narrow value.index
  let generation ← narrow value.generation
  let _ ← narrow (DataCodec.codeSize value.outputCode)
  pure ⟨graph,module,namespaceId,owner,index,generation,value.outputCode⟩

def subject : App.SubjectDesc → Except Error Reply2.Structural.Subject
  | .none => .ok .none
  | .oldLive value => do pure (.oldLive (← oldLive value))
  | .tentative index => do pure (.tentative (← narrow index))

def disposition : App.Disposition → Reply2.Structural.Disposition
  | .external => .external
  | .observer => .observer
  | .adminConsumed => .adminConsumed
  | .skipped => .skipped
  | .rejected => .rejected
  | .deferred => .deferred
  | .halted => .halted
  | .hostRejected => .hostRejected

def domainDiagnostic : App.DomainDiagnostic → Reply2.Structural.DomainDiagnostic
  | .denied => .denied
  | .counterCap => .counterCap
  | .formRequired => .formRequired
  | .staleEpoch => .staleEpoch
  | .staleReply => .staleReply
  | .unsupportedSchema => .unsupportedSchema
  | .keyReuse => .keyReuse
  | .duplicate => .duplicate
  | .missingOwner => .missingOwner

def declarationDiagnostic : App.DeclarationDiagnostic → Reply2.Structural.DeclarationDiagnostic
  | .deadOwner => .deadOwner
  | .unboundOwner => .unboundOwner
  | .deadTarget => .deadTarget
  | .unboundTarget => .unboundTarget
  | .unknownReaction => .unknownReaction
  | .unknownCode => .unknownCode
  | .targetCode => .targetCode
  | .parameter => .parameter
  | .capacity => .capacity
  | .invariant => .invariant

def abortCategory : App.AbortCategory → Reply2.Structural.AbortCategory
  | .domain reason => .domain (domainDiagnostic reason)
  | .subscription reason => .subscription (declarationDiagnostic reason)
  | .rejected => .rejected | .semantic => .semantic | .fuel => .fuel
  | .schema => .schema | .invalidView => .invalidView | .resource => .resource

def diagnostic (value : App.ExternalAbort) : Except Error Reply2.Structural.Diagnostic := do
  let step ← narrow value.step
  let subject ← subject value.subject
  pure ⟨abortCategory value.category,step,subject⟩

def appMetadata (value : Producer.AppAdapter.Metadata) : Except Error Reply2.Structural.Metadata := do
  let diagnostic ← value.diagnostic.mapM diagnostic
  pure (.app (disposition value.disposition) diagnostic)

def legacyMetadata : Session2.Legacy.Metadata → Except Error Reply2.Structural.Metadata
  | .accepted => .ok (.legacy .accepted)
  | .denied => .ok (.legacy .denied)
  | .noHandler => .ok (.legacy .noHandler)

/-- Selection is from the decoded request. Public installed initialization
    provenance and mounted descriptor provenance are separate earned laws. -/
def appInfo (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request) :
    Except Error (Option Reply2.Structural.AppInfo) :=
  match request.payload with
  | .initialize => do
      let _ ← narrow spec.descriptor.length
      pure (some ⟨mode spec.mode,spec.descriptor⟩)
  | _ => pure none

def replyFields (metadata : Meta → Except Error Reply2.Structural.Metadata)
    (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (request : Session2.Request)
    (candidate : Session2.Prepared spec) : Except Error Reply2.Structural.Message := do
  let header ← header candidate
  let ops ← candidate.ops.mapM op
  let images ← candidate.presented.mapM presented
  let metadata ← candidate.app.mapM metadata
  let info ← appInfo spec request
  pure ⟨header,ops,images,metadata,info⟩

def snapshot (value : Session2.Snapshot) : Except Error Snapshot.Message := do
  let b := value.binding
  if b.count ≠ value.images.length then .error .invalidSnapshot else
  if b.imageBytes ≠ Snapshot.byteTotal value.images then .error .invalidSnapshot else
  let epoch ← epoch b.hostEpoch
  let seq ← narrow b.requestSeq
  let generation ← narrow b.generation
  let commit ← narrow b.presentationCommit
  let appCommit ← narrow b.appCommit.value
  let count ← narrow b.count
  let imageBytes ← narrow b.imageBytes
  let images ← value.images.mapM (fun bytes => do
    let _ ← narrow bytes.length
    pure bytes)
  pure ⟨⟨epoch,seq,generation,commit,appCommit,count,imageBytes⟩,images⟩

def snapshotOptional (candidate : Session2.Prepared spec) : Except Error (Option Snapshot.Message) :=
  candidate.snapshot.mapM snapshot

/-- Modeled projection failure uses the existing encoder verdict/fault path. -/
def projectionFault (spec : Session2.Spec D Msg Meta Ref CE IE E F C) (prior : Session2.State spec)
    (candidate : Session2.Prepared spec) : Session2.Delivery spec :=
  Session2.deliver spec prior (.prepared candidate) .fault

theorem projectionFault_exact (spec : Session2.Spec D Msg Meta Ref CE IE E F C)
    (prior : Session2.State spec) (candidate : Session2.Prepared spec) :
    projectionFault spec prior candidate = .internalFault prior .modeledEncoder := rfl
end Lakeport.Web.Wire2.Model
namespace Lakeport.Web.Wire2.Model

theorem widenPayload_valid (payload : Request2.Payload) :
    (widenPayload payload).valid = payload.valid := by
  cases payload with
  | capture serial gen kind compSeq text origin =>
    simp only [widenPayload,Session2.Payload.valid,Request2.Payload.valid]
    have zero : (compSeq.toNat == 0) = (compSeq == 0) := by rfl
    rw [zero]
  | _ => rfl

theorem request_valid (value : Request2.Request) : (request value).payload.valid = true := by
  exact (widenPayload_valid value.fields.payload).trans value.valid
end Lakeport.Web.Wire2.Model
