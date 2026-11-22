import LakeportSession.Supervisor.DriverAdvance
namespace LakeportSession.Supervisor.Driver.CampaignV3
set_option autoImplicit false

/-! Driver behavioral campaign v3 harness (v2 harness rows unchanged, plus RU-M26). Imports only the theorem-free runtime
extract (DriverTypes .. DriverAdvance). Expected values are hand-written protocol
literals from driver-campaign-plan-v2.json; none is read back from the
implementation. `H.ext` = `receive`, `H.int` = `executeInternal` (the `eventStep`
clauses), `H.adv` = `advance` (`Step.advance`). -/

inductive H where
  | ext (message : External)
  | int (intent : Internal)
  | adv

def hstep (s : State) : H → Result
  | .ext m => receive s m
  | .int i => executeInternal s i
  | .adv => advance s

def hrun (s : State) : List H → State
  | [] => s
  | h :: rest => hrun (hstep s h).state rest

def calls (ds : List Directive) : List Token :=
  ds.filterMap fun d => match d with
    | .call t => some t
    | _ => none

def copies (ds : List Directive) : List Copy :=
  ds.filterMap fun d => match d with
    | .copyPayload c => some c
    | _ => none

def gos (ds : List Directive) : List Directive :=
  ds.filter fun d => match d with
    | .dispatchGo _ _ => true
    | _ => false

def teardown (ds : List Directive) : List Directive :=
  ds.filter fun d => match d with
    | .quarantine _ | .retire _ => true
    | _ => false

/-! ## Fixtures (driver-campaign-plan-v1 fixtures, plus v2 `rb`) -/

def b : Binding := ⟨⟨1⟩,10,⟨1⟩,7⟩
def cb : Binding := {b with instanceId := 11}
def ab : Binding := ⟨⟨1⟩,11,⟨2⟩,7⟩
/-- v2: rollback binding after revert from `ab` (old instance, route epoch 3). -/
def rb : Binding := ⟨⟨1⟩,10,⟨3⟩,7⟩
def artifact : Artifact := ⟨⟨#[1]⟩,⟨#[2]⟩,⟨#[3]⟩⟩
def G : Grant := ⟨4,5,6,7,⟨#[8]⟩,⟨#[9]⟩,1,4,4⟩
def G2 : Grant := ⟨4,5,6,7,⟨#[8]⟩,⟨#[9]⟩,2,4,4⟩
def X : Grant := ⟨99,5,6,7,⟨#[8]⟩,⟨#[9]⟩,1,4,4⟩
def payload : Payload := ⟨⟨#[8]⟩,⟨#[1,2]⟩⟩
def resultPayload : Payload := ⟨⟨#[9]⟩,⟨#[3]⟩⟩
def budget : Budget := ⟨10,60,80⟩
def subjects : List (PropertyKind × ByteArray) :=
  [(.invariant,⟨#[1]⟩),(.migration,⟨#[2]⟩),(.activation,⟨#[3]⟩),(.presenter,⟨#[4]⟩)]
def policy : Option Policy := some ⟨subjects⟩
def P : Profile := ⟨G,G,2,1,1,2,1⟩
def CP : Profile := {P with maxAckAttempts := 3}

def bootWith (p : Profile) (qe : Bool := true) (grants : List Grant := [G]) (bud : Budget := budget) : Option State :=
  match boot b artifact grants bud ⟨0⟩ ⟨0⟩ 0 qe true policy 0 p with
  | .ok s => some s
  | .error _ => none

def bootDenied (p : Profile) : Bool :=
  match boot b artifact [G] budget ⟨0⟩ ⟨0⟩ 0 true true policy 0 p with
  | .error .denied => true
  | _ => false

def A0 : Accepted := ⟨⟨b,0,.input⟩,⟨1⟩,⟨1⟩,42,[⟨payload,G⟩],1,true,true,true,0⟩
def id0 : OriginId := ⟨⟨1⟩,⟨1⟩,⟨1⟩,0⟩
def id1 : OriginId := ⟨⟨1⟩,⟨1⟩,⟨1⟩,1⟩
def Pub : Publication := ⟨b,⟨1⟩,⟨1⟩,42,1,0,[id0]⟩
def C : Candidate := ⟨17,11,{artifact with identity := ⟨#[10]⟩},[G]⟩
def cp (cutNonce : Nat) : Checkpoint := ⟨⟨1⟩,cutNonce,17,C.artifact,⟨#[30,31]⟩⟩
def receipts : List Receipt := subjects.map fun p => ⟨p.1,p.2,C.artifact⟩
def claim : RebuildClaim := ⟨true,0,0,[]⟩

/-! ## Trace prefixes (plan v1 `trace_prefixes`; `internal` = `H.int`) -/

def HELD : List H := [.ext (.input b ⟨#[20]⟩), .ext (.accepted A0)]
def ACK1 : List H := HELD ++ [.ext (.hostAck Pub)]
def WAIT : List H := ACK1 ++ [.ext (.rejected ⟨b,1,.presentationAck⟩)]
def READY : List H := WAIT ++ [.ext (.resume (.ack b 1 Pub))]
def ACK2 : List H := READY ++ [.int .ack]
def REL : List H := ACK2 ++ [.ext (.presented ⟨b,2,.presentationAck⟩ ⟨1⟩ 1 true)]
def COPY1 : List H := REL ++ [.int (.copy id0)]
def CWAIT : List H := COPY1 ++ [.ext (.copyFailed ⟨b,3,.input⟩)]
def CREADY : List H := CWAIT ++ [.ext (.resume (.copy b 3 id0))]
def COPY2 : List H := CREADY ++ [.int (.copy id0)]
def GO : List H := COPY2 ++ [.ext (.copied ⟨⟨b,4,.input⟩,id0,payload⟩)]
def LOADED : List H := GO ++ [.ext (.offer C CP), .ext (.loaded ⟨cb,5,.load⟩ [])]
def VALIDATED : List H := LOADED ++ [.int (.cut 17), .ext (.checkpoint ⟨b,6,.checkpoint⟩ (cp 6)),
  .ext (.validate ⟨cb,7,.rebuild⟩ receipts [.rebind id0 G] [] 66 claim)]
def PAUSED : List H := VALIDATED ++ [.int (.activate 17 66)]
/-- v2: seam lifecycle directly from boot (no prior app traffic). -/
def SEAM_LOADED : List H := [.ext (.offer C CP), .ext (.loaded ⟨cb,0,.load⟩ [])]
def SEAM_VALIDATED : List H := SEAM_LOADED ++ [.adv, .ext (.checkpoint ⟨b,1,.checkpoint⟩ (cp 1)),
  .ext (.validate ⟨cb,2,.rebuild⟩ receipts [] [] 66 claim)]
def SEAM_PAUSED : List H := SEAM_VALIDATED ++ [.adv]
/-- v2: validated seam with a deliverable completion that arrived after validation. -/
def VALIDATED_C : List H := GO ++ [.ext (.offer C CP), .ext (.loaded ⟨cb,5,.load⟩ []), .adv,
  .ext (.checkpoint ⟨b,6,.checkpoint⟩ (cp 6)), .ext (.validate ⟨cb,7,.rebuild⟩ receipts [.rebind id0 G] [] 66 claim),
  .ext (.completion b id0 4 resultPayload)]
/-- v2 (D-AD8): dead cut — the checkpoint call is rejected after a completion arrived. -/
def TIGHT : List H := GO ++ [.ext (.offer C CP), .ext (.loaded ⟨cb,5,.load⟩ []), .adv,
  .ext (.completion b id0 4 resultPayload), .ext (.rejected ⟨b,6,.checkpoint⟩)]

def on (o : Option State) (f : State → List (String × Bool)) : List (String × Bool) :=
  match o with
  | some s => f s
  | none => [("boot-ok",false)]

def ackView (s : State) : Option (Nat × Nat × RetryStatus) :=
  s.retries.ack.map fun r => (r.attempt.nonce,r.attemptsIssued,r.status)
def copyView (s : State) : Option (Nat × Nat × RetryStatus) :=
  s.retries.copy.map fun r => (r.attempt.nonce,r.attemptsIssued,r.status)
def unchangedStop (s : State) (r : Result) : Bool :=
  r.state == s && r.error == none && r.directives.isEmpty && r.actions.isEmpty

/-! ## v1 discriminators (v2 refinements marked in the plan) -/

def rows : List (String × List (String × Bool)) := [
  ("D-00", on (bootWith P) fun s0 =>
    let s := hrun s0 HELD
    [("awaiting=Pub", s.core.awaiting == some Pub), ("nonce=1", s.core.nextNonce == 1)]),
  ("D-PA1", [("boot denied", bootDenied {P with maxAckAttempts := 0})]),
  ("D-PA2", [("boot denied", bootDenied {P with maxCopyAttempts := 0})]),
  ("D-PA3", [("boot denied", bootDenied {P with inputGrant := X})]),
  ("D-PA4", [("boot denied", bootDenied {P with observerGrant := X})]),
  ("D-PA5", on (bootWith P) fun s0 =>
    let s := hrun s0 REL
    let r := receive s (.offer C {CP with maxCopyAttempts := 0})
    [("error denied", r.error == some .denied), ("state unchanged", r.state == s),
     ("no directives", r.directives.isEmpty), ("no actions", r.actions.isEmpty), ("reload none", r.state.core.reload.isNone)]),
  ("D-PA6", on (bootWith P) fun s0 =>
    let s := hrun s0 ACK1
    match peekCall s ⟨b,1,.presentationAck⟩ with
    | some v => [("effectsDenied", v.authority == .effectsDenied), ("zero commands", v.flight.grant.maxCommands == 0)]
    | none => [("peek some", false)]),
  ("D-PA7", on (bootWith P) fun s0 =>
    let s := hrun s0 [.ext (.input b ⟨#[20]⟩)]
    match peekCall s ⟨b,0,.input⟩ with
    | some v => [("domain G", v.authority == .domain G)]
    | none => [("peek some", false)]),
  ("D-AK1", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 HELD) (.ext (.hostAck Pub))
    [("calls", calls r.directives == [⟨b,1,.presentationAck⟩]), ("record", ackView r.state == some (1,1,.flying))]),
  ("D-AK2", on (bootWith P) fun s0 =>
    let s := hrun s0 ACK1
    let r := hstep s (.ext (.hostAck Pub))
    [("stale", r.error == some .stale), ("no directives", r.directives.isEmpty), ("no actions", r.actions.isEmpty),
     ("unchanged", r.state == s)]),
  ("D-AK3", on (bootWith P) fun s0 =>
    let s := hrun s0 WAIT
    [("record", ackView s == some (1,1,.waiting)), ("flight none", s.core.flight.isNone),
     ("waitingKeys", waitingKeys s == [.ack b 1 Pub]), ("pendingRetryKeys", pendingRetryKeys s == [.ack b 1 Pub])]),
  ("D-AK4", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 WAIT) (.ext (.hostAck Pub))
    [("stale", r.error == some .stale), ("no call", (calls r.directives).isEmpty), ("record", ackView r.state == some (1,1,.waiting))]),
  ("D-AK5", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 WAIT) (.int .ack)
    [("no call", (calls r.directives).isEmpty), ("record waiting", ackView r.state == some (1,1,.waiting))]),
  ("D-AK6", on (bootWith P) fun s0 =>
    let w := hrun s0 WAIT
    let r := hstep w (.ext (.resume (.ack b 1 Pub)))
    [("record ready", ackView r.state == some (1,1,.ready)), ("no directives", r.directives.isEmpty),
     ("no actions", r.actions.isEmpty), ("core unchanged", r.state.core == w.core), ("no pending keys", pendingRetryKeys r.state == [])]),
  ("D-AK7", on (bootWith P) fun s0 =>
    let s := hrun s0 READY
    let r := hstep s (.ext (.resume (.ack b 1 Pub)))
    [("stale", r.error == some .stale), ("unchanged", r.state == s)]),
  ("D-AK8", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 WAIT) (.ext (.resume (.ack b 0 Pub)))
    [("stale", r.error == some .stale), ("record waiting", ackView r.state == some (1,1,.waiting))]),
  ("D-AK9", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 READY) (.int .ack)
    [("calls", calls r.directives == [⟨b,2,.presentationAck⟩]), ("record", ackView r.state == some (2,2,.flying))]),
  ("D-AK10", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 ACK2) (.ext (.rejected ⟨b,1,.presentationAck⟩))
    [("stale", r.error == some .stale), ("record", ackView r.state == some (2,2,.flying))]),
  ("D-AK11", on (bootWith P) fun s0 =>
    let s := hrun s0 REL
    [("ack none", s.retries.ack.isNone), ("released", s.core.broker.released == [id0])]),
  ("D-AK12", on (bootWith P) fun s0 =>
    let s := hrun s0 (WAIT ++ [.ext (.presentationFailed Pub), .ext (.remountPrepared ⟨b,2,.remount⟩ 2 43)])
    let r := hstep s (.ext (.resume (.ack b 1 Pub)))
    [("old evidence dropped", s.retries.ack.isNone), ("no waiting keys", waitingKeys s == []), ("resume stale", r.error == some .stale)]),
  ("D-CP1", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 REL) (.int (.copy id0))
    [("copyPayload", copies r.directives == [⟨⟨b,3,.input⟩,id0,payload⟩]), ("record", copyView r.state == some (3,1,.flying))]),
  ("D-CP2", on (bootWith P) fun s0 =>
    let s := hrun s0 CWAIT
    [("record", copyView s == some (3,1,.waiting)), ("copying none", s.core.copying.isNone),
     ("pendingRetryKeys", pendingRetryKeys s == [.copy b 3 id0])]),
  ("D-CP3", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 CWAIT) (.ext (.copyFailed ⟨b,3,.input⟩))
    [("stale", r.error == some .stale), ("record waiting", copyView r.state == some (3,1,.waiting))]),
  ("D-CP4", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 CWAIT) (.int (.copy id0))
    [("no copyPayload", (copies r.directives).isEmpty), ("record waiting", copyView r.state == some (3,1,.waiting))]),
  ("D-CP5", on (bootWith P) fun s0 =>
    let s := hrun s0 CREADY
    let r := hstep s (.ext (.resume (.copy b 3 id0)))
    [("record ready", copyView s == some (3,1,.ready)), ("second resume stale", r.error == some .stale)]),
  ("D-CP6", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 CREADY) (.int (.copy id0))
    [("copyPayload", copies r.directives == [⟨⟨b,4,.input⟩,id0,payload⟩]), ("record", copyView r.state == some (4,2,.flying))]),
  ("D-CP7", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 COPY2) (.ext (.copied ⟨⟨b,4,.input⟩,id0,payload⟩))
    [("go", r.directives == [.dispatchGo ⟨id0⟩ 4]), ("record none", r.state.retries.copy.isNone),
     ("copying none", r.state.core.copying.isNone)]),
  ("D-CP8", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 COPY2) (.ext (.copied ⟨⟨b,3,.input⟩,id0,payload⟩))
    [("no go", (gos r.directives).isEmpty), ("stale", r.error == some .stale)]),
  ("D-CP10", on (bootWith {P with inputGrant := G2, observerGrant := G2} true [G2]) fun s0 =>
    let pub2 : Publication := ⟨b,⟨1⟩,⟨1⟩,42,1,0,[id0,id1]⟩
    let a2 : Accepted := ⟨⟨b,0,.input⟩,⟨1⟩,⟨1⟩,42,[⟨payload,G2⟩,⟨payload,G2⟩],1,true,true,true,0⟩
    let s := hrun s0 [.ext (.input b ⟨#[20]⟩), .ext (.accepted a2), .ext (.hostAck pub2),
      .ext (.presented ⟨b,1,.presentationAck⟩ ⟨1⟩ 2 true), .int (.copy id0), .ext (.copyFailed ⟨b,2,.input⟩),
      .ext (.resume (.copy b 2 id0))]
    let r := hstep s (.int (.copy id1))
    [("both released", s.core.broker.released == [id0,id1]), ("id0 record ready", copyView s == some (2,1,.ready)),
     ("no copyPayload", (copies r.directives).isEmpty), ("refused by retry slot (busy)", r.error == some .busy),
     ("record kept", copyView r.state == some (2,1,.ready))]),
  ("D-EX1", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 ACK2) (.ext (.rejected ⟨b,2,.presentationAck⟩))
    let s := r.state
    [("exhausted", ackView s == some (2,2,.exhausted)), ("no waiting keys", waitingKeys s == []),
     ("resume stale", (receive s (.resume (.ack b 2 Pub))).error == some .stale),
     ("internal ack no call", (calls (executeInternal s .ack).directives).isEmpty),
     ("no teardown", (teardown r.directives).isEmpty), ("not quarantined", s.core.quarantined == [])]),
  ("D-EX2", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 COPY2) (.ext (.copyFailed ⟨b,4,.input⟩))
    let s := r.state
    [("exhausted", copyView s == some (4,2,.exhausted)), ("no pending keys", pendingRetryKeys s == []),
     ("internal copy refused", (copies (executeInternal s (.copy id0)).directives).isEmpty),
     ("no quarantine", (teardown r.directives).isEmpty)]),
  ("D-EX3", on (bootWith P) fun s0 =>
    let r := hstep (hrun s0 ACK1) (.ext (.trapped ⟨b,1,.presentationAck⟩ .timeout))
    let s := r.state
    [("quarantine 10", r.directives.contains (.quarantine 10)), ("fault", r.error == some .appContractFault),
     ("ack none", s.retries.ack.isNone), ("hostAck no call", (calls (receive s (.hostAck Pub)).directives).isEmpty),
     ("internal ack no call", (calls (executeInternal s .ack).directives).isEmpty)]),
  ("D-EX4", on (bootWith P) fun s0 =>
    let s := hrun s0 (PAUSED ++ [.ext (.rejected ⟨ab,8,.rebuild⟩)])
    let timeout := receive s (.remountFailed ⟨rb,9,.remount⟩ .timeout)
    let refused := receive s (.remountFailed ⟨rb,9,.remount⟩ .refused)
    [("rolled back", s.core.binding == rb && s.core.remountToken == some ⟨rb,9,.remount⟩),
     ("timeout parks authorityFault", timeout.progress == .park .authorityFault),
     ("timeout quarantines 10", timeout.directives.contains (.quarantine 10)),
     ("refused parks remountRefused", refused.progress == .park .remountRefused),
     ("refused no quarantine", (teardown refused.directives).isEmpty)]),
  ("D-EX5", on (bootWith P) fun s0 =>
    let s := hrun s0 [.ext (.input b ⟨#[20]⟩)]
    let r := receive s (.accepted {A0 with commands := [⟨payload,G⟩,⟨payload,G⟩]})
    let n := receive r.state (.input b ⟨#[21]⟩)
    [("fault", r.error == some .appContractFault), ("quarantine 10", r.directives.contains (.quarantine 10)),
     ("awaiting none", r.state.core.awaiting.isNone), ("next input no call", (calls n.directives).isEmpty)]),
  ("D-PF1", on (bootWith P) fun s0 =>
    let s := hrun s0 (PAUSED ++ [.ext (.dispatchUnknown ab id0), .int (.revertPending 17)])
    [("unknown survives", s.core.broker.unknown.contains id0), ("rolled back to old instance, fresh route", s.core.binding == rb)]),
  ("D-PF2", on (bootWith P) fun s0 =>
    let s := hrun s0 (PAUSED ++ [.ext (.completion ab id0 4 resultPayload), .int (.revertPending 17)])
    [("completion survives", s.core.broker.completions.contains ⟨id0,resultPayload⟩)]),
  ("D-PF3", on (bootWith P) fun s0 =>
    let paused := hrun s0 PAUSED
    let s := hrun paused [.int (.revertPending 17)]
    [("candidate profile while paused", paused.profile == CP), ("old profile restored", s.profile == P),
     ("snapshot cleared", s.profileSnapshot.isNone)]),
  ("D-DV1", on (bootWith P) fun s0 =>
    let s := hrun s0 (GO ++ [.ext (.completion b id0 4 resultPayload), .ext (.offer C CP), .ext (.loaded ⟨cb,5,.load⟩ [])])
    let r := hstep s (.int (.delivery id0))
    [("delivery call", calls r.directives == [⟨b,6,.delivery⟩]), ("reload kept", r.state.core.reload.isSome),
     ("phase loaded", r.state.core.phase == .loaded)]),
  ("D-DV2", on (bootWith P) fun s0 =>
    let s := hrun s0 (GO ++ [.ext (.completion b id0 4 resultPayload), .ext (.offer C CP), .ext (.loaded ⟨cb,5,.load⟩ []),
      .int (.cut 17), .ext (.checkpoint ⟨b,6,.checkpoint⟩ (cp 6)),
      .ext (.validate ⟨cb,7,.rebuild⟩ receipts [.rebind id0 G] [] 66 claim)])
    let r := hstep s (.int (.delivery id0))
    let a := executeInternal r.state (.activate 17 66)
    [("validated before", s.core.phase == .validated), ("delivery call", calls r.directives == [⟨b,8,.delivery⟩]),
     ("reload dropped", r.state.core.reload.isNone), ("serving", r.state.core.phase == .serving),
     ("activate wrongPhase", a.error == some .wrongPhase)]),
  ("D-DV3", on (bootWith P) fun s0 =>
    let s := hrun s0 (GO ++ [.ext (.completion b id0 4 resultPayload), .int (.delivery id0)])
    let r := hstep s (.ext (.accepted ⟨⟨b,5,.delivery⟩,⟨1⟩,⟨1⟩,0,[],1,false,false,true,0⟩))
    [("delivery record before", s.retries.delivery.isSome), ("accepted", r.error == none),
     ("delivery record none", r.state.retries.delivery.isNone),
     ("delivered", r.state.core.broker.deliveries.any (fun d => d.origin == id0))]),
  ("D-SC1", on (bootWith {P with maxDrainChain := 0} false) fun s0 =>
    let r := hstep s0 (.int .drain)
    [("park overrun", r.progress == .park .observerOverrun), ("denied", r.error == some .denied), ("no call", (calls r.directives).isEmpty)]),
  ("D-SC2", on (bootWith P false) fun s0 =>
    let chained := hrun s0 [.int .drain, .ext (.accepted ⟨⟨b,0,.drainObserver⟩,⟨0⟩,⟨0⟩,0,[],0,false,false,false,0⟩)]
    let second := hstep chained (.int .drain)
    let refilled := hrun s0 [.int .drain, .ext (.accepted ⟨⟨b,0,.drainObserver⟩,⟨0⟩,⟨0⟩,0,[],0,false,false,true,0⟩),
      .ext (.input b ⟨#[20]⟩), .ext (.accepted ⟨⟨b,1,.input⟩,⟨0⟩,⟨0⟩,0,[],0,false,false,false,0⟩)]
    let third := hstep refilled (.int .drain)
    [("second chained drain parks", second.progress == .park .observerOverrun), ("second no call", (calls second.directives).isEmpty),
     ("input refills chain", refilled.drainsLeft == 1), ("drain after input", calls third.directives == [⟨b,2,.drainObserver⟩])]),
  ("D-SC3", on (bootWith P) fun s0 =>
    let s := hrun s0 (LOADED ++ [.int (.cut 17)])
    let r := hstep s (.int (.abandonCut 17))
    [("wrongPhase", r.error == some .wrongPhase), ("flight retained", r.state.core.flight == s.core.flight && s.core.flight.isSome),
     ("reload retained", r.state.core.reload.isSome)]),
  /- ## D-AD: selector / advance / drive (B-01, B-02) -/
  ("D-AD1", on (bootWith P) fun s0 =>
    let s := hrun s0 SEAM_VALIDATED
    let r := advance s
    [("continue", r.progress == .continue), ("clean", r.error == none),
     ("activation patch", r.directives.contains (.patch ab ⟨0⟩ 0 66 3)), ("paused", r.state.core.phase == .activePendingPatch),
     ("then waits", (advance r.state).progress == .wait .pending)]),
  ("D-AD2", on (bootWith P) fun s0 =>
    let s := hrun s0 SEAM_LOADED
    let r := advance s
    let r2 := advance r.state
    [("one checkpoint call", calls r.directives == [⟨b,1,.checkpoint⟩]), ("cut", r.state.core.phase == .cut),
     ("clean continue", r.error == none && r.progress == .continue),
     ("next waits unchanged", r2.progress == .wait .pending && r2.state == r.state)]),
  ("D-AD3", on (bootWith P) fun s0 =>
    let s := hrun s0 (GO ++ [.ext (.completion b id0 4 resultPayload), .ext (.offer C CP), .ext (.loaded ⟨cb,5,.load⟩ [])])
    let r := advance s
    [("delivery first", calls r.directives == [⟨b,6,.delivery⟩]), ("still loaded", r.state.core.phase == .loaded),
     ("reload kept", r.state.core.reload.isSome)]),
  ("D-AD4", on (bootWith P) fun s0 =>
    let s := hrun s0 VALIDATED_C
    let r := advance s
    [("validated", s.core.phase == .validated), ("activation", r.directives.contains (.patch ab ⟨1⟩ 1 66 8)),
     ("no delivery call", (calls r.directives).isEmpty), ("paused", r.state.core.phase == .activePendingPatch)]),
  ("D-AD5", on (bootWith P) fun s0 =>
    let s := hrun s0 (VALIDATED_C ++ [.ext (.observeHost b false false)])
    let r := advance s
    [("delivery runs", calls r.directives == [⟨b,8,.delivery⟩]), ("cut invalidated", r.state.core.reload.isNone),
     ("clean", r.error == none)]),
  ("D-AD6", on (bootWith P) fun s0 =>
    let s := hrun s0 SEAM_PAUSED
    let r := advance s
    [("paused pending", s.core.phase == .activePendingPatch && s.core.flight.isSome),
     ("waits pending", r.progress == .wait .pending), ("stop unchanged", unchangedStop s r)]),
  ("D-AD7", on (bootWith P) fun s0 =>
    let s := hrun s0 (SEAM_LOADED ++ [.adv])
    let r := advance s
    [("cut pending", s.core.phase == .cut && s.core.flight.isSome), ("waits pending", r.progress == .wait .pending),
     ("stop unchanged", unchangedStop s r)]),
  ("D-AD8", on (bootWith P) fun s0 =>
    let s := hrun s0 TIGHT
    let r1 := advance s
    let r2 := advance r1.state
    let r3 := advance r2.state
    [("dead cut measure 2", internalMeasure s == 2 && s.core.phase == .cut && s.core.flight.isNone),
     ("abandon: clean continue", r1.error == none && r1.progress == .continue),
     ("abandon: no call", (calls r1.directives).isEmpty), ("abandon: reload cleared", r1.state.core.reload.isNone),
     ("measure 1", internalMeasure r1.state == 1),
     ("delivery second", calls r2.directives == [⟨b,7,.delivery⟩] && r2.progress == .continue),
     ("measure 0", internalMeasure r2.state == 0), ("third waits", r3.progress == .wait .pending)]),
  ("D-AD9", on (bootWith P) fun s0 =>
    let f := hstep (hrun s0 SEAM_PAUSED) (.ext (.accepted ⟨⟨ab,3,.rebuild⟩,⟨0⟩,⟨0⟩,0,[],0,false,false,true,0⟩))
    let s := f.state
    let r1 := advance s
    let r2 := advance r1.state
    [("patch reply faults candidate", f.error == some .appContractFault && f.directives.contains (.quarantine 11)),
     ("dead patch measure 2", internalMeasure s == 2),
     ("revert remount", r1.directives.contains (.remount ⟨rb,4,.remount⟩ []) && r1.progress == .continue),
     ("rolled back", r1.state.core.binding == rb && internalMeasure r1.state == 1),
     ("waits remount reply", r2.progress == .wait (.remountReply ⟨rb,4,.remount⟩))]),
  ("D-AD10", on (bootWith {P with maxDrainChain := 0} false) fun s0 =>
    let r := advance s0
    [("park overrun", r.progress == .park .observerOverrun), ("stop unchanged", unchangedStop s0 r)]),
  ("D-AD11", on (bootWith P) fun s0 =>
    let s := hrun s0 CWAIT
    let r := advance s
    [("park retryWaiting", r.progress == .park .retryWaiting), ("stop unchanged", unchangedStop s r),
     ("evidence kept", copyView r.state == some (3,1,.waiting))]),
  ("D-AD12", on (bootWith P true [G] ⟨1,60,80⟩) fun s0 =>
    let s := hrun s0 [.ext (.input b ⟨#[20]⟩), .ext (.accepted A0), .ext (.hostAck Pub),
      .ext (.presented ⟨b,1,.presentationAck⟩ ⟨1⟩ 1 true), .adv, .ext (.copied ⟨⟨b,2,.input⟩,id0,payload⟩),
      .ext (.completion b id0 4 resultPayload)]
    let r := advance s
    [("handed out", s.core.broker.handedOut == [id0]), ("park restartNeeded", r.progress == .park .restartNeeded),
     ("stop unchanged", unchangedStop s r)]),
  /- ## Raw-state unit rows (unreachable by boot; never counted as protocol traces) -/
  ("RU-M05", on (bootWith P) fun s0 =>
    let s := hrun s0 ACK1
    let raw : State := {s with core := {s.core with flight := s.core.flight.map (fun f => {f with grant := {f.grant with maxCommands := 1}})}}
    [("control flight effectful", raw.core.flight.any (fun f => f.grant.maxCommands == 1)),
     ("peek refused", (peekCall raw ⟨b,1,.presentationAck⟩).isNone)]),
  ("RU-M09", on (bootWith P) fun s0 =>
    let s := hrun s0 WAIT
    let raw : State := {s with core := {s.core with awaiting := none}}
    [("waiting", waitingKeys raw == [.ack b 1 Pub]), ("not live", pendingRetryKeys raw == []),
     ("resume stale", (resume raw (.ack b 1 Pub)).error == some .stale)]),
  ("RU-M11", on (bootWith P) fun s0 =>
    let s := hrun s0 READY
    let raw : State := {s with retries := {s.retries with ack := s.retries.ack.map (fun r => {r with attemptsIssued := 2})}}
    let r := executeInternal raw .ack
    [("ready at max", ackView raw == some (1,2,.ready)), ("refused", r.error.isSome), ("no call", (calls r.directives).isEmpty)]),
  ("RU-M15", on (bootWith P) fun s0 =>
    let s := hrun s0 COPY1
    let raw : State := {s with retries := {s.retries with copy := s.retries.copy.map (fun r => {r with attempt := ⟨b,99,.input⟩})}}
    let r := receive raw (.copyFailed ⟨b,3,.input⟩)
    [("kernel accepts", r.error == none), ("foreign-token record kept flying", copyView r.state == some (99,1,.flying))]),
  ("RU-M35", on (bootWith P) fun s0 =>
    let s := hrun s0 SEAM_VALIDATED
    let raw : State := {s with profileSnapshot := s.profileSnapshot.map (fun sn => {sn with cut := none})}
    [("stale snapshot parks", nextInternal raw == .park .restartNeeded), ("no error", (advance raw).error == none)]),
  ("RU-M26", on (bootWith P) fun s0 =>
    let s := hrun s0 (GO ++ [.ext (.completion b id0 4 resultPayload), .ext (.input b ⟨#[21]⟩)])
    let raw : State := {s with retries := {s.retries with delivery := some ⟨id0,⟨b,5,.input⟩,1,.flying⟩}}
    let r := receive raw (.accepted ⟨⟨b,5,.input⟩,⟨1⟩,⟨1⟩,0,[],1,false,false,true,0⟩)
    [("input call pending", s.core.flight.any (fun f => f.token == ⟨b,5,.input⟩)), ("accepted", r.error == none),
     ("replied-token delivery record dropped", r.state.retries.delivery.isNone)])
]

def report : IO Unit :=
  rows.forM fun (row : String × List (String × Bool)) => do
    let failed : List String := (row.2.filter (fun (c : String × Bool) => !c.2)).map Prod.fst
    if failed.isEmpty then IO.println s!"ROW|{row.1}|PASS" else IO.println s!"ROW|{row.1}|FAIL|{failed}"

#eval report

end LakeportSession.Supervisor.Driver.CampaignV3
