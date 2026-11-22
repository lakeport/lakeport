import LakeportSession.Supervisor.DriverState
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Closed request data copied by the future bridge. These descriptions do not
prove a physical call, decoder, renderer or effect-denied compartment contract. -/
structure ExportHeader where
  session : SessionId
  cut : Nat
  candidate : Nat
  artifact : Artifact
  byteLimit : Nat
  deriving DecidableEq

inductive RequestArgs where
  | input (bytes : ByteArray) (grant : Grant)
  | observer (grant : Grant)
  | presentationAck (publication : Publication)
  | delivery (origin : OriginId) (payload : Payload) (grant : Grant)
  | checkpointExport (header : ExportHeader)
  | load (candidate : Candidate)
  | rebuild (candidate : Candidate) (checkpoint : Checkpoint) (oldJobsLeft diagnosticByteLimit : Nat)
  | remountPrepare (publication : Publication)
  deriving DecidableEq

structure DirectedRequest where
  token : Token
  authority : CallAuthority
  args : RequestArgs
  deriving DecidableEq

/-- Exact candidate/cut snapshot correlation; no host-chosen replacement data. -/
def requestSnapshot (s : State) : Bool :=
  s.profileSnapshot.any (snapshotMatches s)

def requestArgs (s : State) (f : Flight) : Option RequestArgs :=
  let active := f.token.binding == s.core.binding && !paused s.core
  let candidate := fun r : Reload =>
    requestSnapshot s && r.oldBinding == s.core.binding &&
    r.candidate.instanceId != s.core.binding.instanceId &&
    f.token.binding == {s.core.binding with instanceId := r.candidate.instanceId}
  match f.token.purpose with
  | .input =>
    if active && f.grant == s.profile.inputGrant && f.delivery.isNone then some (.input f.input f.grant) else none
  | .drainObserver =>
    if active && f.grant == s.profile.observerGrant && f.input == ByteArray.empty && f.delivery.isNone then some (.observer f.grant) else none
  | .presentationAck =>
    match s.core.awaiting with
    | some pub => if active && pub.binding == s.core.binding && f.input == ByteArray.empty && f.delivery.isNone then some (.presentationAck pub) else none
    | none => none
  | .delivery =>
    match f.delivery with
    | none => none
    | some id => match completionFor s.core.broker id with
      | none => none
      | some payload =>
        if active && deliveryLive s.core id && f.input == payload.body &&
            s.core.owned.any (fun o => o.origin == id && o.grant == f.grant) then
          some (.delivery id payload f.grant) else none
  | .checkpoint =>
    match s.core.reload with
    | none => none
    | some r => match r.cut with
      | none => none
      | some cut =>
        if active && requestSnapshot s && s.core.phase == .cut && cut.binding == s.core.binding &&
            cut.candidate == r.candidate.id && cut.nonce == f.token.nonce && f.input == ByteArray.empty && f.delivery.isNone then
          some (.checkpointExport ⟨s.core.binding.session,cut.nonce,r.candidate.id,r.candidate.artifact,s.core.checkpointByteLimit⟩)
        else none
  | .load =>
    match s.core.reload with
    | none => none
    | some r => if candidate r && s.core.phase == .offered && f.input == ByteArray.empty && f.delivery.isNone then some (.load r.candidate) else none
  | .rebuild =>
    match s.core.reload with
    | none => none
    | some r => match r.cut,r.checkpoint with
      | some cut,some cp =>
        if candidate r && s.core.phase == .checkpointed && cp.session == s.core.binding.session &&
            cp.cut == cut.nonce && cp.candidate == r.candidate.id && cp.artifact == r.candidate.artifact &&
            cp.bytes.size ≤ s.core.checkpointByteLimit && f.input == cp.bytes && f.delivery.isNone then
          some (.rebuild r.candidate cp s.core.observerJobsLeft s.core.checkpointByteLimit)
        else none
      | _,_ => none
  | .remount =>
    match s.core.awaiting with
    | none => none
    | some pub => if active && !s.core.remountBarrier && pub.binding == s.core.binding &&
        f.input == ByteArray.empty && f.delivery.isNone then some (.remountPrepare pub) else none

/-- A pending activation patch has a rebuild-purpose response Flight but is
not an app rebuild call: requestArgs requires checkpointed, not paused phase.
Controls use the actual zero grant and effectsDenied; no-new-effects reply
admission remains the separately checked controlReplyOK contract. -/
def peekRequest (s : State) (token : Token) : Option DirectedRequest :=
  match s.core.flight with
  | none => none
  | some f =>
    if f.token != token || barredInstance s.core token.binding.instanceId then none
    else
      let authority := authorityFor f
      let admitted := match authority with
        | .domain grant => s.core.grants.contains grant
        | .effectsDenied => f.grant == controlGrant
      if !admitted then none
      else (requestArgs s f).map (fun args => ⟨token,authority,args⟩)

structure PatchKey where
  binding : Binding
  presentation : PresentationCommitId
  generation : Nat
  buffer : Nat
  nonce : Nat
  deriving DecidableEq

inductive PatchReceipt where
  | publication (publication : Publication)
  | activation (token : Token)
  deriving DecidableEq

def publicationKey (pub : Publication) : PatchKey :=
  ⟨pub.binding,pub.presentation,pub.generation,pub.buffer,pub.callNonce⟩

/-- The bridge supplies the exact received directive fields; Lean supplies the
reply kind and complete publication/token correlation. -/
def peekPatch (s : State) (key : PatchKey) : Option PatchReceipt :=
  if key.binding != s.core.binding || barredInstance s.core key.binding.instanceId then none
  else if paused s.core then
    match s.core.flight,s.core.reload with
    | some f,some r =>
      if requestSnapshot s && f.token == ⟨key.binding,key.nonce,.rebuild⟩ &&
          r.patchBuffer == some key.buffer && key.presentation == s.core.presentation && key.generation == s.core.generation then
        some (.activation f.token) else none
    | _,_ => none
  else match s.core.awaiting with
    | some pub => if publicationKey pub == key then some (.publication pub) else none
    | none => none

structure RemountRequest where
  token : Token
  publication : Publication
  origins : List OriginId
  deriving DecidableEq

/-- Fixed host rollback-remount leg, separate from app .remountPrepare. It
carries no new command bytes. Physical remount/presented ownership remains a
named future port contract; timeout does not prove physical termination. -/
def peekRemount (s : State) (token : Token) : Option RemountRequest :=
  if !firstLeg s token then none
  else s.core.awaiting.map (fun pub => ⟨token,pub,pub.origins⟩)

end LakeportSession.Supervisor.Driver
