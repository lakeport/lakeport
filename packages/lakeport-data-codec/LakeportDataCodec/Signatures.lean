import LakeportDataCodec.Prim
import LakeportSignals.Data
namespace Lakeport.DataCodec
open Lakeport.Signals
/-- A deployment choice, not a default or stack-safety claim. -/
structure Limits where
  maxBytes : Nat
  maxDepth : Nat
  maxNatBytes : Nat
  bytesBound : maxBytes ≤ 2^31 - 1

/-- Proposed payload data, not an encoder or schema-validity claim. -/
structure Payload where
  moduleEpoch : Nat
  code : DataCode
  term : Term

/-- Depth counts constructors, with a primitive leaf at depth one. -/
def codeDepth : DataCode → Nat
  | .prod a b | .sum a b => 1 + max (codeDepth a) (codeDepth b)
  | .list a | .option a | .handle a => 1 + codeDepth a
  | _ => 1

/-- Every cons spine constructor counts. Embedded handle outputCode is a child. -/
def termDepth : Term → Nat
  | .pair a b | .cons a b => 1 + max (termDepth a) (termDepth b)
  | .left a | .right a | .some a | .ctor _ _ a => 1 + termDepth a
  | .handle h => 1 + codeDepth h.outputCode
  | _ => 1

/-- Signature carriers for future concrete functions. These are type aliases,
    not codec values or records carrying assumed inverse laws. -/
abbrev Encoder (α : Type) := Limits → α → Except Error Bytes
abbrev Parser (α : Type) := Limits → Cursor → Except Error (α × Cursor)
abbrev WholeParser (α : Type) := Limits → Bytes → Except Error α
end Lakeport.DataCodec
