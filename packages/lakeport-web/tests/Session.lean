import Entry
import LakeportWeb.SessionProperties
namespace Lakeport.Web.Session.Fixtures
open Lakeport Lakeport.Web Lakeport.Web.Entry Lakeport.Web.Session2 Host Host.Protocol Host.Renderer Signals
set_option maxRecDepth 20000
set_option maxHeartbeats 8000000
private def ready? : State spec → Option (Ready spec)
  | .ready old => some old | _ => none
private def idle? := ready? Entry.Fixtures.ackApp.1
private def applyEvent (old : Ready appSpec) (event : AppSlice.Event) : Option (Ready appSpec) :=
  if h : old.machine.phase = .idle then
    let result := deliver appSpec (.ready old)
      (prepareInput appSpec old old.machine.replica.replica.textRecords old.machine.replica.replica.textExact
        old.machine.replica.consistent h old.machine.nextTransportSeq (.press event)) .ok
    ready? result.state
  else none
private def reload? := do
  let old ← idle?
  applyEvent old ⟨old.machine.domain.value.epoch,.reload 1⟩
private def reloadAck? := do
  let old ← reload?
  ready? (step appSpec (.ready old) ⟨⟨11,2,3⟩,3,.ack 2 1⟩ .ok).state
private def oldTicket? := do
  let old ← reloadAck?
  let external : Reference.External := .baseReply ⟨7,0,0⟩ 1 7
  let bytes ← (DataCodec.encodePayload ConsumerCodec.limits (ConsumerCodec.externalPayload external)).toOption
  pure (step appSpec (.ready old) ⟨⟨11,2,3⟩,4,.named 0 bytes⟩ .ok)
private def search? := do
  let old ← idle?
  let serial ← Entry.Fixtures.serial? (.ready old) fun event => match event with | ⟨_,.request⟩ => true | _ => false
  pure (step appSpec (.ready old) ⟨⟨11,2,3⟩,2,.capture serial 1 .click 0 "" .captured⟩ .ok)
private def ack? := do
  let result ← search?
  pure (step appSpec result.state ⟨⟨11,2,3⟩,3,.ack 2 1⟩ .ok)
private def capacity? := do
  let result ← search?
  pure (step appSpec result.state ⟨⟨11,2,3⟩,3,.ack 2 1⟩ (.capacity 1000 0))
private def noRepeat? := do
  let result ← ack?
  pure (step appSpec result.state ⟨⟨11,2,3⟩,4,.ack 2 1⟩ .ok)
private def edit? := do
  let old ← idle?
  let serial ← ((old.machine.replica.replica.mounted.labels).find? fun (label : NodeId × (Segment × TargetNode AppSlice.Event AppSlice.Field)) => match label.2.2 with
    | .element props => match props.content with | .input _ => true | _ => false
    | _ => false).map fun (label : NodeId × (Segment × TargetNode AppSlice.Event AppSlice.Field)) => label.1.serial
  pure (step appSpec (.ready old) ⟨⟨11,2,3⟩,2,.capture serial 1 .input 0 "Ada" .captured⟩ .ok)
private def denySubmit? := do
  let old ← idle?
  let serial ← Entry.Fixtures.serial? (.ready old) fun event => match event with | ⟨_,.form .submit⟩ => true | _ => false
  pure (step appSpec (.ready old) ⟨⟨11,2,3⟩,2,.capture serial 1 .click 0 "" .captured⟩ .ok)
private def init : Request := ⟨⟨11,2,3⟩,0,.initialize⟩
private def boot := step appSpec (appInitState ()) init .ok
private def cases : List (String × Bool) := [
  ("host identity independent",decide (hostEpoch ≠ AppSlice.initial.epoch)),
  ("initial remount",match boot with | .installed c => decide (c.outcome = .remounting 1) && c.presented.isEmpty | _ => false),
  ("initial ack",idle?.any fun old => decide (old.machine.phase = .idle) && old.machine.nextTransportSeq == 2),
  ("search held",search?.any fun result => match result with | .installed c => decide (c.outcome = .committed 1) && c.next.machine.held.isSome && c.next.machine.nextTransportSeq == 3 && c.presented.isEmpty | _ => false),
  ("matching ack releases once",ack?.any fun result => match result with | .installed c => decide (c.outcome = .presented 1) && c.ops.isEmpty && (match c.presented with | [image] => image.id.commitId == 1 && image.id.index == 0 | _ => false) | _ => false),
  ("capacity preserves held ownership",capacity?.any fun result => match result with | .rejected (.ready old) (.capacity 1000 0) => old.machine.nextTransportSeq == 3 && old.machine.held.isSome && result.commands.isEmpty && !result.inputConsumed | _ => false),
  ("no repeat ack",noRepeat?.any fun result => result.commands.isEmpty && (match result with | .rejected _ (.transport .wrongAckPhase) => true | _ => false)),
  ("reload keeps host identity",reloadAck?.any fun old => old.machine.epoch == hostEpoch && old.machine.domain.value.epoch == (⟨7,0,1⟩ : Lakeport.Epoch) && old.machine.nextTransportSeq == 4),
  ("old app ticket denied",oldTicket?.any fun result => match result with | .installed c => decide (c.outcome = .noCommit .denied) && c.next.machine.commitId == 1 && c.next.machine.epoch == hostEpoch && c.next.machine.domain.value.epoch == (⟨7,0,1⟩ : Lakeport.Epoch) && c.presented.isEmpty | _ => false),
  ("echo edit avoids value rewrite",edit?.any fun result => match result with | .installed c => decide (c.outcome = .committed 1) && c.next.machine.domain.value.form.draft == "Ada" && c.ops.all (fun op => match op with | .setElement _ _ (.write _) => false | _ => true) | _ => false),
  ("denied submit no commit",denySubmit?.any fun result => match result with | .installed c => decide (c.outcome = .noCommit .denied) && c.next.machine.commitId == 0 && c.next.machine.domain.value.form.draft == "" && c.presented.isEmpty | _ => false),
  ("pending wrong ack",match step appSpec (appInitState ()) ⟨⟨11,2,3⟩,0,.ack 1 0⟩ .ok with | .rejected (.pending _) (.transport .wrongAckPhase) => true | _ => false),
  ("pending wrong epoch",match step appSpec (appInitState ()) ⟨⟨12,2,3⟩,0,.initialize⟩ .ok with | .rejected (.pending _) (.transport (.legacy .epoch)) => true | _ => false),
  ("pending wrong sequence",match step appSpec (appInitState ()) ⟨⟨11,2,3⟩,1,.initialize⟩ .ok with | .rejected (.pending _) (.transport (.legacy .sequence)) => true | _ => false),
  ("initial presentation failure retires",match step appSpec boot.state ⟨⟨11,2,3⟩,1,.presentationFailed 1⟩ .ok with | .installed c => decide (c.outcome = .retired) && decide (c.next.machine.phase = .retired) && c.next.machine.nextTransportSeq == 2 | _ => false)]
#eval (do
  for (name,passed) in cases do
    unless passed do throw (IO.userError name)
    IO.println s!"PASS {name}" : IO Unit)
example (spec : Spec D Msg Meta Ref CE IE E F C) (prior : State spec) (request : Request) :
    let result := step spec prior request .preflight
    result.state = prior ∧ result.inputConsumed = false ∧ result.commands = [] :=
  step_preflight_exact spec prior request
end Lakeport.Web.Session.Fixtures
