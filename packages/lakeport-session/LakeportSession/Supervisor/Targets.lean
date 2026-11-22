import LakeportSession.Supervisor.Types
namespace LakeportSession.Supervisor
set_option autoImplicit false

inductive TeardownKind where
  | quarantine | retire
  deriving DecidableEq

/-- Operational bindings name the app authority and host destination. Copy bytes
come from the coordinator journal: its binding is an admission authority, not the
source of those bytes. Teardown is fixed-host isolation/release, never a callback
into barred app code. Journal Go is static host dispatch, not an app-instance call. -/
inductive TargetClass where
  | operational (binding : Binding)
  | copyAuthority (binding : Binding)
  | teardown (instanceId : Nat) (kind : TeardownKind)
  | journalOnly
  deriving DecidableEq

/-- Exhaustive: adding any Directive constructor requires a classification. -/
def Directive.targetClass : Directive → TargetClass
  | .call t => .operational t.binding
  | .patch b _ _ _ _ => .operational b
  | .remount t _ => .operational t.binding
  | .copyPayload c => .copyAuthority c.token.binding
  | .dispatchGo _ _ => .journalOnly
  | .unknownOutcome _ => .journalOnly
  | .targetRefused _ => .journalOnly
  | .quarantine instanceId => .teardown instanceId .quarantine
  | .retire instanceId => .teardown instanceId .retire

def Directive.operationalTarget (d : Directive) : Option Binding :=
  match d.targetClass with
  | .operational b => some b
  | .copyAuthority _ | .teardown _ _ | .journalOnly => none

def Directive.copyAuthority (d : Directive) : Option Binding :=
  match d.targetClass with
  | .copyAuthority b => some b
  | .operational _ | .teardown _ _ | .journalOnly => none

def Directive.admissionAuthority (d : Directive) : Option Binding :=
  match d.targetClass with
  | .operational b | .copyAuthority b => some b
  | .teardown _ _ | .journalOnly => none

def Directive.teardownTarget (d : Directive) : Option (Nat × TeardownKind) :=
  match d.targetClass with
  | .teardown instanceId kind => some (instanceId,kind)
  | .operational _ | .copyAuthority _ | .journalOnly => none

def barredInstance (s : State) (instanceId : Nat) : Bool :=
  s.quarantined.contains instanceId || s.retiredInstances.contains instanceId

def targetAllowed (s : State) (d : Directive) : Bool :=
  match d.targetClass with
  | .operational b | .copyAuthority b => !barredInstance s b.instanceId
  | .teardown _ _ | .journalOnly => true

def targetsAllowed (s : State) (ds : List Directive) : Bool := ds.all (targetAllowed s)

def quarantineIds (ds : List Directive) : List Nat :=
  ds.filterMap fun d => match d.targetClass with
    | .teardown instanceId .quarantine => some instanceId
    | .teardown _ .retire | .operational _ | .copyAuthority _ | .journalOnly => none

def retirementIds (ds : List Directive) : List Nat :=
  ds.filterMap fun d => match d.targetClass with
    | .teardown instanceId .retire => some instanceId
    | .teardown _ .quarantine | .operational _ | .copyAuthority _ | .journalOnly => none

/-- Authoritative append-only logical histories derive from typed emitted
teardown requests. They do not establish physical retirement/reclamation. -/
def recordTargetHistories (old proposed : State) (ds : List Directive) : State :=
  {proposed with quarantined := old.quarantined ++ quarantineIds ds, retiredInstances := old.retiredInstances ++ retirementIds ds}
end LakeportSession.Supervisor
