import LakeportSession.Supervisor.Kernel
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false
structure Profile where
  inputGrant : Grant
  observerGrant : Grant
  maxAckAttempts : Nat
  maxDrainAttempts : Nat
  maxDeliveryAttempts : Nat
  maxCopyAttempts : Nat
  maxDrainChain : Nat
  deriving DecidableEq
-- Retry maxima must be positive. A zero drain-chain limit is an explicit park policy.
def Profile.valid (p : Profile) (grants : List Grant) : Bool :=
  grants.contains p.inputGrant && grants.contains p.observerGrant &&
  0 < p.maxAckAttempts && 0 < p.maxDrainAttempts &&
  0 < p.maxDeliveryAttempts && 0 < p.maxCopyAttempts
inductive RetryStatus where
  | flying | waiting | ready | exhausted
  deriving DecidableEq
inductive RetryKey where
  | ack (binding : Binding) (nonce : Nat) (publication : Publication)
  | drain (binding : Binding) (nonce : Nat)
  | delivery (binding : Binding) (nonce : Nat) (origin : OriginId)
  | copy (binding : Binding) (nonce : Nat) (origin : OriginId)
  deriving DecidableEq
/-- Retained admitted-source data; validity is a future transition invariant. -/
inductive AckSource where
  | hostAck (publication : Publication) (firstAttempt : Token)
  | remounted (remountToken : Token) (publication : Publication) (firstAttempt : Token)
  deriving DecidableEq
structure AckRetry where
  source : AckSource
  publication : Publication
  attempt : Token
  attemptsIssued : Nat
  status : RetryStatus
  deriving DecidableEq
structure DrainRetry where
  attempt : Token
  attemptsIssued : Nat
  status : RetryStatus
  deriving DecidableEq
structure OriginRetry where
  origin : OriginId
  attempt : Token
  attemptsIssued : Nat
  status : RetryStatus
  deriving DecidableEq
structure Retries where
  ack : Option AckRetry := none
  drain : Option DrainRetry := none
  delivery : Option OriginRetry := none
  copy : Option OriginRetry := none
  deriving DecidableEq
inductive RemountFailure where
  | refused | trap | timeout | applyFailed
  deriving DecidableEq
inductive RemountLeg where
  | none | issued | refused | evidenced | failed
  deriving DecidableEq
structure ProfileSnapshot where
  offeredFrom : Binding
  candidate : Candidate
  oldProfile : Profile
  candidateProfile : Profile
  cut : Option Cut := none
  deriving DecidableEq
/-- Proposed serving wrapper, not yet connected to the serving transition.
Raw constructors are not a security boundary. -/
structure State where
  core : Supervisor.State
  profile : Profile
  retries : Retries := {}
  drainsLeft : Nat := 0
  remountLeg : RemountLeg := .none
  profileSnapshot : Option ProfileSnapshot := none
  deriving DecidableEq
inductive CallAuthority where
  | domain (grant : Grant)
  | effectsDenied
  deriving DecidableEq
def controlGrant : Grant := ⟨0,0,0,0,ByteArray.empty,ByteArray.empty,0,0,0⟩
/-- Both authority mode and newly produced effects are checked, not just a zero sentinel.
Already enrolled origins acknowledged by Presented are outside this list. -/
def controlReplyOK (authority : CallAuthority) (grant : Grant) (effects : List Command) : Bool :=
  authority == .effectsDenied && grant.maxCommands == 0 && effects.isEmpty
structure CallView where
  flight : Flight
  authority : CallAuthority
  deriving DecidableEq
inductive External where
  | input (binding : Binding) (bytes : ByteArray)
  | rejected (token : Token)
  | accepted (reply : Accepted)
  | trapped (token : Token) (failure : CallFailure)
  | presentationFailed (publication : Publication)
  | remountPrepared (token : Token) (generation buffer : Nat)
  | hostAck (publication : Publication)
  | presented (token : Token) (commit : PresentationCommitId) (count : Nat) (queueEmpty : Bool)
  | copied (copy : Copy)
  | copyFailed (token : Token)
  | completion (binding : Binding) (origin : OriginId) (principal : Nat) (payload : Payload)
  | observeHost (binding : Binding) (idle transient : Bool)
  | composition (binding : Binding) (node incarnation sequence : Nat) (started : Bool)
  | dispatchUnknown (binding : Binding) (origin : OriginId)
  | remounted (token : Token)
  | remountFailed (token : Token) (failure : RemountFailure)
  | resume (key : RetryKey)
  | typedPlan (bytes : ByteArray)
  | abortCandidate (candidate : Nat)
  | offer (candidate : Candidate) (profile : Profile)
  | loaded (token : Token) (effects : List Command)
  | checkpoint (token : Token) (checkpoint : Checkpoint)
  | validate (token : Token) (receipts : List Receipt) (dispositions : List Disposition)
      (commands : List Command) (buffer : Nat) (claim : RebuildClaim)
  | activationAck (token : Token)
  deriving DecidableEq
inductive Internal where
  | abandonCut (candidate : Nat)
  | revertPending (candidate : Nat)
  | activate (candidate buffer : Nat)
  | cut (candidate : Nat)
  | ack | drain
  | delivery (origin : OriginId)
  | copy (origin : OriginId)
  deriving DecidableEq
inductive Wait where
  | pending | presentation | host | composition | observer | noWork
  | remountReply (token : Token)
  deriving DecidableEq
inductive Park where
  | retryWaiting | retryExhausted | remountRefused | authorityFault | restartNeeded | observerOverrun
  deriving DecidableEq
inductive Selection where
  | run (intent : Internal)
  | wait (reason : Wait)
  | park (reason : Park)
  deriving DecidableEq
inductive Progress where
  | continue | wait (reason : Wait) | park (reason : Park)
  deriving DecidableEq
structure Result where
  state : State
  error : Option Error := none
  directives : List Directive := []
  actions : List Action := []
  progress : Progress
  deriving DecidableEq
-- Future functions: receive : State → External → Result;
-- nextInternal : State → Selection; advance : State → Result.
-- They are not declared as trusted constants or implemented by these signatures.
theorem control_reply_no_effects (a : CallAuthority) (g : Grant) (effects : List Command)
    (h : controlReplyOK a g effects = true) : a = .effectsDenied ∧ g.maxCommands = 0 ∧ effects = [] := by
  simpa [controlReplyOK, and_assoc] using h
end LakeportSession.Supervisor.Driver
