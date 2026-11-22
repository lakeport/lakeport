import RowRender
import Lakeport.App.Driver
namespace ReactiveApp.Rows
open Lakeport Lakeport.App Lakeport.Signals ViewApi AuthoringTrial
set_option maxRecDepth 6000
set_option maxHeartbeats 2000000

/-- Named callbacks retain only an encoded request event. They execute through
    the ordinary transaction interpreter after a dirty marker is dequeued. -/
def reactions : ReactionRegistry schema where
  body := fun _ _ _ parameter _ _ =>
    match RowRoutes.eventDecode parameter.val with
    | some event => .dispatch (.event event) (.pure ())
    | none => .reject

def lowering : DeclarationPlan schema where
  lower := fun state => .ok (state.canonical.table.bindings.filterMap fun binding =>
    match binding.recipe with
    | .node node =>
      if node.codeId = 1 ∧ Live state.canonical.table binding.handle then
        some (.subscribe ⟨⟨binding.handle,0⟩,binding.handle,0,
          RowRoutes.eventTerm ⟨state.canonical.decoded.base.epoch,.request (binding.handle.owner - 8)⟩⟩)
      else none
    | .source _ => none)
def runtime : RuntimePlan schema := ⟨viewPlan,lowering,reactions,128,4⟩
def initialResult : Except ExternalAbort (Aggregate runtime) :=
  initializeApp runtime (RowCodec.encode AuthoringCandidate.initial) table {} 128

def event (action : AuthoringTrial.Action) : Event := ⟨AuthoringCandidate.initial.base.epoch,action⟩
def send (action : AuthoringTrial.Action) : Lakeport.App.Action schema := .event (event action)
def initialCanonical : Canonical schema := canonical AuthoringCandidate.initial

def requestOne := stage schema initialCanonical (event (.request 1)) 0
def requestTwo := requestOne.bind (fun prepared => stage schema prepared.state (event (.request 1)) 1)
def ticketOne : RowTicket := ⟨AppSlice.initial.epoch,1,1⟩
def ticketTwo : RowTicket := ⟨AppSlice.initial.epoch,1,2⟩
def oldReply := requestTwo.bind (fun prepared => stage schema prepared.state (event (.reply ticketOne 17)) 2)
def currentReply := requestTwo.bind (fun prepared => stage schema prepared.state (event (.reply ticketTwo 19)) 2)
def removed := requestOne.bind (fun prepared => stage schema prepared.state (event (.remove 1)) 1)
def removedReply := removed.bind (fun prepared => stage schema prepared.state (event (.reply ticketOne 17)) 2)
def reversed := stage schema initialCanonical (event (.base (.rows .reverse))) 0

def rowSourceOne : RawHandle := ⟨0,0,7,9,16,0,.prod .nat .string⟩
def rowSourceTwo : RawHandle := ⟨0,0,7,10,17,0,.prod .nat .string⟩
def rowAnswerOne : RawHandle := ⟨0,0,7,9,18,0,.option .nat⟩
def rowAnswerTwo : RawHandle := ⟨0,0,7,10,19,0,.option .nat⟩
def initialization_ok : Bool := initialResult.toOption.isSome
def initialization_seeds : Bool := initialResult.toOption.any (fun state =>
  state.staged.subscriptions.records.length == 2 && state.observers.dirty.isEmpty &&
  state.observers.values.all (fun value => value.lastSeen == .none && value.lastAttempted == .none))
def request_candidate_only : Bool := requestOne.toOption.any (fun prepared =>
  prepared.state.decoded.serial == 1 && prepared.commands == [commandEncode (.fetch ticketOne "One")])
def request_twice_stale : Bool := oldReply.toOption.isNone
def request_twice_current : Bool := currentReply.toOption.any (fun prepared =>
  prepared.state.decoded.answers == [(1,19)] && prepared.state.decoded.pending.isEmpty)
def removed_reply_denied : Bool := removedReply.toOption.isNone
def removed_owned_targets : Bool := removed.toOption.any (fun prepared =>
  !decide (Live prepared.state.table rowSourceOne) && !decide (Live prepared.state.table rowAnswerOne) &&
  decide (Live prepared.state.table rowSourceTwo) && decide (Live prepared.state.table rowAnswerTwo))
def reorder_stable : Bool := reversed.toOption.any (fun prepared =>
  prepared.state.decoded.base.rows.map KeyedList.Row.key == [2,1] &&
  prepared.state.table.bindings.map Binding.handle == initialCanonical.table.bindings.map Binding.handle)
def answer_actual_read : Bool := currentReply.toOption.any (fun prepared =>
  match evalFuel (graphOf schema prepared.state) registry 32 (⟨rowAnswerOne,rfl⟩ : TypedHandle (.option .nat)) with
  | .done (.ok value) _ _ _ _ => value.val == .some (.nat 19)
  | _ => false)
def final_view_actual_read : Bool := currentReply.toOption.any (fun prepared =>
  (prepareView viewPlan prepared.state 128 128 0).toOption.isSome)
def removed_read_denied : Bool := removed.toOption.any (fun prepared =>
  match evalFuel (graphOf schema prepared.state) registry 32 (⟨rowAnswerOne,rfl⟩ : TypedHandle (.option .nat)) with
  | .done (.fault (.resolution _ .disposed)) _ _ _ _ => true
  | _ => false)

def throughDriver : Bool := initialResult.toOption.any (fun initial =>
  let program : TxnM schema Unit := .dispatch (send (.request 1)) (.dispatch (send (.request 1)) (.dispatch (send (.reply ticketTwo 19)) (.pure ())))
  let report := stepExternal schema runtime initial true program 128
  report.disposition == .external && report.state.commitId.value == 1 &&
  report.commands.length == 2 && report.state.observers.dirty.length == 1 &&
  report.state.staged.canonical.decoded.answers == [(1,19)])

def disposal_prunes_callbacks : Bool := initialResult.toOption.any (fun initial =>
  let report := stepExternal schema runtime initial true (.dispatch (send (.remove 1)) (.pure ())) 128
  report.disposition == .external && report.state.staged.subscriptions.records.length == 1 &&
  report.state.observers.values.length == 1 && report.state.observers.dirty.isEmpty)

def reload_epoch : Bool := (stage schema initialCanonical (event (.base (.reload 1))) 0).toOption.any (fun prepared =>
  prepared.state.table.authority.graphEpoch == 1 && prepared.state.table.authority.moduleEpoch == 0 &&
  !decide (Live prepared.state.table rowAnswerOne) && (prepareView viewPlan prepared.state 128 128 0).toOption.isSome)

def append_fresh : Bool := removed.toOption.any (fun before =>
  (stage schema before.state (event (.add "Three")) 2).toOption.any (fun after =>
    after.state.decoded.base.rows.map KeyedList.Row.key == [2,3] &&
    decide (Live after.state.table rowSourceTwo) && decide (Live after.state.table rowAnswerTwo) &&
    after.state.table.authority.nextIndex == 22 &&
    after.state.table.bindings.any (fun binding => binding.handle.index == 20 && binding.handle.owner == 11) &&
    after.state.table.bindings.any (fun binding => binding.handle.index == 21 && binding.handle.owner == 11)))
def rollback_complete : Bool :=
  let old : Staged schema := ⟨initialCanonical,{}⟩
  let program : TxnM schema Unit := .dispatch (send (.request 1))
    (.dispatch (send (.remove 1)) (.dispatch (send (.add "Three")) .reject))
  let output := attempt schema 128 128 old program
  output.state.canonical.domain == old.canonical.domain &&
  output.state.canonical.table.authority == old.canonical.table.authority &&
  output.state.canonical.table.bindings == old.canonical.table.bindings &&
  output.state.subscriptions == old.subscriptions && output.commands.isEmpty && output.rejected.isSome

def checks : List (String × Bool) := [
  ("initialization",initialization_ok),("final seeds without reaction",initialization_seeds),
  ("candidate row fetch",request_candidate_only),("old row ticket denied",request_twice_stale),
  ("current row ticket accepted",request_twice_current),("removed row reply denied",removed_reply_denied),
  ("row-owned source and derived target disposal",removed_owned_targets),("reorder keeps identities",reorder_stable),
  ("actual row-answer derived read",answer_actual_read),("actual final view read",final_view_actual_read),
  ("disposed derived read denied",removed_read_denied),("actual driver request/reply",throughDriver),
  ("disposal prunes callbacks",disposal_prunes_callbacks),("fresh graph epoch",reload_epoch),("append allocates fresh row source and node",append_fresh),
  ("late failure restores entire staged resource",rollback_complete)]
end ReactiveApp.Rows

def main : IO Unit := do
  for (name,passed) in ReactiveApp.Rows.checks do
    unless passed do throw (IO.userError s!"FAIL: {name}")
    IO.println s!"PASS: {name}"
