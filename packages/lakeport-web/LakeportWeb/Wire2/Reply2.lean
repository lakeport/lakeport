import LakeportWeb.Element.Wire
import LakeportWeb.Wire2.Pack
import LakeportWeb.Wire.Epochs
import LakeportDataCodec.Code
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw Lakeport.Signals

inductive NoCommit where
  | denied | noHandler | observationOnly
  deriving Repr, DecidableEq
inductive Outcome where
  | noCommit (cause : NoCommit) | committed | presented | remounting | retired
  deriving Repr, DecidableEq
inductive Phase where
  | idle | awaitAck | awaitRemountAck | retired
  deriving Repr, DecidableEq
inductive Readiness where
  | acceptExternal | drainObserver | halted
  deriving Repr, DecidableEq
inductive Mode where
  | publicOnly | coordinator
  deriving Repr, DecidableEq
structure Summary where
  commitId : UInt32
  count : UInt32
  deriving Repr, DecidableEq
structure Header where
  outcome : Outcome
  epoch : Wire.Request.HostEpoch UInt32
  generation : UInt32
  hostDeliveryCommit : UInt32
  nextTransportSeq : UInt32
  phase : Phase
  releasedThrough : UInt32
  held : Option Summary
  undispatched : Option Summary
  inputConsumed : Bool
  readiness : Readiness
  deriving Repr, DecidableEq

inductive Op where
  | createElement (id : UInt32) (props : ViewApi.ElementProps Unit Unit)
  | setElement (id : UInt32) (props : ViewApi.ElementProps Unit Unit) (policy : ViewApi.ValueWrite)
  | createText (id : UInt32) (value : String)
  | remove (id : UInt32)
  | place (id : UInt32) (parent : Option UInt32) (index : UInt32)
  | setText (id : UInt32) (value : String)
  deriving Repr, DecidableEq
structure Presented where
  commitId : UInt32
  index : UInt32
  bytes : Bytes
  deriving Repr, DecidableEq
inductive Disposition where
  | external | observer | adminConsumed | skipped | rejected | deferred | halted | hostRejected
  deriving Repr, DecidableEq
inductive DomainDiagnostic where
  | denied | counterCap | formRequired | staleEpoch | staleReply | unsupportedSchema | keyReuse | duplicate | missingOwner
  deriving Repr, DecidableEq
inductive DeclarationDiagnostic where
  | deadOwner | unboundOwner | deadTarget | unboundTarget | unknownReaction | unknownCode | targetCode | parameter | capacity | invariant
  deriving Repr, DecidableEq
inductive AbortCategory where
  | domain (reason : DomainDiagnostic) | subscription (reason : DeclarationDiagnostic)
  | rejected | semantic | fuel | schema | invalidView | resource
  deriving Repr, DecidableEq
structure OldLive where
  graphEpoch : UInt32
  moduleEpoch : UInt32
  namespaceId : UInt32
  owner : UInt32
  index : UInt32
  generation : UInt32
  outputCode : DataCode
  deriving Repr, DecidableEq
inductive Subject where
  | none | oldLive (value : OldLive) | tentative (index : UInt32)
  deriving Repr, DecidableEq
structure Diagnostic where
  category : AbortCategory
  step : UInt32
  subject : Subject
  deriving Repr, DecidableEq
inductive LegacyMetadata where
  | accepted | denied | noHandler
  deriving Repr, DecidableEq
inductive Metadata where
  | app (disposition : Disposition) (diagnostic : Option Diagnostic)
  | legacy (value : LegacyMetadata)
  deriving Repr, DecidableEq
structure AppInfo where
  mode : Mode
  descriptor : Bytes
  deriving Repr, DecidableEq
structure Message where
  header : Header
  ops : List Op
  presented : List Presented
  metadata : Option Metadata
  appInfo : Option AppInfo
  deriving Repr, DecidableEq

/-- Mathematical needs precede packing and code byte materialization. -/
def packedWords (length : Nat) : Nat := (length + 3) / 4
def packedRecordSize (fixed length : Nat) : Nat := 16 + 4 * (fixed + packedWords length)
def subjectCodeSize : Subject → Nat
  | .oldLive value => DataCodec.codeSize value.outputCode
  | _ => 0
def metadataCodeSize : Metadata → Nat
  | .app _ (some d) => subjectCodeSize d.subject
  | _ => 0

def boolCode (b : Bool) : UInt32 := if b then 1 else 0
def noCommitCode : NoCommit → UInt32
  | .denied => 0 | .noHandler => 1 | .observationOnly => 2
def outcomeCode : Outcome → UInt32 × UInt32
  | .noCommit cause => (0,noCommitCode cause)
  | .committed => (1,0) | .presented => (2,0) | .remounting => (3,0) | .retired => (4,0)
def phaseCode : Phase → UInt32
  | .idle => 0 | .awaitAck => 1 | .awaitRemountAck => 2 | .retired => 3
def readinessCode : Readiness → UInt32
  | .acceptExternal => 0 | .drainObserver => 1 | .halted => 2
def modeCode : Mode → UInt32
  | .publicOnly => 0 | .coordinator => 1
def summaryNumbers : Option Summary → List UInt32
  | none => [0,0,0] | some value => [1,value.commitId,value.count]
def headerRecord (h : Header) : Record :=
  let (kind,reason) := outcomeCode h.outcome
  ⟨0x2600,[kind,reason,h.epoch.owner,h.epoch.lifetime,h.epoch.reload,
    h.generation,h.hostDeliveryCommit,h.nextTransportSeq,phaseCode h.phase,h.releasedThrough] ++
    summaryNumbers h.held ++ summaryNumbers h.undispatched ++
    [boolCode h.inputConsumed,readinessCode h.readiness],[],none⟩
def optionalCode : Option UInt32 → UInt32 × UInt32
  | none => (0,0) | some x => (1,x)
def errorCode : Option String → UInt32 × String
  | none => (0,"") | some s => (1,s)
/-- Element records use one id word and a canonical structural Term payload.
    See Element/SCHEMA.md. Older decoders must reject these tags. -/
def opRecord : Op → Record
  | .createElement id p => ⟨0x261a,[id],[],some (ElementWire.props p)⟩
  | .setElement id p policy => ⟨0x261b,[id],[],some (.pair (ElementWire.props p) (ElementWire.Structural.putValueWrite policy))⟩
  | .createText id value => ⟨0x2610,[id],[value],none⟩
  | .remove id => ⟨0x2614,[id],[],none⟩
  | .place id parent index =>
      let (present,value) := optionalCode parent
      ⟨0x2615,[id,present,value,index],[],none⟩
  | .setText id value => ⟨0x2616,[id],[value],none⟩

def dispositionCode : Disposition → UInt32
  | .external => 0 | .observer => 1 | .adminConsumed => 2 | .skipped => 3
  | .rejected => 4 | .deferred => 5 | .halted => 6 | .hostRejected => 7
def domainCode : DomainDiagnostic → UInt32
  | .denied => 0 | .counterCap => 1 | .formRequired => 2 | .staleEpoch => 3
  | .staleReply => 4 | .unsupportedSchema => 5 | .keyReuse => 6 | .duplicate => 7 | .missingOwner => 8
def declarationCode : DeclarationDiagnostic → UInt32
  | .deadOwner => 0 | .unboundOwner => 1 | .deadTarget => 2 | .unboundTarget => 3
  | .unknownReaction => 4 | .unknownCode => 5 | .targetCode => 6 | .parameter => 7 | .capacity => 8 | .invariant => 9
def categoryCode : AbortCategory → UInt32 × UInt32
  | .domain r => (0,domainCode r) | .subscription r => (1,declarationCode r)
  | .rejected => (2,0) | .semantic => (3,0) | .fuel => (4,0)
  | .schema => (5,0) | .invalidView => (6,0) | .resource => (7,0)
def legacyCode : LegacyMetadata → UInt32
  | .accepted => 0 | .denied => 1 | .noHandler => 2

/-- Fixed fifteen words, followed by canonical packed code words. -/
def metadataPrefix : Metadata → List UInt32
  | .legacy value => [1,legacyCode value,0,0,0,0,0,0,0,0,0,0,0,0,0]
  | .app disposition diagnostic =>
      let base := [0,dispositionCode disposition]
      match diagnostic with
      | none => base ++ [0,0,0,0,0,0,0,0,0,0,0,0,0]
      | some d =>
          let (category,detail) := categoryCode d.category
          let diagnosticHead := base ++ [1,category,detail,d.step]
          match d.subject with
          | .none => diagnosticHead ++ [0,0,0,0,0,0,0,0,0]
          | .tentative index => diagnosticHead ++ [2,0,0,0,0,0,0,index,0]
          | .oldLive v => diagnosticHead ++ [1,v.graphEpoch,v.moduleEpoch,v.namespaceId,v.owner,v.index,v.generation,0,
              (DataCodec.codeSize v.outputCode).toUInt32]

def subjectBytes : Subject → Bytes
  | .oldLive value => DataCodec.codeInto value.outputCode []
  | _ => []
def metadataBytes : Metadata → Bytes
  | .app _ (some d) => subjectBytes d.subject
  | _ => []

/-- Size only: this does not construct recursive code or packed byte images. -/
def frameSize (message : Message) : Nat :=
  16 + recordSize (headerRecord message.header) +
  (message.ops.map (fun op => recordSize (opRecord op))).sum +
  (message.presented.map (fun image => packedRecordSize 3 image.bytes.length)).sum +
  (match message.metadata with | none => 0 | some m => packedRecordSize 15 (metadataCodeSize m)) +
  (match message.appInfo with | none => 0 | some a => packedRecordSize 2 a.descriptor.length)

inductive Error where
  | pack (reason : Pack.Error) | raw (reason : Wire.Raw.Error) | code (reason : DataCodec.Error)
  | invalidSchema | invalidHeader | invalidOutcome | invalidPhase | invalidReadiness
  | invalidOp | invalidPresented | invalidMetadata | invalidAppInfo | wrongOrder
  deriving Repr, DecidableEq

def presentedRecord (value : Presented) : Except Error Record := do
  let p ← (Pack.encode value.bytes).mapError Error.pack
  pure ⟨0x2620,[value.commitId,value.index,p.byteLength] ++ p.words,[],none⟩
def metadataRecord (value : Metadata) : Except Error Record := do
  let p ← (Pack.encode (metadataBytes value)).mapError Error.pack
  pure ⟨0x2630,metadataPrefix value ++ p.words,[],none⟩
def appInfoRecord (value : AppInfo) : Except Error Record := do
  let p ← (Pack.encode value.descriptor).mapError Error.pack
  pure ⟨0x2640,[modeCode value.mode,p.byteLength] ++ p.words,[],none⟩
def records (message : Message) : Except Error (List Record) := do
  let images ← message.presented.mapM presentedRecord
  let metadata ← match message.metadata with
    | none => pure [] | some value => do pure [← metadataRecord value]
  let appInfo ← match message.appInfo with
    | none => pure [] | some value => do pure [← appInfoRecord value]
  pure ([headerRecord message.header] ++ message.ops.map opRecord ++ images ++ metadata ++ appInfo)

/-- Only the full frame-fitting branch materializes diagnostic code bytes. -/
def encode (message : Message) : Except Error Bytes := do
  if frameSize message > Wire.Raw.maxBytes then .error (.raw .tooLarge) else
  let records ← records message
  (Wire.Raw.encode ⟨3,records⟩).mapError Error.raw
end Lakeport.Web.Wire2.Reply2.Structural
