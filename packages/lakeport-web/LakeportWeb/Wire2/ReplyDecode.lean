import LakeportWeb.Wire2.Reply2
namespace Lakeport.Web.Wire2.Reply2.Structural
open Wire.Raw Lakeport.Signals

def boolFromCode : UInt32 → Option Bool
  | 0 => some false | 1 => some true | _ => none

def noCommitFromCode : UInt32 → Option NoCommit
  | 0 => some .denied | 1 => some .noHandler | 2 => some .observationOnly | _ => none

def outcomeFromCode : UInt32 → UInt32 → Option Outcome
  | 0,r => (noCommitFromCode r).map .noCommit
  | 1,0 => some .committed | 2,0 => some .presented
  | 3,0 => some .remounting | 4,0 => some .retired | _,_ => none

def phaseFromCode : UInt32 → Option Phase
  | 0 => some .idle | 1 => some .awaitAck | 2 => some .awaitRemountAck | 3 => some .retired | _ => none

def readinessFromCode : UInt32 → Option Readiness
  | 0 => some .acceptExternal | 1 => some .drainObserver | 2 => some .halted | _ => none

def modeFromCode : UInt32 → Option Mode
  | 0 => some .publicOnly | 1 => some .coordinator | _ => none

def summaryFromCode : UInt32 → UInt32 → UInt32 → Option (Option Summary)
  | 0,0,0 => some none | 1,cid,count => some (some ⟨cid,count⟩) | _,_,_ => none

def optionalFromCode : UInt32 → UInt32 → Option (Option UInt32)
  | 0,0 => some none | 1,value => some (some value) | _,_ => none

def errorFromCode : UInt32 → String → Option (Option String)
  | 0,"" => some none | 1,value => some (some value) | _,_ => none

def parseHeader (r : Record) : Except Error Header :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2600,[o,reason,owner,lifetime,reload,gen,cid,seq,p,released,h,hcid,hcount,u,ucid,ucount,c,ready],[],none => do
      let some outcome := outcomeFromCode o reason | .error .invalidOutcome
      let some phase := phaseFromCode p | .error .invalidPhase
      let some held := summaryFromCode h hcid hcount | .error .invalidHeader
      let some undispatched := summaryFromCode u ucid ucount | .error .invalidHeader
      let some consumed := boolFromCode c | .error .invalidHeader
      let some readiness := readinessFromCode ready | .error .invalidReadiness
      pure ⟨outcome,⟨owner,lifetime,reload⟩,gen,cid,seq,phase,released,held,undispatched,consumed,readiness⟩
  | _,_,_,_ => .error .invalidHeader

def parseOp (r : Record) : Option Op :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2610,[id],[value],none => some (.createText id value)
  | 0x2614,[id],[],none => some (.remove id)
  | 0x2615,[id,present,parent,index],[],none =>
      (optionalFromCode present parent).map (fun p => .place id p index)
  | 0x2616,[id],[value],none => some (.setText id value)
  | 0x261a,[id],[],some t => (ElementWire.Structural.parseProps t).map (.createElement id)
  | 0x261b,[id],[],some (.pair t policy) => .setElement id <$> ElementWire.Structural.parseProps t <*> ElementWire.Structural.getValueWrite policy
  | 0x2611,_,_,_ | 0x2612,_,_,_ | 0x2613,_,_,_
  | 0x2617,_,_,_ | 0x2618,_,_,_ | 0x2619,_,_,_ => none
  | _,_,_,_ => none

def parsePresented (r : Record) : Except Error Presented :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2620,cid::index::length::words,[],none => do
      let bytes ← (Pack.decode ⟨length,words⟩).mapError Error.pack
      pure ⟨cid,index,bytes⟩
  | _,_,_,_ => .error .invalidPresented

def dispositionFromCode : UInt32 → Option Disposition
  | 0 => some .external
  | 1 => some .observer
  | 2 => some .adminConsumed
  | 3 => some .skipped
  | 4 => some .rejected
  | 5 => some .deferred
  | 6 => some .halted
  | 7 => some .hostRejected
  | _ => none

def domainFromCode : UInt32 → Option DomainDiagnostic
  | 0 => some .denied
  | 1 => some .counterCap
  | 2 => some .formRequired
  | 3 => some .staleEpoch
  | 4 => some .staleReply
  | 5 => some .unsupportedSchema
  | 6 => some .keyReuse
  | 7 => some .duplicate
  | 8 => some .missingOwner
  | _ => none

def declarationFromCode : UInt32 → Option DeclarationDiagnostic
  | 0 => some .deadOwner
  | 1 => some .unboundOwner
  | 2 => some .deadTarget
  | 3 => some .unboundTarget
  | 4 => some .unknownReaction
  | 5 => some .unknownCode
  | 6 => some .targetCode
  | 7 => some .parameter
  | 8 => some .capacity
  | 9 => some .invariant
  | _ => none

def legacyFromCode : UInt32 → Option LegacyMetadata
  | 0 => some .accepted
  | 1 => some .denied
  | 2 => some .noHandler
  | _ => none

def categoryFromCode : UInt32 → UInt32 → Option AbortCategory
  | 0,r => (domainFromCode r).map .domain
  | 1,r => (declarationFromCode r).map .subscription
  | 2,0 => some .rejected | 3,0 => some .semantic | 4,0 => some .fuel
  | 5,0 => some .schema | 6,0 => some .invalidView | 7,0 => some .resource | _,_ => none

/-- Mathematical grammar bound derived from actual packed byte input length;
    this is not a measured safe host recursion/stack configuration. -/
def parseDiagnosticCode (bytes : Bytes) : Except Error DataCode := do
  if bytes.length > Wire.Raw.maxBytes then .error (.raw .tooLarge) else
  let (code,tail) ← (DataCodec.readCode bytes.length bytes.length (DataCodec.cursor bytes)).mapError Error.code
  if tail.bytes.isEmpty then pure code else .error (.code .trailingBytes)

def parseMetadata (r : Record) : Except Error Metadata :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2630,1::value::0::0::0::0::0::0::0::0::0::0::0::0::0::[],[],none =>
      match legacyFromCode value with
      | some value => .ok (.legacy value) | none => .error .invalidMetadata
  | 0x2630,0::disp::0::0::0::0::0::0::0::0::0::0::0::0::0::[],[],none =>
      match dispositionFromCode disp with
      | some disposition => .ok (.app disposition none) | none => .error .invalidMetadata
  | 0x2630,0::disp::1::cat::detail::step::subject::graph::mod::ns::owner::index::gen::tentative::length::words,[],none => do
      let some disposition := dispositionFromCode disp | .error .invalidMetadata
      let some category := categoryFromCode cat detail | .error .invalidMetadata
      match subject,graph,mod,ns,owner,index,gen,tentative,length,words with
      | 0,0,0,0,0,0,0,0,0,[] => pure (.app disposition (some ⟨category,step,.none⟩))
      | 2,0,0,0,0,0,0,index,0,[] => pure (.app disposition (some ⟨category,step,.tentative index⟩))
      | 1,graph,mod,ns,owner,index,gen,0,length,words => do
          let bytes ← (Pack.decode ⟨length,words⟩).mapError Error.pack
          let code ← parseDiagnosticCode bytes
          pure (.app disposition (some ⟨category,step,.oldLive ⟨graph,mod,ns,owner,index,gen,code⟩⟩))
      | _,_,_,_,_,_,_,_,_,_ => .error .invalidMetadata
  | _,_,_,_ => .error .invalidMetadata

def parseAppInfo (r : Record) : Except Error AppInfo :=
  match r.tag,r.numbers,r.texts,r.payload with
  | 0x2640,mode::length::words,[],none => do
      let some mode := modeFromCode mode | .error .invalidAppInfo
      let bytes ← (Pack.decode ⟨length,words⟩).mapError Error.pack
      pure ⟨mode,bytes⟩
  | _,_,_,_ => .error .invalidAppInfo

def isOp (r : Record) : Bool := r.tag ≥ 0x2610 && r.tag ≤ 0x261b

def readOps : List Record → Except Error (List Op × List Record)
  | [] => .ok ([],[])
  | r::rest =>
      if isOp r then do
        let some op := parseOp r | .error .invalidOp
        let (ops,tail) ← readOps rest
        pure (op::ops,tail)
      else .ok ([],r::rest)

def readPresented : List Record → Except Error (List Presented × List Record)
  | [] => .ok ([],[])
  | r::rest =>
      if r.tag == 0x2620 then do
        let image ← parsePresented r
        let (images,tail) ← readPresented rest
        pure (image::images,tail)
      else .ok ([],r::rest)

def readMetadata : List Record → Except Error (Option Metadata × List Record)
  | [] => .ok (none,[])
  | r::rest => if r.tag == 0x2630 then do
      let metadata ← parseMetadata r
      pure (some metadata,rest)
    else .ok (none,r::rest)

def readAppInfo : List Record → Except Error (Option AppInfo × List Record)
  | [] => .ok (none,[])
  | r::rest => if r.tag == 0x2640 then do
      let info ← parseAppInfo r
      pure (some info,rest)
    else .ok (none,r::rest)

def decodeFrame (frame : Frame) : Except Error Message := do
  if frame.schemaVersion != 3 then .error .invalidSchema else
  match frame.records with
  | [] => .error .invalidHeader
  | head::tail => do
      let header ← parseHeader head
      let (ops,tail) ← readOps tail
      let (images,tail) ← readPresented tail
      let (metadata,tail) ← readMetadata tail
      let (info,tail) ← readAppInfo tail
      if !tail.isEmpty then .error .wrongOrder else
      pure ⟨header,ops,images,metadata,info⟩

def decode (bytes : Bytes) : Except Error Message := do
  let frame ← (Wire.Raw.decodeCount bytes).mapError Error.raw
  decodeFrame frame
end Lakeport.Web.Wire2.Reply2.Structural

namespace Lakeport.Web.Wire2.Reply2.Structural
/-- Removed control tags refuse for every record shape, including arbitrary payloads. -/
theorem retired_control_tags_refuse (numbers : List UInt32) (texts : List String)
    (payload : Option Lakeport.Signals.Term) :
    parseOp ⟨0x2611,numbers,texts,payload⟩ = none ∧
    parseOp ⟨0x2612,numbers,texts,payload⟩ = none ∧
    parseOp ⟨0x2613,numbers,texts,payload⟩ = none ∧
    parseOp ⟨0x2617,numbers,texts,payload⟩ = none ∧
    parseOp ⟨0x2618,numbers,texts,payload⟩ = none ∧
    parseOp ⟨0x2619,numbers,texts,payload⟩ = none := by
  simp [parseOp]
end Lakeport.Web.Wire2.Reply2.Structural
