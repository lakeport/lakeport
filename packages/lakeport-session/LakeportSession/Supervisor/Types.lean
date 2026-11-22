import LakeportSession.Proofs
namespace LakeportSession.Supervisor
structure Binding where
  session : SessionId
  instanceId : Nat
  route : RoutingEpoch
  hostEpoch : Nat
  deriving DecidableEq
inductive Purpose where
  | input | drainObserver | presentationAck | delivery | checkpoint | load | rebuild | remount
  deriving DecidableEq
structure Token where
  binding : Binding
  nonce : Nat
  purpose : Purpose
  deriving DecidableEq
structure Grant where
  principal : Nat
  owner : Nat
  lifetime : Nat
  capability : Nat
  commandSchema : ByteArray
  completionSchema : ByteArray
  maxCommands : Nat
  maxCommandBytes : Nat
  maxCompletionBytes : Nat
  deriving DecidableEq
structure Command where
  payload : Payload
  grant : Grant
  deriving DecidableEq
structure Owned where
  origin : OriginId
  grant : Grant
  deriving DecidableEq
structure Reservation where
  records : Nat := 0
  bytes : Nat := 0
  entries : Nat := 0
  deriving DecidableEq
structure Publication where
  binding : Binding
  appCommit : AppCommitId
  presentation : PresentationCommitId
  buffer : Nat
  generation : Nat
  callNonce : Nat
  origins : List OriginId
  deriving DecidableEq
structure Flight where
  token : Token
  grant : Grant
  reservation : Reservation
  input : ByteArray := ByteArray.empty
  delivery : Option OriginId := none
  deriving DecidableEq
structure Copy where
  token : Token
  origin : OriginId
  payload : Payload
  deriving DecidableEq
structure Watermark where
  table : Nat
  withdrawn : Nat
  deliveries : Nat
  deriving DecidableEq
inductive Phase where
  | serving | offered | loaded | cut | checkpointed | validated | activePendingPatch | sealed
  deriving DecidableEq
structure Artifact where
  identity : ByteArray
  schema : ByteArray
  abi : ByteArray
  deriving DecidableEq
inductive PropertyKind where
  | invariant | migration | activation | presenter
  deriving DecidableEq
structure Receipt where
  kind : PropertyKind
  subject : ByteArray
  artifact : Artifact
  deriving DecidableEq
structure Policy where
  subjects : List (PropertyKind × ByteArray)
  deriving DecidableEq
inductive Disposition where
  | rebind (origin : OriginId) (grant : Grant)
  | orphan (origin : OriginId)
  deriving DecidableEq
def Disposition.origin : Disposition → OriginId
  | .rebind id _ | .orphan id => id
structure Cut where
  nonce : Nat
  binding : Binding
  candidate : Nat
  watermark : Watermark
  openOrigins : List OriginId
  deriving DecidableEq
structure Candidate where
  id : Nat
  instanceId : Nat
  artifact : Artifact
  grants : List Grant
  deriving DecidableEq
structure Checkpoint where
  session : SessionId
  cut : Nat
  candidate : Nat
  artifact : Artifact
  bytes : ByteArray
  deriving DecidableEq
structure ReseedDiagnostic where
  logicalOwner : Nat
  logicalSlot : Nat
  oldBaseline : ByteArray
  newBaseline : ByteArray
  deriving DecidableEq
/-- Port claim, not a proof of reseed correctness or observation equivalence. -/
structure RebuildClaim where
  reseed : Bool := true
  oldJobsLeft : Nat := 0
  newJobsLeft : Nat := 0
  diagnostics : List ReseedDiagnostic := []
  deriving DecidableEq
structure Reload where
  candidate : Candidate
  cut : Option Cut := none
  checkpoint : Option Checkpoint := none
  dispositions : List Disposition := []
  oldBinding : Binding
  oldArtifact : Artifact
  oldGrants : List Grant
  patchBuffer : Option Nat := none
  rebuildClaim : Option RebuildClaim := none
  deriving DecidableEq
structure State where
  binding : Binding
  artifact : Artifact
  grants : List Grant
  broker : Broker
  owned : List Owned := []
  nextNonce : Nat := 0
  flight : Option Flight := none
  copying : Option Copy := none
  awaiting : Option Publication := none
  appCommit : AppCommitId := ⟨0⟩
  presentation : PresentationCommitId := ⟨0⟩
  observerJobsLeft : Nat := 0
  observerQueueEmpty : Bool := false
  hostIdle : Bool := false
  composing : Bool := false
  transient : Bool := false
  usedCandidates : List Nat := []
  usedInstances : List Nat := []
  retiredInstances : List Nat := []
  quarantined : List Nat := []
  phase : Phase := .serving
  reload : Option Reload := none
  activations : List (SessionId × Nat × Nat) := []
  checkpointByteLimit : Nat := 65536
  dispositions : List Disposition := []
  lastRebuildClaim : Option RebuildClaim := none
  remountToken : Option Token := none
  remountBarrier : Bool := false
  remountAttempted : Bool := false
  generation : Nat := 0
  compositionNodes : List ((Nat × Nat) × Nat) := []
  compositionFrontiers : List ((Nat × Nat) × Nat) := []
  policy : Option Policy := none
  deriving DecidableEq
inductive Error where
  | stale | busy | denied | policyUnavailable | restartNeeded | appContractFault | wrongPhase | unsupported
  deriving DecidableEq
inductive Directive where
  | call (token : Token)
  | patch (binding : Binding) (presentation : PresentationCommitId) (generation buffer callNonce : Nat)
  | copyPayload (copy : Copy)
  | dispatchGo (go : Go) (copyNonce : Nat)
  | remount (token : Token) (origins : List OriginId)
  | targetRefused (instanceId : Nat)
  | unknownOutcome (origin : OriginId)
  | retire (instanceId : Nat)
  | quarantine (instanceId : Nat)
  deriving DecidableEq
structure Result where
  state : State
  error : Option Error := none
  directives : List Directive := []
  actions : List Action := []
  deriving DecidableEq
/-- Future conforming port snapshot, not the current renderer schema1 Reply.
Committed schema1 replies contain held count only. Obtaining these closed payloads
requires a bounded token+generation+presentation-bound held snapshot export.
Failure after public app commit is quarantine, not exact-old rollback. -/
structure Accepted where
  token : Token
  appCommit : AppCommitId
  presentation : PresentationCommitId
  buffer : Nat
  commands : List Command
  generation : Nat
  committed : Bool
  needsAck : Bool
  observerQueueEmpty : Bool
  jobsLeft : Nat := 0
  deriving DecidableEq
inductive CallFailure where
  | trap | timeout
  deriving DecidableEq
inductive Message where
  | drainObserver (binding : Binding) (grant : Grant)
  | input (binding : Binding) (bytes : ByteArray) (grant : Grant)
  | rejected (token : Token)
  | accepted (reply : Accepted)
  | trapped (token : Token) (failure : CallFailure := .trap)
  | presentationFailed (publication : Publication)
  | remountPrepared (token : Token) (generation buffer : Nat)
  | hostAck (publication : Publication)
  | presented (token : Token) (commit : PresentationCommitId) (count : Nat) (observerQueueEmpty : Bool)
  | requestCopy (origin : OriginId)
  | copied (copy : Copy)
  | copyFailed (token : Token)
  | completion (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload)
  | requestDelivery (origin : OriginId)
  | delivered (token : Token) (origin : OriginId) (commit : AppCommitId)
  | observeHost (binding : Binding) (idle transient : Bool)
  | composition (binding : Binding) (node incarnation sequence : Nat) (started : Bool)
  | dispatchUnknown (binding : Binding) (origin : OriginId)
  | remounted (token : Token)
  | typedPlan (bytes : ByteArray)
  | abortCandidate (candidate : Nat)
  | offer (candidate : Candidate)
  | loaded (token : Token) (effects : List Command)
  | turnEnd
  | checkpoint (token : Token) (checkpoint : Checkpoint)
  | validate (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
      (rebuildCommands : List Command) (buffer : Nat) (claim : RebuildClaim := {})
  | activate (candidate : Nat) (buffer : Nat)
  | activationAck (token : Token)
  | revert (candidate : Nat)
  deriving DecidableEq
end LakeportSession.Supervisor
