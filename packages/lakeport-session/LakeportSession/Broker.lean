import LakeportSession.Ids
namespace LakeportSession
/-- Exact schema bytes and exact retained body bytes. No executable payload. -/
structure Payload where
  schema : ByteArray
  body : ByteArray
  deriving DecidableEq
structure Entry where
  origin : OriginId
  payload : Payload
  deriving DecidableEq
structure Completion where
  origin : OriginId
  payload : Payload
  deriving DecidableEq
structure Delivery where
  origin : OriginId
  appCommit : AppCommitId
  deriving DecidableEq
structure Budget where
  entries : Nat
  records : Nat
  retainedPayloadBytes : Nat
  deriving DecidableEq
/-- Append-only session-volatile journal. Constructors are data, not admission authority. -/
structure Broker where
  budget : Budget
  table : List Entry := []
  released : List OriginId := []
  handedOut : List OriginId := []
  withdrawn : List OriginId := []
  unknown : List OriginId := []
  completions : List Completion := []
  deliveries : List Delivery := []
  deriving DecidableEq
inductive Error where
  | absent | conflict | resourceLimit | wrongPhase
  deriving DecidableEq
structure Go where
  origin : OriginId
  deriving DecidableEq
structure Reply where
  state : Broker
  error : Option Error := none
  go : Option Go := none
  deriving DecidableEq
def reject (s : Broker) (e : Error) : Reply := ⟨s, some e, none⟩
def accept (s : Broker) : Reply := ⟨s, none, none⟩
def init (budget : Budget) : Broker := ⟨budget, [], [], [], [], [], [], []⟩
def lookup (s : Broker) (id : OriginId) : Option Payload :=
  (s.table.find? (fun e => e.origin == id)).map Entry.payload
def recordCount (s : Broker) : Nat :=
  s.table.length + s.released.length + s.handedOut.length + s.withdrawn.length +
  s.unknown.length + s.completions.length + s.deliveries.length
def room (s : Broker) : Bool := recordCount s + 1 ≤ s.budget.records
def payloadBytes (p : Payload) : Nat := p.schema.size + p.body.size
def retainedPayloadBytes (s : Broker) : Nat :=
  (s.table.map (fun e => payloadBytes e.payload)).sum +
  (s.completions.map (fun e => payloadBytes e.payload)).sum
def eligible (s : Broker) (id : OriginId) : Bool :=
  (lookup s id).isSome && s.released.contains id &&
  !s.handedOut.contains id && !s.withdrawn.contains id
def enroll (s : Broker) (id : OriginId) (p : Payload) : Reply :=
  match lookup s id with
  | some old => if old = p then accept s else reject s .conflict
  | none =>
    if room s ∧ s.table.length + 1 ≤ s.budget.entries ∧
        retainedPayloadBytes s + payloadBytes p ≤ s.budget.retainedPayloadBytes then
      accept { s with table := s.table ++ [⟨id,p⟩] }
    else reject s .resourceLimit
/-- Records a supervisor assertion; does not itself prove a host acknowledgement. -/
def releaseRecorded (s : Broker) (id : OriginId) : Reply :=
  if (lookup s id).isNone then reject s .absent
  else if s.handedOut.contains id || s.withdrawn.contains id then reject s .wrongPhase
  else if s.released.contains id then accept s
  else if room s then accept { s with released := s.released ++ [id] } else reject s .resourceLimit
def peek (s : Broker) (id : OriginId) : Option Payload :=
  if eligible s id then lookup s id else none
/-- Go is local authorization; no world side effect is performed. -/
def commitBegin (s : Broker) (id : OriginId) : Reply :=
  if eligible s id then
    if room s then
      match lookup s id with
      | none => reject s .absent
      | some _p => ⟨{ s with handedOut := s.handedOut ++ [id] }, none, some ⟨id⟩⟩
    else reject s .resourceLimit
  else reject s .wrongPhase
def withdraw (s : Broker) (id : OriginId) : Reply :=
  if (lookup s id).isNone then reject s .absent
  else if s.handedOut.contains id then reject s .wrongPhase
  else if s.withdrawn.contains id then accept s
  else if room s then accept { s with withdrawn := s.withdrawn ++ [id] } else reject s .resourceLimit
def completionFor (s : Broker) (id : OriginId) : Option Payload :=
  (s.completions.find? (fun e => e.origin == id)).map Completion.payload
/-- Cancellation/trap after handout records uncertainty, never undispatched work.
Known completion wins over a later cancellation/trap report. -/
def markUnknown (s : Broker) (id : OriginId) : Reply :=
  if (completionFor s id).isSome then reject s .wrongPhase
  else if s.handedOut.contains id then
    if s.unknown.contains id then accept s
    else if room s then accept { s with unknown := s.unknown ++ [id] } else reject s .resourceLimit
  else reject s .wrongPhase
/-- Also the reconciliation ingress: actual retained result, including after unknown. -/
def complete (s : Broker) (id : OriginId) (p : Payload) : Reply :=
  if !s.handedOut.contains id then reject s .wrongPhase
  else match completionFor s id with
  | some old => if old = p then accept s else reject s .conflict
  | none =>
    if retainedPayloadBytes s + payloadBytes p ≤ s.budget.retainedPayloadBytes then
      if room s then accept { s with completions := s.completions ++ [⟨id,p⟩] } else reject s .resourceLimit
    else reject s .resourceLimit
def deliveredAppCommit (s : Broker) (id : OriginId) (app : AppCommitId) : Reply :=
  if (completionFor s id).isNone then reject s .wrongPhase
  else match s.deliveries.find? (fun d => d.origin == id) with
  | some old => if old.appCommit = app then accept s else reject s .conflict
  | none => if room s then accept { s with deliveries := s.deliveries ++ [⟨id,app⟩] } else reject s .resourceLimit
end LakeportSession
