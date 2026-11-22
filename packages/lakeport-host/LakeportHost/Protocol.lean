import LakeportHost.Reference
namespace Lakeport.Host.Protocol
abbrev CommitId := Nat
abbrev Generation := Nat
inductive Phase where
  | idle | awaitAck (generation : Generation) | awaitRemountAck (generation : Generation) | retired
  deriving Repr, DecidableEq
inductive NoCommitCause where
  | denied | noHandler | observationOnly
  deriving Repr, DecidableEq
inductive TransportReason where
  | malformed | epoch | sequence | deadTarget | disabled | wrongKind | oldValueGeneration
  | compositionSequence | busy | desync
  deriving Repr, DecidableEq
inductive Outcome where
  | transportRejected (reason : TransportReason)
  | replyTooLarge
  | noCommit (cause : NoCommitCause)
  | committed (commitId : CommitId)
  | presented (commitId : CommitId)
  | remounting (generation : Generation)
  | retired
  deriving Repr, DecidableEq
structure CommandId where
  commitId : CommitId
  index : Nat
  deriving Repr, DecidableEq
structure UndispatchedSummary where
  commitId : CommitId
  count : Nat
  deriving Repr, DecidableEq
structure Held (Command : Type) where
  commitId : CommitId
  commands : List Command
  deriving Repr
inductive EventKind where
  | click | input | compositionStart | compositionUpdate | compositionEnd
  deriving Repr, DecidableEq
inductive Origin where
  | captured | resync
  deriving Repr, DecidableEq
/-- transportSeq is assigned at send, not capture. -/
structure Envelope where
  epoch : Lakeport.Epoch
  transportSeq : Nat
  capturedGen : Generation
  nodeId : NodeId
  kind : EventKind
  compSeq : Nat
  payload : String
  origin : Origin
  deriving Repr, DecidableEq
structure TextObservation where
  nodeId : NodeId
  lastReportedText : String
  diverge : Option String
  composing : Bool
  compSeq : Nat
  lastValueWriteGen : Generation
  deriving Repr, DecidableEq

inductive SyncStatus where
  | synchronized | desync
  deriving Repr, DecidableEq
/-- Data contract only: its temporal invariants are obligations, not constructor proofs. -/
structure State (D Command : Type) where
  domain : D
  epoch : Lakeport.Epoch
  commitId : CommitId
  generation : Generation
  phase : Phase
  replica : HostTree
  observations : List TextObservation
  held : Option (Held Command)
  releasedThrough : CommitId
  remountAttempted : Bool
  undispatched : Option UndispatchedSummary
  nextTransportSeq : Nat
  sync : SyncStatus
  deriving Repr

/-- Normalization preserves precisely the observed difference from committed text. -/
def recordText (committed captured : String) (o : TextObservation) : TextObservation :=
  {o with
    lastReportedText := captured
    diverge := if captured == committed then none else some captured}

def effectiveValue (committed : String) (observation : TextObservation) : String :=
  if observation.composing then observation.lastReportedText else committed

def observedValue (committed : String) (observation : TextObservation) : String :=
  observation.diverge.getD committed

def needsValueWrite (committed : String) (observation : TextObservation) : Bool :=
  !observation.composing && observedValue committed observation != committed

/-- Stages a complete result, independent of the future transport/reply-copy implementation. -/
def capacityGate (old proposed : S) (commitId : CommitId) (fits : Bool) : S × Outcome :=
  if fits then (proposed, .committed commitId) else (old, .replyTooLarge)

theorem oversize_exact_old (old proposed : S) (commitId : CommitId) :
    capacityGate old proposed commitId false = (old, .replyTooLarge) := rfl

theorem composing_no_value_write (committed : String) (o : TextObservation)
    (h : o.composing = true) : needsValueWrite committed o = false := by
  simp [needsValueWrite, h]

def advanceWatermark (old acknowledged : CommitId) : CommitId := max old acknowledged

theorem watermark_nondecreasing (old acknowledged : CommitId) :
    old ≤ advanceWatermark old acknowledged := Nat.le_max_left _ _
/-- Typed semantic ingress. Generation is exact because subscriptions may change
    without a text write. Payload-kind agreement is carried by ElementEvent. -/
structure ElementEnvelope where
  epoch : Lakeport.Epoch
  generation : Nat
  node : NodeId
  event : ViewApi.ElementEvent

end Lakeport.Host.Protocol
