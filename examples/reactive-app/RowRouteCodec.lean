import RouteCodec
import RowCodec
namespace ReactiveApp.RowRoutes
open Lakeport.Signals Lakeport.App AuthoringTrial

def actionCode : DataCode := .sum Routes.actionCode
  (.sum .string (.sum .nat (.sum .nat (.prod RowCodec.ticketCode .nat))))
def actionTerm : Action → Term
  | .base a => .left (Routes.actionTerm a)
  | .add label => .right (.left (.string label))
  | .remove key => .right (.right (.left (.nat key)))
  | .request key => .right (.right (.right (.left (.nat key))))
  | .reply ticket value => .right (.right (.right (.right (.pair (RowCodec.ticketTerm ticket) (.nat value)))))
def actionDecode : Term → Option Action
  | .left a => (Routes.actionDecode a).map Action.base
  | .right (.left (.string label)) => some (.add label)
  | .right (.right (.left (.nat key))) => some (.remove key)
  | .right (.right (.right (.left (.nat key)))) => some (.request key)
  | .right (.right (.right (.right (.pair ticket (.nat value))))) => do return .reply (← RowCodec.ticketDecode ticket) value
  | _ => none
theorem action_roundtrip (a : Action) : actionDecode (actionTerm a) = some a := by
  cases a <;> simp [actionDecode, actionTerm, Routes.action_roundtrip, RowCodec.ticket_roundtrip]
theorem action_typed (a : Action) : WT [] actionCode (actionTerm a) := by
  cases a with
  | base a => exact .left (Routes.action_typed a)
  | add label => exact .right (.left .string)
  | remove key => exact .right (.right (.left .nat))
  | request key => exact .right (.right (.right (.left .nat)))
  | reply ticket value => exact .right (.right (.right (.right (.pair (RowCodec.ticket_typed ticket) .nat))))
def eventCode : DataCode := .prod Routes.epochCode actionCode
def eventTerm (e : Event) : Term := .pair (Routes.epochTerm e.epoch) (actionTerm e.action)
def eventDecode : Term → Option Event
  | .pair epoch action => do return ⟨← Routes.epochDecode epoch, ← actionDecode action⟩
  | _ => none
theorem event_roundtrip (e : Event) : eventDecode (eventTerm e) = some e := by
  cases e; simp [eventDecode, eventTerm, Routes.epoch_roundtrip, action_roundtrip]
def eventRepr : UserTypeRepr [] Event eventCode :=
  ⟨eventTerm, eventDecode, event_roundtrip, fun e => .pair (Routes.epoch_typed _) (action_typed _)⟩

theorem event_admitted (s : State) (e : Event) (current : e.epoch = s.base.epoch) :
    admitRoute eventRepr (fun e => decide (e.epoch = s.base.epoch)) eventCode (eventTerm e) = .ok e := by
  apply admitRoute_roundtrip; rfl; simp [current]
theorem stale_event_denied (s : State) (e : Event) (stale : e.epoch ≠ s.base.epoch) :
    admitRoute eventRepr (fun e => decide (e.epoch = s.base.epoch)) eventCode (eventTerm e) = .error .stale := by
  simp [admitRoute, eventRepr, event_roundtrip, stale, eventCode, actionCode,
    Routes.actionCode, Routes.epochCode, RowCodec.ticketCode, refsKnown]
end ReactiveApp.RowRoutes
