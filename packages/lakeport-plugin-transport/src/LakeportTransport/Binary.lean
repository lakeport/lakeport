import LakeportTransport
namespace LakeportTransport

private def alphabet : Array Char := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".toList.toArray
private def digit (n : Nat) : Char := alphabet[n % 64]!

-- Emit into a reversed accumulator before the tail call. Neither the encoder
-- nor decoder retains one continuation for each input triple/quartet.
private def encode64Rev : List UInt8 → List Char → List Char
  | [], out => out.reverse
  | [a], out =>
      ('=' :: '=' :: digit (a.toNat % 4 * 16) :: digit (a.toNat / 4) :: out).reverse
  | [a,b], out =>
      ('=' :: digit (b.toNat % 16 * 4) :: digit (a.toNat % 4 * 16 + b.toNat / 16) :: digit (a.toNat / 4) :: out).reverse
  | a :: b :: c :: rest, out =>
      encode64Rev rest (digit (c.toNat % 64) :: digit (b.toNat % 16 * 4 + c.toNat / 64) ::
        digit (a.toNat % 4 * 16 + b.toNat / 16) :: digit (a.toNat / 4) :: out)

/-- Binary body encoding authored and executed in Lean, not a host string cast. -/
def encodeBase64 (bytes : ByteArray) : String := String.ofList (encode64Rev bytes.data.toList [])

private def value (c : Char) : Option Nat :=
  let n := alphabet.toList.idxOf c
  if n < 64 then some n else none

private def decode64Rev : List Char → List UInt8 → Option (List UInt8)
  | [], out => some out.reverse
  | [a,b,'=','='], out => do
    let a ← value a; let b ← value b
    if b % 16 != 0 then none else some ((UInt8.ofNat (a*4+b/16) :: out).reverse)
  | [a,b,c,'='], out => do
    let a ← value a; let b ← value b; let c ← value c
    if c % 4 != 0 then none else some ((UInt8.ofNat (b%16*16+c/4) :: UInt8.ofNat (a*4+b/16) :: out).reverse)
  | a :: b :: c :: d :: rest, out => do
    let a ← value a; let b ← value b; let c ← value c; let d ← value d
    decode64Rev rest (UInt8.ofNat (c%4*64+d) :: UInt8.ofNat (b%16*16+c/4) :: UInt8.ofNat (a*4+b/16) :: out)
  | _, _ => none

def decodeBase64 (s : String) : Option ByteArray :=
  (decode64Rev s.toList []).map (fun xs => ByteArray.mk xs.toArray)
example : decodeBase64 "Zh==" = none := by decide
example : decodeBase64 "AAE=" = some (ByteArray.mk #[0,1]) := by decide
end LakeportTransport
