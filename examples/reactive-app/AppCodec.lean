import App
import Lakeport.App.Project
namespace ReactiveApp
open Lakeport.Signals ViewApi

def rowsTerm : List KeyedList.Row → Term
  | [] => .nil
  | r :: rs => .cons (.pair (.nat r.key) (.string r.label)) (rowsTerm rs)
def rowsDecode : Term → Option (List KeyedList.Row)
  | .nil => some []
  | .cons (.pair (.nat key) (.string label)) tail =>
      (rowsDecode tail).map (⟨key, label⟩ :: ·)
  | _ => none
theorem rows_roundtrip (rows : List KeyedList.Row) : rowsDecode (rowsTerm rows) = some rows := by
  induction rows with
  | nil => rfl
  | cons r rs ih => cases r; simp [rowsTerm, rowsDecode, ih]
theorem rows_typed (rows : List KeyedList.Row) : WT [] (.list (.prod .nat .string)) (rowsTerm rows) := by
  induction rows with
  | nil => exact .nil
  | cons r rs ih => exact .cons (.pair .nat .string) ih

def optionNat : Option Nat → Term | none => .none | some n => .some (.nat n)
def decodeNat : Term → Option (Option Nat)
  | .none => some none | .some (.nat n) => some (some n) | _ => none
 theorem nat_roundtrip (v : Option Nat) : decodeNat (optionNat v) = some v := by cases v <;> rfl
 theorem nat_typed (v : Option Nat) : WT [] (.option .nat) (optionNat v) := by
  cases v with | none => exact .none | some n => exact .some .nat

def optionName : Option Form.Name → Term | none => .none | some n => .some (.string n.value)
def decodeName : Term → Option (Option Form.Name)
  | .none => some none
  | .some (.string value) => if hn : value ≠ "" then some (some ⟨value, hn⟩) else none
  | _ => none
 theorem name_roundtrip (v : Option Form.Name) : decodeName (optionName v) = some v := by
  cases v with
  | none => rfl
  | some n => simp [optionName, decodeName, n.nonempty]
 theorem name_typed (v : Option Form.Name) : WT [] (.option .string) (optionName v) := by
  cases v with | none => exact .none | some n => exact .some .string

def domainCode : DataCode := .prod .nat (.prod .string (.prod (.option .string)
  (.prod (.list (.prod .nat .string)) (.prod .nat (.prod .nat (.prod .nat (.prod .nat
    (.prod .nat (.prod .bool (.option .nat))))))))))

def encode (s : AppSlice.State) : Term :=
  .pair (.nat s.counter.count) (.pair (.string s.form.draft) (.pair (optionName s.form.submitted)
    (.pair (rowsTerm s.rows) (.pair (.nat s.nextKey) (.pair (.nat s.epoch.owner)
      (.pair (.nat s.epoch.lifetime) (.pair (.nat s.epoch.reload) (.pair (.nat s.serial)
        (.pair (.bool s.pending) (optionNat s.answer))))))))))

def decode : Term → Option AppSlice.State
  | .pair (.nat count) (.pair (.string draft) (.pair submitted
      (.pair rows (.pair (.nat nextKey) (.pair (.nat owner) (.pair (.nat lifetime)
        (.pair (.nat reload) (.pair (.nat serial) (.pair (.bool pending) answer))))))))) => do
    let submitted ← decodeName submitted
    let rows ← rowsDecode rows
    let answer ← decodeNat answer
    if bound : count ≤ 10 then
      if unique : (rows.map KeyedList.Row.key).Nodup then
        if allocated : rows.all (fun row => row.key < nextKey) = true then
          some ⟨⟨count, bound⟩, ⟨draft, submitted⟩, rows, unique, nextKey, allocated,
            ⟨owner, lifetime, reload⟩, serial, pending, answer⟩
        else none
      else none
    else none
  | _ => none

theorem roundtrip (s : AppSlice.State) : decode (encode s) = some s := by
  rcases s with ⟨⟨count, bound⟩, ⟨draft, submitted⟩, rows, unique, nextKey, allocated,
    ⟨owner, lifetime, reload⟩, serial, pending, answer⟩
  simp [encode, decode, name_roundtrip, rows_roundtrip, nat_roundtrip, bound, unique]
  simpa using allocated

theorem encode_typed (s : AppSlice.State) : WT [] domainCode (encode s) := by
  exact .pair .nat (.pair .string (.pair (name_typed _) (.pair (rows_typed _)
    (.pair .nat (.pair .nat (.pair .nat (.pair .nat (.pair .nat (.pair .bool (nat_typed _))))))))))

def representation : UserTypeRepr [] AppSlice.State domainCode :=
  ⟨encode, decode, roundtrip, encode_typed⟩
end ReactiveApp
