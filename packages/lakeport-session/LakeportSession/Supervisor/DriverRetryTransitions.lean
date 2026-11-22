import LakeportSession.Supervisor.DriverRetryRecordEvents
namespace LakeportSession.Supervisor.Driver
set_option autoImplicit false

/-- Exact guard from the actual class-specific negative-result handler. -/
def managedRejectionGuard (s : State) (kind : ManagedRetryClass) (token : Token) : Bool :=
  match kind with
  | .observer | .delivery =>
    let result := publish s (Supervisor.prepare s.core (.rejected token))
    result.error.isSome || result.state.core.binding != s.core.binding || barredInstance result.state.core result.state.core.binding.instanceId
  | .copy => (publish s (Supervisor.prepare s.core (.copyFailed token))).error.isSome

def ManagedRejectionSite (kind : ManagedRetryClass) (token : Token) (event : Event) : Prop :=
  match kind with
  | .observer | .delivery => event = .external (.rejected token)
  | .copy => event = .external (.copyFailed token)

def managedRejectedRecord (s : State) (kind : ManagedRetryClass) (previous : ManagedRetryRecord) : ManagedRetryRecord :=
  {previous with status := afterRejection previous.attemptsIssued (managedRetryLimit s.profile kind)}

def ManagedRejected (s : State) (kind : ManagedRetryClass) (token : Token) (retry : ManagedRetryRecord) : Prop :=
  ∃ previous, managedRetry s kind = some previous ∧ previous.status = .flying ∧ previous.attempt = token ∧
    retry = managedRejectedRecord s kind previous ∧ managedRejectionGuard s kind token = false

def ManagedResumed (s : State) (kind : ManagedRetryClass) (key : RetryKey) (retry : ManagedRetryRecord) : Prop :=
  ∃ previous, managedRetry s kind = some previous ∧ previous.status = .waiting ∧ managedRetryKey kind previous = some key ∧
    key ∈ pendingRetryKeys s ∧ retry = {previous with status := .ready}

/-- Actual first issue/reissue evidence, including full fresh token, actual
class-specific directive, and successful returned coordinator result. -/
def ManagedIssueEvidence (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord) : Prop :=
  ManagedIssueSite kind retry event ∧ retry.attempt = managedMintToken s.core kind ∧
    ManagedIssuedDirective kind retry (eventStep s event).directives ∧ (eventStep s event).error = none ∧
    (eventStep s event).state.core.nextNonce = s.core.nextNonce + 1

def ManagedBorn (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord) : Prop :=
  managedRetry s kind = none ∧ retry.attemptsIssued = 1 ∧ retry.status = .flying ∧ ManagedIssueEvidence s kind event retry

def ManagedReissued (s : State) (kind : ManagedRetryClass) (event : Event) (retry : ManagedRetryRecord) : Prop :=
  ∃ previous key, managedRetry s kind = some previous ∧ previous.status = .ready ∧
    previous.attemptsIssued < managedRetryLimit s.profile kind ∧ managedRetryKey kind previous = some key ∧ keyLive s key = true ∧
    retry = {previous with attempt := managedMintToken s.core kind,attemptsIssued := previous.attemptsIssued + 1,status := .flying} ∧
    ManagedIssueEvidence s kind event retry
end LakeportSession.Supervisor.Driver
