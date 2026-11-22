import AppValidity
namespace ReactiveApp.Routes
open Lakeport.Signals Lakeport.App ViewApi

def epochCode : DataCode := .prod .nat (.prod .nat .nat)
def epochTerm (e : AppSlice.Epoch) : Term := .pair (.nat e.owner) (.pair (.nat e.lifetime) (.nat e.reload))
def epochDecode : Term → Option AppSlice.Epoch
  | .pair (.nat o) (.pair (.nat l) (.nat r)) => some ⟨o,l,r⟩
  | _ => none
theorem epoch_roundtrip (e : AppSlice.Epoch) : epochDecode (epochTerm e) = some e := by cases e; rfl
theorem epoch_typed (e : AppSlice.Epoch) : WT [] epochCode (epochTerm e) := .pair .nat (.pair .nat .nat)
def actionCode : DataCode := .prod .nat (.prod .nat (.prod .string (.prod epochCode (.prod .nat .nat))))
def actionParts (a : AppSlice.Action) : Nat × Nat × String × AppSlice.Epoch × Nat × Nat :=
  let zero : AppSlice.Epoch := ⟨0,0,0⟩
  match a with
  | .counter .increment => (0,0,"",zero,0,0)
  | .form (.edit v) => (1,0,v,zero,0,0)
  | .form .submit => (2,0,"",zero,0,0)
  | .rows .reverse => (3,0,"",zero,0,0)
  | .rows (.remove k) => (4,k,"",zero,0,0)
  | .rows (.append k v) => (5,k,v,zero,0,0)
  | .request => (6,0,"",zero,0,0)
  | .reply t v => (7,0,"",t.epoch,t.request,v)
  | .reload n => (8,n,"",zero,0,0)
def actionTerm (a : AppSlice.Action) : Term :=
  let (tag,n,str,e,r,v) := actionParts a
  .pair (.nat tag) (.pair (.nat n) (.pair (.string str) (.pair (epochTerm e) (.pair (.nat r) (.nat v)))))
def actionDecode : Term → Option AppSlice.Action
  | .pair (.nat tag) (.pair (.nat n) (.pair (.string str) (.pair e (.pair (.nat r) (.nat v))))) => do
      let e ← epochDecode e
      match tag with
      | 0 => some (.counter .increment)
      | 1 => some (.form (.edit str))
      | 2 => some (.form .submit)
      | 3 => some (.rows .reverse)
      | 4 => some (.rows (.remove n))
      | 5 => some (.rows (.append n str))
      | 6 => some .request
      | 7 => some (.reply ⟨e,r⟩ v)
      | 8 => some (.reload n)
      | _ => none
  | _ => none
theorem action_roundtrip (a : AppSlice.Action) : actionDecode (actionTerm a) = some a := by
  cases a with
  | counter e => cases e; rfl
  | form e => cases e <;> rfl
  | rows e => cases e <;> rfl
  | request => rfl
  | reply t v => cases t; simp [actionTerm, actionParts, actionDecode, epoch_roundtrip]
  | reload n => rfl
theorem action_typed (a : AppSlice.Action) : WT [] actionCode (actionTerm a) :=
  .pair .nat (.pair .nat (.pair .string (.pair (epoch_typed _) (.pair .nat .nat))))
def eventCode : DataCode := .prod epochCode actionCode
def eventTerm (e : AppSlice.Event) : Term := .pair (epochTerm e.epoch) (actionTerm e.action)
def eventDecode : Term → Option AppSlice.Event
  | .pair e a => do return ⟨← epochDecode e, ← actionDecode a⟩
  | _ => none
theorem event_roundtrip (e : AppSlice.Event) : eventDecode (eventTerm e) = some e := by
  cases e; simp [eventDecode,eventTerm,epoch_roundtrip,action_roundtrip]
def eventRepr : UserTypeRepr [] AppSlice.Event eventCode :=
  ⟨eventTerm,eventDecode,event_roundtrip,fun e => .pair (epoch_typed _) (action_typed _)⟩
def fieldCode : DataCode := .prod epochCode .unit
def fieldTerm (f : AppSlice.Field) : Term := .pair (epochTerm f.epoch) .unit
def fieldDecode : Term → Option AppSlice.Field
  | .pair e .unit => do return ⟨← epochDecode e,.name⟩
  | _ => none
theorem field_roundtrip (f : AppSlice.Field) : fieldDecode (fieldTerm f) = some f := by
  rcases f with ⟨e,f⟩; cases f; simp [fieldDecode,fieldTerm,epoch_roundtrip]
def fieldRepr : UserTypeRepr [] AppSlice.Field fieldCode :=
  ⟨fieldTerm,fieldDecode,field_roundtrip,fun f => .pair (epoch_typed _) .unit⟩

theorem event_admitted (s : AppSlice.State) (e : AppSlice.Event) (current : e.epoch = s.epoch) :
    admitRoute eventRepr (fun e => decide (e.epoch = s.epoch)) eventCode (eventTerm e) = .ok e := by
  apply admitRoute_roundtrip; rfl; simp [current]
theorem stale_event_denied (s : AppSlice.State) (e : AppSlice.Event) (stale : e.epoch ≠ s.epoch) :
    admitRoute eventRepr (fun e => decide (e.epoch = s.epoch)) eventCode (eventTerm e) = .error .stale := by
  simp [admitRoute, eventRepr, event_roundtrip, stale, eventCode, actionCode, epochCode, refsKnown]
end ReactiveApp.Routes
