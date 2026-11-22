import LakeportWeb.Wire.Raw

open Lakeport Lakeport.Web.Wire.Raw

namespace RawPayloadTests

instance [BEq ε] [BEq α] : BEq (Except ε α) where
  beq a b := match a, b with
    | .ok x, .ok y => x == y
    | .error x, .error y => x == y
    | _, _ => false


def nested : Nat → Signals.Term
  | 0 => .unit
  | n + 1 => .left (nested n)

theorem nested_depth (n : Nat) : DataCodec.termDepth (nested n) = n + 1 := by
  induction n with
  | zero => rfl
  | succ n ih => simp [nested, DataCodec.termDepth, ih, Nat.add_comm]

/-- A concrete AST value remains constructible while its physical encoding refuses. -/
example : encode ⟨0, [⟨7, [], [], some (nested 512)⟩]⟩ = .error .tooLarge :=
  encode_refuses_depth 7 (nested 512) (by rw [nested_depth]; decide)

example : readRecord (encodeRecord ⟨7, [], [], none⟩ ++ [99]) =
    .ok (⟨7, [], [], none⟩, [99]) :=
  readRecord_encode 7 [] [] [99] (by decide) (by decide) (by simp)

#print axioms decode_encode
#print axioms encode_size
#print axioms decode_exact
#print axioms decodeCount_eq
#print axioms encode_refuses_depth

def check (label : String) (ok : Bool) : IO Unit := do
  unless ok do throw (IO.userError label)
  IO.println s!"ok {label}"

def main : IO Unit := do
  let r : Record := ⟨7, [1, 2], ["hello", "λ"], some (.pair (.nat (2^100)) (.string "typed"))⟩
  let f : Frame := ⟨3, [r, ⟨8, [], [], none⟩]⟩
  let .ok bs := encode f | throw (IO.userError "encode")
  check "typed physical roundtrip" (decode bs == .ok f)
  check "tail encoder" (encodeTail f == .ok bs)
  check "count decoder" (decodeCount bs == .ok f)
  check "tail decoder" (decodeTail bs == .ok f)
  check "exact size" (bs.length == frameSize f)
  check "payload-free base size 16" (recordSize ⟨0, [], [], none⟩ == 16)
  check "unit payload size 21" (recordSize ⟨0, [], [], some .unit⟩ == 21)
  check "version 2" (frameVersion == 2)
  check "unknown flag" (readPayload (put32 2) == .error .malformedPayload)
  check "missing flag" (readPayload [] == .error .truncated)
  check "missing length" (readPayload (put32 1) == .error .truncated)
  check "truncated payload" (readPayload (put32 1 ++ put32 2 ++ [0]) == .error .truncated)
  check "bad term tag" (readPayload (put32 1 ++ put32 1 ++ [255]) == .error .malformedPayload)
  check "bad payload UTF8" (readPayload (put32 1 ++ put32 6 ++ [6, 1, 0, 0, 0, 255]) == .error .malformedPayload)
  check "payload trailing bytes" (readPayload (put32 1 ++ put32 2 ++ [0, 0]) == .error .malformedPayload)
  let allowed : Frame := ⟨0, [⟨0, [], [], some (nested 511)⟩]⟩
  let .ok boundary := encode allowed | throw (IO.userError "depth 512 encode")
  check "depth 512 roundtrip" (decode boundary == .ok allowed)
  let refused : Frame := ⟨0, [⟨0, [], [], some (nested 512)⟩]⟩
  check "depth 513 encode refusal" (encode refused == .error .tooLarge)
  check "depth 513 parse refusal" (readPayload (encodePayload (some (nested 512))) == .error .malformedPayload)
  check "frame trailing bytes" (decode (bs ++ [0]) == .error .trailingBytes)
  check "version 1 rejected" (decode (put32 magic ++ put32 1 ++ bs.drop 8) == .error .badVersion)

end RawPayloadTests

def main : IO Unit := RawPayloadTests.main
