import AppSchema
import RowAdapter
namespace ReactiveApp.RowCodec
open Lakeport.Signals AuthoringTrial

def ticketCode : DataCode := .prod .nat (.prod .nat (.prod .nat (.prod .nat .nat)))
def ticketTerm (t : RowTicket) : Term := .pair (.nat t.epoch.owner) (.pair (.nat t.epoch.lifetime)
  (.pair (.nat t.epoch.reload) (.pair (.nat t.key) (.nat t.serial))))
def ticketDecode : Term → Option RowTicket
  | .pair (.nat o) (.pair (.nat l) (.pair (.nat r) (.pair (.nat k) (.nat n)))) => some ⟨⟨o,l,r⟩,k,n⟩
  | _ => none
theorem ticket_roundtrip (t : RowTicket) : ticketDecode (ticketTerm t) = some t := by cases t; rfl
theorem ticket_typed (t : RowTicket) : WT [] ticketCode (ticketTerm t) :=
  .pair .nat (.pair .nat (.pair .nat (.pair .nat .nat)))

def ticketsTerm : List RowTicket → Term
  | [] => .nil
  | t :: ts => .cons (ticketTerm t) (ticketsTerm ts)
def ticketsDecode : Term → Option (List RowTicket)
  | .nil => some []
  | .cons t ts => do return (← ticketDecode t) :: (← ticketsDecode ts)
  | _ => none
theorem tickets_roundtrip (ts : List RowTicket) : ticketsDecode (ticketsTerm ts) = some ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih => simp [ticketsTerm, ticketsDecode, ticket_roundtrip, ih]
theorem tickets_typed (ts : List RowTicket) : WT [] (.list ticketCode) (ticketsTerm ts) := by
  induction ts with
  | nil => exact .nil
  | cons t ts ih => exact .cons (ticket_typed t) ih

def answersTerm : List (Nat × Nat) → Term
  | [] => .nil
  | (k,v) :: ts => .cons (.pair (.nat k) (.nat v)) (answersTerm ts)
def answersDecode : Term → Option (List (Nat × Nat))
  | .nil => some []
  | .cons (.pair (.nat k) (.nat v)) ts => (answersDecode ts).map ((k,v) :: ·)
  | _ => none
theorem answers_roundtrip (ts : List (Nat × Nat)) : answersDecode (answersTerm ts) = some ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih => cases t; simp [answersTerm, answersDecode, ih]
theorem answers_typed (ts : List (Nat × Nat)) : WT [] (.list (.prod .nat .nat)) (answersTerm ts) := by
  induction ts with
  | nil => exact .nil
  | cons t ts ih => cases t; exact .cons (.pair .nat .nat) ih

def code : DataCode := .prod ReactiveApp.domainCode (.prod .nat (.prod (.list ticketCode) (.list (.prod .nat .nat))))
/-- Full resource state, including both serials, pending tickets and answers. -/
def encode (s : State) : Term := .pair (ReactiveApp.encode s.base)
  (.pair (.nat s.serial) (.pair (ticketsTerm s.pending) (answersTerm s.answers)))
def decode : Term → Option State
  | .pair b (.pair (.nat serial) (.pair pending answers)) => do
      return ⟨← ReactiveApp.decode b, serial, ← ticketsDecode pending, ← answersDecode answers⟩
  | _ => none
theorem roundtrip (s : State) : decode (encode s) = some s := by
  cases s; simp [encode, decode, ReactiveApp.roundtrip, tickets_roundtrip, answers_roundtrip]
theorem typed (s : State) : WT [] code (encode s) :=
  .pair (encode_typed s.base) (.pair .nat (.pair (tickets_typed s.pending) (answers_typed s.answers)))
def representation : UserTypeRepr [] State code := ⟨encode, decode, roundtrip, typed⟩
end ReactiveApp.RowCodec
