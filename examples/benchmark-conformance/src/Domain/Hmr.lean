import Domain.BenchState
import LakeportDataCodec.Prim

/-!
# `Domain.Hmr` — Proof-backed HMR checkpoint/restore codec for `BenchState`

Wired via `[lakeport]` `hmrSave`/`hmrLoad`/`hmrLaw` in `lakefile.toml`.
The generated root module checks `load (save d) = some d` via `Domain.Hmr.law`
before emitting `lakeport_checkpoint` / `lakeport_restore` Wasm exports.
Zero `sorry`, zero custom axioms.
-/
namespace Domain.Hmr
open Domain.BenchState
open Lakeport.DataCodec

private def splitCount : List UInt8 → Nat → Option (Nat × List UInt8)
  | 0 :: rest, acc => splitCount rest (acc + 1)
  | 0xFE :: rest, acc => some (acc, rest)
  | _, _ => none

private theorem splitCount_replicate (n acc : Nat) (rest : List UInt8) :
    splitCount (List.replicate n (0 : UInt8) ++ (0xFE : UInt8) :: rest) acc = some (acc + n, rest) := by
  induction n generalizing acc with
  | zero => rfl
  | succ k ih =>
    simpa [List.replicate_succ, splitCount, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using ih (acc + 1)

private def splitCommit : List UInt8 → Nat → Option (Nat × List UInt8)
  | 0 :: rest, acc => splitCommit rest (acc + 1)
  | 0xFF :: rest, acc => some (acc, rest)
  | _, _ => none

private theorem splitCommit_replicate (n acc : Nat) (rest : List UInt8) :
    splitCommit (List.replicate n (0 : UInt8) ++ (0xFF : UInt8) :: rest) acc = some (acc + n, rest) := by
  induction n generalizing acc with
  | zero => rfl
  | succ k ih =>
    simpa [List.replicate_succ, splitCommit, Nat.add_assoc, Nat.add_comm, Nat.add_left_comm] using ih (acc + 1)

def save (s : BenchState) : ByteArray :=
  toArray
    (List.replicate s.count (0 : UInt8) ++
      (0xFE : UInt8) :: (List.replicate s.commit (0 : UInt8) ++
        (0xFF : UInt8) :: utf8Bytes s.draft))

def load (b : ByteArray) : Option BenchState :=
  match splitCount (toList b) 0 with
  | some (count, rest1) =>
    match splitCommit rest1 0 with
    | some (commit, rest2) =>
      match parseUTF8 rest2 with
      | .ok draft => some { count, commit, draft }
      | .error _ => none
    | none => none
  | none => none

theorem law (s : BenchState) : load (save s) = some s := by
  cases s with
  | mk count commit draft =>
    simp [load, save, splitCount_replicate, splitCommit_replicate, utf8_roundtrip]

end Domain.Hmr
